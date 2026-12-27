import Foundation
import Testing
@testable import OpenWorkoutKit

@Suite struct PlanTests {
    func log(_ entry: String, _ week: Int, startedAt: String = "2026-12-14T06:00:00+10:00", sets: [LoggedSet] = []) -> WorkoutLog {
        WorkoutLog(id: "\(entry)-\(week)", startedAt: startedAt, completed: true, workout: nil,
                   plan: .init(id: "hybrid-base-4wk", version: 1, startedOn: "2026-12-14", scheduleEntry: entry, week: week), exercises: [:], sets: sets)
    }

    @Test func sessionsFollowPlanOrder() throws {
        let progress = PlanProgress(bundle: try bundleFixture(), logs: [], skipped: [])
        #expect(progress.sessions.map(\.id) == [
            "strength-base@1", "intervals-base@1", "long-run-base@1", "strength-base@2", "intervals-base@2", "long-run-base@2",
            "strength-base@3", "intervals-base@3", "long-run-base@3", "strength-deload@4", "long-run-deload@4",
        ])
        #expect(progress.next?.id == "strength-base@1")
    }

    @Test func nextIsTheFirstNotDoneOrSkipped() throws {
        let progress = PlanProgress(bundle: try bundleFixture(), logs: [log("strength-base", 1), log("strength-base", 2)], skipped: ["intervals-base@1"])
        #expect(progress.next?.id == "long-run-base@1")
        #expect(progress.sessions.prefix(5).map(progress.status) == [.done, .skipped, .next, .done, .upcoming])
    }

    @Test func datesAndWeeklyCount() throws {
        let bundle = try bundleFixture()
        let sessions = PlanProgress.sessions(in: bundle)
        #expect(PlanProgress.date(of: sessions[0], startedOn: "2026-12-14").map(Day.string) == "2026-12-14")
        #expect(PlanProgress.date(of: sessions[5], startedOn: "2026-12-14").map(Day.string) == "2026-12-26")
        #expect(PlanProgress.sessionsPerWeek(in: bundle.plan) == 2...3)
    }

    @Test func lastPerformanceIsTheMostRecent() throws {
        let set = { (kilos: Double, reps: Int, warmup: Bool?) in LoggedSet(exercise: "back-squat", warmup: warmup, reps: reps, load: kg(kilos)) }
        let logs = [
            log("strength-base", 2, startedAt: "2026-12-21T06:00:00+10:00", sets: [set(20, 10, true), set(62.5, 8, nil), set(62.5, 7, nil)]),
            log("strength-base", 1, sets: [set(60, 8, nil)]),
        ]
        let last = try #require(LastPerformance(exercise: "back-squat", logs: logs))
        #expect(Describe.last(last, unit: .kg) == "62.5 kg: 8, 7")
        #expect(Describe.last(last, unit: .lb) == "138 lb: 8, 7")
        #expect(last.load == kg(62.5))
        #expect(LastPerformance(exercise: "deadlift", logs: logs) == nil)
    }

    @Test func timestampsKeepTheOffset() {
        let text = Timestamp.string(start, offsetSeconds: 36_000)
        #expect(text.hasSuffix("+10:00"))
        #expect(Timestamp.date(text) == start)
        #expect(Timestamp.date("2026-12-21T06:30:00.250-03:30") != nil)
        #expect(Timestamp.date("2026-12-21T06:30:00Z") != nil)
    }

    @Test func typedNumbersFollowTheLocale() {
        let german = Locale(identifier: "de_DE")
        #expect(Numbers.parse("62,5", locale: german) == 62.5)
        #expect(Numbers.text(62.5, locale: german) == "62,5")
        let english = Locale(identifier: "en_AU")
        #expect(Numbers.parse("62.", locale: english) == 62)
        #expect(Numbers.text(1000, locale: english) == "1000")
        for text in ["", ".", "-5", "abc", "nan", "inf"] { #expect(Numbers.parse(text, locale: english) == nil) }
    }

    @Test func wording() throws {
        let squat = try #require(try workoutFixture("strength-a").step("squat-work"))
        #expect(Describe.target(squat) == "6–8 reps, 2 left in reserve")
        #expect(Describe.volume(Volume(type: .distance, value: 6500)) == "6.5 km")
        #expect(Describe.volume(Volume(type: .duration, value: 45, perSide: true)) == "0:45 each side")
        #expect(Describe.clock(3725) == "1:02:05")
        let climb = try #require(try workoutFixture("bike-climb").step("climb"))
        #expect(Describe.target(climb) == "10:00, 88–93% of FTP, 55–65 per minute cadence, 6% incline")
    }
}
