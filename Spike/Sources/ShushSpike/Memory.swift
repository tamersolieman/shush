import AppKit

enum Memory {
    /// Physical footprint of a process, as Activity Monitor counts it.
    static func megabytes(of pid: pid_t) -> Int? {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return status == 0 ? Int(info.ri_phys_footprint / 1_048_576) : nil
    }

    /// The real Shush, which keeps the speech model loaded.
    @MainActor static var shush: Int? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "ai.pivotstudio.shush")
            .first.flatMap { megabytes(of: $0.processIdentifier) }
    }
}
