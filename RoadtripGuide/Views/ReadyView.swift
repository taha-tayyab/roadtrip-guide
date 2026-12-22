import CoreLocation
import RoadtripCore
import SwiftUI

/// Before the trip: who's in the car, and Start. Remembers the last setup.
/// Explains location in one sentence before iOS asks, and says what stops working if it's refused.
struct ReadyView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @State private var explainingLocation = false

    var body: some View {
        @Bindable var store = trip.preferences
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HighwaySign {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Roadtrip Guide").font(.system(size: 36, weight: .bold))
                        Text("Stories about what you're passing").font(.title3.weight(.semibold))
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Who's in the car?")
                        .font(.title2.bold())
                        .foregroundStyle(Palette.ink(scheme))
                    Picker("Youngest listener", selection: $store.value.ageBand) {
                        ForEach(AgeBand.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(Palette.dim(scheme))
                }

                if trip.location.authorization == .denied || trip.location.authorization == .restricted {
                    deniedNotice
                }

                startButtons
            }
            .padding()
        }
        .sheet(isPresented: $explainingLocation) { locationExplainer }
    }

    private var summary: String {
        let p = trip.preferences.value
        let themes = Theme.allCases.filter { p.themes.contains($0) }.map(\.displayName)
        return "\(p.effectiveWording.displayName) wording · " + (themes.isEmpty ? "No themes" : themes.joined(separator: ", "))
    }

    @ViewBuilder
    private var startButtons: some View {
        if trip.heardCount > 0 {
            Button { begin(newTrip: false) } label: { Label("Continue trip", systemImage: "car.fill") }
                .buttonStyle(DrivingButtonStyle(prominent: true))
            Text("Skips the \(trip.heardCount) places you've already heard about.")
                .font(.subheadline)
                .foregroundStyle(Palette.dim(scheme))
            Button { begin(newTrip: true) } label: { Label("New trip", systemImage: "sparkles") }
                .buttonStyle(DrivingButtonStyle())
        } else {
            Button { begin(newTrip: false) } label: { Label("Start trip", systemImage: "car.fill") }
                .buttonStyle(DrivingButtonStyle(prominent: true))
        }
    }

    private func begin(newTrip: Bool) {
        if trip.location.authorization == .notDetermined {
            pendingNewTrip = newTrip
            explainingLocation = true
        } else {
            trip.start(newTrip: newTrip)
        }
    }

    @State private var pendingNewTrip = false

    private var locationExplainer: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "location.fill")
                .font(.system(size: 44))
                .foregroundStyle(Palette.sign)
                .accessibilityHidden(true)
            Text("Roadtrip Guide uses your location while a trip is running, even with the screen locked, so it can say what's on your left and right.")
                .font(.title3.weight(.semibold))
            Text("Your location is used on this phone and to look up nearby places on Wikipedia. It isn't stored anywhere else.")
                .font(.body)
                .foregroundStyle(Palette.dim(scheme))
            Spacer()
            Button {
                explainingLocation = false
                trip.start(newTrip: pendingNewTrip)
            } label: { Label("Continue", systemImage: "arrow.right") }
                .buttonStyle(DrivingButtonStyle(prominent: true))
        }
        .padding(24)
        .presentationDetents([.medium])
    }

    private var deniedNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Location is off", systemImage: "location.slash.fill")
                .font(.headline)
            Text("Without it, the guide can't tell where you are, so no stories will play. \"What's around here?\" and the map won't work either.")
                .font(.subheadline)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .font(.headline)
            .frame(minHeight: 44)
        }
        .foregroundStyle(Palette.caution(scheme))
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.panel(scheme), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// The end of a trip: stories, miles and saved places, ready to share.
struct RecapView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let recap = trip.recap {
            let units = trip.preferences.value.units
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HighwaySign {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Trip complete").font(.system(size: 36, weight: .bold))
                            Text("\(recap.distanceText(units: units)) · \(recap.stories.count) places")
                                .font(.title2.weight(.semibold))
                        }
                    }
                    if !recap.stories.isEmpty {
                        section("Places you heard about", items: recap.stories)
                    }
                    if !recap.saved.isEmpty {
                        section("Saved for later", items: recap.saved)
                    }
                    ShareLink(item: recap.shareText(units: units)) {
                        Label("Share recap", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(DrivingButtonStyle(prominent: true))
                    Button { trip.closeRecap() } label: { Label("Done", systemImage: "checkmark") }
                        .buttonStyle(DrivingButtonStyle())
                }
                .padding()
            }
        }
    }

    private func section(_ title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3.bold())
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Label(item, systemImage: "mappin")
                    .font(.body)
            }
        }
        .foregroundStyle(Palette.ink(scheme))
    }
}
