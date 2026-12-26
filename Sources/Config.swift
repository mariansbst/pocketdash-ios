import Foundation

/// The only file to change: where your own server lives.
enum Config {
    /// Tried in this order. The first one should work from anywhere (a Tailscale address, for example),
    /// because commands such as restart only ever go there.
    static let servers = ["http://server.example:8770"]

    /// Devices on your home network that can send the Wake-on-LAN signal (UDP port 8779). Optional.
    static let wakeHelpers: [String] = []
}
