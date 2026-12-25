import Foundation

/// The fields `dockkeeper status` reports, in one place so the CLI and the
/// `DockKeeperStatusIntent` cannot drift — a claim that now holds because both
/// go through `live(settings:now:)` rather than re-spelling the construction,
/// and because no field may be silently omitted (see `init`).
///
/// Pure and `Sendable`, and that includes the clock: `reportedAt` is a stored
/// input, so every rendering on one value reads the same "now" and `==` still
/// implies identical output. `live(settings:now:)` is the only place that
/// touches the real clock, the same way it is the only place that touches
/// `Settings` and `CoreDock`.
public struct StatusSummary: Equatable, Sendable {
    public let isEnabled: Bool
    public let lockEdge: DockOrientation
    /// The Dock's current edge, or `nil` when macOS reports an unknown value.
    public let currentEdge: DockOrientation?
    /// Human-readable name of the active edge mechanism (primary or fallback).
    public let mechanism: String
    public let coreDockAvailable: Bool

    /// The durable pause record, or `nil` when corrections are not paused
    /// (DK-FR-009, ADR-014). Distinct from `isEnabled`: a paused instance is
    /// still enabled and still configured, it is simply not correcting — which
    /// is why reporting only `Enabled: yes` was actively misleading (#36).
    public let pauseRecord: PauseRecord?

    /// When this snapshot was taken — the "now" every pause deadline is read
    /// against.
    ///
    /// It is a stored input rather than a `Date()` read inside the accessors
    /// because the type's contract is that it is pure: `live(settings:now:)` is
    /// the one place allowed to touch the real clock, exactly as it is the one
    /// place allowed to touch `Settings` and `CoreDock`. A hidden clock read
    /// would also make `cliText` and `voiceLine` two *different* nows on the
    /// same value, which is the bug `Diagnostics.pauseStatus()` already avoids
    /// by taking one reading for both quantities.
    ///
    /// The consequence, stated because it is surprising: `Equatable` gets
    /// stricter. Two summaries of an identical state taken a millisecond apart
    /// now compare unequal. That is the safe direction — `==` again implies
    /// identical rendered output, which it would *not* if the clock were read
    /// per-accessor — but a test comparing whole summaries must supply the same
    /// `reportedAt` to both.
    public let reportedAt: Date

    public init(
        isEnabled: Bool,
        lockEdge: DockOrientation,
        currentEdge: DockOrientation?,
        mechanism: String,
        coreDockAvailable: Bool,
        // Deliberately **not** defaulted. It was, for source compatibility, and
        // that default silently kept a stale hand-rolled copy in
        // `AppState.statusSummary()` compiling — so the Shortcuts/Siri intent
        // went on reporting "enabled" while paused. A required argument turns
        // that class of miss into a build error instead of a wrong answer.
        pauseRecord: PauseRecord?,
        // Not defaulted either, for the same reason and with a sharper edge: a
        // `= Date()` here would put an ambient clock read back into every call
        // site that forgot it, which is precisely the hidden-clock property the
        // stored value exists to remove.
        reportedAt: Date
    ) {
        self.isEnabled = isEnabled
        self.lockEdge = lockEdge
        self.currentEdge = currentEdge
        self.mechanism = mechanism
        self.coreDockAvailable = coreDockAvailable
        self.pauseRecord = pauseRecord
        self.reportedAt = reportedAt
    }

    /// Snapshot the live state from the shared engine surface. Works without the
    /// menu-bar app running — it reads the same `Settings`/`DockController`/
    /// `CoreDock` the CLI does.
    public static func live(settings: Settings = .shared, now: Date = Date()) -> StatusSummary {
        let controller = DockController(settings: settings)
        return StatusSummary(
            isEnabled: settings.isEnabled,
            lockEdge: settings.lockEdge,
            currentEdge: controller.currentOrientation(),
            mechanism: controller.activeMechanismName,
            coreDockAvailable: CoreDock.isAvailable,
            pauseRecord: settings.pauseRecord,
            reportedAt: now
        )
    }

    /// The exact lines `dockkeeper status` prints, in order.
    public var cliLines: [String] {
        [
            "Enabled:    \(isEnabled ? "yes" : "no")",
            "Lock edge:  \(lockEdge.displayName)",
            "Dock is on: \(currentEdge?.displayName ?? "unknown")",
            "Paused:     \(pauseLine)",
            "CoreDock:   \(coreDockAvailable ? "available" : "unavailable (using defaults fallback)")",
        ]
    }

    /// What the pause record says once read against `reportedAt`. The
    /// classification is shared with `--diagnostics` through `PauseReading`
    /// (#70); each surface renders it in its own idiom.
    private var pauseReading: PauseReading {
        PauseReading.classify(pauseRecord, now: reportedAt)
    }

    /// A deadline the reader cannot misdate (same-day rule in Core, shared with
    /// the menu, #71).
    private func deadlineText(_ until: Date) -> String {
        PauseReading.deadlineText(until, now: reportedAt)
    }

    /// Appended when a record is present alongside `Enabled: no`.
    ///
    /// The pair is reachable and durable: an untrappable exit leaves the record
    /// (ADR-014), and `dockkeeper unlock` then writes `isEnabled` from a
    /// separate process without touching it, so nothing reconciles the two
    /// until the app next launches. The record is **qualified, never
    /// suppressed** — dropping it would destroy the evidence #36 exists to
    /// preserve, and both lines are individually true. What was wrong was the
    /// report contradicting itself.
    private var disabledQualifier: String {
        isEnabled ? "" : "; DockKeeper is disabled"
    }

    /// The `Paused:` value, printed whether or not a pause is in force — the
    /// point of #36 is that the two cases be *distinguishable*, which a line
    /// that vanishes when unpaused does not achieve in a pasted support report.
    ///
    /// A wall-clock deadline is fine here: unlike `--diagnostics`, `status` is
    /// read by the user at their own machine, and a wall clock is what the menu
    /// shows them (`AppState.pausedStatusText`, which uses the same Core
    /// same-day rule since #71).
    ///
    /// Every branch keeps the `yes (` prefix, so the line stays greppable and
    /// the existing substring assertions keep meaning what they meant.
    var pauseLine: String {
        guard let detail = pauseDetail else { return "no" }
        return "yes (\(detail)\(disabledQualifier))"
    }

    /// The parenthetical after `yes`, or `nil` when there is no record.
    private var pauseDetail: String? {
        switch pauseReading {
        case .notPaused:
            return nil
        case .untimed:
            return "until resumed — no timer"
        case .timed(let until):
            return "until \(deadlineText(until))"
        case .overdue(let until):
            // "auto-resume overdue", not "stale record". The deadline having
            // passed is a fact this process can establish from the record
            // alone; that the record is stale is a liveness claim it cannot
            // make (ADR-014: `status` reports configured state, not liveness).
            return "auto-resume overdue since \(deadlineText(until))"
        case .unreadableDeadline:
            return "deadline unreadable — record may be corrupt"
        }
    }

    /// The CLI `status` block as a single string.
    public var cliText: String { cliLines.joined(separator: "\n") }

    /// A one-line, voice-friendly summary for Siri / Shortcuts results.
    public var voiceLine: String {
        let state = isEnabled
            ? "enabled, locking the Dock to the \(lockEdge.displayName.lowercased())"
            : "disabled"
        let current = currentEdge.map { " The Dock is on the \($0.displayName.lowercased())." } ?? ""
        // Pause leads, and suppresses the mechanism tail: asked out loud whether
        // DockKeeper is on, "enabled" alone is the wrong answer while it is
        // deliberately not correcting anything (#36).
        //
        // Gated on `isEnabled` since #47. The pause branch used to return before
        // `state` was ever read, so a record left by an untrappable exit and a
        // later `dockkeeper unlock` made Siri answer "DockKeeper is paused" for
        // an install that is simply off. #36's rule is untouched: it forbids
        // "enabled" standing alone *while paused*, and a disabled install never
        // says "enabled" — "disabled" is itself an honest "not correcting
        // anything", and a more actionable one than inviting the user to resume
        // a pause that no longer governs.
        if isEnabled {
            switch pauseReading {
            case .notPaused:
                break
            case .untimed:
                return "DockKeeper is paused, so it is not correcting the Dock right now.\(current)"
            case .timed(let until):
                return "DockKeeper is paused until \(deadlineText(until)), "
                    + "so it is not correcting the Dock right now.\(current)"
            case .overdue(let until):
                // Must not fall through to the enabled line: a record is
                // present, and answering "DockKeeper is enabled" out loud would
                // be the #36 defect again. Says the deadline passed, not that
                // the app died — see `PauseReading.overdue`.
                return "DockKeeper is paused, and its auto-resume deadline of "
                    + "\(deadlineText(until)) has already passed.\(current)"
            case .unreadableDeadline:
                // Distinct from the untimed line on purpose. Folding the two
                // together would speak an unreadable record as a plain live
                // pause, asserting a deadline nothing could read.
                return "DockKeeper is paused, but its auto-resume deadline is unreadable.\(current)"
            }
        }
        return "DockKeeper is \(state).\(current) Mechanism: \(mechanism)."
    }
}
