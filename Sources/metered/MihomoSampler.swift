import AppKit
import Darwin
import Foundation

/// Reads per-connection byte counters from Clash Verge / mihomo's local controller
/// (`GET /connections`) and turns successive snapshots into per-app deltas for
/// non-TUN (HTTP / SOCKS5 / Mixed) proxied traffic.
final class MihomoSampler {
    struct AppDelta {
        let id: String
        let name: String
        let icon: NSImage?
        let down: Double
        let up: Double
    }

    private enum Endpoint {
        case unixSocket(String)
        case http(host: String, port: Int, secret: String?)
    }

    private struct ConnectionsResponse: Decodable {
        struct Connection: Decodable {
            struct Metadata: Decodable {
                let type: String?
                let process: String?
                let processPath: String?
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
    private var appBundleCache: [String: (id: String, name: String, icon: NSImage?)] = [:]

    /// Fetches `/connections` and returns per-app deltas for non-TUN proxy connections.
    /// Runs synchronously on a background queue; returns `[]` quickly if no controller is reachable.
    func sample() -> [AppDelta] {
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
        var byApp: [String: (name: String, icon: NSImage?, down: Double, up: Double)] = [:]

        for conn in conns {
            nextPrev[conn.id] = (conn.download, conn.upload)

            // TUN connections are already counted on the originating app by `nettop` via `utun*`;
            // skip them here so we only re-attribute loopback/system-proxy connections.
            let connType = (conn.metadata.type ?? "").lowercased()
            if connType == "tun" || connType == "inner" {
                continue
            }

            let downDelta: Double
            let upDelta: Double
            if let prev = previous[conn.id] {
                downDelta = max(0, conn.download - prev.down)
                upDelta = max(0, conn.upload - prev.up)
            } else {
                // New connection opened since last tick: count its initial bytes as long as
                // we already have a baseline (or if it's small/fresh).
                downDelta = previous.isEmpty ? 0 : conn.download
                upDelta = previous.isEmpty ? 0 : conn.upload
            }

            guard downDelta > 0 || upDelta > 0 else { continue }
            guard let owner = resolveOwner(processPath: conn.metadata.processPath, process: conn.metadata.process) else {
                continue
            }

            if var existing = byApp[owner.id] {
                existing.down += downDelta
                existing.up += upDelta
                byApp[owner.id] = existing
            } else {
                byApp[owner.id] = (owner.name, owner.icon, downDelta, upDelta)
            }
        }

        previous = nextPrev

        return byApp.map { id, v in
            AppDelta(id: id, name: v.name, icon: v.icon, down: v.down, up: v.up)
        }
    }

    // MARK: - app resolution

    private func resolveOwner(processPath: String?, process: String?) -> (id: String, name: String, icon: NSImage?)? {
        if let path = processPath, !path.isEmpty {
            if let appRange = path.range(of: ".app/") ?? (path.hasSuffix(".app") ? path.endIndex..<path.endIndex : nil) {
                let appPath: String
                if path.hasSuffix(".app") {
                    appPath = path
                } else {
                    appPath = String(path[..<appRange.upperBound].dropLast())
                }
                if let cached = appBundleCache[appPath] {
                    return cached
                }
                let resolved = loadAppBundle(at: appPath)
                appBundleCache[appPath] = resolved
                return resolved
            }

            let binary = URL(fileURLWithPath: path).lastPathComponent
            if !binary.isEmpty {
                return ("proc:" + binary, binary, nil)
            }
        }

        if let proc = process, !proc.isEmpty {
            return ("proc:" + proc, proc, nil)
        }

        return nil
    }

    private func loadAppBundle(at appPath: String) -> (id: String, name: String, icon: NSImage?) {
        let url = URL(fileURLWithPath: appPath)
        let bundle = Bundle(url: url)
        let fallbackName = url.deletingPathExtension().lastPathComponent
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? fallbackName
        let id = bundle?.bundleIdentifier ?? ("proc:" + fallbackName)
        let icon = NSWorkspace.shared.icon(forFile: appPath)
        return (id, name, icon)
    }

    // MARK: - endpoint discovery

    private func discoverEndpoint() -> Endpoint? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let socketCandidates = [
            "/tmp/verge/verge-mihomo.sock",
            "/tmp/verge-mihomo.sock",
            "\(home)/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/verge-mihomo.sock"
        ]
        for sock in socketCandidates where FileManager.default.fileExists(atPath: sock) {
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
