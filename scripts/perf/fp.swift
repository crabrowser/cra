// fp <pid> [--self]: physical footprint (MB), CPU time (ns), wakeups and MB written to disk and energy (nJ, what macOS bills the process: CPU and GPU work) summed over the pid's process tree
// (--self: that process alone), with the same per process kind and CPU, wakeups, MB written and energy of each process, as one JSON line. Built by bench.sh.
import Darwin
import Foundation
func children(_ p: pid_t) -> [pid_t] {
    var buf = [pid_t](repeating: 0, count: 4096)
    let n = proc_listchildpids(p, &buf, Int32(buf.count * MemoryLayout<pid_t>.size))
    return n > 0 ? Array(buf.prefix(Int(n))) : []
}
// Some Chromium helpers share an executable. Only read argv for those, up to argc (before the environment).
func chromiumType(_ pid: pid_t) -> String? {
    var mib = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    return withUnsafeTemporaryAllocation(byteCount: size, alignment: MemoryLayout<Int32>.alignment) { bytes in
        guard sysctl(&mib, 3, bytes.baseAddress, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        let argc = Int(bytes.load(as: Int32.self))
        let fields = bytes[MemoryLayout<Int32>.size..<size]
        guard argc > 0, let end = fields.firstIndex(of: 0) else { return nil }
        var args = fields[end...].drop(while: { $0 == 0 })
        let prefix = "--type=".utf8
        for _ in 0..<argc {
            guard let zero = args.firstIndex(of: 0) else { break }
            let arg = args[..<zero]
            if arg.starts(with: prefix) { return String(decoding: arg.dropFirst(prefix.count), as: UTF8.self) }
            args = args[(zero + 1)...]
        }
        return nil
    }
}

func kind(_ pid: pid_t, root: pid_t) -> String {
    var path = [CChar](repeating: 0, count: 4096)
    proc_pidpath(pid, &path, 4096)
    let name = String(cString: path).split(separator: "/").last ?? "?"
    // Cra Helper (Renderer) and Cra Helper (Aperitif Renderer) already say what they do.
    if name.hasSuffix("(Renderer)") || name.hasSuffix(" Renderer)") { return "renderer" }
    if name.hasSuffix("(GPU)") || name.hasSuffix(" GPU)") { return "gpu" }
    if name.hasSuffix("(Plugin)") { return "plugin" }
    if name == "Cra Helper" || name.hasPrefix("Cra Helper (") {
        switch chromiumType(pid) {
        case "gpu-process": return "gpu"
        case "renderer": return "renderer"
        default: return "utility"
        }
    }
    // The root can be Cra, CraDev or CraEngine. procs.sh also runs fp --self on individual helpers.
    return pid == root ? "browser" : "other:" + name
}


let root = pid_t(CommandLine.arguments[1])!
var all = [root]; var i = 0
if !CommandLine.arguments.contains("--self") { while i < all.count { all += children(all[i]); i += 1 } }
var fp: UInt64 = 0, cpu: UInt64 = 0, wk: UInt64 = 0, wrote: UInt64 = 0, energy: UInt64 = 0
var kinds: [String: UInt64] = [:]
var each: [String: [UInt64]] = [:]
var kcpu: [String: UInt64] = [:], kwk: [String: UInt64] = [:]
for p in all {
    var ri = rusage_info_v6()
    let r = withUnsafeMutablePointer(to: &ri) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p, RUSAGE_INFO_V6, $0) } }
    guard r == 0 else { continue }
    fp += ri.ri_phys_footprint; cpu += ri.ri_user_time + ri.ri_system_time; wk += ri.ri_pkg_idle_wkups + ri.ri_interrupt_wkups; wrote += ri.ri_diskio_byteswritten; energy += ri.ri_energy_nj
    each[String(p)] = [ri.ri_user_time + ri.ri_system_time, ri.ri_pkg_idle_wkups + ri.ri_interrupt_wkups, ri.ri_diskio_byteswritten, ri.ri_energy_nj]
    let k = kind(p, root: root)
    kinds[k, default: 0] += ri.ri_phys_footprint
    kcpu[k, default: 0] += ri.ri_user_time + ri.ri_system_time
    kwk[k, default: 0] += ri.ri_pkg_idle_wkups + ri.ri_interrupt_wkups
}
var tb = mach_timebase_info(); mach_timebase_info(&tb)
let out: [String: Any] = ["procs": all.count, "fpMB": Double(fp) / 1048576, "cpuNs": Double(cpu) * Double(tb.numer) / Double(tb.denom), "wakeups": wk, "wroteMB": Double(wrote) / 1048576, "energyNj": energy,
  "kindsMB": kinds.mapValues { Double($0) / 1048576 }, "kindsCpuNs": kcpu.mapValues { Double($0) * Double(tb.numer) / Double(tb.denom) }, "kindsWk": kwk,
  "each": each.mapValues { [Double($0[0]) * Double(tb.numer) / Double(tb.denom), Double($0[1]), Double($0[2]) / 1048576, Double($0[3])] }]
print(String(data: try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]), encoding: .utf8)!)
