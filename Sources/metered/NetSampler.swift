import AppKit
import Foundation

/// Keeps a single `nettop` child alive and turns its once-per-second snapshots into
/// per-process byte deltas. No root required.
final class NetSampler {
    struct Delta {
        let pid: pid_t
        let name: String
        let down: Double
        let up: Double
    }

    private let queue = DispatchQueue(label: "metered.nettop")
    private var process: Process?
    private var pipe: Pipe?
    private var buffer = ""
    private var pending: [pid_t: (down: Double, up: Double, name: String)] = [:]
    private var previous: [pid_t: (down: Double, up: Double)] = [:]

    private var stopped = true

    var onDeltas: (([Delta]) -> Void)?

    deinit {
        stop()
    }

    func start() {
        guard process == nil else { return }
        stopped = false
        launch()
    }

    func stop() {
        stopped = true
        pipe?.fileHandleForReading.readabilityHandler = nil
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        pipe = nil
    }

    private func launch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-x", "-l", "0", "-s", "1", "-n", "-t", "external", "-J", "bytes_in,bytes_out"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.queue.async { self?.ingest(data) }
        }

        process.terminationHandler = { [weak self] _ in
            self?.queue.asyncAfter(deadline: .now() + 2) {
                guard let self, !self.stopped else { return }
                self.process = nil
                self.launch()
            }
        }

        do {
            try process.run()
        } catch {
            return
        }

        self.process = process
        self.pipe = pipe
    }

    private func ingest(_ data: Data) {
        buffer += String(decoding: data, as: UTF8.self)

        var lines = buffer.components(separatedBy: "\n")
        buffer = lines.removeLast()

        for line in lines {
            if line.contains("bytes_in") {
                flush()
            } else {
                parseRow(line, into: &pending)
            }
        }
    }

    private func flush() {
        guard !pending.isEmpty else { return }
        let rows = pending
        pending = [:]
        DispatchQueue.main.async { [weak self] in
            self?.consume(rows)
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

    private func parseRow(_ line: String, into rows: inout [pid_t: (down: Double, up: Double, name: String)]) {
        let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count >= 3 else { return }
        guard let down = Double(parts[parts.count - 2]),
              let up = Double(parts[parts.count - 1]) else { return }

        let label = parts.dropLast(2).joined(separator: " ")
        guard let dot = label.lastIndex(of: ".") else { return }
        guard let pid = Int32(label[label.index(after: dot)...]) else { return }

        rows[pid] = (down, up, String(label[..<dot]))
    }
}
