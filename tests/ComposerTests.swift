import Foundation

// Simulate the editable field and accessibility events. The input rules and
// submission sequence under test are the same ones used by the native driver.
private final class TestComposer: Composer {
    var visible = true
    var readable = true
    var text = ""
    var hasFocus = false
    var isBusy = false
    var canShow = true
    var canFocus = true
    var reportWorking = true
    var duringFocus: ((TestComposer) -> Void)?
    var afterChunk: ((TestComposer) -> Void)?
    var returned: [String] = []
    var writes: [String] = []
    var actions: [String] = []

    func idle() -> Bool { !isBusy }
    func working() -> Bool { reportWorking && isBusy }
    func composer() -> Int? { visible ? 1 : nil }
    func showComposer() -> Bool {
        actions.append("show")
        visible = canShow
        return visible
    }
    func contents(_ field: Int) -> String? { readable ? text : nil }
    func focused(_ field: Int) -> Bool { hasFocus }
    func focus(_ field: Int) {
        actions.append("focus")
        hasFocus = canFocus
        duringFocus?(self)
    }
    func postText(_ chunk: [UInt16]) throws {
        precondition(chunk.count <= 16)
        let next = String(decoding: chunk, as: UTF16.self)
        precondition(Array(next.utf16) == chunk)
        writes.append(next)
        actions.append("type")
        text += next
        afterChunk?(self)
    }
    func pressReturn() throws {
        actions.append("return")
        returned.append(text)
        text = ""
        isBusy = true
    }
    func wait(_ seconds: TimeInterval, until condition: () -> Bool) -> Bool { condition() }
}

private func mustStop(_ work: () throws -> Void) {
    do { try work(); fatalError("Expected the handoff to stop") }
    catch is Problem {}
    catch { fatalError("Unexpected error \(error)") }
}

func testComposer() {
    let request = "Open Calculator and leave the result visible."
    let standalone = TestComposer()
    try! standalone.checkIdle()
    precondition(standalone.actions.isEmpty)
    standalone.text = "My ordinary Skydive draft"
    mustStop { try standalone.checkIdle() }
    mustStop { try standalone.start(request) }
    precondition(standalone.text == "My ordinary Skydive draft" && standalone.actions.isEmpty)

    let hidden = TestComposer()
    hidden.visible = false
    hidden.text = "Hidden draft"
    mustStop { try hidden.start(request) }
    precondition(hidden.text == "Hidden draft" && hidden.actions == ["show"])

    let active = TestComposer()
    active.isBusy = true
    active.visible = false
    mustStop { try active.start(request) }
    precondition(active.actions.isEmpty)

    let unreadable = TestComposer()
    unreadable.readable = false
    mustStop { try unreadable.start(request) }
    precondition(unreadable.actions.isEmpty)

    let denied = TestComposer()
    denied.canFocus = false
    mustStop { try denied.start(request) }
    precondition(denied.actions == ["focus"])

    let newDraft = TestComposer()
    newDraft.duringFocus = { $0.text = "Typed by the user" }
    mustStop { try newDraft.start(request) }
    precondition(newDraft.text == "Typed by the user" && newDraft.actions == ["focus"])

    let takeover = TestComposer()
    takeover.afterChunk = { $0.text = "My own request" }
    mustStop { try takeover.start(request) }
    precondition(takeover.writes.count == 1 && takeover.text == "My own request" && takeover.returned.isEmpty)

    let lostFocus = TestComposer()
    lostFocus.afterChunk = { $0.hasFocus = false }
    mustStop { try lostFocus.start(request) }
    precondition(lostFocus.writes.count == 1 && lostFocus.returned.isEmpty)

    let busyBeforeReturn = TestComposer()
    busyBeforeReturn.afterChunk = { $0.isBusy = true }
    mustStop { try busyBeforeReturn.start("short") }
    precondition(busyBeforeReturn.returned.isEmpty)

    let noEcho = TestComposer()
    noEcho.afterChunk = { $0.text = "" }
    mustStop { try noEcho.start(request) }
    precondition(noEcho.writes.count == 1 && noEcho.returned.isEmpty)

    let ambiguous = TestComposer()
    ambiguous.reportWorking = false
    mustStop { try ambiguous.start(request) }
    precondition(ambiguous.returned == [request])

    let normal = TestComposer()
    normal.visible = false
    let unicode = String(repeating: "a", count: 15) + "🪂" + String(repeating: "é", count: 783)
    try! normal.start(unicode)
    precondition(normal.writes.joined() == unicode && normal.returned == [unicode])
    mustStop { try normal.start("Second simultaneous task") }
    precondition(normal.returned == [unicode])
    normal.isBusy = false
    normal.text = "An ordinary request after the handoff"
    let before = normal.actions
    mustStop { try normal.start(request) }
    precondition(normal.actions == before && normal.text == "An ordinary request after the handoff")
    normal.text = ""
    try! normal.start(request)
    precondition(normal.returned == [unicode, request])
    print("Composer tests passed for busy sessions, drafts, manual takeover, loss of focus, Unicode, uncertain submissions and reuse.")
}

// Enabled only in the test executable. Drive real stdio and the handoff logic
// with an in-memory composer while the verifier waits for a matching event.
struct SimulatedDesktop: Driver {
    func status() throws -> Outcome {
        try TestComposer().checkIdle()
        return Outcome(message: "Skydive is idle.")
    }

    func submit(_ request: TaskRequest) throws -> Outcome {
        let composer = TestComposer()
        try composer.start(request.task)
        guard let file = ProcessInfo.processInfo.environment["SKYDIVE_TEST_RECEIPT"],
              !FileManager.default.fileExists(atPath: file),
              composer.returned == [request.task], request.bundle == nil else {
            throw Problem("Duplicate or invalid simulated handoff.")
        }
        try request.task.write(toFile: file, atomically: true, encoding: .utf8)
        return Outcome(message: "Skydive started the simulated task.")
    }
}
