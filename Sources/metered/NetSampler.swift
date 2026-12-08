import AppKit
import Darwin
import Foundation

/// Snapshots per-process byte counters with `nettop -l 1` once a second and turns
/// successive snapshots into deltas. Each sample costs a few milliseconds; the
/// long-lived `nettop -l 0` mode costs a full core, so it is avoided.
final class NetSampler {
    struct Delta {
        let pid: pid_t
        let name: String
        let down: Double
        let up: Double
    }

    struct Sample {
        let deltas: [Delta]
        let proxyDeltas: [Delta]
    }

    private var timer: Timer?
    private var previous: [pid_t: (down: Double, up: Double)] = [:]
    private var busy = false
    private var lastSampled = Date.distantPast
    private var lastInterfaceBytes: UInt64 = 0
    private let mihomo = MihomoSampler()

    var onSample: ((Sample) -> Void)?

    func start(interval: TimeInterval = 1) {
        guard timer == nil else { return }
        lastInterfaceBytes = InterfaceTotals.total()
        sample()

        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Cheap check every second: only run `nettop` when the interface counters moved.
    private func tick() {
        let total = InterfaceTotals.total()
        let active = total != lastInterfaceBytes
        lastInterfaceBytes = total

        if active || Date().timeIntervalSince(lastSampled) > 15 {
            sample()
        }
    }

    private func sample() {
        guard !busy else { return }
        busy = true
        lastSampled = Date()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let rows = Self.read()
            let proxyDeltas = self?.mihomo.sample() ?? []
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.consume(rows, proxyDeltas: proxyDeltas)
            }
        }
    }

    private func consume(
        _ rows: [pid_t: (down: Double, up: Double, name: String)],
        proxyDeltas: [Delta]
    ) {
        var deltas: [Delta] = []

        for (pid, current) in rows {
            if let prev = previous[pid] {
                let down = max(0, current.down - prev.down)
                let up = max(0, current.up - prev.up)
                if down > 0 || up > 0 {
                    deltas.append(Delta(pid: pid, name: current.name, down: down, up: up))
                }
            }
        }

        previous = rows.mapValues { ($0.down, $0.up) }
        if !deltas.isEmpty {
            onSample?(Sample(deltas: deltas, proxyDeltas: proxyDeltas))
        }
    }

    static func read() -> [pid_t: (down: Double, up: Double, name: String)] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-x", "-l", "1", "-n", "-t", "external", "-J", "bytes_in,bytes_out"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        // nettop normally exits in ~10 ms; if it ever hangs, do not stall sampling forever.
        let watchdog = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5, execute: watchdog)

        do {
            try process.run()
        } catch {
            watchdog.cancel()
            return [:]
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()

        return parseRows(String(decoding: data, as: UTF8.self))
    }

    static func parseRows(_ text: String) -> [pid_t: (down: Double, up: Double, name: String)] {
        var rows: [pid_t: (down: Double, up: Double, name: String)] = [:]

        for line in text.split(separator: "\n").dropFirst() {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 3 else { continue }
            guard let down = Double(parts[parts.count - 2]),
                  let up = Double(parts[parts.count - 1]) else { continue }

            let label = parts.dropLast(2).joined(separator: " ")
            guard let dot = label.lastIndex(of: ".") else { continue }
            guard let pid = Int32(label[label.index(after: dot)...]) else { continue }

            rows[pid] = (down, up, String(label[..<dot]))
        }

        return rows
    }
}

/// Sum of IBytes/OBytes across non-loopback interfaces.
enum InterfaceTotals {
    static func total() -> UInt64 {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return 0 }
        defer { freeifaddrs(head) }

        var total: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first

        while let current = cursor {
            let entry = current.pointee
            let family = entry.ifa_addr?.pointee.sa_family

            if family == UInt8(AF_LINK), let data = entry.ifa_data,
               !String(cString: entry.ifa_name).hasPrefix("lo") {
                let stats = data.assumingMemoryBound(to: if_data.self).pointee
                total &+= UInt64(stats.ifi_ibytes) &+ UInt64(stats.ifi_obytes)
            }

            cursor = entry.ifa_next
        }

        return total
    }
}
