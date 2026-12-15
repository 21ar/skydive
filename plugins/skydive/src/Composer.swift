import Foundation

// Keep the handoff rules independent of Accessibility so they can be exercised
// without requesting Mac permissions or sending events to a real application.
protocol Composer {
    associatedtype Field
    func idle() -> Bool
    func working() -> Bool
    func composer() -> Field?
    func showComposer() -> Bool
    func contents(_ field: Field) -> String?
    func focused(_ field: Field) -> Bool
    func focus(_ field: Field)
    func postText(_ chunk: [UInt16]) throws
    func pressReturn() throws
    func wait(_ seconds: TimeInterval, until condition: () -> Bool) -> Bool
}

extension Composer {
    func checkIdle() throws {
        guard idle() else {
            throw Problem("Skydive is busy or its state is unknown. Nothing was sent.")
        }
        if let field = composer(), contents(field) != "" {
            throw Problem("Skydive has a draft or an unreadable composer. It was left untouched.")
        }
    }

    private func prepare() throws -> Field {
        try checkIdle()
        var input = composer()
        if input == nil {
            guard showComposer(),
                  wait(4, until: { input = composer(); return input != nil }) else {
                throw Problem("Open Skydive's composer. Nothing was sent.")
            }
        }
        guard let field = input, contents(field) == "" else {
            throw Problem("The Skydive composer has a draft or is unreadable. It was left untouched.")
        }
        if !focused(field) { focus(field) }
        guard wait(1, until: { focused(field) }), contents(field) == "", idle() else {
            throw Problem("Skydive is no longer ready for input. Nothing was sent.")
        }
        return field
    }

    func start(_ text: String) throws {
        let field = try prepare()
        let units = Array(text.utf16)
        var offset = 0
        var expected = ""
        // Check the prefix between events. If a person takes over, stop adding
        // characters immediately and never clear the field or press Return.
        while offset < units.count {
            var end = min(offset + 16, units.count)
            if end < units.count && (0xD800...0xDBFF).contains(units[end - 1]) { end -= 1 }
            let chunk = Array(units[offset..<end])
            guard focused(field), contents(field) == expected else { throw interruptedInput }
            try postText(chunk)
            let previous = expected
            expected += String(decoding: chunk, as: UTF16.self)
            guard wait(1.2, until: { !focused(field) || contents(field) != previous }),
                  focused(field), contents(field) == expected else { throw interruptedInput }
            offset = end
        }
        guard !text.isEmpty, idle(), focused(field), contents(field) == text else {
            throw interruptedInput
        }
        try pressReturn()
        guard wait(4, until: working) else {
            throw Problem("Submission is unconfirmed. Inspect Skydive before taking any further action. Do not resend automatically.")
        }
    }
}

private let interruptedInput = Problem("Skydive input changed or lost focus. Return was not pressed. Check the draft.")
