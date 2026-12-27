import OpenWorkoutKit
import SwiftUI

struct PlayerView: View {
    @Environment(Store.self) private var store
    @State private var showsSets = false
    @State private var isFinishingEarly = false

    var body: some View {
        NavigationStack {
            if let draft = store.draft {
                content(draft)
                    .navigationTitle(draft.workout.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { toolbar(draft) }
                    .sheet(isPresented: $showsSets) { SetListView() }
                    .sheet(isPresented: $isFinishingEarly) {
                        NavigationStack {
                            FinishView(completed: false)
                                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Keep going") { isFinishingEarly = false } } }
                        }
                    }
                    .task(id: draft.timer) { await waitForTimer(draft.timer) }
                    .sensoryFeedback(.success, trigger: draft.sets.count)
                    .sensoryFeedback(.warning, trigger: draft.isResting) { was, isResting in was && !isResting }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private func content(_ draft: SessionDraft) -> some View {
        if let item = draft.current {
            Group {
                switch item.kind {
                case .block: TimedBlockView(draft: draft, item: item).id(item.id)
                case .rest: RestStepView(draft: draft, item: item)
                case .work:
                    if let step = draft.step(of: item) {
                        // A new identity for each set and exercise, so the fields start fresh.
                        WorkStepView(draft: draft, item: item, step: step, lastTime: lastTime(draft, item, step))
                            .id("\(item.id) \(draft.exerciseID(for: step) ?? "")")
                    }
                }
            }
            .safeAreaInset(edge: .top) { if draft.isResting, let timer = draft.timer { RestBanner(timer: timer) } }
        } else {
            FinishView(completed: true)
        }
    }

    private func lastTime(_ draft: SessionDraft, _ item: SessionItem, _ step: Step) -> LastPerformance? {
        guard let exercise = draft.exerciseID(for: step) else { return nil }
        return LastPerformance(exercise: exercise, warmup: draft.block(of: item).role == .warmup, logs: store.logs)
    }

    @ToolbarContentBuilder private func toolbar(_ draft: SessionDraft) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "chevron.down") { store.isPlaying = false }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Sets done", systemImage: "list.bullet") { showsSets = true }
                if let item = draft.current {
                    if item.kind == .work, draft.timer?.kind != .step {
                        Button("Add a set", systemImage: "plus") { store.update { $0.addSet(like: item) } }
                    }
                    Button(item.kind == .block ? "Skip block" : "Skip step", systemImage: "forward.end") { store.update { $0.skipStep(now: .now) } }
                    Button("Finish early", systemImage: "flag.checkered", role: .destructive) { isFinishingEarly = true }
                }
            }
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        }
    }

    private func waitForTimer(_ timer: SessionTimer?) async {
        guard let timer, timer.kind != .block, let end = timer.endsAt else { return }
        try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
        if !Task.isCancelled { store.tick() }
    }
}

private struct RestBanner: View {
    @Environment(Store.self) private var store
    let timer: SessionTimer

    var body: some View {
        HStack {
            Text("Rest")
            Countdown(timer: timer).font(.title.bold())
            Spacer()
            Button("+15 s") { store.update { $0.extendRest(by: 15) } }.accessibilityLabel("Add 15 seconds")
            Button("Skip rest") { store.update { $0.skipRest(now: .now) } }
        }
        .buttonStyle(.bordered)
        .padding()
        .background(.bar)
    }
}

/// Time left, or time so far for a stopwatch.
struct Countdown: View {
    let timer: SessionTimer

    var body: some View {
        TimelineView(.periodic(from: timer.startedAt, by: 1)) { context in
            let seconds = timer.remaining(at: context.date)?.rounded(.up) ?? timer.elapsed(at: context.date).rounded(.down)
            Text(Describe.clock(seconds)).monospacedDigit().contentTransition(.numericText())
        }
    }
}

// MARK: - A set

private struct WorkStepView: View {
    @Environment(Store.self) private var store
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    @State private var entry: SetEntry?
    @State private var entersByHand = false
    let draft: SessionDraft
    let item: SessionItem
    let step: Step
    let lastTime: LastPerformance?

    private var exercise: Exercise? { draft.exercise(for: step) }
    private var fields: ResultFields { ResultFields(step: step, category: exercise?.category) }
    private var isRunning: Bool { draft.timer?.kind == .step }
    private var isTimed: Bool { step.volume.type == .duration }

    /// Reps start at the target. Times and distances start empty unless the plan gives a distance to cover.
    private var starting: SetEntry {
        let goal = step.volume.goal
        return SetEntry(result: SetResult(reps: step.volume.type == .reps ? step.volume.goalCount : nil,
                                          durationSeconds: isTimed ? goal : nil,
                                          distanceMetres: step.volume.type == .distance ? goal : nil,
                                          calories: step.volume.type == .calories ? goal : nil,
                                          load: draft.suggestedLoad(for: step, lastUsed: lastTime?.load)),
                        basis: draft.loadBasis(for: step, lastUsed: lastTime?.load), unit: unit)
    }

    private var current: Binding<SetEntry> { Binding { entry ?? starting } set: { entry = $0 } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if isRunning, let timer = draft.timer {
                    Countdown(timer: timer).font(.system(size: 80, weight: .bold)).minimumScaleFactor(0.5).lineLimit(1).frame(maxWidth: .infinity)
                    if step.volume.perSide == true, isTimed { Text("Switch sides at halfway.").frame(maxWidth: .infinity) }
                } else if isTimed && !entersByHand {
                    if fields.weight {
                        SetFieldsView(entry: current, fields: .weightOnly)
                    }
                } else {
                    SetFieldsView(entry: current, fields: fields)
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { buttons.padding().background(.bar) }
    }

    private var header: some View {
        let block = draft.block(of: item)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: block.title ?? block.role.title)
                Spacer()
                Text(position(block))
            }
            .font(.subheadline).foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: exercise?.name ?? "").font(.title.bold())
                Spacer()
                let choices = draft.choices(for: step)
                if choices.count > 1, !isRunning {
                    Menu("Swap") {
                        ForEach(choices, id: \.self) { id in
                            Button { store.update { $0.swap(step.id, to: id) } } label: {
                                if id == draft.exerciseID(for: step) { Label(draft.workout.exercises[id]?.name ?? id, systemImage: "checkmark") } else { Text(verbatim: draft.workout.exercises[id]?.name ?? id) }
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }

            Text(Describe.target(step, unit: unit)).font(.title3)
            if let fallbacks = step.intensity?.dropFirst(), !fallbacks.isEmpty {
                Text("Or \(fallbacks.map { Describe.intensity($0, unit: unit) }.joined(separator: ", or "))").font(.subheadline).foregroundStyle(.secondary)
            }
            if let lastTime { Text("Last time \(Describe.last(lastTime, unit: unit))").font(.subheadline).foregroundStyle(.secondary) }
            if let notes = step.notes { Text(verbatim: notes).font(.subheadline) }
            if let instructions = exercise?.instructions { DisclosureGroup("How to do it") { Text(verbatim: instructions) }.font(.subheadline) }
        }
    }

    private func position(_ block: Block) -> String {
        let sets = draft.setCount(for: item)
        let rounds = block.structure.count ?? 1
        let parts = [rounds > 1 ? "Round \(item.round) of \(rounds)" : nil, sets > 1 || rounds == 1 ? "Set \(item.set) of \(sets)" : nil]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 10) {
            if isRunning {
                PrimaryButton(isTimed ? "Stop and save" : "Stop") { stop() }
            } else if isTimed && !entersByHand {
                PrimaryButton("Start") { store.update { $0.startStep(load: fields.weight ? current.wrappedValue.load : nil, now: .now) } }
                Button("Enter by hand") { entersByHand = true }
            } else {
                PrimaryButton("Done") { save(current.wrappedValue.result(fields)) }
                    .disabled(!current.wrappedValue.result(fields).isLoggable)
                if fields.duration && !isTimed { Button("Start stopwatch") { store.update { $0.startStep(now: .now) } } }
            }
            if step.restSeconds ?? 0 > 0, !draft.isResting { Text("Then rest \(Describe.clock(Double(step.restSeconds ?? 0)))").font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private func stop() {
        guard let seconds = draft.timedSeconds(now: .now) else { return }
        if isTimed {
            save(SetResult(durationSeconds: seconds, load: draft.timer?.load))
        } else {
            // Let the person check the distance or calories before saving.
            current.wrappedValue.seconds = seconds
            store.update { $0.cancelStepTimer() }
        }
    }

    private func save(_ result: SetResult) { store.update { $0.complete(result, now: .now) } }
}

private struct RestStepView: View {
    @Environment(Store.self) private var store
    let draft: SessionDraft
    let item: SessionItem

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("Rest").font(.largeTitle.bold())
            if let step = draft.step(of: item) {
                if let exercise = draft.exercise(for: step) { Text(verbatim: "Easy: \(exercise.name)") }
                Text(Describe.target(step)).font(.title3)
                if let notes = step.notes { Text(verbatim: notes) }
            }
            if let timer = draft.timer, timer.kind == .step { Countdown(timer: timer).font(.system(size: 80, weight: .bold)).minimumScaleFactor(0.5).lineLimit(1) }
            Spacer()
            PrimaryButton(draft.timer?.kind == .step ? "Skip rest" : "Done resting") { store.update { $0.finishRestStep(now: .now) } }
        }
        .padding()
    }
}

// MARK: - EMOM, AMRAP and for-time

private struct TimedBlockView: View {
    @Environment(Store.self) private var store
    @State private var score: Score?
    let draft: SessionDraft
    let item: SessionItem

    /// What to fill in once the clock stops.
    struct Score {
        var seconds: Double
        var reachedLimit: Bool
        var intervals: Int
    }

    private var block: Block { draft.block(of: item) }
    private var structure: Structure { block.structure }

    var body: some View {
        if let score {
            BlockScoreView(draft: draft, block: block, score: score) { self.score = nil }
        } else if let timer = draft.timer, timer.kind == .block {
            TimelineView(.periodic(from: timer.startedAt, by: 1)) { context in running(timer, now: context.date) }
        } else {
            ScrollView { plan.padding() }
                .safeAreaInset(edge: .bottom) { PrimaryButton("Start") { store.update { $0.startBlock(now: .now) } }.padding().background(.bar) }
        }
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: block.title ?? block.role.title).font(.title.bold())
            Text(Describe.structure(structure)).foregroundStyle(.secondary)
            ForEach(block.steps, id: \.id) { original in
                let step = original.applying(draft.targets[original.id])
                VStack(alignment: .leading) {
                    Text(verbatim: step.type == .rest ? "Rest" : draft.exercise(for: step)?.name ?? "").font(.title3.bold())
                    Text(Describe.target(step))
                }
            }
            if let notes = block.notes { Text(verbatim: notes) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func running(_ timer: SessionTimer, now: Date) -> some View {
        let isOver = timer.endsAt.map { now >= $0 } ?? false
        ScrollView {
            VStack(spacing: 20) {
                if isOver {
                    Text("Time").font(.system(size: 80, weight: .bold))
                } else if let interval = draft.emomInterval(at: now) {
                    Text("Interval \(interval.number) of \(structure.count ?? 1)").font(.title2)
                    clock(interval.endsAt.timeIntervalSince(now).rounded(.up))
                } else {
                    clock(structure.type == .amrap ? (timer.remaining(at: now) ?? 0).rounded(.up) : timer.elapsed(at: now).rounded(.down))
                    if structure.type == .forTime, let cap = structure.timeCapSeconds { Text("Cap \(Describe.clock(Double(cap)))").foregroundStyle(.secondary) }
                }
                if structure.type != .emom { roundCounter }
                plan
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(isOver ? "Enter score" : structure.type == .forTime ? "Finished" : "Stop early") {
                let elapsed = isOver ? timer.endsAt!.timeIntervalSince(timer.startedAt) : timer.elapsed(at: .now)
                let length = Double(structure.intervalSeconds ?? 60)
                score = Score(seconds: elapsed, reachedLimit: isOver, intervals: min(structure.count ?? 1, isOver ? .max : Int((elapsed / length).rounded(.up))))
            }
            .padding()
            .background(.bar)
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: draft.emomInterval(at: now)?.number)
        .sensoryFeedback(.warning, trigger: isOver)
    }

    private func clock(_ seconds: Double) -> some View {
        Text(Describe.clock(seconds)).font(.system(size: 80, weight: .bold).monospacedDigit()).minimumScaleFactor(0.5).lineLimit(1)
    }

    private var roundCounter: some View {
        HStack(spacing: 20) {
            Button("Undo round", systemImage: "minus") { store.update { $0.countRound(-1) } }.labelStyle(.iconOnly).disabled(draft.roundsCounted == 0)
            VStack {
                Text("\(draft.roundsCounted)").font(.largeTitle.bold().monospacedDigit())
                Text("rounds done").font(.subheadline)
            }
            Button("Count round", systemImage: "plus") { store.update { $0.countRound() } }.labelStyle(.iconOnly)
        }
        .buttonStyle(.bordered).controlSize(.extraLarge)
    }
}

private struct BlockScoreView: View {
    @Environment(Store.self) private var store
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    @State private var rounds: Int
    @State private var extraReps = 0
    @State private var intervals: Int
    @State private var entries: [String: SetEntry] = [:]
    let draft: SessionDraft
    let block: Block
    let score: TimedBlockView.Score
    let onBack: () -> Void

    init(draft: SessionDraft, block: Block, score: TimedBlockView.Score, onBack: @escaping () -> Void) {
        self.draft = draft
        self.block = block
        self.score = score
        self.onBack = onBack
        let finished = block.structure.type == .forTime && !score.reachedLimit
        _rounds = State(initialValue: finished ? block.structure.count ?? 1 : draft.roundsCounted)
        _intervals = State(initialValue: score.intervals)
    }

    private var steps: [Step] { block.steps.filter { $0.type == .work }.map { $0.applying(draft.targets[$0.id]) } }

    var body: some View {
        Form {
            // The clock kept running, so stopping by accident costs nothing.
            if !score.reachedLimit { Section { Button("Back to the clock", action: onBack) } }
            if block.structure.type == .emom {
                Section { Stepper("Intervals done: \(intervals)", value: $intervals, in: 0...(block.structure.count ?? 1)) }
                ForEach(steps, id: \.id) { step in
                    Section(draft.exercise(for: step)?.name ?? "") { SetFieldsView(entry: entry(for: step), fields: fields(for: step)) }
                }
            } else {
                Section {
                    LabeledContent("Time", value: Describe.clock(score.seconds))
                    Stepper("Full rounds: \(rounds)", value: $rounds, in: 0...9999)
                    Stepper("Extra reps: \(extraReps)", value: $extraReps, in: 0...9999)
                } footer: {
                    Text("Extra reps are from the last round if you did not finish it.")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { PrimaryButton("Save", action: save).padding().background(.bar) }
    }

    private func fields(for step: Step) -> ResultFields { ResultFields(step: step, category: draft.exercise(for: step)?.category) }

    private func entry(for step: Step) -> Binding<SetEntry> {
        Binding {
            if let entry = entries[step.id] { return entry }
            let last = draft.exerciseID(for: step).flatMap { LastPerformance(exercise: $0, logs: store.logs) }?.load
            let goal = step.volume.goal
            return SetEntry(result: SetResult(reps: step.volume.type == .reps ? step.volume.goalCount : nil,
                                              durationSeconds: step.volume.type == .duration ? goal : nil,
                                              distanceMetres: step.volume.type == .distance ? goal : nil,
                                              calories: step.volume.type == .calories ? goal : nil,
                                              load: draft.suggestedLoad(for: step, lastUsed: last)),
                            basis: draft.loadBasis(for: step, lastUsed: last), unit: unit)
        } set: { entries[step.id] = $0 }
    }

    private func save() {
        store.update { draft in
            if block.structure.type == .emom {
                let results = steps.map { ($0.id, (intervals: intervals, result: entry(for: $0).wrappedValue.result(fields(for: $0)))) }
                draft.finishEMOM(Dictionary(results) { first, _ in first }, now: .now)
            } else {
                draft.finishBlock(rounds: rounds, extraReps: extraReps, durationSeconds: score.seconds, now: .now)
            }
        }
    }
}

// MARK: - Looking back and finishing

private struct SetListView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    @State private var editing: EditedSet?

    var body: some View {
        NavigationStack {
            List {
                if let draft = store.draft {
                    ForEach(Array(draft.sets.enumerated()), id: \.offset) { index, set in
                        let exercise = draft.workout.exercises[set.exercise]
                        Button { editing = EditedSet(index: index, set: set, category: exercise?.category) } label: { SetRow(name: exercise?.name ?? set.exercise, set: set, unit: unit) }
                            .foregroundStyle(.primary)
                            .swipeActions {
                                if let item = draft.items.first(where: { $0.kind == .work && $0.step == set.step && $0.round == set.round && $0.set == set.set }) {
                                    Button("Add a set") {
                                        store.update { $0.addSet(like: item) }
                                        dismiss()
                                    }
                                }
                            }
                    }
                }
            }
            .overlay { if store.draft?.sets.isEmpty ?? true { ContentUnavailableView("No sets yet", systemImage: "list.bullet") } }
            .navigationTitle("Sets done")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(item: $editing) { edited in
                EditSetView(edited: edited, onRemove: { store.update { $0.removeSet(at: edited.index) } }) { result in
                    store.update { $0.correctSet(at: edited.index, to: result) }
                }
            }
        }
    }
}

private struct FinishView: View {
    @Environment(Store.self) private var store
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    @State private var openedAt = Date.now
    @State private var effort: Double?
    @State private var notes = ""
    @State private var progressed: [ProgressedStep] = []
    @State private var showsSets = false
    @State private var confirmsDiscard = false
    let completed: Bool

    var body: some View {
        if let draft = store.draft {
            // A finished session ended with its last set, however long ago that was.
            let endedAt = completed ? draft.lastActivity ?? openedAt : openedAt
            Form {
                Section {
                    LabeledContent("Time", value: Describe.clock(endedAt.timeIntervalSince(draft.startedAt)))
                    Button { showsSets = true } label: { LabeledContent("Sets", value: "\(draft.sets.count)") }.foregroundStyle(.primary)
                    ForEach(draft.blockResults, id: \.block) { result in
                        LabeledContent(draft.workout.blocks[result.block - 1].title ?? "Block \(result.block)", value: Describe.score(result))
                    }
                }
                if !progressed.isEmpty {
                    Section("Next time") {
                        ForEach(progressed, id: \.step) { step in
                            LabeledContent(draft.workout.exercises[step.exercise]?.name ?? step.exercise, value: Describe.change(step.targets, unit: unit))
                        }
                    }
                }
                if draft.hasResults {
                    Section("How was it? (optional)") {
                        Picker("Effort", selection: $effort) {
                            Text("Not set").tag(Double?.none)
                            ForEach(1...10, id: \.self) { Text("\($0) of 10").tag(Double?.some(Double($0))) }
                        }
                        TextField("Notes", text: $notes, axis: .vertical)
                    }
                }
                Section { Button("Discard workout", role: .destructive) { confirmsDiscard = true } }
            }
            .navigationTitle(completed ? "Finished" : "Finish early")
            .safeAreaInset(edge: .bottom) {
                if draft.hasResults {
                    PrimaryButton("Save workout") {
                        store.attempt { try store.finish(draft.log(endedAt: endedAt, completed: completed, rpe: effort, notes: notes)) }
                    }
                    .padding()
                    .background(.bar)
                }
            }
            .onChange(of: draft.sets, initial: true) { progressed = store.progressed(by: draft.log(endedAt: endedAt, completed: completed)) }
            .sheet(isPresented: $showsSets) { SetListView() }
            .confirmationDialog("Discard this workout?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { store.attempt(store.discardDraft) }
            } message: {
                Text("Everything you logged in this session is deleted.")
            }
        }
    }
}
