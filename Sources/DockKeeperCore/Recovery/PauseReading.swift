import Foundation

/// What a `PauseRecord` means when read against a clock: classification only,
/// with no rendering (#70, ADR-014).
///
/// Shared by every surface that reports a pause so they cannot drift (#36 and
/// #47 were both that drift): `dockkeeper status` and the Shortcuts line print
/// a wall clock, `--diagnostics` prints relative ages and never a wall clock
/// (DK-PRIV-001 S2), and the menu prints a wall clock. Each keeps its own
/// strings; only the verdict is shared. `DisplayDuration.wholeSeconds` is the
/// precedent for sharing a safety property while the surfaces keep their
/// wording.
///
/// `pausedAt` is deliberately **not** consulted. Classifying on it would let an
/// absurd-but-decodable `pausedAt` swallow a perfectly good `pausedUntil`.
/// Record age is `--diagnostics`' job and it checks it itself.
public enum PauseReading: Equatable, Sendable {
    case notPaused
    /// No timer at all: nothing but an explicit resume ever ends it.
    case untimed
    case timed(until: Date)
    /// The deadline has passed. Says nothing about whether DockKeeper is
    /// alive: ADR-014 makes `status` report configured state, not liveness.
    case overdue(until: Date)
    /// The deadline is too far from `now` to read safely (see
    /// `DisplayDuration.wholeSeconds`); the record may be corrupt.
    case unreadableDeadline

    /// Pure: `now` is an input, never read here.
    public static func classify(_ record: PauseRecord?, now: Date) -> PauseReading {
        guard let record else { return .notPaused }
        guard let until = record.pausedUntil else { return .untimed }
        // `wholeSeconds` is the clamp: `pausedUntil` is decoded from a
        // user-writable defaults domain, and `Int(_: Double)` traps on
        // decodable-but-absurd stamps.
        let remaining = until.timeIntervalSince(now)
        guard DisplayDuration.wholeSeconds(remaining) != nil else { return .unreadableDeadline }
        // Compared as an interval, not as the truncated `Int`: truncation puts
        // every deadline in [now, now + 1s) at 0 and would call a pause with
        // most of a second left overdue.
        return remaining > 0 ? .timed(until: until) : .overdue(until: until)
    }

    /// A wall-clock deadline the reader cannot misdate: the bare short time
    /// when `until` is on `now`'s calendar day, the abbreviated date plus time
    /// otherwise. `date: .omitted` alone renders tomorrow 3:45 PM identically
    /// to today's. For surfaces allowed a wall clock only; never call this from
    /// `--diagnostics` (DK-PRIV-001 S2).
    ///
    /// Asked of `Calendar` and nothing else: a `< 86_400` shortcut is false on
    /// a 25-hour fall-back DST day.
    public static func deadlineText(_ until: Date, now: Date) -> String {
        Calendar.current.isDate(until, inSameDayAs: now)
            ? until.formatted(date: .omitted, time: .shortened)
            : until.formatted(date: .abbreviated, time: .shortened)
    }
}
