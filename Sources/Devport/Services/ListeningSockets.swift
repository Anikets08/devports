import Darwin
import Foundation

struct ListeningProcess: Sendable {
    let pid: Int32
    let name: String
    let ports: [PortBinding]
}

/// Enumerates listening TCP sockets in-process via libproc. Like an unprivileged `lsof`, this only
/// sees processes the current user may inspect, but without spawning a process on every poll.
enum ListeningSockets {
    static func scan() -> [ListeningProcess] {
        var fds: [proc_fdinfo] = []
        return allPIDs().compactMap { pid in
            let ports = listeningPorts(pid: pid, fds: &fds)
            return ports.isEmpty ? nil : ListeningProcess(pid: pid, name: processName(pid), ports: ports)
        }
    }

    static func allPIDs() -> [Int32] {
        let needed = proc_listallpids(nil, 0)
        guard needed > 0 else { return [] }
        // Headroom for processes spawned between the two calls
        var pids = [Int32](repeating: 0, count: Int(needed) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.stride))
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 > 0 }
    }

    private static func listeningPorts(pid: Int32, fds: inout [proc_fdinfo]) -> [PortBinding] {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let needed = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0))
        guard needed > 0 else { return [] }

        let capacity = needed / stride + 16
        if fds.count < capacity {
            fds = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        }
        let used = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * stride)))
        guard used > 0 else { return [] }

        var bindings: [Int: PortBinding] = [:]
        for fd in fds.prefix(used / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
                  info.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }

            let tcp = info.psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }

            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)))
            guard port > 0, bindings[port] == nil else { continue }
            bindings[port] = PortBinding(
                port: port,
                host: hostLabel(tcp.tcpsi_ini),
                isDebugPort: ServiceClassifier.debugPorts.contains(port)
            )
        }
        return Array(bindings.values)
    }

    /// Matches lsof's labels: "*", "127.0.0.1", "[::1]"
    private static func hostLabel(_ socket: in_sockinfo) -> String {
        var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        if Int32(socket.insi_vflag) & INI_IPV6 == 0 {
            var addr = socket.insi_laddr.ina_46.i46a_addr4
            if addr.s_addr == 0 { return "*" }
            inet_ntop(AF_INET, &addr, &text, socklen_t(text.count))
            return string(text)
        }
        var addr = socket.insi_laddr.ina_6
        inet_ntop(AF_INET6, &addr, &text, socklen_t(text.count))
        let label = string(text)
        return label == "::" ? "*" : "[\(label)]"
    }

    static func processName(_ pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        return proc_name(pid, &buffer, UInt32(buffer.count)) > 0 ? string(buffer) : "pid \(pid)"
    }

    private static func string(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}
