import Foundation
import Network

/// Publishes the interface the machine is actually using and whether it is metered.
/// SSID needs Location permission on modern macOS, so it is deliberately not read.
final class NetworkMonitor: ObservableObject {
    @Published private(set) var label: String
    @Published private(set) var metered: Bool

    private let monitor: NWPathMonitor?

    init(preview: Bool = false) {
        if preview {
            label = "Wi-Fi"
            metered = true
            monitor = nil
            return
        }

        label = "Unknown"
        metered = false

        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.apply(path) }
        }
        monitor.start(queue: DispatchQueue(label: "app.metered.path"))
    }

    deinit {
        monitor?.cancel()
    }

    private func apply(_ path: NWPath) {
        guard path.status == .satisfied else {
            label = "Offline"
            metered = false
            return
        }

        switch true {
        case path.usesInterfaceType(.wifi): label = "Wi-Fi"
        case path.usesInterfaceType(.cellular): label = "Cellular"
        case path.usesInterfaceType(.wiredEthernet): label = "Ethernet"
        case path.usesInterfaceType(.other): label = "VPN"
        default: label = "Network"
        }

        metered = path.isExpensive || path.isConstrained
    }
}
