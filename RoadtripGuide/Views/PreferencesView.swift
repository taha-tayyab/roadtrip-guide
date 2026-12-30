import RoadtripCore
import SwiftUI

/// The preferences form, shared by onboarding and the settings sheet.
struct PreferencesForm: View {
    @Environment(TripModel.self) private var trip
    @AppStorage("lockWhileMoving") private var lockWhileMoving = false
    /// First-time setup asks only who's in the car and which themes.
    var firstTime = false

    var body: some View {
        @Bindable var store = trip.preferences

        Form {
            Section {
                Picker("Youngest listener", selection: $store.value.ageBand) {
                    ForEach(AgeBand.allCases) { Text($0.displayName).tag($0) }
                }
            } header: {
                Text("Who's in the car?")
            } footer: {
                Text("Stories are chosen and worded for the youngest person listening.")
            }

            Section("What are you into?") {
                ForEach(Theme.allCases) { theme in
                    Toggle(isOn: binding(for: theme, in: store)) {
                        Label(theme.displayName, systemImage: theme.symbol)
                    }
                }
            }

            if !firstTime { moreSettings(store) }
        }
    }

    @ViewBuilder
    private func moreSettings(_ store: PreferencesStore) -> some View {
        @Bindable var store = store
        Section {
            Picker("Wording", selection: $store.value.wording) {
                ForEach(Wording.allCases) { Text($0.displayName).tag($0) }
            }
        } header: {
            Text("Wording")
        } footer: {
            Text("Mixed is for cars with kids and grown-ups: a hook for the kids, then one fact for the adults. The youngest listener still decides which stories play.")
        }

        Section {
            Toggle("Lock settings while moving", isOn: $lockWhileMoving)
        } header: {
            Text("Driving")
        } footer: {
            Text("Hides the trip log and these settings while the car is moving, so the driver isn't tempted. End trip always stays.")
        }

        Section {
            Picker("How often", selection: $store.value.frequency) {
                ForEach(NarrationFrequency.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Stories start", selection: $store.value.timing) {
                ForEach(StoryTiming.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Pacing")
        } footer: {
            Text("Longer stories start earlier, so you hear the name before you pass. Earlier or Later shifts every story by a few seconds.")
        }

        Section {
            VoiceServerSettings()
            NavigationLink { PronunciationsView() } label: {
                Label("Pronunciations", systemImage: "character.bubble")
            }
        } header: {
            Text("Voice")
        } footer: {
            Text("Hand-written stops are recorded. With a voice server, Wikipedia stories are made in the same voice a few minutes ahead and kept on the phone. Without one, or offline, the phone's own voice reads them.")
        }

        Section("Phone voice") {
            VStack(alignment: .leading) {
                Text("Speaking speed")
                Slider(value: $store.value.speechRate, in: 0.35...0.6)
            }
            Button("Preview phone voice", systemImage: "speaker.wave.2") { trip.previewVoice() }
        }

        Section {
            Picker("Distances", selection: $store.value.units) {
                Text("Miles").tag(DistanceUnits.imperial)
                Text("Kilometers").tag(DistanceUnits.metric)
            }
            Toggle("Include Wikipedia places", isOn: $store.value.includeWikipedia)
        } header: {
            Text("Content")
        } footer: {
            Text("Hand-picked stories are always on. Wikipedia adds coverage everywhere, sorted by simple keyword rules, so its age filtering is less precise.")
        }

        Section {
        } footer: {
            VStack(spacing: 4) {
                Text(BuildInfo.line)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .accessibilityLabel("Build \(BuildInfo.line)")
                if let expiry = BuildInfo.expiryText() {
                    Text(expiry)
                        .font(.footnote.weight((BuildInfo.daysLeft() ?? 9) <= 2 ? .bold : .regular))
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func binding(for theme: Theme, in store: PreferencesStore) -> Binding<Bool> {
        Binding(
            get: { store.value.themes.contains(theme) },
            set: { isOn in
                if isOn { store.value.themes.insert(theme) } else { store.value.themes.remove(theme) }
            }
        )
    }
}

struct PreferencesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PreferencesForm()
                .navigationTitle("Preferences")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}

struct OnboardingView: View {
    @Environment(TripModel.self) private var trip

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.orange)
                    Text("Your car's tour guide")
                        .font(.title2.bold())
                    Text("As you drive, Roadtrip Guide tells you about the landmarks, history and nature you're passing.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .padding()
                PreferencesForm(firstTime: true)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // Location is asked for later, after a one-line explanation, when the trip starts.
                    Button("Done") { trip.preferences.hasOnboarded = true }
                    .bold()
                }
            }
        }
    }
}
