import SwiftUI
import Network

/// Restart, shut down and turn on the whole server, and what to say while it isn't there.
@Observable @MainActor
final class Power {
    static let shared = Power()
    enum Phase: Equatable { case idle, sending, leaving, off, restarting, waking, silent, problem(String)
        var isProblem: Bool { if case .problem = self { true } else { false } }
    }
    private(set) var phase = Phase.idle
    private(set) var action = ""
    /// "reboot" or "poweroff" while the question is on screen. Nothing is sent before the answer.
    var asking: String?
    private var since = Date.now
    private var lastSeen = Date.now
    private var wakes: Task<Void, Never>?
    private var sent = false
    /// The numbers on screen are old: the machine is off, restarting or out of reach.
    var away: Bool {
        switch phase { case .off, .restarting, .waking, .silent: true; case .problem: action == "wake"; default: false }
    }

    private func go(_ p: Phase) { withAnimation(.smooth) { phase = p }; since = .now }

    func ask(_ what: String) {
        action = what; go(.sending)
        Task {
            if let p = await Remote.send("power", ["action": what]) { go(.problem(p)) } else { go(.leaving) }
        }
    }

    /// The feed answered.
    func seen(_ j: J) {
        lastSeen = .now
        if let ip = j["wakePhone"].s, ip.hasPrefix("192.168.") { UserDefaults.standard.set(ip, forKey: "wallPhone") }
        switch phase {
        case _ where away: wakes?.cancel(); go(.idle)
        case .leaving where Date.now.timeIntervalSince(since) > 150: go(.problem("The server said yes but is still running."))
        default: break
        }
    }

    /// The feed didn't answer, on any address.
    func missed() {
        let quiet = Date.now.timeIntervalSince(lastSeen), here = Date.now.timeIntervalSince(since)
        switch phase {
        case .leaving where quiet > 8: go(action == "poweroff" ? .off : .restarting)
        case .restarting where here > 360: go(.silent)
        case .idle where quiet > 15: go(.silent)
        case .problem where quiet > 15 && here > 30: go(.silent)
        case .waking where here > 240: go(.problem("It didn't wake up. Press the power button on the server itself."))
        default: break
        }
    }
    /// The app was closed for a while, so silence so far means nothing.
    func resume() { lastSeen = .now }
    func clear() { go(.idle) }

    /// iOS doesn't let an app like this broadcast, so the wall phone sends the wake signal.
    func wake() {
        action = "wake"; sent = false; go(.waking)
        wakes?.cancel()
        wakes = Task {
            for round in 0..<20 {
                // at home directly, or the same phone over Tailscale: the first one to answer will do
                let ways = [UserDefaults.standard.string(forKey: "wallPhone")].compactMap { $0 } + Config.wakeHelpers
                let ok = await withTaskGroup(of: Bool.self) { g in
                    for w in ways { g.addTask { await Self.askWallPhone(w) } }
                    for await yes in g where yes { g.cancelAll(); return true }
                    return false
                }
                if Task.isCancelled { return }
                if ok { withAnimation(.smooth) { sent = true } }
                if round == 0 && !ok {
                    go(.problem("Couldn't reach the wall phone, which sends the signal. Be on your home Wi-Fi, or turn on Tailscale on the wall phone, and keep the dashboard open on it."))
                    return
                }
                try? await Task.sleep(for: .seconds(10))
                if Task.isCancelled || phase != .waking { return }
            }
        }
    }

    var spinning: Bool { [.sending, .leaving, .restarting, .waking].contains(phase) }

    var say: (String, String, Bool)? {
        let off = action == "poweroff"
        switch phase {
        case .idle: return nil
        case .sending: return (off ? "Shutting down" : "Restarting", "Asking the server.", false)
        case .leaving: return (off ? "Shutting down" : "Restarting", "It's closing everything first.", false)
        case .off: return ("The server is off", "Give it half a minute before you pull its plug.", true)
        case .restarting: return ("Restarting", "Back in a minute or two.", false)
        case .waking: return ("Turning it on", sent ? "The signal is sent. It needs a minute or two to start." : "Asking the wall phone to send the signal.", false)
        case .silent: return ("The server isn't answering", "It's off, or Tailscale isn't connected on this phone.", true)
        case .problem(let p): return ("That didn't work", p, action == "wake")
        }
    }

    private nonisolated static func askWallPhone(_ ip: String) async -> Bool {
        let c = NWConnection(host: .init(ip), port: 8779, using: .udp)
        c.start(queue: .global())
        defer { c.cancel() }
        return await withTaskGroup(of: Bool.self) { g in
            g.addTask {
                await withCheckedContinuation { k in
                    c.receiveMessage { d, _, _, _ in k.resume(returning: d == Data("ok".utf8)) }
                }
            }
            g.addTask {
                for _ in 0..<4 {
                    c.send(content: Data("wake".utf8), completion: .contentProcessed { _ in })
                    try? await Task.sleep(for: .milliseconds(900))
                }
                c.cancel()              // ends the receive above too
                return false
            }
            let first = await g.next() ?? false
            g.cancelAll()
            c.cancel()
            return first
        }
    }
}

/// The question before anything is sent. It belongs to the whole app, in the middle of the screen,
/// so it can't get lost with a card that is moving or half out of sight.
struct PowerQuestion: ViewModifier {
    @State private var power = Power.shared

    func body(content: Content) -> some View {
        content.alert(power.asking == "poweroff" ? "Shut down the server?" : "Restart the server?",
                      isPresented: Binding { power.asking != nil } set: { if !$0 { power.asking = nil } }, presenting: power.asking) { a in
            Button("Cancel", role: .cancel) {}
            Button(a == "poweroff" ? "Shut down" : "Restart", role: .destructive) { power.ask(a) }
        } message: { a in Text(a == "poweroff" ? off : "Your websites, client galleries, photos and AirPlay go away for a few minutes.") }
    }

    private var off: String {
        "Your websites, client galleries, photos and AirPlay stay off until you turn it back on. " +
        (UserDefaults.standard.string(forKey: "wallPhone") == nil ? "This phone can't do that yet: you'd have to press the button on the server itself."
                                                                  : "Turning it on goes through the wall phone, so that has to be on.")
    }
}

/// Restart and Shut down, at the foot of the Machine card.
struct PowerRow: View {
    @State private var power = Power.shared

    var body: some View {
        Group {
            if let (title, text, _) = power.say {       // said here too: the card on top is out of sight from down here
                HStack(spacing: 12) {
                    if power.spinning { ProgressView() }
                    Text("\(Text(title + ".").foregroundStyle(.primary)) \(text)").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(minHeight: 40)
            } else {
                HStack(spacing: 10) {
                    button("Restart", "arrow.clockwise", "reboot")
                    button("Shut down", "power", "poweroff")
                }
            }
        }
        .sensoryFeedback(.warning, trigger: power.asking) { _, n in n != nil }
    }

    private func button(_ t: String, _ icon: String, _ a: String) -> some View {
        Button { power.asking = a } label: {
            Label(t, systemImage: icon).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(.glass)
    }
}

/// Sits on top of the Server page only while something is going on.
struct PowerCard: View {
    @State private var power = Power.shared
    var say: (String, String, Bool)
    var appeared: Bool

    var body: some View {
        let (title, text, wake) = say
        VStack(spacing: 0) {
            Card(title: title, index: 0, appeared: appeared) {
                HStack(spacing: 12) {
                    if power.spinning { ProgressView() }
                    Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if wake {
                    Button { power.wake() } label: {
                        Label(power.phase.isProblem ? "Try again" : "Turn it on", systemImage: "power").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                } else if case .problem = power.phase {
                    Button("Close") { power.clear() }.font(.subheadline.weight(.medium)).buttonStyle(.glass)
                }
            }
        }
    }
}
