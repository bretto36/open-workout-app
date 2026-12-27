import OpenWorkoutKit
import SwiftUI
import UniformTypeIdentifiers

/// Getting a file into the app: choose, open from another app, or paste. All three end up in `check`.
@MainActor @Observable
final class ImportFlow {
    struct Checked: Identifiable {
        let id = UUID()
        let result: Result<CheckedFile, ImportRejection>
    }

    var isChoosing = false
    var isPickingFile = false
    var checked: Checked?

    func check(_ data: Data, store: Store) {
        checked = Checked(result: store.checker.check(data))
    }

    func open(_ url: URL, store: Store) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        do {
            // Check the size first, so a huge file is never read into memory.
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            if size > ImportChecker.maximumBytes {
                checked = Checked(result: .failure(ImportRejection(message: "This file is too big. Plans can be up to 5 MB.")))
            } else {
                check(try Data(contentsOf: url), store: store)
            }
        } catch {
            checked = Checked(result: .failure(ImportRejection(message: "This file could not be opened. \(error.localizedDescription)")))
        }
    }
}

extension View {
    func importFlow(_ flow: ImportFlow) -> some View { modifier(ImportFlowModifier(flow: flow)) }
}

private struct ImportFlowModifier: ViewModifier {
    @Environment(Store.self) private var store
    @Bindable var flow: ImportFlow

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Import a plan or workout", isPresented: $flow.isChoosing, titleVisibility: .visible) {
                Button("Choose a file") { flow.isPickingFile = true }
                Button("Paste") {
                    if let text = UIPasteboard.general.string {
                        flow.check(Data(text.utf8), store: store)
                    } else {
                        flow.checked = .init(result: .failure(ImportRejection(message: "There is no text to paste. Copy the plan from your chat first.")))
                    }
                }
            }
            .fileImporter(isPresented: $flow.isPickingFile, allowedContentTypes: [.json, .plainText]) { result in
                switch result {
                case .success(let url): flow.open(url, store: store)
                case .failure(let error): store.problem = error.localizedDescription
                }
            }
            .sheet(item: $flow.checked) { ImportResultView(result: $0.result) }
    }
}

private struct ImportResultView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var saved: SavedImport?
    @State private var copied = false
    let result: Result<CheckedFile, ImportRejection>

    var body: some View {
        NavigationStack {
            Group {
                switch result {
                case .success(let file): preview(file)
                case .failure(let rejection): rejected(rejection)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(item: $saved) { StartPlanView(saved: $0) { dismiss() } }
        }
    }

    private func rejected(_ rejection: ImportRejection) -> some View {
        ContentUnavailableView {
            Label("Not imported", systemImage: "exclamationmark.triangle")
        } description: {
            Text(rejection.message)
        } actions: {
            if let details = rejection.detailsForAI {
                Button(copied ? "Copied" : "Copy details for your AI") {
                    UIPasteboard.general.string = details
                    copied = true
                }
                .buttonStyle(.borderedProminent)
                if copied { Text("Paste this into the chat that wrote the plan.").font(.footnote) }
            }
        }
    }

    private func preview(_ file: CheckedFile) -> some View {
        List {
            Section {
                Text(verbatim: file.document.title).font(.title2.bold())
                switch file.document {
                case .bundle(let bundle):
                    PlanSummary(bundle: bundle)
                case .workout(let workout):
                    if let description = workout.description { Text(verbatim: description) }
                    LabeledContent("Equipment", value: Describe.equipment(workout.equipment))
                    WorkoutOutline(workout: workout)
                }
            }
            if !file.warnings.isEmpty {
                Section("Worth checking") {
                    ForEach(file.warnings, id: \.self) { warning in
                        VStack(alignment: .leading) {
                            Text(verbatim: warning.message)
                            Text(verbatim: warning.path).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            actions(file)
        }
        .navigationTitle("Import")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func actions(_ file: CheckedFile) -> some View {
        switch (try? store.match(for: file)) ?? .new {
        case .new:
            Section { Button("Save") { save(file) }.bold() }
        case .identical(let same):
            Section {
                Button("Open the saved copy") { open(same.id) }.bold()
            } footer: {
                Text("You already have this exact file.")
            }
        case .sameVersion(let other, let canReplace):
            Section {
                Button("Keep both") { save(file) }.bold()
                if canReplace { Button("Replace the saved one") { save(file, replacing: other) } }
            } footer: {
                Text(canReplace ? "You have a different file with the same name and version." : "You have a different file with the same name and version. It has workouts in your history, so it cannot be replaced.")
            }
        }
    }

    private func save(_ file: CheckedFile, replacing old: SavedImport? = nil) {
        store.attempt { open(try store.add(file, replacing: old)) }
    }

    /// A plan goes on to choosing a start date. A workout is ready to do at any time.
    private func open(_ id: UUID) {
        guard let item = store.library.first(where: { $0.id == id }) else { return }
        if item.isArchived { store.attempt { try store.restore(id) } }
        if case .bundle = item.document, store.run?.importID != id { saved = item } else { dismiss() }
    }
}
