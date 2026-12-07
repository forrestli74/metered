import AppKit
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

    private var timer: Timer?
    private var previous: [pid_t: (down: Double, up: Double)] = [:]
    private var busy = false

    var onDeltas: (([Delta]) -> Void)?

    func start(interval: TimeInterval = 1) {
        guard timer == nil else { return }
        sample()

        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.sample()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        guard !busy else { return }
        busy = true

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let rows = Self.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.consume(rows)
            }
        }
    }

    private func consume(_ rows: [pid_t: (down: Double, up: Double, name: String)]) {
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
            onDeltas?(deltas)
        }
    }

    static func read() -> [pid_t: (down: Double, up: Double, name: String)] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-x", "-l", "1", "-n", "-t", "external", "-J", "bytes_in,bytes_out"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return [:]
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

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
