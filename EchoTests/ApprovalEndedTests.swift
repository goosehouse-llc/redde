import Foundation
import Testing
@testable import Echo

/// An approval that timed out or was said no to, said under the reply in Hermes's own words
/// (GitHub issue 89, point 3).
struct ApprovalEndedTests {
    private func tool(_ name: String, _ output: String?) -> ToolActivity {
        ToolActivity(name: name, preview: nil, status: .completed, output: output)
    }

    /// Hermes 0.23.2's terminal answer when nobody answered in time (`terminal_tool`, `_error_json`).
    private let timedOut = #"{"output": "", "exit_code": -1, "error": "BLOCKED: Command timed out waiting for approval.", "status": "blocked", "user_summary": "No answer within 5 minutes — the command did not run."}"#

    @Test func aStoredAnswerSaysWhyTheCommandDidNotRun() {
        #expect(ApprovalEnded.summary(timedOut) == "No answer within 5 minutes — the command did not run.")
        let denied = #"{"approved": false, "message": "BLOCKED: User denied.", "outcome": "denied", "user_consent": false, "user_summary": "You denied this command — it did not run."}"#
        #expect(ApprovalEnded.summary(denied) == "You denied this command — it did not run.")
    }

    @Test func aLiveAnswerShownAsFieldsSaysItToo() {
        // The Dashboard's live `tool.complete` result, as `ToolActivity.detail` lays an object out.
        let live = ToolActivity.detail(try? JSONValue.parse(Data(timedOut.utf8)))
        #expect(live.flatMap(ApprovalEnded.summary) == "No answer within 5 minutes — the command did not run.")
        // Cut short (the Hermes API's preview): what's there of it.
        let cut = #"{"output": "", "status": "blocked", "user_summary": "No answer within 2 hours — the command did not run.", "err"#
        #expect(ApprovalEnded.summary(cut) == "No answer within 2 hours — the command did not run.")
    }

    @Test func nothingIsSaidOfACommandThatRanOrOfOtherAnswers() {
        #expect(ApprovalEnded.summary(#"{"output": "done", "exit_code": 0}"#) == nil)
        #expect(ApprovalEnded.summary(#"{"approved": true, "user_summary": "Approved once."}"#) == nil)
        #expect(ApprovalEnded.summary(#"{"status": "blocked", "user_summary": "  "}"#) == nil)
        #expect(ApprovalEnded.summary("plain text that mentions user_summary") == nil)
    }

    @Test func eachSentenceOnceInTheOrderTheyCame() {
        let tools = [tool("terminal", timedOut), tool("web_search", #"{"results": []}"#), tool("terminal", timedOut),
                     tool("execute_code", #"{"status": "blocked", "user_summary": "You denied this script — it did not run."}"#),
                     tool("terminal", nil)]
        #expect(ApprovalEnded.lines(tools) == ["No answer within 5 minutes — the command did not run.",
                                               "You denied this script — it did not run."])
        #expect(ApprovalEnded.lines([]) == [])
    }
}
