import AppKit
import ApplicationServices
import CoreImage

signal(SIGPIPE, SIG_IGN)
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
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = Application()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
