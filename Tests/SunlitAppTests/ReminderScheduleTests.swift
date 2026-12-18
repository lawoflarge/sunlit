import XCTest
import UserNotifications
@testable import Sunlit

@MainActor
private final class FakeReminderCenter: ReminderCenter {
    enum Failure: Error { case rejected }

    var pending: [UNNotificationRequest] = []
    var attempted: [String] = []
    var rejected: Set<String> = []
    var onRead: (() -> Void)?
    var onAdd: (() -> Void)?

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        let snapshot = pending
        let callback = onRead
        onRead = nil
        callback?()
        await Task.yield()
        return snapshot
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        pending.removeAll { identifiers.contains($0.identifier) }
    }

    func add(_ request: UNNotificationRequest) async throws {
        attempted.append(request.identifier)
        let callback = onAdd
        onAdd = nil
        callback?()
        // The system can still accept an in-flight write after cancellation.
        await Task.yield()
        if rejected.contains(request.identifier) { throw Failure.rejected }
        pending.append(request)
    }
}

final class ReminderScheduleTests: XCTestCase {
    private static func event(_ name: String) -> UNNotificationRequest {
        UNNotificationRequest(identifier: "sunlit.event." + name,
                              content: UNMutableNotificationContent(), trigger: nil)
    }

    @MainActor
    func testTurningOffDuringPreparationOnlyRemovesEventReminders() async throws {
        let center = FakeReminderCenter()
        let other = UNNotificationRequest(identifier: "other", content: UNMutableNotificationContent(), trigger: nil)
        center.pending = [Self.event("old"), other]
        let schedule = ReminderSchedule(center: center)
        var replacement: Task<Void, Never>?
        await schedule.replace {
            replacement = schedule.replace { [] }
            await Task.yield()
            return [Self.event("late")]
        }.value
        let final = try XCTUnwrap(replacement)
        await final.value
        XCTAssertTrue(center.attempted.isEmpty)
        XCTAssertEqual(center.pending.map(\.identifier), ["other"])
        XCTAssertEqual(schedule.count, 0)
    }

    @MainActor
    func testAStaleReadCannotEraseReminders() async {
        let center = FakeReminderCenter()
        center.pending = [Self.event("existing")]
        let schedule = ReminderSchedule(center: center)
        var run: Task<Void, Never>?
        center.onRead = { run?.cancel() }
        run = schedule.replace { [Self.event("canceled")] }
        await run?.value
        XCTAssertTrue(center.attempted.isEmpty)
        XCTAssertEqual(center.pending.map(\.identifier), ["sunlit.event.existing"])
        XCTAssertNil(schedule.count)
    }

    @MainActor
    func testLateAddCannotUndoAnOffSwitch() async throws {
        let center = FakeReminderCenter()
        let schedule = ReminderSchedule(center: center)
        var replacement: Task<Void, Never>?
        center.onAdd = { replacement = schedule.replace { [] } }
        await schedule.replace { [Self.event("first"), Self.event("second")] }.value
        let final = try XCTUnwrap(replacement)
        await final.value
        XCTAssertEqual(center.attempted, ["sunlit.event.first"])
        XCTAssertTrue(center.pending.isEmpty)
        XCTAssertEqual(schedule.count, 0)
    }

    @MainActor
    func testOnlyLatestSelectionCommitsAndCountsAcceptedRequests() async throws {
        let center = FakeReminderCenter()
        center.rejected = ["sunlit.event.rejected"]
        let schedule = ReminderSchedule(center: center)
        var replacement: Task<Void, Never>?
        center.onAdd = {
            schedule.replace { [Self.event("superseded")] }
            replacement = schedule.replace { [Self.event("rejected"), Self.event("last")] }
        }
        await schedule.replace { [Self.event("first")] }.value
        let final = try XCTUnwrap(replacement)
        await final.value
        XCTAssertEqual(center.attempted, ["sunlit.event.first", "sunlit.event.rejected", "sunlit.event.last"])
        XCTAssertEqual(center.pending.map(\.identifier), ["sunlit.event.last"])
        XCTAssertEqual(schedule.count, 1)
    }
}
