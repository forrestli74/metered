import Darwin
import Foundation

/// Reads per-connection byte counters from Clash Verge / mihomo's local controller
/// (`GET /connections`) and turns successive snapshots into per-process deltas, for both
/// system-proxy (HTTP / SOCKS5) and TUN connections. `nettop -t external` sees neither:
/// the app's socket is on loopback or `utun*`.
final class MihomoSampler {
    private enum Endpoint {
        case unixSocket(String)
        case http(host: String, port: Int, secret: String?)
    }

    private struct ConnectionsResponse: Decodable {
        struct Connection: Decodable {
            struct Metadata: Decodable {
                let type: String?
                let network: String?
                let sourcePort: String?
            }

            let id: String
            let upload: Double
            let download: Double
            let metadata: Metadata
        }

        let connections: [Connection]?
    }

    private var endpoint: Endpoint?
    private var lastDiscovery = Date.distantPast
    private var previous: [String: (down: Double, up: Double)] = [:]
    private var owners: [String: pid_t] = [:]

    /// Fetches `/connections` and returns per-process deltas for proxied connections.
    /// Runs synchronously on a background queue; returns `[]` quickly if no controller is reachable.
    func sample() -> [NetSampler.Delta] {
        if endpoint == nil || Date().timeIntervalSince(lastDiscovery) > 30 {
            endpoint = discoverEndpoint()
            lastDiscovery = Date()
        }
        guard let ep = endpoint else { return [] }

        guard let data = fetchConnections(from: ep) else {
            // Controller may have restarted or changed port; rediscover on next cycle.
            endpoint = nil
            previous.removeAll()
            return []
        }

        guard let response = try? JSONDecoder().decode(ConnectionsResponse.self, from: data) else {
            return []
        }

        let conns = response.connections ?? []
        var nextPrev: [String: (down: Double, up: Double)] = [:]
        var nextOwners: [String: pid_t] = [:]
        var byPID: [pid_t: (down: Double, up: Double)] = [:]
        var ports: [SocketOwners.Key: pid_t]?

        for conn in conns {
            nextPrev[conn.id] = (conn.download, conn.upload)

            // mihomo's own requests (DNS, rule updates) have no originating app.
            if conn.metadata.type?.lowercased() == "inner" { continue }

            // The controller rarely names the process (`find-process-mode: strict`), so match
            // the connection's source port against open sockets. Resolve even while idle, so
            // a connection that closes soon after its next burst is already known.
            var pid = owners[conn.id]
            if pid == nil, let port = conn.metadata.sourcePort.flatMap({ UInt16($0) }) {
                if ports == nil { ports = SocketOwners.snapshot() }
                pid = ports?[SocketOwners.Key(port: port, udp: conn.metadata.network?.lowercased() == "udp")]
            }
            nextOwners[conn.id] = pid

            // A connection opened since the last sample counts in full once there is a baseline.
            let prev = previous[conn.id] ?? (previous.isEmpty ? (conn.download, conn.upload) : (0, 0))
            let down = max(0, conn.download - prev.down)
            let up = max(0, conn.upload - prev.up)

            guard let pid, down > 0 || up > 0 else { continue }
            let total = byPID[pid] ?? (0, 0)
            byPID[pid] = (total.down + down, total.up + up)
        }

        previous = nextPrev
        owners = nextOwners

        return byPID.map { pid, v in
            NetSampler.Delta(pid: pid, name: SocketOwners.name(of: pid), down: v.down, up: v.up)
        }
    }

    // MARK: - endpoint discovery

    private func discoverEndpoint() -> Endpoint? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let socketCandidates = [
            "/var/run/clash-verge-service/users/\(getuid())/verge-mihomo.sock",
            "\(NSTemporaryDirectory())verge-mihomo.sock",
            "/tmp/verge/verge-mihomo.sock",
            "/tmp/verge-mihomo.sock",
            "\(home)/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/verge-mihomo.sock"
        ]
        for sock in socketCandidates where fetchConnections(from: .unixSocket(sock)) != nil {
            return .unixSocket(sock)
        }

        // Check Clash Verge config files for external-controller + secret.
        let configCandidates = [
            "\(home)/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/clash-verge.yaml",
            "\(home)/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/config.yaml",
            "\(home)/.config/clash-verge/clash-verge.yaml"
        ]
        for cfg in configCandidates {
            if let ep = parseControllerFromYAML(path: cfg), fetchConnections(from: ep) != nil {
                return ep
            }
        }

        // Fallback to common local Clash / mihomo controller ports.
        for port in [9097, 9090] {
            let ep = Endpoint.http(host: "127.0.0.1", port: port, secret: nil)
            if fetchConnections(from: ep) != nil {
                return ep
            }
        }

        return nil
    }

    private func parseControllerFromYAML(path: String) -> Endpoint? {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var controller: String?
        var secret: String?

        for rawLine in content.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") { continue }
            if line.hasPrefix("external-controller:") {
                let value = line.dropFirst("external-controller:".count)
                    .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'")))
                if !value.isEmpty { controller = value }
            } else if line.hasPrefix("secret:") {
                let value = line.dropFirst("secret:".count)
                    .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'")))
                if !value.isEmpty { secret = value }
            }
        }

        guard let controller else { return nil }
        let parts = controller.split(separator: ":")
        guard let portStr = parts.last, let port = Int(portStr) else { return nil }
        let hostPart = parts.count >= 2 ? String(parts[parts.count - 2]) : "127.0.0.1"
        let host = (hostPart.isEmpty || hostPart == "0.0.0.0") ? "127.0.0.1" : hostPart
        return .http(host: host, port: port, secret: secret)
    }

    // MARK: - HTTP fetch (Unix socket & TCP)

    private func fetchConnections(from endpoint: Endpoint) -> Data? {
        switch endpoint {
        case .unixSocket(let path):
            return httpGetOverUnixSocket(path: path, requestPath: "/connections")
        case .http(let host, let port, let secret):
            return httpGetOverTCP(host: host, port: port, requestPath: "/connections", secret: secret)
        }
    }

    private func httpGetOverTCP(host: String, port: Int, requestPath: String, secret: String?) -> Data? {
        guard let url = URL(string: "http://\(host):\(port)\(requestPath)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 0.4)
        request.httpMethod = "GET"
        if let secret, !secret.isEmpty {
            request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        }

        let semaphore = DispatchSemaphore(value: 0)
        var result: Data?
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                result = data
            }
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + 0.5)
        return result
    }

    private func httpGetOverUnixSocket(path: String, requestPath: String) -> Data? {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var timeout = timeval(tv_sec: 0, tv_usec: 400_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard path.utf8.count < maxLen else { return nil }
        _ = path.withCString { cstr in
            memcpy(&addr.sun_path, cstr, path.utf8.count + 1)
        }

        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectResult == 0 else { return nil }

        let req = "GET \(requestPath) HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"
        let sent = req.withCString { cstr in
            Darwin.send(fd, cstr, req.utf8.count, 0)
        }
        guard sent > 0 else { return nil }

        var raw = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = Darwin.recv(fd, &buf, buf.count, 0)
            if n <= 0 { break }
            raw.append(buf, count: n)
        }

        guard let headerEnd = raw.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerText = String(decoding: raw[..<headerEnd.lowerBound], as: UTF8.self)
        guard headerText.contains(" 200 ") else { return nil }

        let body = raw[headerEnd.upperBound...]
        if headerText.lowercased().contains("transfer-encoding: chunked") {
            return decodeChunked(Data(body))
        }
        return Data(body)
    }

    private func decodeChunked(_ data: Data) -> Data? {
        var out = Data()
        var idx = data.startIndex
        let crlf = Data("\r\n".utf8)

        while idx < data.endIndex {
            guard let lineEnd = data.range(of: crlf, in: idx..<data.endIndex) else { break }
            let sizeStr = String(decoding: data[idx..<lineEnd.lowerBound], as: UTF8.self)
                .split(separator: ";").first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            guard let chunkSize = Int(sizeStr, radix: 16) else { break }
            if chunkSize == 0 { break }
            let chunkStart = lineEnd.upperBound
            let chunkEnd = chunkStart + chunkSize
            guard chunkEnd <= data.endIndex else { break }
            out.append(data[chunkStart..<chunkEnd])
            idx = chunkEnd + 2
        }
        return out
    }
}
