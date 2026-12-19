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
            if let narration = trip.current {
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

            HStack {
                if let state = trip.location.lastState, trip.isActive {
                    Text(speedText(state.speed))
                        .font(.title3.monospacedDigit().bold())
                }
                Spacer()
                Button {
                    trip.isActive ? trip.stop() : trip.start()
                } label: {
                    Label(trip.isActive ? "End trip" : "Start trip",
                          systemImage: trip.isActive ? "stop.fill" : "car.fill")
                        .frame(minWidth: 140)
                }
                .buttonStyle(.borderedProminent)
                .tint(trip.isActive ? .red : .green)
                .controlSize(.large)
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

    private func speedText(_ metersPerSecond: Double) -> String {
        let speed = max(0, metersPerSecond)
        return trip.preferences.value.units == .imperial
            ? "\(Int((speed * 2.23694).rounded())) mph"
            : "\(Int((speed * 3.6).rounded())) km/h"
    }
}
