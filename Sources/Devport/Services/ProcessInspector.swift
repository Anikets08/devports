import Darwin
import Foundation

struct ProcessSnapshot: Sendable {
    let pid: Int32
    let parentPID: Int32
    let cwd: String?
    let commandLine: String
    let executablePath: String?
    let memoryBytes: UInt64
    let totalCPUNanoseconds: UInt64
}

enum ProcessInspector {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        if info.denom == 0 {
            info.numer = 1
            info.denom = 1
        }
        return info
    }()

    static func inspect(pid: Int32) -> ProcessSnapshot {
        let cwd = workingDirectory(for: pid)
        let ppid = parentPID(for: pid)
        let (execPath, cmdLine) = commandLine(for: pid)
        let (memoryBytes, cpuNs) = resourceUsage(for: pid)

        return ProcessSnapshot(
            pid: pid,
            parentPID: ppid,
            cwd: cwd,
            commandLine: cmdLine,
            executablePath: execPath,
            memoryBytes: memoryBytes,
            totalCPUNanoseconds: cpuNs
        )
    }

    static func workingDirectory(for pid: Int32) -> String? {
        var vnodeInfo = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        let result = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnodeInfo, size)
        guard result > 0 else { return nil }

        let path = withUnsafePointer(to: &vnodeInfo.pvi_cdir.vip_path) { ptr -> String in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { cStr in
                String(cString: cStr)
            }
        }
        return path.isEmpty ? nil : path
    }

    static func parentPID(for pid: Int32) -> Int32 {
        // The short variant also works for other users' processes, e.g. a terminal's root-owned `login`
        var bsdInfo = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.stride)
        let result = proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &bsdInfo, size)
        guard result > 0 else { return 0 }
        return Int32(bsdInfo.pbsi_ppid)
    }

    static func isAlive(pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    static func resourceUsage(for pid: Int32) -> (memoryBytes: UInt64, cpuNanoseconds: UInt64) {
        var rusage = rusage_info_v4()
        let ret = withUnsafeMutablePointer(to: &rusage) { ptr -> Int32 in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                proc_pid_rusage(pid, RUSAGE_INFO_V4, rusagePtr)
            }
        }

        if ret == 0 {
            let mem = rusage.ri_phys_footprint > 0 ? rusage.ri_phys_footprint : rusage.ri_resident_size
            let totalTicks = rusage.ri_user_time &+ rusage.ri_system_time
            let cpuNs = (totalTicks / UInt64(timebase.denom)) &* UInt64(timebase.numer)
            return (mem, cpuNs)
        }

        // Fallback to PROC_PIDTASKINFO
        var taskInfo = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.stride)
        let infoRet = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, size)
        if infoRet > 0 {
            let totalTicks = taskInfo.pti_total_user &+ taskInfo.pti_total_system
            let cpuNs = (totalTicks / UInt64(timebase.denom)) &* UInt64(timebase.numer)
            return (taskInfo.pti_resident_size, cpuNs)
        }

        return (0, 0)
    }

    static func commandLine(for pid: Int32) -> (executablePath: String?, commandLine: String) {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size: Int = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else {
            return (nil, "")
        }

        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else {
            return (nil, "")
        }

        let argc: Int32 = buffer.withUnsafeBytes { raw in
            raw.load(as: Int32.self)
        }
        guard argc > 0 else { return (nil, "") }

        var index = MemoryLayout<Int32>.size

        // Skip executable path string
        let execStart = index
        while index < size && buffer[index] != 0 {
            index += 1
        }
        let execPath = String(decoding: buffer[execStart..<index], as: UTF8.self)

        // Skip trailing NUL padding after execPath
        while index < size && buffer[index] == 0 {
            index += 1
        }

        var args: [String] = []
        args.reserveCapacity(Int(min(argc, 64)))

        while index < size && args.count < Int(argc) {
            let start = index
            while index < size && buffer[index] != 0 {
                index += 1
            }
            if start < index {
                let arg = String(decoding: buffer[start..<index], as: UTF8.self)
                args.append(arg)
            }
            while index < size && buffer[index] == 0 {
                index += 1
            }
        }

        let joined = args.joined(separator: " ")
        return (execPath.isEmpty ? nil : execPath, joined)
    }

    @discardableResult
    static func terminate(pid: Int32, force: Bool = false) -> Bool {
        kill(pid, force ? SIGKILL : SIGTERM) == 0
    }
}
