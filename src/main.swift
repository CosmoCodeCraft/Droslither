import AppKit
import ApplicationServices
import CoreImage

signal(SIGPIPE, SIG_IGN)
// Do not let a second invocation of this installation run a live helper
// alongside the laboratory. Probes use a distinct, isolated build path.
let entry = CommandLine.arguments.dropFirst().first ?? ""
let labEntries = ["--lab-controls","--lab-replay","--lab-incident-test","--lab","--lab-ui-check","--lab-check","--lab-batch"]
if CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--lab") }) && !labEntries.contains(entry) {
    FileHandle.standardError.write(Data("Укажите режим лаборатории первым аргументом.\n".utf8))
    exit(2)
}
func lockSession() {
    let lockURL = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(".droslither-session")
    let fd = open(lockURL.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        FileHandle.standardError.write(Data("Закройте запущенную копию или откройте лабораторию через меню «Сеанс».\n".utf8))
        exit(1)
    }
}
if labEntries.contains(entry) { lockSession() }
if entry == "--lab-replay" || entry == "--lab-incident-test" {
    do {
        if entry == "--lab-replay" { try incidentReplay(Array(CommandLine.arguments.dropFirst(2))) }
        else { try incidentProbe() }
        exit(0)
    } catch { print(error.localizedDescription); exit(1) }
}
if entry == "--lab-controls" {
    do {
        if CommandLine.arguments.count == 2 { try blindBattery() }
        else if Array(CommandLine.arguments.dropFirst(2)) == ["--screen"] { try blindScreen() }
        else { throw Failure("Укажите --screen или запустите без параметров.") }
        exit(0)
    }
    catch { print(error); exit(1) }
}
if entry == "--lab" || entry == "--lab-ui-check" {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let lab = LabWindow()
        app.delegate = lab
        app.setActivationPolicy(.regular)
        withExtendedLifetime(lab) { app.run() }
    }
    exit(0)
}
if let flag = CommandLine.arguments.dropFirst().first, ["--lab-batch","--lab-check"].contains(flag) {
    do {
        if flag == "--lab-check" { try labCheck() }
        else { try labBatch(Array(CommandLine.arguments.dropFirst(2))) }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
if CommandLine.arguments.contains("--response-probe") || CommandLine.arguments.contains("--behavior-probe") {
    do {
        if CommandLine.arguments.contains("--behavior-probe") { try behaviorProbe() }
        else { try responseProbe() }
        exit(0)
    }
    catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
if let index = CommandLine.arguments.firstIndex(of: "--hud-probe") {
    do {
        try hudProbe(CommandLine.arguments[(index + 1)...])
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
if let index = CommandLine.arguments.firstIndex(of: "--frame-probe") {
    do {
        try visionFileProbe(CommandLine.arguments[(index + 1)...])
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
if let index = CommandLine.arguments.firstIndex(of: "--runtime-probe") {
    do {
        try MainActor.assumeIsolated { try runtimeProbe(CommandLine.arguments[(index + 1)...]) }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
if CommandLine.arguments.contains("--layout-probe") || CommandLine.arguments.contains("--display-probe") {
    do {
        try MainActor.assumeIsolated {
            _ = NSApplication.shared
            let application = Application()
            if CommandLine.arguments.contains("--display-probe") {
                try application.verifyBrainDisplay()
            } else {
                try application.verifyControlLayout()
            }
        }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
if CommandLine.arguments.contains("--mouse-guard") {
    MouseGuard().run()
    exit(0)
}
if entry == "--mouse-window-check" {
    lockSession()
    do {
        try MainActor.assumeIsolated {
            NSApplication.shared.setActivationPolicy(.regular)
            try verifyMouseTestWindow()
        }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
if CommandLine.arguments.contains("--check-permissions") {
    print("screenRecording=\(CGPreflightScreenCaptureAccess()) accessibility=\(AXIsProcessTrusted()) inputMonitoring=\(CGPreflightListenEventAccess()) post=\(CGPreflightPostEventAccess())")
    exit(0)
}
if CommandLine.arguments.contains("--probe") || CommandLine.arguments.contains("--mouse-probe") ||
   CommandLine.arguments.contains("--vision-probe") || CommandLine.arguments.contains("--telemetry-probe") {
    do {
        let full = CommandLine.arguments.contains("--probe")
        if full || CommandLine.arguments.contains("--mouse-probe") { try mouseProbe() }
        if full || CommandLine.arguments.contains("--vision-probe") { try visionProbe(); try directWorldProbe(); try hudProbe([]) }
        if full || CommandLine.arguments.contains("--telemetry-probe") { try telemetryProbe() }
        if full {
            try brainProbe()
            if CommandLine.arguments.contains("--with-response") { try responseProbe() }
            if CommandLine.arguments.contains("--layout-check") {
                try MainActor.assumeIsolated {
                    _ = NSApplication.shared
                    try Application().verifyControlLayout()
                }
            }
            if let index = CommandLine.arguments.firstIndex(of: "--replay-case") {
                try MainActor.assumeIsolated { try runtimeProbe(CommandLine.arguments[(index + 1)...]) }
            }
            if let index = CommandLine.arguments.firstIndex(of: "--frame-case") {
                try visionFileProbe(CommandLine.arguments[(index + 1)...])
            }
            if let index = CommandLine.arguments.firstIndex(of: "--hud-case") {
                try hudProbe(CommandLine.arguments[(index + 1)...])
            }
        }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
lockSession()
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = Application()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
