import AppKit
import HeliumSong
import QuartzCore
import Synchronization
import os
import simd

/// How far the picture has been dragged, and where it was pressed. Views that share a hand turn together.
public final class StageHand: Sendable {
    fileprivate let state = Mutex((drag: SIMD2<Double>.zero, isDragging: false, press: StageInput.Press()))
    fileprivate let music = Mutex<(arrangement: Arrangement, take: Int, isIdle: Bool)?>(nil)

    public init() {}

    /// What plays, without the way through SwiftUI. If the needle got to another place first, there would be one more picture of
    /// what was there before.
    public func hold(_ input: StageInput) { music.withLock { $0 = (input.arrangement, input.take, input.isIdle) } }
}

/// The stage in a window. It draws on a thread of its own, so a busy app never costs it a picture.
public final class StageView: NSView {
    /// What to show. What depends on the display is filled in here.
    public var input: StageInput {
        get { loop.input.withLock { $0 } }
        set {
            loop.input.withLock {
                let mine = $0
                $0 = newValue
                ($0.headroom, $0.scale) = (mine.headroom, mine.scale)
            }
        }
    }

    private let metal: CAMetalLayer
    private let loop: StageLoop
    private let hand: StageHand
    private var observers: [any NSObjectProtocol] = []

    /// `clock` answers where the song is at a moment in the near future. It is called from the drawing thread.
    public init(hand: StageHand = StageHand(), clock: @escaping @Sendable (Double) -> Moment) throws {
        self.hand = hand
        guard let device = MTLCreateSystemDefaultDevice() else { throw StageError.needsMetal4 }
        metal = CAMetalLayer()
        metal.device = device
        metal.pixelFormat = StageRenderer.pixelFormat
        metal.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        metal.preferredDynamicRange = .high
        metal.isOpaque = true
        metal.backgroundColor = .black
        loop = StageLoop(renderer: try StageRenderer(device: device), layer: metal, hand: hand, clock: clock)
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        loop.stop()
    }

    public override func makeBackingLayer() -> CALayer { metal }

    // MARK: - Window and display

    public override func viewDidMoveToWindow() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { return loop.stop() }
        observe(NSWindow.didChangeOcclusionStateNotification, of: window) { $0.matchWindow() }
        observe(NSWindow.didChangeScreenNotification, of: window) { $0.matchDisplay() }
        observe(NSApplication.didChangeScreenParametersNotification, of: nil) { $0.matchDisplay() }
        matchSize()
        matchDisplay()
        loop.start()
        matchWindow()
    }

    private func observe(_ name: Notification.Name, of object: Any?, _ action: @escaping @MainActor (StageView) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        })
    }

    public override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        matchSize()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        matchSize()
    }

    private func matchSize() {
        let size = convertToBacking(bounds.size)
        guard size.width >= 16, size.height >= 16 else { return }
        let scale = window?.backingScaleFactor ?? 2
        loop.input.withLock { $0.scale = scale }
        metal.contentsScale = scale
        metal.drawableSize = size
    }

    /// Light can go past white where the display has room for it. Beyond three times it only dazzles.
    private func matchDisplay() {
        let headroom = window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
        loop.input.withLock { $0.headroom = Float(min(max(headroom, 1), 3)) }
    }

    /// Nobody is looking at a covered window, so it doesn't draw.
    private func matchWindow() {
        loop.setPaused(window?.occlusionState.contains(.visible) != true)
    }

    // MARK: - Dragging

    public override var mouseDownCanMoveWindow: Bool { false }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil), place = (input.wall ?? .full).toView.inverse * SIMD3(point.x / bounds.width, 1 - point.y / bounds.height, 1)
        hand.state.withLock {
            $0.isDragging = true
            ($0.press.count, $0.press.place) = ($0.press.count + 1, SIMD2(place.x, place.y) / place.z)
        }
    }

    public override func mouseDragged(with event: NSEvent) {
        hand.state.withLock { $0.drag += SIMD2(-event.deltaX * 0.28, event.deltaY * 0.22) }
    }

    public override func mouseUp(with event: NSEvent) {
        hand.state.withLock { $0.isDragging = false }
    }
}

/// Draws a picture every time the display is ready for one.
///
/// Everything except `input` belongs to whoever has the `turn`.
private final class StageLoop: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    let input = Mutex(StageInput())

    private let renderer: StageRenderer
    private let layer: CAMetalLayer
    private let hand: StageHand
    private let clock: @Sendable (Double) -> Moment
    private var director = StageDirector()
    private var link: CAMetalDisplayLink?
    private var last: Double?
    private var pace = Pace()
    /// The look that is shown until the one somebody chose is ready.
    private var look: Look?
    /// While a panel slides in or out, macOS may ask for a picture on the main thread as well. They are drawn one after the other.
    private let turn = Mutex(())

    private let runLoop = Mutex<CFRunLoop?>(nil)

    init(renderer: StageRenderer, layer: CAMetalLayer, hand: StageHand, clock: @escaping @Sendable (Double) -> Moment) {
        self.renderer = renderer
        self.layer = layer
        self.hand = hand
        self.clock = clock
        super.init()
        renderer.use(layer.residencySet)
    }

    func start() {
        guard runLoop.withLock({ $0 }) == nil else { return }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            runLoop.withLock { $0 = CFRunLoopGetCurrent() }
            let link = CAMetalDisplayLink(metalLayer: layer)
            link.delegate = self
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .current, forMode: .default)
            self.link = link
            ready.signal()
            CFRunLoopRun()
            link.invalidate()
            self.link = nil
        }
        thread.name = "Helium stage"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }

    func stop() {
        runLoop.withLock {
            if let loop = $0 { CFRunLoopStop(loop) }
            $0 = nil
        }
    }

    func setPaused(_ isPaused: Bool) {
        guard let loop = runLoop.withLock({ $0 }) else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [self] in
            link?.isPaused = isPaused
            turn.withLock { _ in last = nil }
        }
        CFRunLoopWakeUp(loop)
    }

    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        turn.withLock { _ in draw(update) }
    }

    private func draw(_ update: CAMetalDisplayLink.Update) {
        let start = CACurrentMediaTime(), shown = update.targetPresentationTimestamp, texture = update.drawable.texture
        if let last, shown <= last { return }                                 // the other thread was here already
        let seconds = last.map { shown - $0 } ?? 0, moment = clock(shown)     // the clock first, so that the music is never older
        var input = input.withLock { $0 }
        (input.drag, input.isDragging, input.press) = hand.state.withLock { $0 }
        if let music = hand.music.withLock({ $0 }) { (input.arrangement, input.take, input.isIdle) = music }
        // The first picture is in the look that was chosen, and not in another one that gives way to it. The others get ready meanwhile, one by one.
        look = renderer.look(for: input.look) ?? look
        guard let look else { return }
        input.look = look
        _ = Look.allCases.first { renderer.look(for: $0) == nil }
        last = shown
        director.update(input, clock: moment, seconds: seconds, size: [Double(texture.width), Double(texture.height)])
        renderer.draw(director.frame, to: texture, presenting: update.drawable)
        pace.add(interval: seconds, processor: CACurrentMediaTime() - start, graphics: renderer.lastGPUTime, beat: moment.beat)
    }
}

/// Notes once a second how smoothly the stage runs. See it with
/// `log stream --level debug --predicate 'subsystem == "HeliumStudio"'`.
private struct Pace {
    private static let log = Logger(subsystem: "HeliumStudio", category: "pace")
    private var intervals: [Double] = [], processor: [Double] = [], graphics: [Double] = []

    mutating func add(interval: Double, processor: Double, graphics: Double, beat: Double) {
        intervals.append(interval)
        self.processor.append(processor)
        self.graphics.append(graphics)
        let elapsed = intervals.reduce(0, +)
        guard elapsed >= 1 else { return }
        func summary(_ times: [Double]) -> String {
            String(format: "%.2f ms, at most %.2f", times.sorted()[times.count / 2] * 1000, (times.max() ?? 0) * 1000)
        }
        let line = String(format: "beat %.2f, %.1f pictures a second, ", beat, Double(intervals.count) / elapsed)
            + "gap \(summary(intervals)), processor \(summary(self.processor)), graphics \(summary(self.graphics))"
        Self.log.debug("\(line, privacy: .public)")
        self = Pace()
    }
}
