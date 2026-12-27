import OpenWorkoutKit
import SwiftUI

struct PlanView: View {
    @Environment(Store.self) private var store
    @Environment(ImportFlow.self) private var importing
    @State private var confirmsEnd = false
    @State private var restarting: SavedImport?

    var body: some View {
        NavigationStack {
            Group {
                if let run = store.run { list(run) } else { LibraryView() }
            }
            .navigationTitle(store.run == nil ? "Plans" : "Plan")
            .toolbar {
                Button("Import", systemImage: "square.and.arrow.down") { importing.isChoosing = true }
            }
        }
    }

    private func list(_ run: ActiveRun) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: run.bundle.plan.title).font(.title2.bold())
                    if let description = run.bundle.plan.description { Text(verbatim: description) }
                }
                if let assumptions = run.bundle.plan.assumptions, !assumptions.isEmpty {
                    DisclosureGroup("What this plan assumes") {
                        ForEach(assumptions, id: \.self) { Text(verbatim: $0) }
                    }
                }
            }
            ForEach(1...run.bundle.plan.durationWeeks, id: \.self) { week in
                let sessions = run.progress.sessions.filter { $0.week == week }
                if !sessions.isEmpty {
                    Section("Week \(week)") {
                        ForEach(sessions) { session in
                            NavigationLink { SessionPreview(session: session) } label: {
                                SessionRow(session: session, status: run.progress.status(of: session))
                            }
                        }
                    }
                }
            }
            Section {
                NavigationLink("Saved plans and workouts") { LibraryView() }
                Button("Start again") { restarting = store.library.first { $0.id == run.importID } }
                Button("End plan", role: .destructive) { confirmsEnd = true }
            } footer: {
                Text("Starting again is a new run, so weights and other targets go back to the beginning. Your history is kept either way.")
            }
        }
        .sheet(item: $restarting) { StartPlanView(saved: $0) }
        .confirmationDialog("End this plan?", isPresented: $confirmsEnd, titleVisibility: .visible) {
            Button("End plan", role: .destructive) { store.attempt { try store.endPlan() } }
        } message: {
            Text("Your history is kept.")
        }
    }
}

private struct SessionRow: View {
    let session: PlannedSession
    let status: PlanProgress.Status

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(verbatim: session.workout.title)
                    .foregroundStyle(status == .done || status == .skipped ? .secondary : .primary)
                if let notes = session.entry.notes { Text(verbatim: notes).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer()
            switch status {
            case .done: Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .skipped: Label("Skipped", systemImage: "arrow.uturn.forward.circle").foregroundStyle(.secondary)
            case .next: Label("Next", systemImage: "play.circle.fill").foregroundStyle(.tint)
            case .upcoming: EmptyView()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SessionPreview: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let session: PlannedSession

    private var status: PlanProgress.Status { store.run?.progress.status(of: session) ?? .upcoming }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let description = session.workout.description { Text(verbatim: description) }
                if let notes = session.entry.notes { Text(verbatim: notes) }
                WorkoutFacts(workout: session.workout)
                WorkoutOutline(workout: session.workout, targets: (try? store.targets(for: session)) ?? [:])
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(session.workout.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if status == .skipped {
                Button("Undo skip") { store.attempt { try store.setSkipped(session, false) } }
            } else if status != .done {
                Button("Skip") {
                    if store.attempt({ try store.setSkipped(session, true) }) { dismiss() }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if store.draft != nil {
                Text("Finish the workout in progress before starting another.").font(.footnote).padding()
            } else if status != .done {
                PrimaryButton("Start") { store.attempt { try store.start(session) } }.padding().background(.bar)
            }
        }
    }
}

struct LibraryView: View {
    @Environment(Store.self) private var store
    @Environment(ImportFlow.self) private var importing

    private var saved: [SavedImport] { store.library.filter { !$0.isArchived } }

    var body: some View {
        List {
            ForEach(saved) { item in
                switch item.document {
                case .bundle(let bundle):
                    NavigationLink { SavedPlanView(saved: item, bundle: bundle) } label: {
                        row(item, "\(bundle.plan.durationWeeks)-week plan" + (store.run?.importID == item.id ? ", in use" : ""))
                    }
                case .workout(let workout):
                    NavigationLink { SavedWorkoutView(saved: item, workout: workout) } label: { row(item, "Single workout") }
                }
            }
            .onDelete { offsets in
                for item in offsets.map({ saved[$0] }) { store.attempt { try store.remove(item) } }
            }
        }
        .overlay {
            if saved.isEmpty {
                ContentUnavailableView {
                    Label("Nothing saved yet", systemImage: "tray")
                } description: {
                    Text("Imported plans and workouts appear here.")
                } actions: {
                    Button("Import") { importing.isChoosing = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Saved")
    }

    private func row(_ item: SavedImport, _ detail: String) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: item.document.title)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

private struct SavedPlanView: View {
    @State private var starting = false
    let saved: SavedImport
    let bundle: PlanBundle

    var body: some View {
        List {
            Section { PlanSummary(bundle: bundle) }
            ForEach(bundle.workouts, id: \.self) { workout in
                Section { DisclosureGroup(workout.title) { WorkoutOutline(workout: workout) } }
            }
        }
        .navigationTitle(bundle.plan.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ShareFileButton { try Exporting.file(saved.json, named: bundle.plan.title) } }
        .safeAreaInset(edge: .bottom) { PrimaryButton("Start plan") { starting = true }.padding().background(.bar) }
        .sheet(isPresented: $starting) { StartPlanView(saved: saved) }
    }
}

private struct SavedWorkoutView: View {
    @Environment(Store.self) private var store
    let saved: SavedImport
    let workout: Workout

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let description = workout.description { Text(verbatim: description) }
                WorkoutFacts(workout: workout)
                WorkoutOutline(workout: workout)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(workout.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ShareFileButton { try Exporting.file(saved.json, named: workout.title) } }
        .safeAreaInset(edge: .bottom) {
            if store.draft == nil {
                PrimaryButton("Start") { store.attempt { try store.start(workout, from: saved) } }.padding().background(.bar)
            } else {
                Text("Finish the workout in progress before starting another.").font(.footnote).padding()
            }
        }
    }
}

struct PlanSummary: View {
    let bundle: PlanBundle

    var body: some View {
        let perWeek = PlanProgress.sessionsPerWeek(in: bundle.plan)
        if let description = bundle.plan.description { Text(verbatim: description) }
        LabeledContent("Length", value: bundle.plan.durationWeeks == 1 ? "1 week" : "\(bundle.plan.durationWeeks) weeks")
        LabeledContent("Sessions per week", value: perWeek.lowerBound == perWeek.upperBound ? "\(perWeek.lowerBound)" : "\(perWeek.lowerBound)–\(perWeek.upperBound)")
        LabeledContent("Equipment", value: Describe.equipment(Set(bundle.workouts.flatMap(\.equipment)).sorted()))
        if let assumptions = bundle.plan.assumptions, !assumptions.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("This plan assumes")
                ForEach(assumptions, id: \.self) { Text(verbatim: "• \($0)").foregroundStyle(.secondary) }
            }
        }
    }
}

struct StartPlanView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    let saved: SavedImport
    var onStart: () -> Void = {}

    var body: some View {
        let isFree = store.canStart(saved, on: date)
        NavigationStack {
            Form {
                Section {
                    DatePicker("Day 1", selection: $date, displayedComponents: .date)
                } footer: {
                    Text(isFree ? "Dates are a guide. Missing a day never breaks the plan." : "You already have workouts from this plan with this start date. Choose another day so the two runs stay separate.")
                }
                if let run = store.run {
                    Section { Text("This ends \(run.bundle.plan.title). Your history is kept.") }
                }
            }
            .navigationTitle("Start plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        if store.attempt({ try store.startPlan(saved.id, on: date) }) {
                            dismiss()
                            onStart()
                        }
                    }
                    .disabled(!isFree)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Makes the file only when it is wanted, then opens the share sheet.
struct ShareFileButton: View {
    @Environment(Store.self) private var store
    @State private var file: SharedFile?
    var title = "Share"
    let makeFile: () throws -> URL

    private struct SharedFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        Button(title, systemImage: "square.and.arrow.up") { store.attempt { file = SharedFile(url: try makeFile()) } }
            .sheet(item: $file) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
