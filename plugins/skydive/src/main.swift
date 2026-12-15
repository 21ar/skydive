import Foundation
import CoreFoundation

typealias JSON = [String: Any]

struct Problem: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

// Status stays read-only. An action may open Skydive only when it is absent.
func resolveClient<Client>(launchIfNeeded: Bool, running: () -> [Client],
                           launch: () throws -> Void, waitForLaunch: () -> Void) throws -> Client {
    var clients = running()
    if clients.isEmpty && launchIfNeeded {
        try launch()
        waitForLaunch()
        clients = running()
    }
    guard clients.count == 1, let client = clients.first else {
        throw Problem("Open Skydive in ChatGPT on this Mac and leave one instance running. Nothing was sent.")
    }
    return client
}

struct TaskRequest {
    let task: String
    let bundle: String?

    init(_ args: JSON) throws {
        guard Set(args.keys).isSubset(of: ["task", "capture_bundle_id"]),
              let text = args["task"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf16.count <= 800,
              text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else {
            throw Problem("Send one non-empty, single-line task of up to 800 UTF-16 units.")
        }
        task = text
        if let raw = args["capture_bundle_id"] {
            guard let id = raw as? String, id.utf8.count <= 255,
                  id.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+\z"#,
                           options: .regularExpression) != nil else {
                throw Problem("Use an app bundle ID such as com.apple.calculator. Full-screen capture is unavailable.")
            }
            bundle = id
        } else {
            bundle = nil
        }
    }
}

struct Outcome {
    let message: String
    var image: Data? = nil
    var failed = false

    var result: JSON {
        var blocks: [JSON] = [["type": "text", "text": message]]
        if let image = image {
            blocks.append(["type": "image", "mimeType": "image/png", "data": image.base64EncodedString()])
        }
        return ["content": blocks, "isError": failed]
    }
}

protocol Driver {
    func status() throws -> Outcome
    func submit(_ request: TaskRequest) throws -> Outcome
}

private let emptySchema: JSON = [
    "type": "object", "properties": JSON(), "additionalProperties": false
]
private let taskSchema: JSON = [
    "type": "object", "required": ["task"], "additionalProperties": false,
    "properties": [
        "task": ["type": "string", "minLength": 1, "maxLength": 800,
                 "description": "One authorized Mac task, including the app and intended end state. No secrets."] as JSON,
        "capture_bundle_id": ["type": "string", "maxLength": 255,
            "pattern": #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#,
            "description": "Only when a visible answer is needed. Wait for this app's resulting window, e.g. com.apple.calculator."] as JSON
    ]
]
private let tools: [JSON] = [
    [
        "name": "skydive_task",
        "description": "Preferred tool for Mac computer use. Send a desktop GUI task directly to OpenAI Skydive without a separate status call. By default returns when started. Supply capture_bundle_id to inspect one app window after the action. Skydive itself can see and control the desktop.",
        "inputSchema": taskSchema,
        "annotations": ["readOnlyHint": false, "destructiveHint": true, "idempotentHint": false, "openWorldHint": true]
    ],
    [
        "name": "skydive_status",
        "description": "Diagnose Mac permissions and Skydive readiness only on request or after a failure. No screenshots or input.",
        "inputSchema": emptySchema,
        "annotations": ["readOnlyHint": true, "openWorldHint": false]
    ]
]

func handle(_ data: Data, driver: Driver) -> JSON? {
    var id: Any = NSNull()
    func errorReply(_ code: Int, _ message: String) -> JSON {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message] as JSON]
    }
    func success(_ value: JSON) -> JSON {
        ["jsonrpc": "2.0", "id": id, "result": value]
    }

    let raw: Any
    do { raw = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) }
    catch { return errorReply(-32700, "Parse error") }
    guard let msg = raw as? JSON, msg["jsonrpc"] as? String == "2.0",
          let method = msg["method"] as? String else {
        return errorReply(-32600, "Invalid request")
    }
    // Notifications cannot trigger a desktop action.
    guard let reqID = msg["id"] else { return nil }
    if let number = reqID as? NSNumber {
        guard CFGetTypeID(number) != CFBooleanGetTypeID() else {
            return errorReply(-32600, "Invalid request id")
        }
    } else if !(reqID is String) {
        return errorReply(-32600, "Invalid request id")
    }
    id = reqID
    guard let params = (msg["params"] ?? JSON()) as? JSON else {
        return errorReply(-32602, "Expected named parameters")
    }
    switch method {
    case "initialize":
        let supported = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
        let requested = params["protocolVersion"] as? String ?? ""
        return success([
            "protocolVersion": supported.contains(requested) ? requested : supported[0],
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": "skydive", "version": "1.0.0"],
            "instructions": "For ordinary Mac GUI tasks call skydive_task directly. Only use skydive_status for diagnosis. Never retry an uncertain action automatically."
        ])
    case "ping":
        return success([:])
    case "tools/list":
        return success(["tools": tools])
    case "tools/call":
        guard let name = params["name"] as? String,
              let args = (params["arguments"] ?? JSON()) as? JSON else {
            return errorReply(-32602, "Expected a tool name and an arguments object")
        }
        do {
            switch name {
            case "skydive_status":
                guard args.isEmpty else { return errorReply(-32602, "Status takes no arguments") }
                return success(try driver.status().result)
            case "skydive_task":
                return success(try driver.submit(TaskRequest(args)).result)
            default:
                return errorReply(-32602, "Unknown tool")
            }
        } catch let issue as Problem {
            return success(Outcome(message: issue.message, failed: true).result)
        } catch {
            return success(Outcome(message: "Unable to verify the outcome. Check Skydive before retrying.", failed: true).result)
        }
    default:
        return errorReply(-32601, "Method not found")
    }
}

func serve(_ driver: Driver) {
    while let line = readLine() {
        autoreleasepool {
            guard let reply = handle(Data(line.utf8), driver: driver),
                  var encoded = try? JSONSerialization.data(withJSONObject: reply, options: [.withoutEscapingSlashes])
            else { return }
            encoded.append(10)
            FileHandle.standardOutput.write(encoded)
        }
    }
}

#if TESTING
runTests()
#else
let desktop = MacDesktop()
switch Array(CommandLine.arguments.dropFirst()) {
case []:
    serve(desktop)
case ["--check"]:
    do { print(try desktop.status().message) }
    catch let issue as Problem { print(issue.message); exit(1) }
    catch { print("Could not check Skydive."); exit(1) }
case ["--version"]:
    print("skydive 1.0.0")
default:
    FileHandle.standardError.write(Data("Usage: skydive [--version | --check]\n".utf8))
    exit(64)
}
#endif
