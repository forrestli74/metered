import Darwin

/// Maps local TCP/UDP ports to the process holding the socket, via `libproc`.
/// Only the current user's processes are visible without root.
enum SocketOwners {
    struct Key: Hashable {
        let port: UInt16
        let udp: Bool
    }

    static func snapshot() -> [Key: pid_t] {
        var owners: [Key: pid_t] = [:]
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard count > 0 else { return owners }

        let fdSize = MemoryLayout<proc_fdinfo>.stride
        for pid in pids.prefix(Int(count)) where pid > 0 {
            let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard bytes > 0 else { continue }
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / fdSize)
            let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, bytes)

            for fd in fds.prefix(max(0, Int(used) / fdSize)) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                var info = socket_fdinfo()
                let size = Int32(MemoryLayout<socket_fdinfo>.stride)
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size else { continue }

                let socket = info.psi
                guard socket.soi_family == AF_INET || socket.soi_family == AF_INET6 else { continue }
                // `pri_in` and `pri_tcp.tcpsi_ini` share their leading layout.
                let raw = socket.soi_proto.pri_in.insi_lport
                let port = UInt16(truncatingIfNeeded: raw).bigEndian
                guard port != 0 else { continue }
                owners[Key(port: port, udp: socket.soi_protocol == IPPROTO_UDP)] = pid
            }
        }

        return owners
    }

    /// Process name, cut to the 15 characters `nettop` reports so both yield the same row.
    static func name(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 64)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return "" }
        return String(String(cString: buffer).prefix(15))
    }
}
