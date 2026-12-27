import OpenWorkoutKit
import SwiftUI

struct HistoryView: View {
    @Environment(Store.self) private var store

    var body: some View {
        NavigationStack {
            List(store.logs) { log in
                NavigationLink(value: log.id) {
                    VStack(alignment: .leading) {
                        Text(verbatim: log.title ?? "Workout")
                        Text(summary(log)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .overlay {
                if store.logs.isEmpty {
                    ContentUnavailableView("No workouts yet", systemImage: "clock.arrow.circlepath", description: Text("Workouts you finish appear here."))
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: String.self) { LogView(id: $0) }
            .toolbar {
                if !store.logs.isEmpty { ShareFileButton(title: "Export all") { try Exporting.archive(store.logs) } }
            }
        }
    }

    private func summary(_ log: WorkoutLog) -> String {
        log.startDate.formatted(date: .abbreviated, time: .shortened) + (log.completed ? "" : ", stopped early")
    }
}

private struct LogView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    @State private var editing: EditedSet?
    @State private var confirmsDelete = false
    let id: String

    var body: some View {
        if let log = store.logs.first(where: { $0.id == id }) {
            List {
                Section {
                    LabeledContent("Date", value: log.startDate.formatted(date: .long, time: .shortened))
                    if let end = log.endDate { LabeledContent("Time", value: Describe.clock(end.timeIntervalSince(log.startDate))) }
                    if let plan = log.plan { LabeledContent("Plan week", value: "\(plan.week)") }
                    if let rpe = log.rpe { LabeledContent("Effort", value: "\(Describe.number(rpe)) of 10") }
                    if let notes = log.notes { Text(verbatim: notes) }
                }
                if let results = log.blockResults {
                    Section("Scores") {
                        ForEach(results, id: \.block) { LabeledContent("Block \($0.block)", value: Describe.score($0)) }
                    }
                }
                Section {
                    ForEach(Array(log.sets.enumerated()), id: \.offset) { index, set in
                        Button { editing = EditedSet(index: index, set: set, category: log.exercises[set.exercise]?.category) } label: { SetRow(name: log.exercises[set.exercise]?.name ?? set.exercise, set: set, unit: unit) }
                            .foregroundStyle(.primary)
                    }
                } header: {
                    Text("Sets")
                } footer: {
                    Text("Tap a set to correct it. This can change what your plan asks for next.")
                }
                Section { Button("Delete workout", role: .destructive) { confirmsDelete = true } }
            }
            .navigationTitle(log.title ?? "Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ShareFileButton { try Exporting.file(log) } }
            .sheet(item: $editing) { edited in
                EditSetView(edited: edited) { result in
                    var changed = log
                    changed.sets[edited.index].result = result
                    store.attempt { try store.replace(changed) }
                }
            }
            .confirmationDialog("Delete this workout?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if store.attempt({ try store.delete(log) }) { dismiss() } }
            } message: {
                Text("This cannot be undone. In a plan, the session goes back to not done.")
            }
        }
    }
}

struct SetRow: View {
    let name: String
    let set: LoggedSet
    let unit: WeightUnit

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: name + (set.warmup == true ? " (warm-up)" : ""))
            Text(Describe.result(set, unit: unit)).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
