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
        ZStack(alignment: .bottom) {
            DriveMap().ignoresSafeArea()
            GeometryReader { geo in
            ScrollView {
                VStack(spacing: 10) {
                    Spacer(minLength: 0)
                    if trip.location.authorization == .denied || trip.location.authorization == .restricted {
                        deniedNotice
                    }
                    if let days = BuildInfo.daysLeft(), days <= 2, let expiry = BuildInfo.expiryText() {
                        expiryNotice(expiry)
                    }
                    GlassGroup { setupCard }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .bottom)
            }
            .defaultScrollAnchor(.bottom)
            .scrollBounceBehavior(.basedOnSize)
            }
        }
        .sheet(isPresented: $explainingLocation) { locationExplainer }
    }

    /// One glass card over the map: the promise, who's in the car, and the start buttons.
    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Roadtrip Guide")
                    .font(.system(size: 14, weight: .bold))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(Palette.accent(scheme))
                Text("Stories about what you're passing")
                    .font(.system(size: 30, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Who's in the car?")
                    .font(.headline)
                ageChips
                Label(summary, systemImage: "slider.horizontal.3")
                    .font(.subheadline)
                    .foregroundStyle(Palette.dim(scheme))
                    .lineLimit(2)
            }

            startButtons
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Palette.ink(scheme))
        .glass(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    /// The youngest listener, as four chips: name over ages, never cut off.
    private var ageChips: some View {
        let chosen = trip.preferences.value.ageBand
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(AgeBand.allCases) { band in
                let selected = band == chosen
                let parts = band.displayName.split(separator: " (", maxSplits: 1)
                Button { trip.preferences.value.ageBand = band } label: {
                    VStack(spacing: 2) {
                        Text(parts.first.map(String.init) ?? band.displayName)
                            .font(.headline)
                        if parts.count > 1 {
                            Text(parts[1].dropLast())
                                .font(.subheadline)
                                .opacity(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(selected ? Palette.onAccent(scheme) : Palette.ink(scheme))
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.accent(scheme))
                        } else {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.ink(scheme).opacity(0.07))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(band.displayName)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Youngest listener")
    }

    private var summary: String {
        let p = trip.preferences.value
        let count = Theme.allCases.filter { p.themes.contains($0) }.count
        let themes = count == Theme.allCases.count ? "All themes" : count == 0 ? "No themes" : "\(count) of \(Theme.allCases.count) themes"
        return "\(p.effectiveWording.displayName) wording · \(themes)"
    }

    @ViewBuilder
    private var startButtons: some View {
        if trip.heardCount > 0 {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button { begin(newTrip: false) } label: { Label("Continue", systemImage: "car.fill") }
                        .buttonStyle(DrivingButtonStyle(prominent: true))
                        .accessibilityLabel("Continue trip")
                    Button { begin(newTrip: true) } label: { Label("New trip", systemImage: "sparkles") }
                        .buttonStyle(DrivingButtonStyle(tinted: true))
                }
                Text("Continue skips the \(trip.heardCount) places you've already heard about.")
                    .font(.footnote)
                    .foregroundStyle(Palette.dim(scheme))
            }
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
                .foregroundStyle(Palette.accent(scheme))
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

    /// A free Apple account's install stops opening after 7 days: say so two days ahead.
    private func expiryNotice(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(text, systemImage: "clock.badge.exclamationmark")
                .font(.headline)
            Text("Before then, plug the phone into your Mac and press ⌘R in Xcode to renew it.")
                .font(.subheadline)
        }
        .foregroundStyle(Palette.caution(scheme))
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(RoundedRectangle(cornerRadius: 28, style: .continuous))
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
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

/// The end of a trip: stories, miles and saved places, ready to share.
struct RecapView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let recap = trip.recap {
            let units = trip.preferences.value.units
            ZStack {
            DriveMap().ignoresSafeArea()
            GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Trip complete")
                            .font(.system(size: 14, weight: .bold))
                            .tracking(0.8)
                            .textCase(.uppercase)
                            .foregroundStyle(Palette.accent(scheme))
                        Text("\(recap.distanceText(units: units)) · \(recap.stories.count) places")
                            .font(.system(size: 32, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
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
                        .buttonStyle(DrivingButtonStyle(tinted: true))
                }
                .padding(20)
                .foregroundStyle(Palette.ink(scheme))
                .glass(RoundedRectangle(cornerRadius: 32, style: .continuous))
                .padding(12)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .bottom)
            }
            .defaultScrollAnchor(.bottom)
            .scrollBounceBehavior(.basedOnSize)
            }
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
