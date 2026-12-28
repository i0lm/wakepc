import SwiftUI
import UIKit

struct SettingsView: View {
    let model: WakeModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WakeConfig
    @State private var errorMessage: String?

    init(model: WakeModel) {
        self.model = model
        _draft = State(initialValue: model.config)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Name") {
                        TextField("PC name", text: $draft.name)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                    }
                }

                Section {
                    addressField("MAC Address", placeholder: "FC:34:97:16:D4:3F", text: $draft.macAddress)
                    addressField("IP Address", placeholder: "192.168.8.110", text: $draft.ipAddress, keyboard: .decimalPad)
                    addressField("Broadcast Address", placeholder: "192.168.8.255", text: $draft.broadcastAddress, keyboard: .decimalPad)
                } header: {
                    Text("Network")
                } footer: {
                    Text("Changes apply to this app and to Siri Shortcuts. Lock Screen and Home Screen widgets always use the default addresses built into the app, because a free Apple ID doesn't support sharing data between the app and its widgets.")
                }

                Section {
                    Button("Restore Default Settings") {
                        model.reset()
                        dismiss()
                    }
                } footer: {
                    Text("Defaults: DESKTOP-Q9BEPOH, FC:34:97:16:D4:3F, 192.168.8.110, broadcast 192.168.8.255.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try model.apply(draft)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert(
                "Check Your Settings",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func addressField(
        _ title: String,
        placeholder: String,
        text: Binding<String>,
        keyboard: UIKeyboardType = .asciiCapable
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .font(.body.monospaced())
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .decimalPad ? .never : .characters)
                .autocorrectionDisabled()
                .accessibilityLabel(title)
        }
        .padding(.vertical, 2)
    }
}
