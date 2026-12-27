import OpenWorkoutKit
import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    @AppStorage(Preferences.soundsKey) private var timerSounds = true
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Weight", selection: $unit) {
                        Text("Kilograms").tag(WeightUnit.kg)
                        Text("Pounds").tag(WeightUnit.lb)
                    }
                    Toggle("Timer sounds", isOn: $timerSounds)
                } footer: {
                    Text("Timers use notifications, so they work while your phone is locked. If you hear nothing, check that notifications are allowed for this app.")
                }
                Section {
                    ShareFileButton(title: "Export all workouts") { try Exporting.archive(store.logs) }.disabled(store.logs.isEmpty)
                    Button("Delete all data", role: .destructive) { confirmsDelete = true }
                } footer: {
                    Text("Your plans and workouts stay on this phone and in your own backups. The app sends nothing anywhere.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Delete all data?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) { if store.attempt(store.deleteEverything) { dismiss() } }
            } message: {
                Text("This deletes every plan and workout, including your history. It cannot be undone.")
            }
        }
    }
}
