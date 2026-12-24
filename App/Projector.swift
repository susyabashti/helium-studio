import AppKit
import HeliumStage
import SwiftUI

/// Throws the stage on another screen, such as a projector or a television. Without one it can fill the studio's own display.
@Observable
final class Projector {
    struct Screen: Identifiable, Hashable {
        let id: String
        let name: String
        let frame: CGRect
        /// The studio's window is on it, so the picture covers that.
        let isStudio: Bool
    }

    /// How the picture sits on one wall. Every screen has its own.
    struct Fit: Codable, Equatable {
        var corners = Corners.full
        var brightness = 1.0
        var motion = 1.0
    }

    static let brightness = 0.4...1.8, motion = 0.0...1.5

    /// Every screen there is. The one the studio is on comes last.
    private(set) var screens: [Screen] = []
    /// The screen the picture goes to.
    private(set) var screen: Screen?
    private(set) var isOn = false
    /// The corner that was taken hold of last. The arrow keys move it.
    var held: Corners.Name?
    /// Somebody is at work on the wall, so the corners are shown there too.
    private(set) var showsCorners = false

    /// What to put on the wall.
    @ObservationIgnored var content: () -> AnyView = { AnyView(EmptyView()) }

    private var fits: [String: Fit]
    /// The screen somebody picked by name.
    private var picked: String?
    /// The screen went away while the picture was on it. It carries on there as soon as the screen is back.
    private var isInterrupted = false
    @ObservationIgnored private var window: WallWindow?
    @ObservationIgnored private var activity: (any NSObjectProtocol)?
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init() {
        let settings = Studio.settings
        fits = settings.data(forKey: "walls").flatMap { try? JSONDecoder().decode([String: Fit].self, from: $0) } ?? [:]
        picked = settings.string(forKey: "projector")
        for change in [NSApplication.didChangeScreenParametersNotification, NSWindow.didChangeScreenNotification, NSWindow.didBecomeMainNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: change, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lookAround() }
            })
        }
        lookAround()
    }

    // MARK: - Screens

    /// For trying it without a second screen: `-pretendProjector 1920x1080` puts a window of this size in the place of one.
    private static let pretend: Screen? = {
        let sides = UserDefaults.standard.string(forKey: "pretendProjector")?.split(separator: "x").compactMap { Double($0) } ?? []
        guard sides.count == 2 else { return nil }
        return Screen(id: "pretend", name: "Pretend Projector", frame: CGRect(x: 0, y: 0, width: sides[0], height: sides[1]), isStudio: false)
    }()

    private func lookAround() {
        let windows = [NSApp?.mainWindow].compactMap(\.self) + (NSApp?.windows ?? [])
        let studio = windows.first { $0.canBecomeMain && !$0.isSettings }?.screen ?? .main
        let found = NSScreen.screens.map { Screen(id: $0.identifier, name: $0.localizedName, frame: $0.frame, isStudio: $0 == studio) } + [Self.pretend].compactMap(\.self)
        let sorted = found.filter { !$0.isStudio } + found.filter(\.isStudio)
        if screens != sorted { screens = sorted }

        if isOn || isInterrupted {
            guard let now = screens.first(where: { $0.id == screen?.id }) else {
                if isOn { (isOn, isInterrupted) = (false, true); close() }
                return
            }
            if screen != now { screen = now }
            if isInterrupted { return start() }
            window?.cover(now)
        } else {
            let best = screens.first { $0.id == picked } ?? screens.first
            if screen != best { screen = best }
        }
    }

    /// Chooses where the picture goes. If it is on a wall already, it moves over.
    func pick(_ screen: Screen) {
        (picked, isInterrupted) = (screen.id, false)
        Studio.settings.set(picked, forKey: "projector")
        self.screen = screen
        window?.cover(screen)
    }

    // MARK: - The picture on the wall

    /// The first screen that isn't the studio's own.
    var other: Screen? { screen.flatMap { $0.isStudio ? nil : $0 } ?? screens.first { !$0.isStudio } }

    func toggle() { isOn ? stop() : start() }

    func start() {
        guard !isOn, let screen else { return }
        (isOn, isInterrupted) = (true, false)
        let window = WallWindow(showing: content()) { [weak self] in self?.touch() }
        window.cover(screen)
        window.appear()
        self.window = window
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "The stage is on the wall")
    }

    func stop() {
        (isOn, isInterrupted) = (false, false)
        close()
    }

    private func close() {
        rest?.cancel()
        showsCorners = false
        window?.disappear()
        window = nil
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
    }

    // MARK: - Fitting it

    private(set) var fit: Fit {
        get { screen.flatMap { fits[$0.id] } ?? Fit() }
        set {
            guard let screen, newValue != fit else { return }
            fits[screen.id] = newValue
            Studio.settings.set(try? JSONEncoder().encode(fits), forKey: "walls")
        }
    }

    var corners: Corners {
        get { fit.corners }
        set {
            fit.corners = newValue
            touch()
        }
    }

    var brightness: Double {
        get { fit.brightness }
        set { fit.brightness = min(max(newValue, Self.brightness.lowerBound), Self.brightness.upperBound) }
    }

    var motion: Double {
        get { fit.motion }
        set { fit.motion = min(max(newValue, Self.motion.lowerBound), Self.motion.upperBound) }
    }

    /// How wide the wall is for its height.
    var size: CGSize { screen?.frame.size ?? CGSize(width: 1920, height: 1080) }

    /// Moves the held corner by single points of the projector.
    func nudge(x: Double, y: Double) {
        guard let held else { return }
        corners = corners.moving(held, to: corners[held] + SIMD2(x / size.width, y / size.height))
    }

    /// Shows the corners on the wall for a moment.
    func touch() {
        if isOn, !showsCorners { showsCorners = true }
        rest?.cancel()
        rest = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            showsCorners = false
            if window?.frame.contains(NSEvent.mouseLocation) == true { NSCursor.setHiddenUntilMouseMoves(true) }
        }
    }
}

private extension NSScreen {
    /// Stays the same when the screen is connected again.
    var identifier: String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        return CGDisplayCreateUUIDFromDisplayID(number).flatMap { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String? } ?? localizedName
    }
}

/// Covers a whole screen, and leaves the keyboard to the studio.
private final class WallWindow: NSPanel {
    private static let fade = 0.5

    init(showing content: AnyView, onMove: @escaping () -> Void) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .black
        (hasShadow, isMovable, isReleasedWhenClosed, animationBehavior, alphaValue) = (false, false, false, .none, 0)
        let host = WallContent(rootView: content)
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.onMove = onMove
        contentView = host
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }

    /// Over the menu bar and the Dock. On the studio's own display it makes way for other apps.
    func cover(_ screen: Projector.Screen) {
        level = screen.id == "pretend" ? .normal : NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        hidesOnDeactivate = screen.isStudio
        if frame != screen.frame { setFrame(screen.frame, display: true) }
    }

    func appear() {
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fade
            animator().alphaValue = 1
        }
    }

    func disappear() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fade
            animator().alphaValue = 0
        }
        Task {
            try? await Task.sleep(for: .seconds(Self.fade + 0.1))
            contentView = nil
            close()
        }
    }
}

/// Notices the pointer in a window that never has the keyboard.
private final class WallContent: NSHostingView<AnyView> {
    var onMove: () -> Void = {} {
        didSet { addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .inVisibleRect], owner: self)) }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onMove()
    }
}
