import RoadtripCore
import SwiftUI

/// The preferences form, shared by onboarding and the settings sheet.
struct PreferencesForm: View {
    @Environment(TripModel.self) private var trip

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

            Section("Voice") {
                VStack(alignment: .leading) {
                    Text("Speaking speed")
                    Slider(value: $store.value.speechRate, in: 0.35...0.6)
                }
                Button("Preview voice", systemImage: "speaker.wave.2") { trip.previewVoice() }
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
                PreferencesForm()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Let's go") {
                        trip.location.requestPermission()
                        trip.preferences.hasOnboarded = true
                    }
                    .bold()
                }
            }
        }
    }
}
