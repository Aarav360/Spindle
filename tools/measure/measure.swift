// measure.swift: sample memory, CPU and energy for one or more Mac apps,
// including the helper processes they own (WebKit's WebContent, GPU and
// Networking processes, XPC services). Those helpers are where a web-based
// player like Kaset spends most of its memory, and Activity Monitor lists
// them separately, so it is easy to under-count an app.
//
// Usage:
//   swift tools/measure/measure.swift Kaset [Safari ...] [--minutes 30] [--interval 5]
//                                     [--csv out.csv] [--label playing] [--quiet]
//
// Stop early with Ctrl-C; the summary still prints.
//
// Numbers:
//   memory  = physical footprint, the same figure as Activity Monitor's Memory column
//   cpu     = % of one core (100% = one core fully busy), summed over the app's processes
//   power   = the kernel's per-process energy counter (CPU and GPU) as average milliwatts; an
//             estimate, only for comparing runs on this Mac

import Darwin
import Foundation

// MARK: - Arguments

struct Options {
    var apps: [String] = []
    var minutes: Double = 30
    var interval: Double = 5
    var csvPath: String?
    var label = ""
    var quiet = false
}

func usage() -> Never {
    print("""
    usage: swift measure.swift <AppName> [<AppName> ...] [--minutes N] [--interval S]
                               [--csv file.csv] [--label text] [--quiet]
    App names match the process name, case-insensitive (e.g. Kaset, Safari, Music).
    """)
    exit(2)
}

func parseOptions() -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    while !args.isEmpty {
        let a = args.removeFirst()
        func value() -> String {
            guard !args.isEmpty else { usage() }
            return args.removeFirst()
        }
        func number() -> Double {
            guard let n = Double(value()) else { usage() }
            return n
        }
        switch a {
        case "--minutes": o.minutes = number()
        case "--interval": o.interval = number()
        case "--csv": o.csvPath = value()
        case "--label": o.label = value()
        case "--quiet": o.quiet = true
        case "-h", "--help": usage()
        default:
            if a.hasPrefix("--") { usage() }
            o.apps.append(a)
        }
    }
    if o.apps.isEmpty || o.interval < 1 || o.minutes <= 0 { usage() }
    return o
}

// MARK: - Process inspection

typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
let responsibleFor: ResponsibleFn? = {
    guard let sym = dlsym(dlopen(nil, RTLD_NOW), "responsibility_get_pid_responsible_for_pid") else { return nil }
    return unsafeBitCast(sym, to: ResponsibleFn.self)
}()

let ticksToNanos: Double = {
    var tb = mach_timebase_info_data_t()
    mach_timebase_info(&tb)
    return Double(tb.numer) / Double(tb.denom)
}()

func allPids() -> [pid_t] {
    let count = proc_listallpids(nil, 0)
    guard count > 0 else { return [] }
    var pids = [pid_t](repeating: 0, count: Int(count) + 128)
    let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    return pids.prefix(Int(max(n, 0))).filter { $0 > 0 }
}

func processName(_ pid: pid_t) -> String {
    var buf = [CChar](repeating: 0, count: 1024)
    proc_name(pid, &buf, UInt32(buf.count))
    return String(cString: buf)
}

struct Usage {
    var footprint: UInt64   // bytes
    var cpuNanos: Double    // user + system CPU time
    var energyNJ: UInt64    // CPU+GPU energy used, nanojoules
}

func usage(of pid: pid_t) -> Usage? {
    var info = rusage_info_v6()
    let rc = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
    }
    guard rc == 0 else { return nil }
    let cpu = Double(info.ri_user_time + info.ri_system_time) * ticksToNanos
    return Usage(footprint: info.ri_phys_footprint, cpuNanos: cpu, energyNJ: info.ri_energy_nj)
}

/// The app's own processes plus every process macOS holds it responsible for.
func members(ofApp app: String, pids: [pid_t]) -> [pid_t: String] {
    let names = Dictionary(uniqueKeysWithValues: pids.map { ($0, processName($0)) })
    let roots = Set(names.filter { $0.value.caseInsensitiveCompare(app) == .orderedSame }.map(\.key))
    guard !roots.isEmpty else { return [:] }
    var out: [pid_t: String] = [:]
    for pid in pids {
        if roots.contains(pid) || (responsibleFor.map { roots.contains($0(pid)) } ?? false) {
            out[pid] = names[pid] ?? "?"
        }
    }
    return out
}

// MARK: - Statistics

struct Sample {
    let time: Date
    let memoryMB: Double
    let cpuPercent: Double
    let powerMW: Double
    let processCount: Int
}

final class AppTracker {
    let name: String
    var last: [pid_t: Usage] = [:]
    var samples: [Sample] = []
    var lastBreakdown: [(String, Double)] = []
    var seen = false
    var unreadable = false

    init(name: String) { self.name = name }

    func sample(pids: [pid_t], at now: Date, elapsed: Double) -> Sample? {
        let group = members(ofApp: name, pids: pids)
        if group.isEmpty { last = [:]; return nil }
        seen = true
        var current: [pid_t: Usage] = [:]
        var mem: UInt64 = 0, cpuDelta = 0.0, energyDelta: UInt64 = 0
        var breakdown: [String: Double] = [:]
        for (pid, pname) in group {
            guard let u = usage(of: pid) else { unreadable = true; continue }
            current[pid] = u
            mem += u.footprint
            breakdown[pname, default: 0] += Double(u.footprint) / 1_048_576
            if let prev = last[pid] {   // processes new since the last sample start counting next time
                cpuDelta += max(0, u.cpuNanos - prev.cpuNanos)
                energyDelta += u.energyNJ >= prev.energyNJ ? u.energyNJ - prev.energyNJ : 0
            }
        }
        if current.isEmpty { return nil }   // found, but owned by the system and not readable
        let first = last.isEmpty
        last = current
        lastBreakdown = breakdown.sorted { $0.value > $1.value }
        let s = Sample(
            time: now,
            memoryMB: Double(mem) / 1_048_576,
            cpuPercent: first ? .nan : cpuDelta / (elapsed * 1e9) * 100,
            powerMW: first ? .nan : Double(energyDelta) / elapsed / 1e6,
            processCount: current.count
        )
        samples.append(s)
        return s
    }
}

func avg(_ xs: [Double]) -> Double { xs.isEmpty ? .nan : xs.reduce(0, +) / Double(xs.count) }
func fmt(_ x: Double, _ digits: Int = 1) -> String { x.isNaN ? "-" : String(format: "%.\(digits)f", x) }

// MARK: - Main

let opts = parseOptions()
if responsibleFor == nil {
    print("warning: cannot link helper processes to apps on this macOS; counting app processes only")
}
let trackers = opts.apps.map(AppTracker.init)
let started = Date()
var csv = opts.csvPath.map { _ in ["time,elapsed_s,app,label,memory_mb,cpu_percent,power_mw,processes"] }

func printSummary() {
    let minutes = Date().timeIntervalSince(started) / 60
    print("\n=== Summary (\(fmt(minutes)) min, sample every \(fmt(opts.interval, 0)) s\(opts.label.isEmpty ? "" : ", label: \(opts.label)")) ===")
    for t in trackers {
        guard t.seen, !t.samples.isEmpty else {
            print(t.unreadable ? "\(t.name): running, but owned by the system; can't be read without sudo" : "\(t.name): not running during the run")
            continue
        }
        let mem = t.samples.map(\.memoryMB)
        let cpu = t.samples.map(\.cpuPercent).filter { !$0.isNaN }
        let pwr = t.samples.map(\.powerMW).filter { !$0.isNaN }
        // Growth: compare the first and last tenth of the run, so one spike does not decide it.
        let k = max(1, mem.count / 10)
        let growth = avg(Array(mem.suffix(k))) - avg(Array(mem.prefix(k)))
        print("""
        \(t.name)
          memory   avg \(fmt(avg(mem), 0)) MB   peak \(fmt(mem.max() ?? .nan, 0)) MB   change over run \(growth >= 0 ? "+" : "")\(fmt(growth, 0)) MB
          cpu      avg \(fmt(avg(cpu)))%   peak \(fmt(cpu.max() ?? .nan))%   (100% = one core)
          power    avg \(fmt(avg(pwr), 0)) mW (estimate, for comparison only)
          processes at end:
        """)
        for (pname, mb) in t.lastBreakdown { print("            \(fmt(mb, 0).leftPad(6)) MB  \(pname)") }
    }
    if let path = opts.csvPath, let rows = csv {
        do {
            let dir = (path as NSString).deletingLastPathComponent
            if !dir.isEmpty { try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true) }
            try (rows.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            print("CSV written to \(path)")
        } catch { print("could not write CSV: \(error)") }
    }
}

extension String {
    func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: " ", count: n - count) + self }
}

signal(SIGINT, SIG_IGN)
let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigint.setEventHandler { printSummary(); exit(0) }
sigint.resume()

print("Measuring \(opts.apps.joined(separator: ", ")) for \(fmt(opts.minutes)) min. Ctrl-C to stop early.")
if !opts.quiet { print("time        app              memory MB   cpu %   power mW   procs") }

var lastTick = Date()
let deadline = started.addingTimeInterval(opts.minutes * 60)
let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now(), repeating: opts.interval)
timer.setEventHandler {
    let now = Date()
    let elapsed = max(now.timeIntervalSince(lastTick), 0.001)
    lastTick = now
    let pids = allPids()
    let clock = DateFormatter.localizedString(from: now, dateStyle: .none, timeStyle: .medium)
    for t in trackers {
        let s = t.sample(pids: pids, at: now, elapsed: elapsed)
        if !opts.quiet {
            let line = s.map { "\(fmt($0.memoryMB, 0).leftPad(9))   \(fmt($0.cpuPercent).leftPad(5))   \(fmt($0.powerMW, 0).leftPad(8))   \($0.processCount)" } ?? "   not running"
            print("\(clock.padding(toLength: 11, withPad: " ", startingAt: 0)) \(t.name.padding(toLength: 16, withPad: " ", startingAt: 0)) \(line)")
        }
        if let s = s, csv != nil {
            let iso = ISO8601DateFormatter().string(from: now)
            csv!.append("\(iso),\(fmt(now.timeIntervalSince(started), 0)),\(t.name),\(opts.label),\(fmt(s.memoryMB)),\(fmt(s.cpuPercent, 2)),\(fmt(s.powerMW, 0)),\(s.processCount)")
        }
    }
    if now >= deadline { printSummary(); exit(0) }
}
timer.resume()
dispatchMain()
