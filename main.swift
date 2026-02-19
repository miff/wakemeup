//
// https://miff.me
// Build: swiftc main.swift -o miggler
// Run:   ./miggler --move 10 --move-every 60 --scroll 2 --scroll-every 180
//
// Notes:
// - Needs macOS Accessibility permission to post events.
//   System Settings → Privacy & Security → Accessibility (and sometimes Input Monitoring)

import Foundation
import CoreGraphics
import AppKit

// MARK: - CLI

struct Options {
    var moveDelta: CGFloat = 60
    var moveEvery: TimeInterval = 180

    var scrollDelta: Int32 = 2
    var scrollEvery: TimeInterval = 10

    var doMove: Bool = true
    var doScroll: Bool = true

    var tap: CGEventTapLocation = .cghidEventTap // or .cgSessionEventTap
}

func printUsage() {
    let msg = """
    miggler (macOS) — mouse nudge + optional scroll, as a CLI

    Usage:
      miggler [options]

    Options:
      --move <px>              Mouse move delta in pixels (default: 10). Use 0 to disable move.
      --move-every <seconds>   Interval for mouse move (default: 60)

      --scroll <ticks>         Scroll delta in "lines" (default: 2). Use 0 to disable scroll.
      --scroll-every <seconds> Interval for scroll (default: 180)

      --tap <hid|session>      Event tap location (default: hid)
      --status                 Print computed configuration and exit
      -h, --help               Show help

    Examples:
      ./miggler
      ./miggler --move 10 --move-every 30 --scroll 2 --scroll-every 180
      ./miggler --move 0 --scroll 3 --scroll-every 120
      ./miggler --tap session

    Permissions:
      Needs Accessibility permission to post events:
      System Settings → Privacy & Security → Accessibility
      (Sometimes also Input Monitoring)
    """
    print(msg)
}

enum CLIError: Error, CustomStringConvertible {
    case missingValue(String)
    case invalidNumber(String, String)
    case invalidTap(String)

    var description: String {
        switch self {
        case .missingValue(let flag): return "Missing value for \(flag)"
        case .invalidNumber(let flag, let val): return "Invalid number for \(flag): \(val)"
        case .invalidTap(let val): return "Invalid --tap value: \(val) (use hid or session)"
        }
    }
}

func parseArgs(_ args: [String]) throws -> (Options, statusOnly: Bool) {
    var opt = Options()
    var i = 0
    var statusOnly = false

    func requireValue(_ flag: String) throws -> String {
        guard i + 1 < args.count else { throw CLIError.missingValue(flag) }
        i += 1
        return args[i]
    }

    while i < args.count {
        let a = args[i]

        switch a {
        case "-h", "--help":
            printUsage()
            exit(0)

        case "--status":
            statusOnly = true

        case "--move":
            let v = try requireValue(a)
            guard let d = Double(v) else { throw CLIError.invalidNumber(a, v) }
            opt.moveDelta = CGFloat(d)
            opt.doMove = (opt.moveDelta != 0)

        case "--move-every":
            let v = try requireValue(a)
            guard let d = Double(v), d > 0 else { throw CLIError.invalidNumber(a, v) }
            opt.moveEvery = d

        case "--scroll":
            let v = try requireValue(a)
            guard let d = Int32(v) else { throw CLIError.invalidNumber(a, v) }
            opt.scrollDelta = d
            opt.doScroll = (opt.scrollDelta != 0)

        case "--scroll-every":
            let v = try requireValue(a)
            guard let d = Double(v), d > 0 else { throw CLIError.invalidNumber(a, v) }
            opt.scrollEvery = d

        case "--tap":
            let v = try requireValue(a).lowercased()
            if v == "hid" {
                opt.tap = .cghidEventTap
            } else if v == "session" {
                opt.tap = .cgSessionEventTap
            } else {
                throw CLIError.invalidTap(v)
            }

        default:
            if a.hasPrefix("-") {
                print("Unknown option: \(a)\n")
                printUsage()
                exit(2)
            } else {
                // ignore stray positional args (or treat as error if you prefer)
            }
        }

        i += 1
    }
    return (opt, statusOnly)
}

// MARK: - Quartz helpers

func currentMouseLocation() -> CGPoint {
    NSEvent.mouseLocation
}

func postMouseNudge(delta: CGFloat, tap: CGEventTapLocation) {
    var p = currentMouseLocation()
    p.x += delta

    guard let e1 = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left) else { return }
    e1.post(tap: tap)

    DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
        var p2 = p
        p2.x -= delta
        if let e2 = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p2, mouseButton: .left) {
            e2.post(tap: tap)
        }
    }
}

func postScrollNudge(delta: Int32, tap: CGEventTapLocation) {
    guard let e1 = CGEvent(scrollWheelEvent2Source: nil,
                           units: .line,
                           wheelCount: 1,
                           wheel1: delta,
                           wheel2: 0,
                           wheel3: 0) else { return }
    e1.post(tap: tap)

    DispatchQueue.global().asyncAfter(deadline: .now() + 0.08) {
        if let e2 = CGEvent(scrollWheelEvent2Source: nil,
                            units: .line,
                            wheelCount: 1,
                            wheel1: -delta,
                            wheel2: 0,
                            wheel3: 0) {
            e2.post(tap: tap)
        }
    }
}

// MARK: - Main

do {
    let (opt, statusOnly) = try parseArgs(Array(CommandLine.arguments.dropFirst()))

    func tapName(_ t: CGEventTapLocation) -> String {
        switch t {
        case .cghidEventTap: return "hid"
        case .cgSessionEventTap: return "session"
        default: return "unknown"
        }
    }

    print("""
    miggler started
      move:   \(opt.doMove ? "ON" : "OFF")  delta=\(Int(opt.moveDelta))px  every=\(Int(opt.moveEvery))s
      scroll: \(opt.doScroll ? "ON" : "OFF")  delta=\(opt.scrollDelta)     every=\(Int(opt.scrollEvery))s
      tap:    \(tapName(opt.tap))
    Press Ctrl+C to stop.
    """)

    if statusOnly {
        exit(0)
    }

    if !opt.doMove && !opt.doScroll {
        print("Nothing to do: both move and scroll are disabled. Exiting.")
        exit(0)
    }

    let runLoop = RunLoop.current

    if opt.doMove {
        let t = Timer(timeInterval: opt.moveEvery, repeats: true) { _ in
            postMouseNudge(delta: opt.moveDelta, tap: opt.tap)
        }
        runLoop.add(t, forMode: .default)
    }

    if opt.doScroll {
        let t = Timer(timeInterval: opt.scrollEvery, repeats: true) { _ in
            postScrollNudge(delta: opt.scrollDelta, tap: opt.tap)
        }
        runLoop.add(t, forMode: .default)
    }

    runLoop.run()

} catch {
    print("Error: \(error)\n")
    printUsage()
    exit(2)
}
