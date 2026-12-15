// Accessibility integration adapted from Wangnov/skydive-cli v0.1.1 (MIT).
// See THIRD_PARTY_NOTICES.md for attribution and license.
import AppKit
import ApplicationServices
import Darwin
import ImageIO

private typealias AX = AXUIElement
private let bundleID = "com.openai.sky.dive"
private let uncertain = "Submission is unconfirmed. Inspect Skydive before taking any further action. Do not resend automatically."

private func value(_ element: AX, _ key: String) -> AnyObject? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, ("AX" + key) as CFString, &result) == .success else {
        return nil
    }
    return result
}

private func children(_ element: AX, _ key: String = "Children") -> [AX] {
    value(element, key) as? [AX] ?? []
}

private func find(_ node: AX, _ depth: Int, _ predicate: (AX) -> Bool) -> AX? {
    if predicate(node) { return node }
    if depth > 0 {
        for child in children(node) {
            if let result = find(child, depth - 1, predicate) { return result }
        }
    }
    return nil
}

private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

private func waitUntil(_ deadline: TimeInterval, _ condition: () -> Bool) -> Bool {
    repeat {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.045)
    } while now() < deadline
    return false
}

// A long-lived stdio server must give macOS a chance to refresh the running-app list.
private func running(_ identifier: String) -> [NSRunningApplication] {
    _ = RunLoop.current.run(mode: .default, before: Date())
    return NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
}

private func openSkydive() throws {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
          Bundle(url: url)?.bundleIdentifier == bundleID else {
        throw Problem("Open Skydive in ChatGPT on this Mac. macOS could not find a launchable Skydive app.")
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    config.addsToRecentItems = false
    NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
}

private struct Session {
    let pid: pid_t
    let app: AX
    let bar: AX

    init(launchIfNeeded: Bool = false) throws {
        guard AXIsProcessTrusted() else {
            throw Problem("Allow Accessibility for the Mac host running this plugin in System Settings > Privacy & Security, then restart that host.")
        }
        let client = try resolveClient(
            launchIfNeeded: launchIfNeeded,
            running: { running(bundleID) },
            launch: openSkydive,
            waitForLaunch: {
                _ = waitUntil(now() + 5) {
                    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
                    return running(bundleID).contains { $0.isFinishedLaunching }
                }
            }
        )
        pid = client.processIdentifier
        let element = AXUIElementCreateApplication(client.processIdentifier)
        app = element
        AXUIElementSetMessagingTimeout(element, 1)
        guard let bar = value(element, "MenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else {
            throw Problem("Cannot read Skydive's menu. Check Accessibility and reopen Skydive.")
        }
        self.bar = bar as! AX
        guard item("Stop Skydive") != nil else {
            throw Problem("Skydive's English Session menu is unavailable. Check the app language and version.")
        }
    }

    func item(_ title: String) -> AX? {
        // Skydive can rebuild its menu when a session starts or stops.
        children(bar).filter { value($0, "Title") as? String == "Session" }
            .flatMap { children($0) }.flatMap { children($0) }
            .first { value($0, "Title") as? String == title }
    }

    func lookup(_ check: (AX) -> Bool) -> AX? {
        for window in children(app, "Windows") {
            if let match = find(window, 9, check) { return match }
        }
        return nil
    }

    func composer() -> AX? {
        lookup {
            value($0, "Role") as? String == "AXTextArea" &&
            value($0, "Description") as? String == "Instructions"
        }
    }

    func working() -> Bool {
        lookup { node in
            guard value(node, "Role") as? String == "AXUnknown" else { return false }
            return ["Title", "Description", "Help", "Value", "Identifier"].contains {
                value(node, $0) as? String == "Working"
            }
        } != nil
    }

    func idle() -> Bool {
        guard let stop = item("Stop Skydive"), value(stop, "Enabled") as? Bool == false else {
            return false
        }
        return !working()
    }

    func prepare() throws -> AX {
        guard idle() else { throw Problem("Skydive is busy or its state is unknown. Nothing was sent.") }
        var input = composer()
        if input == nil {
            guard let show = item("Show Composer"),
                  AXUIElementPerformAction(show, kAXPressAction as CFString) == .success,
                  waitUntil(now() + 4, { input = composer(); return input != nil }) else {
                throw Problem("Open Skydive's composer. Nothing was sent.")
            }
        }
        guard let field = input, value(field, "Value") as? String == "" else {
            throw Problem("The Skydive composer has a draft or is unreadable. It was left untouched.")
        }
        if value(field, "Focused") as? Bool != true {
            AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        }
        guard waitUntil(now() + 1, { value(field, "Focused") as? Bool == true }),
              value(field, "Value") as? String == "", idle() else {
            throw Problem("Skydive is no longer ready for input. Nothing was sent.")
        }
        return field
    }

    func type(_ text: String, into field: AX) throws {
        // Target only Skydive. Never use the clipboard, a shell, or global keystrokes.
        let units = Array(text.utf16)
        var offset = 0
        while offset < units.count {
            var end = min(offset + 16, units.count)
            if end < units.count && (0xD800...0xDBFF).contains(units[end - 1]) { end -= 1 }
            let chunk = Array(units[offset..<end])
            guard value(field, "Focused") as? Bool == true,
                  let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else {
                throw Problem("Input was interrupted. Check Skydive's draft before continuing.")
            }
            down.flags = []
            up.flags = []
            down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            down.postToPid(pid)
            up.postToPid(pid)
            offset = end
            if offset < units.count { usleep(12000) }
        }
    }

    func start(_ text: String) throws {
        let field = try prepare()
        try type(text, into: field)
        guard waitUntil(now() + 1.2, { value(field, "Value") as? String == text }),
              idle(), value(field, "Focused") as? Bool == true,
              value(field, "Value") as? String == text,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: false) else {
            throw Problem("Skydive input could not be verified. Return was not pressed. Check the draft.")
        }
        down.flags = []
        up.flags = []
        down.postToPid(pid)
        up.postToPid(pid)
        guard waitUntil(now() + 4, working) else { throw Problem(uncertain) }
    }
}

struct MacDesktop: Driver {
    func status() throws -> Outcome {
        let session = try Session()
        let capture = CGPreflightScreenCaptureAccess() ? "available" : "unavailable"
        guard session.idle() else {
            throw Problem("Skydive is working, active, or unavailable. Window capture is \(capture).")
        }
        if let field = session.composer(), value(field, "Value") as? String != "" {
            throw Problem("Skydive has an existing draft or an unreadable composer. Leave it intact.")
        }
        return Outcome(message: "Skydive is idle. Window capture is \(capture).")
    }

    func submit(_ request: TaskRequest) throws -> Outcome {
        // One sender across all local chats. The OS releases this lock on exit.
        let dir = try privateDirectory()
        let fd = open(dir.appendingPathComponent("session.lock").path,
                      O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Problem("Cannot open the local Skydive session lock.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            throw Problem("Another chat is using Skydive. Nothing was sent.")
        }
        if request.bundle != nil && !CGPreflightScreenCaptureAccess() {
            throw Problem("Allow Screen Recording for this host to return a window. Nothing was sent.")
        }
        let session = try Session(launchIfNeeded: true)
        try session.start(request.task)
        guard let target = request.bundle else {
            return Outcome(message: "Skydive started the task. Completion has not been verified.")
        }
        let deadline = now() + 42
        // Wait for sustained idle to avoid taking a frame between actions.
        guard waitUntil(deadline, {
            guard session.idle() else { return false }
            Thread.sleep(forTimeInterval: 0.2)
            return session.idle()
        }) else {
            throw Problem("Skydive started and may still be working. No result was captured. Do not resend.")
        }
        do {
            let png = try captureWindow(target, in: dir)
            guard session.idle() else { throw Problem(uncertain) }
            return Outcome(message: "Skydive returned to idle. Inspect the visible \(target) window to verify the result.",
                           image: png)
        } catch {
            throw Problem("Skydive started, but the \(target) window could not be verified. Do not repeat the action automatically.")
        }
    }
}

private func privateDirectory() throws -> URL {
    let fm = FileManager.default
    let dir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/io.github.21ar.skydive")
    try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let info = try fm.attributesOfItem(atPath: dir.path)
    guard info[.type] as? FileAttributeType == .typeDirectory,
          info[.ownerAccountID] as? UInt32 == getuid(), info[.posixPermissions] as? Int == 0o700 else {
        throw Problem("Skydive needs its own private cache directory with mode 0700.")
    }
    return dir
}

private func captureWindow(_ target: String, in directory: URL) throws -> Data {
    let pids = Set(running(target).map { $0.processIdentifier })
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    guard let window = windows.first(where: {
        pids.contains($0["kCGWindowOwnerPID"] as? Int32 ?? -1) && $0["kCGWindowLayer"] as? Int == 0
    }), let number = window["kCGWindowNumber"] as? Int, number > 0 else { throw Problem(uncertain) }

    let file = directory.appendingPathComponent(UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: file) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-x", "-o", "-l\(number)", file.path]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0,
          let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { throw Problem(uncertain) }
    let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                   kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw Problem(uncertain) }
    return data
}
