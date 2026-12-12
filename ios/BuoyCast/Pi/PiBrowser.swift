import Foundation
import Network

/// Finds BuoyCast Pis on the local network over Bonjour (`_buoycast._tcp`,
/// advertised by Avahi on the Pi) and resolves each to an IPv4 URL.
@MainActor
final class PiBrowser: ObservableObject {
    struct Found: Identifiable, Hashable {
        let name: String
        let url: URL
        var id: String { name }
    }

    @Published private(set) var found: [Found] = []
    @Published private(set) var isSearching = false
    private var browser: NWBrowser?
    private var resolving: [String: NWConnection] = [:]

    func start() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjour(type: "_buoycast._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in self?.update(results) }
        }
        b.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                if case .failed = state { self?.isSearching = false }
            }
        }
        browser = b
        isSearching = true
        b.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
        resolving.values.forEach { $0.cancel() }
        resolving = [:]
        isSearching = false
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        let names = Set(results.compactMap { Self.serviceName($0.endpoint) })
        found.removeAll { !names.contains($0.name) }
        for r in results {
            guard let name = Self.serviceName(r.endpoint),
                  !found.contains(where: { $0.name == name }),
                  resolving[name] == nil else { continue }
            resolve(name: name, endpoint: r.endpoint)
        }
    }

    private func resolve(name: String, endpoint: NWEndpoint) {
        let params = NWParameters.tcp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4  // an IPv4 literal makes a simple, guard-friendly URL
        }
        let c = NWConnection(to: endpoint, using: params)
        resolving[name] = c
        c.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    if case .hostPort(let host, let port)? = c.currentPath?.remoteEndpoint {
                        let h = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                        if let url = URL(string: "http://\(h):\(port.rawValue)") {
                            self.found.append(Found(name: name, url: url))
                        }
                    }
                    c.cancel()
                    self.resolving[name] = nil
                case .failed, .cancelled:
                    self.resolving[name] = nil
                default:
                    break
                }
            }
        }
        c.start(queue: .main)
    }

    private static func serviceName(_ endpoint: NWEndpoint) -> String? {
        if case .service(let name, _, _, _) = endpoint { return name }
        return nil
    }
}
