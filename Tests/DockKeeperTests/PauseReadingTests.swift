import Foundation
import Testing
@testable import DockKeeperCore

/// The shared pause-record classification (#70, ADR-014) and the same-day
/// deadline rule the menu and `status` both use (#71).
@Suite("PauseReading classification")
struct PauseReadingTests {

    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("No record is not paused")
    func notPaused() {
        #expect(PauseReading.classify(nil, now: now) == .notPaused)
    }

    @Test("A record with no deadline is untimed")
    func untimed() {
        let record = PauseRecord(pausedAt: now, pausedUntil: nil)
        #expect(PauseReading.classify(record, now: now) == .untimed)
    }

    @Test("A future deadline is timed")
    func timed() {
        let until = now.addingTimeInterval(600)
        let record = PauseRecord(pausedAt: now, pausedUntil: until)
        #expect(PauseReading.classify(record, now: now) == .timed(until: until))
    }

    @Test("A deadline within the next second is still timed, not overdue")
    func subSecondRemaining() {
        let until = now.addingTimeInterval(0.5)
        let record = PauseRecord(pausedAt: now, pausedUntil: until)
        #expect(PauseReading.classify(record, now: now) == .timed(until: until))
    }

    @Test("A deadline exactly now or in the past is overdue")
    func overdue() {
        let past = now.addingTimeInterval(-30)
        #expect(PauseReading.classify(PauseRecord(pausedAt: now, pausedUntil: past), now: now) == .overdue(until: past))
        #expect(PauseReading.classify(PauseRecord(pausedAt: now, pausedUntil: now), now: now) == .overdue(until: now))
    }

    // The bound is `DisplayDuration`'s 9.0e18 s (unchanged from the old
    // StatusSummary logic); 1e18 still classifies, so these stamps exceed it.
    @Test("An absurd deadline is unreadable rather than trapping")
    func unreadable() {
        let far = Date(timeIntervalSinceReferenceDate: 1e300)
        let record = PauseRecord(pausedAt: now, pausedUntil: far)
        #expect(PauseReading.classify(record, now: now) == .unreadableDeadline)
        let distantPast = Date(timeIntervalSinceReferenceDate: -1e300)
        #expect(PauseReading.classify(PauseRecord(pausedAt: now, pausedUntil: distantPast), now: now) == .unreadableDeadline)
    }

    @Test("pausedAt is never consulted")
    func pausedAtIgnored() {
        let until = now.addingTimeInterval(60)
        let record = PauseRecord(pausedAt: Date(timeIntervalSinceReferenceDate: 1e18), pausedUntil: until)
        #expect(PauseReading.classify(record, now: now) == .timed(until: until))
    }

    @Test("Same-day deadline is a bare time; a later-day deadline carries its date")
    func deadlineText() {
        let cal = Calendar.current
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: now)!
        let sameDay = cal.date(bySettingHour: 12, minute: 30, second: 0, of: noon)!
        let nextDay = cal.date(byAdding: .day, value: 1, to: sameDay)!

        let bare = PauseReading.deadlineText(sameDay, now: noon)
        #expect(bare == sameDay.formatted(date: .omitted, time: .shortened))

        let dated = PauseReading.deadlineText(nextDay, now: noon)
        #expect(dated == nextDay.formatted(date: .abbreviated, time: .shortened))
        #expect(dated != bare)
    }
}
