import AppKit
import AudioToolbox
import CoreAudioKit
import HeliumSong
import HeliumSound
import SwiftUI

/// The plug-ins of a track: which ones it goes through, and all that could be added.
struct PlugInMenu: View {
    let studio: Studio
    let windows: PlugInWindows
    let lane: Lane
    let track: Track

    var body: some View {
        Menu {
            ForEach(track.plugIns) { plugIn in
                Menu(plugIn.name) {
                    Button("Open") { windows.open(plugIn, on: lane) }
                    Toggle("On", isOn: Binding { plugIn.isOn } set: { isOn in change { $0[plugIn.id]?.isOn = isOn } })
                    Divider()
                    Button("Remove") { change { $0.removeAll { $0.id == plugIn.id } } }
                }
            }
            if !track.plugIns.isEmpty { Divider() }
            ForEach(makers, id: \.name) { maker in
                Menu(maker.name) {
                    ForEach(maker.models, id: \.self) { model in Button(model.name) { add(model) } }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "powerplug").font(.system(size: 11, weight: .medium))
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(.white.opacity(0.1), in: .capsule)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .foregroundStyle(track.plugIns.contains(where: \.isOn) ? .primary : .secondary)
        .help("Send \(track.name) through your Audio Unit plug-ins")
        .accessibilityLabel("Plug-ins of \(track.name)")
    }

    private var title: String {
        switch track.plugIns.count {
        case 0: "Plug-ins"
        case 1: track.plugIns[0].name
        case let count: "\(count) plug-ins"
        }
    }

    private var makers: [(name: String, models: [PlugIn.Model])] {
        studio.plugIns.reduce(into: []) { makers, model in
            if makers.last?.name == model.maker { makers[makers.count - 1].models.append(model) } else { makers.append((model.maker, [model])) }
        }
    }

    private func add(_ model: PlugIn.Model) {
        let plugIn = PlugIn(model)
        change { $0.append(plugIn) }
        windows.open(plugIn, on: lane)
    }

    private func change(_ change: (inout [PlugIn]) -> Void) {
        var plugIns = track.plugIns
        change(&plugIns)
        studio.edit(.plugIns(lane, plugIns))
    }
}

private extension [PlugIn] {
    subscript(id: PlugIn.ID) -> PlugIn? {
        get { first { $0.id == id } }
        set { if let newValue, let index = firstIndex(where: { $0.id == id }) { self[index] = newValue } }
    }
}

// MARK: - Windows

/// A plug-in's window. What is typed there is meant for the plug-in.
final class PlugInPanel: NSPanel {}

/// Each plug-in has a window of its own, made by whoever made the plug-in. What is turned there becomes part of the song.
@MainActor
final class PlugInWindows {
    private let studio: Studio
    private var windows: [PlugIn.ID: (panel: PlugInPanel, keep: () -> Void)] = [:]

    init(for studio: Studio) { self.studio = studio }

    func open(_ plugIn: PlugIn, on lane: Lane) {
        if let window = windows[plugIn.id] { return window.panel.makeKeyAndOrderFront(nil) }
        Task {
            do {
                let unit = try await studio.open(plugIn)
                guard windows[plugIn.id] == nil, let au = unit.au, has(plugIn.id, lane) else { return }
                show(await Self.controls(of: au), of: plugIn, on: lane, unit)
            } catch {
                studio.tell("\(plugIn.name) can’t be opened")
            }
        }
    }

    /// What was turned a moment ago is not lost when the app quits.
    func keepAll() { for window in windows.values { window.keep() } }

    /// Its own, or else a slider for everything that can be turned.
    private static func controls(of au: AUAudioUnit) async -> NSViewController {
        let own = await withCheckedContinuation { done in au.requestViewController { done.resume(returning: $0) } }
        // One without a view of its own gets an empty one that is a point wide, when it runs in another process.
        if let own, own.preferredContentSize != CGSize(width: 1, height: 1) { return own }
        let plain = AUGenericViewController()
        plain.auAudioUnit = au
        return plain
    }

    private func has(_ id: PlugIn.ID, _ lane: Lane) -> Bool { studio.song.tracks[lane]?.plugIns.contains { $0.id == id } == true }

    private func show(_ controls: NSViewController, of plugIn: PlugIn, on lane: Lane, _ unit: Rack.Unit) {
        let panel = PlugInPanel(contentViewController: controls), wanted = controls.preferredContentSize, size = wanted == .zero ? controls.view.fittingSize : wanted
        panel.styleMask = [.titled, .closable, .utilityWindow, .resizable, .nonactivatingPanel]
        panel.title = studio.song.tracks[lane].map { "\(plugIn.name) on \($0.name)" } ?? plugIn.name
        panel.setContentSize(size.width > 80 && size.height > 40 ? size : CGSize(width: 480, height: 360))
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.center()
        let step = CGFloat(windows.count) * 26
        panel.setFrameOrigin(CGPoint(x: panel.frame.minX + step, y: panel.frame.minY - step))
        panel.makeKeyAndOrderFront(nil)
        // Plug-ins don't always say when something was turned, so somebody has to look.
        windows[plugIn.id] = (panel, { [weak self] in self?.keep(unit, plugIn, on: lane) })
        Task { [weak self] in
            while !Task.isCancelled, panel.isVisible || panel.isMiniaturized || !NSApp.isActive, self?.has(plugIn.id, lane) == true {
                self?.keep(unit, plugIn, on: lane, isSettled: true)
                try? await Task.sleep(for: .milliseconds(500))
            }
            self?.keep(unit, plugIn, on: lane)
            panel.close()
            self?.windows[plugIn.id] = nil
        }
    }

    private func keep(_ unit: Rack.Unit, _ plugIn: PlugIn, on lane: Lane, isSettled: Bool = false) {
        guard has(plugIn.id, lane), let settings = unit.changes(isSettled: isSettled), var plugIns = studio.song.tracks[lane]?.plugIns, let index = plugIns.firstIndex(where: { $0.id == plugIn.id }) else { return }
        plugIns[index].settings = settings
        studio.edit(.plugIns(lane, plugIns))
    }
}
