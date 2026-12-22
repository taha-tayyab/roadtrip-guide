import RoadtripCore
import SwiftUI

/// The voice server's address and optional token, with a test that plays a sample.
struct VoiceServerSettings: View {
    @Environment(TripModel.self) private var trip
    @State private var token = ""
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        @Bindable var voice = trip.voice
        TextField("Voice server (https://…)", text: $voice.serverURL)
            .textContentType(.URL)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        SecureField("Token (if the server needs one)", text: $token)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onAppear { token = trip.voice.token }
            .onSubmit { trip.voice.token = token }
            .onChange(of: token) { _, value in trip.voice.token = value }
        Button {
            testing = true
            Task {
                let ok = await trip.testVoiceServer()
                testResult = ok ? "Working" : (trip.voice.lastError ?? "Can't reach the voice server")
                testing = false
            }
        } label: {
            HStack {
                Label("Test voice server", systemImage: "waveform")
                Spacer()
                if testing { ProgressView() } else if let testResult { Text(testResult).foregroundStyle(.secondary) }
            }
        }
        .disabled(!trip.voice.isConfigured || testing)
    }
}

/// The pronunciation list (A4): how the voices should say names they'd get wrong.
struct PronunciationsView: View {
    @Environment(TripModel.self) private var trip
    @State private var written = ""
    @State private var said = ""

    var body: some View {
        let store = trip.pronunciations
        List {
            Section {
                TextField("Written (e.g. Schuylkill)", text: $written)
                    .autocorrectionDisabled()
                TextField("Said (e.g. Skookill)", text: $said)
                    .autocorrectionDisabled()
                HStack {
                    Button("Add") {
                        store.set(written, said: said)
                        written = ""
                        said = ""
                    }
                    .disabled(written.isEmpty || said.isEmpty)
                    Spacer()
                    Button("Hear it", systemImage: "speaker.wave.2") {
                        trip.narrator.say(said.isEmpty ? written : said)
                    }
                    .disabled(written.isEmpty && said.isEmpty)
                }
                .buttonStyle(.borderless)
            } header: {
                Text("Add or change")
            } footer: {
                Text("Spell it the way it sounds. Changes apply to stories made from now on; recorded stops use the list they were recorded with.")
            }

            Section("In use") {
                ForEach(store.entries, id: \.written) { entry in
                    HStack {
                        Text(entry.written)
                        Spacer()
                        Text(entry.said).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        written = entry.written
                        said = entry.said
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Tap to edit")
                }
                .onDelete { offsets in
                    let all = store.entries
                    for i in offsets { store.remove(all[i].written) }
                }
            }

            Section {
                Button("Reset to the built-in list", role: .destructive) { store.resetToBundled() }
            }
        }
        .navigationTitle("Pronunciations")
    }
}
