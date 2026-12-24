import Testing
@testable import DockKeeperCore

@Suite("CLICommand parse table (#97)")
struct CLICommandTests {

    @Test("Every valid form parses")
    func validForms() {
        #expect(CLICommand.parse(["lock", "bottom"]) == .success(.lock(.bottom)))
        #expect(CLICommand.parse(["lock", "left"]) == .success(.lock(.left)))
        #expect(CLICommand.parse(["lock", "right"]) == .success(.lock(.right)))
        #expect(CLICommand.parse(["unlock"]) == .success(.unlock))
        #expect(CLICommand.parse(["status"]) == .success(.status))
        #expect(CLICommand.parse(["status", "--live"]) == .success(.statusLive))
        for word in ["-h", "--help", "help"] {
            #expect(CLICommand.parse([word]) == .success(.help))
        }
    }

    @Test("Extras after lock are refused, not discarded")
    func lockExtras() {
        #expect(CLICommand.parse(["lock", "bottom", "--whatever"])
            == .failure(.unexpectedArguments(command: "lock", extras: ["--whatever"])))
        #expect(CLICommand.parse(["lock", "left", "a", "b"])
            == .failure(.unexpectedArguments(command: "lock", extras: ["a", "b"])))
    }

    @Test("A destructive command never runs on a plausible-looking flag")
    func unlockExtras() {
        #expect(CLICommand.parse(["unlock", "--dry-run"])
            == .failure(.unexpectedArguments(command: "unlock", extras: ["--dry-run"])))
    }

    @Test("status accounts for every token")
    func statusExtras() {
        #expect(CLICommand.parse(["status", "--liv"]) == .failure(.unknownStatusOption(["--liv"])))
        #expect(CLICommand.parse(["status", "--live", "x"])
            == .failure(.unknownStatusOption(["--live", "x"])))
    }

    @Test("Bad edges, no command and unknown commands are distinct failures")
    func failures() {
        #expect(CLICommand.parse([]) == .failure(.noCommand))
        #expect(CLICommand.parse(["lock"]) == .failure(.invalidEdge))
        #expect(CLICommand.parse(["lock", "top"]) == .failure(.invalidEdge))
        #expect(CLICommand.parse(["lock", "sideways"]) == .failure(.invalidEdge))
        #expect(CLICommand.parse(["lock", "top", "extra"]) == .failure(.invalidEdge))
        #expect(CLICommand.parse(["lock", "LEFT"]) == .success(.lock(.left)))
        #expect(CLICommand.parse(["frobnicate"]) == .failure(.unknownCommand("frobnicate")))
    }
}
