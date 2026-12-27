import OpenWorkoutKit
import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store
    @Environment(ImportFlow.self) private var importing
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if let draft = store.draft {
                    ResumeView(draft: draft)
                } else if let run = store.run {
                    if let next = run.progress.next {
                        NextSessionView(run: run, session: next)
                    } else {
                        ContentUnavailableView {
                            Label("Plan finished", systemImage: "checkmark.seal")
                        } description: {
                            Text("You reached the end of \(run.bundle.plan.title). End it or start it again from the Plan tab, or import a new one.")
                        } actions: {
                            Button("Import a plan") { importing.isChoosing = true }.buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    NoPlanView()
                }
            }
            .navigationTitle("Today")
            .toolbar {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
        }
    }
}

private struct NoPlanView: View {
    @Environment(Store.self) private var store
    @Environment(ImportFlow.self) private var importing

    var body: some View {
        ContentUnavailableView {
            Label("No plan yet", systemImage: "doc.badge.plus")
        } description: {
            Text("Ask an AI chat to write you a training plan as an Open Workout bundle. Save the file it gives you, or copy it, then import it here.")
        } actions: {
            Button("Import") { importing.isChoosing = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            if store.library.contains(where: { !$0.isArchived }) {
                NavigationLink("Saved plans and workouts") { LibraryView() }
            }
        }
    }
}

private struct ResumeView: View {
    @Environment(Store.self) private var store
    let draft: SessionDraft

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(draft.workout.title).font(.largeTitle.bold())
                Text("Started \(draft.startedAt.formatted(.relative(presentation: .named))). \(draft.sets.count == 1 ? "1 set" : "\(draft.sets.count) sets") done.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Resume") {
                store.tick()
                store.isPlaying = true
            }
            .padding()
        }
    }
}

private struct NextSessionView: View {
    @Environment(Store.self) private var store
    let run: ActiveRun
    let session: PlannedSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    Text(session.workout.title).font(.largeTitle.bold())
                    if session.entry.optional == true { Text("Optional").font(.subheadline) }
                    if let notes = session.entry.notes { Text(verbatim: notes) }
                }
                WorkoutFacts(workout: session.workout)
                WorkoutOutline(workout: session.workout, targets: (try? store.targets(for: session)) ?? [:], mainOnly: true)
                NavigationLink("See the whole workout") { SessionPreview(session: session) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("Start") { store.attempt { try store.start(session) } }.padding().background(.bar)
        }
    }

    private var subtitle: String {
        let date = PlanProgress.date(of: session, startedOn: run.startedOn).map { ", planned for \($0.formatted(.dateTime.weekday(.wide).day().month()))" }
        return "Week \(session.week) of \(run.bundle.plan.durationWeeks)\(date ?? "")"
    }
}

/// Time and equipment.
struct WorkoutFacts: View {
    let workout: Workout

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let minutes = workout.estimatedMinutes { Label("About \(minutes) minutes", systemImage: "clock") }
            Label(Describe.equipment(workout.equipment), systemImage: "dumbbell")
        }
        .foregroundStyle(.secondary)
    }
}

/// The blocks and steps of a workout, with this session's targets.
struct WorkoutOutline: View {
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    let workout: Workout
    var targets: [String: StepTargets] = [:]
    var mainOnly = false

    private var blocks: [Block] {
        let main = workout.blocks.filter { $0.role == .main && $0.steps.contains { $0.type == .work } }
        return mainOnly && !main.isEmpty ? main : workout.blocks
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading) {
                        Text(verbatim: block.title ?? block.role.title).font(.headline)
                        if block.structure.type != .rounds || (block.structure.count ?? 1) > 1 {
                            Text(Describe.structure(block.structure)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(block.steps, id: \.id) { step in row(step.applying(targets[step.id])) }
                    if let notes = block.notes { Text(verbatim: notes).font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func row(_ step: Step) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: step.type == .rest ? "Rest" : step.exercise.flatMap { workout.exercises[$0]?.name } ?? "")
            Text(((step.sets ?? 1) > 1 ? "\(step.sets ?? 1) sets of " : "") + Describe.target(step, unit: unit))
                .font(.subheadline).foregroundStyle(.secondary)
            if let notes = step.notes { Text(verbatim: notes).font(.footnote).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

extension Block.Role {
    var title: String {
        switch self {
        case .warmup: "Warm-up"
        case .main: "Main block"
        case .accessory: "Accessory"
        case .cooldown: "Cool-down"
        }
    }
}

struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).font(.title2.bold()).frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
    }
}
