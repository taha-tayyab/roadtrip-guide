import MapKit
import RoadtripCore
import SwiftUI

struct DriveView: View {
    @Environment(TripModel.self) private var trip
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
    @State private var showingSettings = false
    @State private var showingLog = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                map
                bottomPanel
                    .padding()
            }
            .navigationTitle("Roadtrip Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingLog = true } label: { Image(systemName: "list.bullet.rectangle") }
                        .accessibilityLabel("Trip log")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Preferences")
                }
            }
            .sheet(isPresented: $showingSettings) { PreferencesView() }
            .sheet(isPresented: $showingLog) { TripLogView() }
            .fullScreenCover(isPresented: onboardingBinding) { OnboardingView() }
        }
    }

    private var onboardingBinding: Binding<Bool> {
        Binding(get: { !trip.preferences.hasOnboarded },
                set: { trip.preferences.hasOnboarded = !$0 })
    }

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(trip.repository.pois) { poi in
                Annotation(poi.name, coordinate: CLLocationCoordinate2D(poi.coordinate)) {
                    Image(systemName: poi.kind.symbol)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(poi.source == .curated ? Color.orange : Color.blue, in: Circle())
                }
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
        }
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let drive = trip.replayingDrive {
                Label("Replaying \(drive)", systemImage: "play.circle")
                    .font(.footnote.bold())
                    .foregroundStyle(.orange)
            }

            if let until = trip.quietUntil {
                HStack {
                    Label("Quiet until \(until.formatted(date: .omitted, time: .shortened))", systemImage: "moon.zzz")
                        .font(.headline)
                    Spacer()
                    Button("Resume", systemImage: "speaker.wave.2") { trip.resume() }
                        .buttonStyle(.bordered)
                }
            } else if let narration = trip.current, trip.isActive {
                Text(narration.title)
                    .font(.headline)
                Text(narration.text)
                    .font(.subheadline)
                    .lineLimit(5)
                HStack {
                    Button("Replay", systemImage: "arrow.counterclockwise") { trip.replay() }
                    Button("Skip", systemImage: "forward.fill") { trip.skip() }
                        .disabled(!trip.narrator.isSpeaking)
                    Spacer()
                }
                .buttonStyle(.bordered)
            } else if trip.isActive {
                Label("Listening for things to point out…", systemImage: "ear")
                    .foregroundStyle(.secondary)
            }

            if trip.isActive {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(trip.repository.lastError == nil ? Color.secondary : Color.red)
            }

            HStack {
                if let state = trip.location.lastState, trip.isActive {
                    Text(speedText(state.speed))
                        .font(.title3.monospacedDigit().bold())
                }
                Spacer()
                if trip.isActive && trip.quietUntil == nil {
                    Menu {
                        Button("15 minutes") { trip.quiet(minutes: 15) }
                        Button("30 minutes") { trip.quiet(minutes: 30) }
                        Button("1 hour") { trip.quiet(minutes: 60) }
                    } label: {
                        Label("Quiet", systemImage: "moon.zzz")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                if trip.isActive {
                    Button { trip.stop() } label: {
                        Label("End trip", systemImage: "stop.fill").frame(minWidth: 110)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.large)
                } else if trip.heardCount > 0 {
                    Button("New trip") { trip.start(newTrip: true) }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    Button { trip.start() } label: {
                        Label("Continue", systemImage: "car.fill").frame(minWidth: 110)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.large)
                } else {
                    Button { trip.start() } label: {
                        Label("Start trip", systemImage: "car.fill").frame(minWidth: 140)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.large)
                }
            }

            if !trip.isActive && trip.heardCount > 0 {
                Text("Continue skips the \(trip.heardCount) places you've already heard about. New trip starts fresh.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if trip.location.authorization == .denied || trip.location.authorization == .restricted {
                Text("Location access is off. Turn it on in Settings so the guide knows where you are.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    /// One line on whether the guide can find places, so a failed lookup never looks like plain silence.
    private var statusText: String {
        let repo = trip.repository
        if !trip.preferences.value.includeWikipedia { return "Hand-written stories only" }
        if let error = repo.lastError { return "Can't reach Wikipedia: \(error)" }
        guard let at = repo.lastLookupAt else { return "Looking for places nearby…" }
        return "\(repo.lastLookupCount) places found nearby · checked \(at.formatted(date: .omitted, time: .shortened))"
    }

    private func speedText(_ metersPerSecond: Double) -> String {
        let speed = max(0, metersPerSecond)
        return trip.preferences.value.units == .imperial
            ? "\(Int((speed * 2.23694).rounded())) mph"
            : "\(Int((speed * 3.6).rounded())) km/h"
    }
}
