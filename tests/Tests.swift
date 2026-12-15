import Foundation

private final class Fake: Driver {
    var submissions: [TaskRequest] = []
    var checks = 0
    var fail = false

    func status() throws -> Outcome {
        checks += 1
        return Outcome(message: "idle")
    }

    func submit(_ request: TaskRequest) throws -> Outcome {
        submissions.append(request)
        if fail { throw Problem("Unconfirmed. Do not retry.") }
        return Outcome(message: "started", image: request.bundle == nil ? nil : Data([1, 2, 3]))
    }
}

func runTests() {
    if CommandLine.arguments.dropFirst().first == "--simulate-stdio" {
        serve(SimulatedDesktop())
        return
    }
    testComposer()
    var instances: [Int] = []
    var launches = 0
    var waits = 0
    func resolve(_ canLaunch: Bool) -> Int? {
        try? resolveClient(launchIfNeeded: canLaunch, running: { instances },
                           launch: { launches += 1 }, waitForLaunch: { waits += 1; instances = [7] })
    }
    precondition(resolve(false) == nil && launches == 0 && waits == 0)
    precondition(resolve(true) == 7 && launches == 1 && waits == 1)
    precondition(resolve(true) == 7 && launches == 1 && waits == 1)
    instances = [7, 8]
    precondition(resolve(true) == nil && launches == 1 && waits == 1)
    let driver = Fake()
    func call(_ method: String, _ params: JSON = [:], notify: Bool = false) -> JSON? {
        var input: JSON = ["jsonrpc": "2.0", "method": method, "params": params]
        if !notify { input["id"] = 7 }
        let data = try! JSONSerialization.data(withJSONObject: input)
        let reply = handle(data, driver: driver)
        if !notify {
            precondition(reply?["id"] as? Int == 7)
            precondition(JSONSerialization.isValidJSONObject(reply!))
        }
        return reply
    }

    func task(_ args: JSON) -> JSON {
        let params: JSON = ["name": "skydive_task", "arguments": args]
        return call("tools/call", params)!["result"] as! JSON
    }

    let initialization = call("initialize", ["protocolVersion": "2025-06-18"])!["result"] as! JSON
    precondition(initialization["protocolVersion"] as? String == "2025-06-18")
    precondition(call("notifications/initialized", notify: true) == nil)
    let catalog = call("tools/list")!["result"] as! JSON
    let names = (catalog["tools"] as! [JSON]).compactMap { $0["name"] as? String }
    precondition(names == ["skydive_task", "skydive_status"])
    precondition(call("ping")?["result"] != nil)
    precondition(call("bogus")?["error"] != nil)
    precondition(call("tools/call", ["name": "shell"])?["error"] != nil)
    precondition(call("tools/call", ["name": "skydive_task", "arguments": ["task": "noop"]], notify: true) == nil)
    precondition(handle(Data("invalid".utf8), driver: driver)?["error"] != nil)
    precondition(handle(Data(#"{"jsonrpc":"2.0","method":"tools/call","id":true}"#.utf8), driver: driver)?["error"] != nil)

    let invalid: [JSON] = [
        [:], ["task": 12], ["task": "   "], ["task": "a\nb"], ["task": "a\u{0}b"],
        ["task": "a\u{2028}b"], ["task": String(repeating: "🪂", count: 401)],
        ["task": "open", "unexpected": true], ["task": "open", "capture_bundle_id": "screen"],
        ["task": "open", "capture_bundle_id": "../../private"],
        ["task": "open", "capture_bundle_id": "com.example\n"],
        ["task": "open", "capture_bundle_id": NSNull()]
    ]
    for args in invalid { precondition(task(args)["isError"] as? Bool == true) }
    precondition(driver.submissions.isEmpty && driver.checks == 0)

    let literal = "Open Notes and type 'π', $HOME, and 🪂"
    let first = task(["task": literal])
    precondition((first["content"] as! [JSON]).count == 1)
    precondition(driver.submissions.count == 1 && driver.checks == 0)
    precondition(driver.submissions[0].task == literal && driver.submissions[0].bundle == nil)

    let second = task(["task": String(repeating: "🪂", count: 400), "capture_bundle_id": "com.apple.calculator"])
    let blocks = second["content"] as! [JSON]
    precondition(blocks.count == 2 && blocks[1]["data"] as? String == "AQID")
    precondition(driver.submissions.count == 2 && driver.checks == 0)
    precondition(driver.submissions[1].bundle == "com.apple.calculator")
    driver.fail = true
    precondition(task(["task": "once"])["isError"] as? Bool == true)
    precondition(driver.submissions.count == 3 && driver.checks == 0)
    precondition(call("tools/call", ["name": "skydive_status"])?["result"] != nil)
    precondition(driver.checks == 1)
    print("Protocol, direct dispatch, optional capture, input validation and no-retry tests passed.")
}
