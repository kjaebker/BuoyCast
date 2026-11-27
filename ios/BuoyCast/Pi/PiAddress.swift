import Foundation

/// Turns what someone types ("buoycast.local", "192.168.1.40:8080",
/// "http://rower.example.com") into the Pi's base URL.
enum PiAddress {
    static let defaultPort = 8080

    static func url(from input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var c = URLComponents(string: text),
              let scheme = c.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = c.host, !host.isEmpty else { return nil }
        c.scheme = scheme
        if c.port == nil && scheme == "http" { c.port = defaultPort }
        c.path = ""
        c.query = nil
        c.fragment = nil
        return c.url
    }

    /// `ws://host:port/<path>` (or `wss://`) for a Pi base URL.
    static func webSocketURL(base: URL, path: String) -> URL? {
        guard var c = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        c.scheme = c.scheme == "https" ? "wss" : "ws"
        c.path = path
        return c.url
    }
}
