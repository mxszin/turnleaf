import Foundation

@MainActor final class Server {
    var lastTurn = Obj(), lastThread = Obj()
    var event: ((String, Obj) -> Void)?
    var ended: (() -> Void)?
    func start() async throws {}
    func all() async throws -> [Chat] { [] }
    func history(_ id: String, _ valid: () -> Bool = { true }) async throws -> [Msg] { [] }
    func call(_ m: String, _ params: Obj = [:]) async throws -> Obj {
        switch m {
        case "thread/resume": throw Failure("thread test-original already has an active writer")
        case "thread/fork":
            lastThread = params
            precondition(params.str("threadId") == "test-original")
            return ["thread": ["id": "test-branch", "cwd": base]]
        case "turn/start":
            lastTurn = params
            precondition(
                params.str("threadId") == "test-branch"
                    && params.array("input").first?.str("text") == "test draft")
            return ["turn": ["id": "test-turn"]]
        default: return [:]
        }
    }
}
