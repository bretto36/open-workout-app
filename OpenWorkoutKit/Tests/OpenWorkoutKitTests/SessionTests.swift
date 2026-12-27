import Foundation
import Testing
@testable import OpenWorkoutKit

@Suite struct SessionTests {
    func strength(targets: [String: StepTargets] = [:]) throws -> SessionDraft {
        SessionDraft(workout: try workoutFixture("strength-a"), targets: targets, now: start)
    }

    @Test func supersetsAlternateAndRestBetweenRoundsOnly() throws {
        let draft = try strength()
        #expect(draft.items.map(\.id) == [
            "0/squat-warmup/1/1", "0/squat-warmup/1/2", "1/squat-work/1/1", "1/squat-work/1/2", "1/squat-work/1/3",
            "2/press/1/1", "2/row/1/1", "2/press/2/1", "2/row/2/1", "2/press/3/1", "2/row/3/1",
        ])
        #expect(draft.items.map(\.restAfter) == [60, 60, 150, 150, 150, 0, 90, 0, 90, 0, 0])
    }

    @Test func targetsChangeTheSets() throws {
        let draft = try strength(targets: ["squat-work": StepTargets(sets: 2, restSeconds: 30)])
        #expect(draft.items.filter { $0.step == "squat-work" }.map(\.restAfter) == [30, 30])
    }

    @Test func doneStartsRestAndRestEnds() throws {
        var draft = try strength()
        draft.complete(SetResult(reps: 10, load: kg(16)), now: at(10))
        #expect(draft.isResting)
        #expect(draft.current?.set == 2)
        #expect(draft.timer?.remaining(at: at(30)) == 40)
        draft.extendRest(by: 15)
        draft.tick(now: at(84))
        #expect(draft.isResting)
        draft.tick(now: at(85))
        #expect(draft.timer == nil)
        #expect(draft.current?.set == 2, "a strength set waits for the person")
    }

    @Test func weightStartsAtLastSetThenTargetThenLastTime() throws {
        var draft = try strength(targets: ["squat-work": StepTargets(intensity: [Intensity(type: .load, value: 62.5, unit: .kg)])])
        let squat = try #require(draft.step("squat-work"))
        let press = try #require(draft.step("press"))
        #expect(draft.suggestedLoad(for: squat, lastUsed: kg(60)) == kg(62.5))
        #expect(draft.suggestedLoad(for: press, lastUsed: kg(20)) == kg(20))
        #expect(draft.suggestedLoad(for: press, lastUsed: nil) == nil)
        #expect(draft.loadBasis(for: press, lastUsed: nil) == .perImplement)

        draft.skipStep(now: start)
        draft.complete(SetResult(reps: 8, load: kg(65)), now: start)
        #expect(draft.suggestedLoad(for: squat, lastUsed: kg(60)) == kg(65))

        draft.swap("squat-work", to: "goblet-squat")
        #expect(draft.suggestedLoad(for: squat, lastUsed: kg(24)) == kg(24), "a target is only for the step's own exercise")
        draft.swap("squat-work", to: "leg-press")
        #expect(draft.exerciseID(for: squat) == "goblet-squat", "only alternatives in the workout are allowed")
        draft.swap("squat-work", to: "back-squat")
        #expect(!draft.isSwapped(squat))
    }

    @Test func skippingCorrectingAndAddingSets() throws {
        var draft = try strength()
        draft.skipStep(now: start)
        #expect(draft.current?.step == "squat-work")
        for reps in [8, 8, 7] { draft.complete(SetResult(reps: reps, load: kg(60)), now: start) }
        #expect(draft.current?.step == "press")

        draft.addSet(like: draft.items[4])
        #expect(draft.current?.id == "1/squat-work/1/4")
        #expect(draft.setCount(for: draft.current!) == 4)
        draft.complete(SetResult(reps: 0, load: kg(70)), now: start)
        #expect(draft.current?.step == "press")

        draft.correctSet(at: 2, to: SetResult(reps: 8, load: kg(60)))
        #expect(draft.sets.map(\.reps) == [8, 8, 8, 0])
        draft.correctSet(at: 2, to: SetResult(load: kg(60)))
        #expect(draft.sets[2].reps == 8, "a set needs a result")
        draft.removeSet(at: 3)
        #expect(draft.sets.count == 3)
        #expect(draft.current?.step == "press")
    }

    @Test func anEmptyResultIsNotLogged() throws {
        var draft = try strength()
        draft.complete(SetResult(load: kg(20)), now: start)
        draft.complete(SetResult(durationSeconds: 0), now: start)
        #expect(draft.sets.isEmpty)
        #expect(draft.current?.set == 1)
    }

    @Test func intervalsRunByThemselvesWhileLocked() throws {
        var draft = SessionDraft(workout: try workoutFixture("intervals-a"), now: start)
        #expect(draft.timer == nil, "the first item waits for Start")
        draft.startStep(now: start)

        let alerts = draft.upcomingAlerts(now: start)
        // Warm-up, four hard runs with four recoveries, and a cool-down.
        #expect(alerts.count == 10)
        #expect(alerts.first?.date == at(600))
        #expect(alerts.first?.body == "Next: Run, 4:00")
        #expect(alerts[1].body == "Next: Rest, 3:00")
        #expect(alerts.last?.date == at(600 + 4 * 420 + 300))
        #expect(alerts.last?.body == "That was the last one.")

        // Reopened partway through the second hard run.
        var reopened = try JSONDecoder().decode(SessionDraft.self, from: JSONEncoder().encode(draft))
        reopened.tick(now: at(600 + 420 + 100))
        #expect(reopened.sets.map(\.durationSeconds) == [600, 240])
        #expect(reopened.current?.id == "1/hard-run/2/1")
        #expect(reopened.timer?.remaining(at: at(600 + 420 + 100)) == 140)
        #expect(reopened.sets[1].completedAt == Timestamp.string(at(840), offsetSeconds: reopened.offsetSeconds))

        reopened.tick(now: at(99_999))
        #expect(reopened.lastActivity == at(600 + 4 * 420 + 300), "the session ended when the last timer did")
        #expect(reopened.reachedEnd)
        #expect(reopened.sets.count == 6)
        #expect(reopened.timer == nil)
    }

    @Test func stoppingATimedSetEarlyLogsTheTimeDone() throws {
        var draft = SessionDraft(workout: try workoutFixture("intervals-a"), now: start)
        draft.startStep(now: start)
        #expect(draft.timedSeconds(now: at(300.4)) == 300)
        draft.complete(SetResult(durationSeconds: 300), now: at(300))
        #expect(draft.timer?.endsAt == at(540), "the next interval starts at once")
    }

    @Test func timedStrengthAndCardioAfterItWaitForThePerson() throws {
        var draft = SessionDraft(workout: try workout(blocks: """
        [{"role":"main","structure":{"type":"rounds","count":1},"steps":[
          {"id":"plank","type":"work","exercise":"plank","sets":2,"volume":{"type":"duration","value":30,"perSide":true},"restSeconds":20}]},
         {"role":"cooldown","structure":{"type":"rounds","count":1},"steps":[
          {"id":"run","type":"work","exercise":"run","volume":{"type":"duration","value":300}}]}]
        """), now: start)
        draft.startStep(load: kg(10), now: start)
        #expect(draft.upcomingAlerts(now: start).map(\.title) == ["Switch sides", "Time", "Rest over"])
        draft.tick(now: at(60))
        #expect(draft.sets.first?.durationSeconds == 30)
        #expect(draft.sets.first?.side == .each)
        #expect(draft.sets.first?.load == kg(10))
        draft.tick(now: at(500))
        #expect(draft.current?.set == 2)
        #expect(draft.timer == nil)
        draft.startStep(now: at(500))
        draft.tick(now: at(1000))
        #expect(draft.current?.step == "run")
        #expect(draft.timer == nil)
    }

    @Test func distanceUsesAStopwatch() throws {
        var draft = SessionDraft(workout: try workoutFixture("long-run"), now: start)
        draft.startStep(now: start)
        #expect(draft.timer?.endsAt == nil)
        draft.tick(now: at(5000))
        #expect(draft.timedSeconds(now: at(2100)) == 2100)
        draft.complete(SetResult(durationSeconds: 2100, distanceMetres: 6000), now: at(2100))
        #expect(draft.reachedEnd)
    }

    @Test func emomRestAndAmrap() throws {
        var draft = SessionDraft(workout: try workoutFixture("conditioning-mix"), now: start)
        #expect(draft.current?.kind == .block)
        draft.startBlock(now: start)
        #expect(draft.emomInterval(at: start)?.number == 1)
        #expect(draft.emomInterval(at: at(59.9))?.number == 1)
        #expect(draft.emomInterval(at: at(60))?.number == 2)
        #expect(draft.emomInterval(at: at(60))?.endsAt == at(120))
        #expect(draft.emomInterval(at: at(600)) == nil)
        #expect(draft.upcomingAlerts(now: at(30)).count == 10)

        draft.tick(now: at(700))
        #expect(draft.current?.block == 0, "it waits for the result")
        draft.finishEMOM(["swings": (intervals: 9, result: SetResult(reps: 12, load: kg(16)))], now: at(700))
        #expect(draft.sets.map(\.round) == Array(1...9))
        #expect(draft.current?.step == "reset")
        #expect(draft.timer?.endsAt == at(880), "rest starts by itself")

        draft.tick(now: at(900))
        #expect(draft.current?.block == 2)
        #expect(draft.timer == nil)
        draft.startBlock(now: at(900))
        draft.countRound()
        draft.countRound()
        #expect(draft.roundsCounted == 2)
        #expect(draft.upcomingAlerts(now: at(900)).map(\.date) == [at(1500)])
        draft.finishBlock(rounds: 2, extraReps: 0, durationSeconds: 600, now: at(1500))
        #expect(draft.reachedEnd)
        #expect(draft.blockResults == [.init(block: 3, rounds: 2, durationSeconds: 600)])
    }

    @Test func forTimeWithoutACapIsAStopwatch() throws {
        var draft = SessionDraft(workout: try workout(blocks: """
        [{"role":"main","structure":{"type":"for-time","count":3},"steps":[
          {"id":"lift","type":"work","exercise":"deadlift","volume":{"type":"reps","value":5}}]}]
        """), now: start)
        draft.startBlock(now: start)
        #expect(draft.timer?.endsAt == nil)
        #expect(draft.upcomingAlerts(now: start).isEmpty)
        draft.finishBlock(rounds: 3, extraReps: nil, durationSeconds: 251.4, now: at(251.4))
        #expect(draft.blockResults == [.init(block: 1, rounds: 3, durationSeconds: 251)])
    }

    @Test func alertsStayUnderTheSystemLimit() throws {
        var draft = SessionDraft(workout: try workout(blocks: """
        [{"role":"main","structure":{"type":"emom","intervalSeconds":30,"count":200},"steps":[
          {"id":"lift","type":"work","exercise":"deadlift","volume":{"type":"reps","value":1}}]}]
        """), now: start)
        draft.startBlock(now: start)
        #expect(draft.upcomingAlerts(now: start).count == 60)
        #expect(draft.upcomingAlerts(now: at(3000)).first?.date == at(3030))
    }

    @Test func warmupsAreMarkedInTheLog() throws {
        var draft = try strength()
        draft.complete(SetResult(reps: 10), now: start)
        draft.skipStep(now: start)
        draft.complete(SetResult(reps: 8, load: kg(60)), now: start)
        let log = draft.log(endedAt: at(60), completed: false, rpe: 7, notes: "  ")
        #expect(log.sets.map(\.warmup) == [true, nil])
        #expect(log.exercises.keys.sorted() == ["back-squat", "goblet-squat"])
        #expect(log.notes == nil)
        #expect(!log.completed)
    }
}
