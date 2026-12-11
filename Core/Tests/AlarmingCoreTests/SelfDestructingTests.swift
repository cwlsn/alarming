import Foundation
import Synchronization
import Testing
@testable import AlarmingCore

private final class Client: AlarmClient {
    let state = Mutex<[UUID: RingState]>([:])
    func authorize() async throws -> Bool { true }
    func isDenied() -> Bool { false }
    func rings() throws -> [UUID: RingState] { state.withLock { $0 } }
    func schedule(_ request: RingRequest) async throws { state.withLock { $0[request.id] = .scheduled } }
    func stop(_ id: UUID) throws { state.withLock { $0[id] = nil } }
    func cancel(_ id: UUID) throws { state.withLock { $0[id] = nil } }
    func set(_ id: UUID, _ ring: RingState?) { state.withLock { $0[id] = ring } }
}

/// The moment the model sees as now, moved by the tests.
private final class TestClock: Sendable {
    private let value = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
    var now: Date { value.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { value.withLock { $0 += seconds } }
}

private let snoozing = SnoozePolicy(firstMinutes: 10, style: .subtract(minutes: 5))

@Suite struct SelfDestructingDefinitionTests {
    @Test func daysAndSelfDestructingExcludeEachOther() {
        var alarm = AlarmDefinition(hour: 7, minute: 0, days: RepeatDays.weekdays, isSelfDestructing: true)
        #expect(alarm.isSelfDestructing && alarm.days.isEmpty)
        alarm.days = [.monday]
        #expect(!alarm.isSelfDestructing)
        alarm.isSelfDestructing = true
        #expect(alarm.days.isEmpty)
    }

    @Test func neverSnoozesButKeepsTheChoice() {
        var alarm = AlarmDefinition(hour: 7, minute: 0, snooze: snoozing, isSelfDestructing: true)
        #expect(!alarm.effectiveSnooze.isEnabled)
        #expect(alarm.snooze == snoozing)
        let ring = RingRequest(id: alarm.id, alarm: alarm, step: 0, timing: .base)
        #expect(ring.nextSnooze == nil && ring.snoozesLeft == 0 && !ring.needsEndButton)
        alarm.isSelfDestructing = false
        #expect(alarm.effectiveSnooze == snoozing)
    }

    @Test func summaries() {
        #expect(AlarmDefinition(hour: 7, minute: 0, isSelfDestructing: true).repeatSummary() == "Self-destructing")
        #expect(AlarmDefinition(hour: 7, minute: 0).repeatSummary() == "No repeat")
    }

    @Test func oldFilesAndSnapshotsStillDecode() throws {
        let json = """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","hour":7,"minute":30,"days":[],"label":"Gym",
         "snooze":{"isEnabled":true,"firstMinutes":9,"style":{"constant":{}}},"isEnabled":true}
        """
        let alarm = try JSONDecoder().decode(AlarmDefinition.self, from: Data(json.utf8))
        #expect(alarm.hour == 7 && alarm.label == "Gym" && alarm.tone == nil)
        #expect(!alarm.isSelfDestructing && alarm.firesAt == nil)
    }

    /// Saved alarms and pending rings keep the key from before the rename.
    @Test func storedUnderItsOldName() throws {
        let alarm = AlarmDefinition(hour: 7, minute: 0, isSelfDestructing: true)
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(alarm)) as? [String: Any]
        #expect(object?["isOneTime"] as? Bool == true)
        #expect(try JSONDecoder().decode(AlarmDefinition.self, from: JSONEncoder().encode(alarm)).isSelfDestructing)
    }

    @Test func roundTrip() throws {
        var alarm = AlarmDefinition(hour: 6, minute: 0, label: "Nap", isSelfDestructing: true)
        alarm.firesAt = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(try JSONDecoder().decode(AlarmDefinition.self, from: JSONEncoder().encode(alarm)) == alarm)
    }

    @Test func snoozeIsRefused() async throws {
        let client = Client(), alarm = AlarmDefinition(hour: 7, minute: 0, snooze: snoozing, isSelfDestructing: true)
        client.set(alarm.id, .alerting)
        #expect(try await SnoozeCoordinator(client: client).snooze(currentID: alarm.id, alarm: alarm, step: 0) == .noSnoozeLeft)
        #expect(try client.rings() == [alarm.id: .alerting])
    }
}

@MainActor @Suite struct SelfDestructingModelTests {
    private let client = Client()
    private let clock = TestClock()
    private let url = URL.temporaryDirectory.appending(path: "alarming-\(UUID()).json")
    private func model() -> AlarmModel {
        let clock = clock
        return AlarmModel(client: client, file: AlarmFile(url: url), now: { clock.now })
    }

    @Test func savingRecordsWhenItRings() async throws {
        let model = model()
        let alarm = AlarmDefinition(hour: 7, minute: 0, isSelfDestructing: true)
        try await model.save(alarm)
        #expect(model.alarms[0].firesAt == alarm.nextOccurrence(after: clock.now))
        try await model.setEnabled(false, id: alarm.id)
        #expect(model.alarms[0].firesAt == nil)
        try await model.save(AlarmDefinition(hour: 8, minute: 0))
        #expect(model.alarms.allSatisfy { $0.isSelfDestructing || $0.firesAt == nil })
    }

    @Test func stoppingDeletesOnlySelfDestructingAlarms() async throws {
        let model = model()
        let selfDestructing = AlarmDefinition(hour: 7, minute: 0, isSelfDestructing: true)
        let noRepeat = AlarmDefinition(hour: 8, minute: 0)
        try await model.save(selfDestructing)
        try await model.save(noRepeat)
        for id in [selfDestructing.id, noRepeat.id] {
            client.set(id, nil)
            try await model.ringEnded(alarmID: id)
        }
        #expect(model.alarms.map(\.id) == [noRepeat.id])
        #expect(model.alarms[0].isEnabled == false)
        #expect(self.model().alarms.map(\.id) == [noRepeat.id])
    }

    @Test func stillScheduledIsKept() async throws {
        let model = model(), alarm = AlarmDefinition(hour: 7, minute: 0, isSelfDestructing: true)
        try await model.save(alarm)
        try await model.ringEnded(alarmID: alarm.id)
        #expect(model.alarms.map(\.id) == [alarm.id])
    }

    @Test func reconcileDeletesOnlyAfterItsTime() async throws {
        let model = model(), alarm = AlarmDefinition(hour: 7, minute: 0, isSelfDestructing: true)
        try await model.save(alarm)
        client.set(alarm.id, nil)
        clock.advance(try #require(model.alarms[0].firesAt).timeIntervalSince(clock.now))
        try await model.reconcile()
        #expect(model.alarms.isEmpty)
    }

    @Test func reconcileTurnsOffALostAlarm() async throws {
        let model = model(), alarm = AlarmDefinition(hour: 7, minute: 0, isSelfDestructing: true)
        try await model.save(alarm)
        client.set(alarm.id, nil)
        try await model.reconcile()
        #expect(model.alarms.count == 1)
        #expect(model.alarms[0].isEnabled == false && model.alarms[0].firesAt == nil)
        // Turned off, so passing its old time later deletes nothing.
        clock.advance(2 * 86_400)
        try await model.reconcile()
        #expect(model.alarms.count == 1)
    }
}
