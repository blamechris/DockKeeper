import Foundation

/// The `dockkeeper` CLI's argument table, parsed without side effects.
///
/// Lives in `DockKeeperCore` for the same reason `ControlCommand` does: the CLI's
/// `main.swift` is top-level code the test bundle cannot link, so a table that
/// stays there cannot be pinned by a test. Every token must be accounted for.
/// Extras after a complete command used to be discarded silently, so
/// `dockkeeper unlock --dry-run` did the real, destructive thing and exited 0 (#97).
public enum CLICommand: Equatable, Sendable {
    case lock(DockOrientation)
    case unlock
    case status
    case statusLive
    case help

    public enum ParseError: Error, Equatable, Sendable {
        /// No arguments at all.
        case noCommand
        case unknownCommand(String)
        /// `lock` without a valid, user-selectable edge as its first argument.
        case invalidEdge
        /// Tokens left over after a complete `lock` or `unlock`.
        case unexpectedArguments(command: String, extras: [String])
        /// Anything after `status` other than `--live`.
        case unknownStatusOption([String])
    }

    public static func parse(_ arguments: [String]) -> Result<CLICommand, ParseError> {
        guard let command = arguments.first else { return .failure(.noCommand) }
        let rest = Array(arguments.dropFirst())

        switch command {
        case "lock":
            guard
                let edgeArg = rest.first,
                let edge = DockOrientation(defaultsValue: edgeArg),
                DockOrientation.userSelectable.contains(edge)
            else { return .failure(.invalidEdge) }
            let extras = Array(rest.dropFirst())
            guard extras.isEmpty else {
                return .failure(.unexpectedArguments(command: "lock", extras: extras))
            }
            return .success(.lock(edge))

        case "unlock":
            guard rest.isEmpty else {
                return .failure(.unexpectedArguments(command: "unlock", extras: rest))
            }
            return .success(.unlock)

        case "status":
            switch rest {
            case []: return .success(.status)
            case ["--live"]: return .success(.statusLive)
            default: return .failure(.unknownStatusOption(rest))
            }

        case "-h", "--help", "help":
            return .success(.help)

        default:
            return .failure(.unknownCommand(command))
        }
    }
}
