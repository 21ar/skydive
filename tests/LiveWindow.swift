// A temporary, inert target for a supervised live check. It never sends input.
// On the manual leg, observe Skydive's Working indicator to reject a hand click.
import AppKit
import ApplicationServices
import Darwin

func report(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

func stop(_ line: String) -> Never {
    FileHandle.standardError.write(Data((line + "\n").utf8))
    exit(1)
}

func readAX(_ node: AXUIElement, _ key: String) -> AnyObject? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(node, key as CFString, &result)
    return result
}

func working(_ node: AXUIElement, depth: Int) -> Bool {
    if readAX(node, "AXRole") as? String == "AXUnknown" {
        let fields = ["AXTitle", "AXDescription", "AXHelp", "AXValue", "AXIdentifier"]
        if fields.contains(where: { readAX(node, $0) as? String == "Working" }) { return true }
    }
    guard depth > 0 else { return false }
    let children = readAX(node, "AXChildren") as? [AXUIElement] ?? []
    return children.contains { working($0, depth: depth - 1) }
}

final class CheckWindow: NSObject, NSWindowDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 260),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let client: NSRunningApplication
    let observer: AXUIElement
    let manual: Bool
    let code: String
    var lastWorking: TimeInterval = -.infinity

    init(client: NSRunningApplication, manual: Bool, code: String) {
        self.client = client
        self.observer = AXUIElementCreateApplication(client.processIdentifier)
        self.manual = manual
        self.code = code
        super.init()
        AXUIElementSetMessagingTimeout(observer, 0.3)
    }

    func observe() {
        if client.isTerminated { stop("Skydive closed or restarted during the check.") }
        guard manual else { return }
        let windows = readAX(observer, "AXWindows") as? [AXUIElement] ?? []
        if windows.contains(where: { working($0, depth: 9) }) {
            lastWorking = ProcessInfo.processInfo.systemUptime
        }
    }

    func show() {
        window.title = "Skydive Check"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let heading = NSTextField(labelWithString: manual ? "2 of 2 · Ordinary Skydive" : "1 of 2 · Plugin handoff")
        heading.font = .systemFont(ofSize: 22, weight: .semibold)
        heading.alignment = .center
        heading.frame = NSRect(x: 18, y: 197, width: 524, height: 34)
        let detail = NSTextField(wrappingLabelWithString: manual
            ? "Ask Skydive directly by voice or text.\n“Click Verify \(code) in Skydive Check once, then stop.”"
            : "The plugin will ask Skydive to click the button below.\nWait for Skydive and leave the window visible.")
        detail.font = .systemFont(ofSize: 16)
        detail.alignment = .center
        detail.frame = NSRect(x: 15, y: 114, width: 530, height: 66)
        let button = NSButton(title: "Verify \(code)", target: self, action: #selector(click))
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.frame = NSRect(x: 156, y: 58, width: 248, height: 51)
        let hint = NSTextField(labelWithString: "Do not click the button yourself. Close this window to cancel.")
        hint.alignment = .center
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 10, y: 18, width: 540, height: 24)
        for view in [heading, detail, button, hint] as [NSView] { window.contentView?.addSubview(view) }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in self?.observe() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            observe()
            report("READY \(client.processIdentifier)")
        }
    }

    @objc func click() {
        observe()
        if manual && ProcessInfo.processInfo.systemUptime - lastWorking > 1.5 {
            stop("A click arrived without recent Skydive activity. The manual check is inconclusive.")
        }
        report("CLICKED \(code)")
        exit(0)
    }

    func windowWillClose(_ notification: Notification) { stop("Check cancelled.") }
}

let args = Array(CommandLine.arguments.dropFirst())
guard args.count == 2, ["plugin", "manual"].contains(args[0]),
      args[1].range(of: #"^[0-9]{4}\z"#, options: .regularExpression) != nil else {
    stop("Run ./test-live.sh from the checkout.")
}
let app = NSApplication.shared
let clients = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.sky.dive")
guard clients.count == 1, let client = clients.first else { stop("Open one Skydive instance first.") }
guard AXIsProcessTrusted() else { stop("The check needs Accessibility permission in this host.") }
app.setActivationPolicy(.regular)
let check = CheckWindow(client: client, manual: args[0] == "manual", code: args[1])
check.show()
app.run()
