import Foundation

// MARK: - What the tap is doing, as opposed to what the plan says

extension BottomDockGuard {

    /// What the event tap is actually doing, as the app observed it after the
    /// last `apply` (#105, #61).
    ///
    /// `Decision` is the geometry plan; this is the other half. The caption used
    /// to be computed from the plan alone, so a tap that failed to create, or one
    /// macOS had disabled, still read "Active — holding". The app target has no
    /// test coverage, so the state is a Core value the app *reports into* and a
    /// test can supply directly.
    public enum TapState: Equatable, Sendable {
        /// No tap exists and none has failed: nothing is armed (yet).
        case released
        /// A tap exists. `filtering` is `CGEvent.tapIsEnabled` — whether macOS
        /// currently has it filtering, which is not the same as it existing.
        case armed(filtering: Bool)
        /// Arming was attempted and could not complete (no Accessibility grant
        /// at that moment, or `CGEventTapCreate` returned nil). Retried on the
        /// next reconcile.
        case couldNotArm
        /// The guard switched itself off after `TimeoutWindow.limit` system
        /// timeouts within `TimeoutWindow.window` seconds (#61). Latched until
        /// the decision goes idle (toggle off, app off, ...), so it does not
        /// re-arm on the next poll tick.
        case stoppedAfterTimeouts

        /// True only when the guard is really holding the pointer.
        public var isHolding: Bool {
            if case .armed(filtering: true) = self { return true }
            return false
        }
    }

    /// Sliding-window bound on how often the tap is re-enabled after macOS
    /// disables it for being slow (#61).
    ///
    /// The tap is head-inserted on the session, so each disable/re-enable cycle
    /// is a pointer stall for every app. Re-arming forever turns one slow
    /// callback into a permanent session-wide degradation while the UI says
    /// "Active". After `limit` timeouts inside `window` seconds the guard stops
    /// and says so instead.
    public struct TimeoutWindow: Equatable, Sendable {
        public static let limit = 5
        public static let window: TimeInterval = 60

        public enum Verdict: Equatable, Sendable {
            case reenable
            case stop
        }

        private var stamps: [Date] = []

        public init() {}

        /// Records one `tapDisabledByTimeout` and says what to do about it.
        /// Timestamps older than `window` seconds are discarded first, so
        /// scattered timeouts over a long session never accumulate to a stop.
        public mutating func recordTimeout(at now: Date) -> Verdict {
            stamps.removeAll { now.timeIntervalSince($0) >= Self.window }
            stamps.append(now)
            return stamps.count >= Self.limit ? .stop : .reenable
        }

        public mutating func reset() { stamps.removeAll() }
    }

    // MARK: Lifecycle log lines (#87)

    /// The tap's fixed lifecycle lines, here rather than in the app target so a
    /// test pins them. They are the support-facing stream (`--diagnostics`
    /// cannot see a live tap, #77/#78), and the first one is what distinguishes
    /// "the grant went stale" from "the tap never ran".
    public enum Lifecycle {
        public static let notStartingNoAccessibility =
            "Bottom-Dock guard: not starting, Accessibility not granted"
        public static let createFailed =
            "Bottom-Dock guard: CGEventTapCreate returned nil; guard inactive"
        public static let released = "Bottom-Dock guard: released"

        public static func reenabled(after reason: String) -> String {
            "Bottom-Dock guard: tap re-enabled after \(reason)"
        }

        public static func stoppedAfterTimeouts(clamps: Int, reenables: Int) -> String {
            "Bottom-Dock guard: stopped after \(TimeoutWindow.limit) timeouts within "
                + "\(Int(TimeoutWindow.window))s (\(clamps) clamp(s), \(reenables) re-enable(s)); "
                + "will not re-arm until the guard is turned off and on"
        }
    }
}
