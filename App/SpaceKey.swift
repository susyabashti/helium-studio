import AppKit

/// Tap Space to play or pause, hold it to talk.
final class SpaceKey {
    private let studio: Studio
    private let conversation: Conversation
    private var monitor: Any?
    private var observer: (any NSObjectProtocol)?
    /// Space is down. After a moment that means talking.
    private var press: (start: ContinuousClock.Instant, talk: Task<Void, Never>)?

    /// A tap is over sooner than this.
    private static let hold = Duration.milliseconds(150)
    /// Somebody who holds it no longer than this and says nothing only tapped slowly.
    private static let slowTap = Duration.milliseconds(350)

    init(studio: Studio, conversation: Conversation) {
        self.studio = studio
        self.conversation = conversation
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            return self.handles(event) ? nil : event
        }
        // Another app gets the key when it is let go there.
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.release() }
        }
    }

    private func handles(_ event: NSEvent) -> Bool {
        switch (event.type, event.keyCode) {
        case (.keyDown, 49):
            if press != nil { return true }                                   // it repeats while it is held
            guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]), !event.isARepeat, isOnStage(event) else { return false }
            down()
            return true
        case (.keyUp, 49):
            guard press != nil else { return false }
            release()
            return true
        case (.keyDown, 53) where isOnStage(event):
            if conversation.isListening {
                conversation.dropWords()
            } else if conversation.isWorking || conversation.humming.isOn {
                conversation.stopWorking()
            } else {
                return false
            }
            return true
        default:
            return false
        }
    }

    /// Not while somebody types, and not behind a panel.
    private func isOnStage(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.attachedSheet == nil, !window.isSheet else { return false }
        return !(window.firstResponder is NSText)
    }

    private func down() {
        press = (.now, Task {
            try? await Task.sleep(for: Self.hold)
            if !Task.isCancelled { conversation.talk() }
        })
    }

    private func release() {
        guard let press else { return }
        self.press = nil
        press.talk.cancel()
        if conversation.humming.isOn { return conversation.humming.finish() }
        let time = press.start.duration(to: .now)
        if time < Self.hold {
            conversation.isListening ? conversation.stopTalking() : studio.togglePlaying()
        } else if time < Self.slowTap, conversation.words.isEmpty {
            conversation.dropWords()
            studio.togglePlaying()
        } else {
            conversation.stopTalking()
        }
    }
}
