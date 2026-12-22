import MapKit
import RoadtripCore
import SwiftUI

/// The driving screen. One state at a time (see `DriveScreen`); while moving it shows at most a
/// direction, a title and one status line, with four big controls and no pop-ups.
struct DriveView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @State private var showingSettings = false
    @State private var showingLog = false
    /// Opt-in: hide the trip log and settings while the car is moving. Off by default.
    @AppStorage("lockWhileMoving") private var lockWhileMoving = false

    var body: some View {
        NavigationStack {
            content
                .background(Palette.background(scheme).ignoresSafeArea())
                .toolbar { toolbar }
                .navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $showingSettings) { PreferencesView() }
                .sheet(isPresented: $showingLog) { TripLogView() }
                .fullScreenCover(isPresented: onboardingBinding) { OnboardingView() }
        }
        .preferredColorScheme(trip.colorScheme)
    }

    @ViewBuilder
    private var content: some View {
        let screen = trip.screen
        Group {
            switch screen {
            case .ready: ReadyView()
            case .ended: RecapView()
            case .detail:
                if let current = trip.current { StoryDetailView(narration: current) }
            case .between, .story, .quiet, .weakSignal: driving(screen)
            }
        }
        .transition(.opacity)
        .drivingTransition(value: screen, reduceMotion: reduceMotion)
    }

    // MARK: - Moving layouts

    /// Portrait: state on top, map, then the four controls. Landscape: state on the left, map on the
    /// right, controls on the passenger edge. Large text drops the map, never the title.
    @ViewBuilder
    private func driving(_ screen: DriveScreen) -> some View {
        let showMap = !typeSize.isAccessibilitySize
        if verticalSize == .compact {
            HStack(spacing: 16) {
                statePanel(screen).frame(maxWidth: .infinity)
                if showMap { map.clipShape(RoundedRectangle(cornerRadius: 16)).frame(maxWidth: .infinity) }
                controls(columns: 1).frame(width: 150)
            }
            .padding()
        } else {
            VStack(spacing: 16) {
                statePanel(screen)
                if showMap { map.clipShape(RoundedRectangle(cornerRadius: 16)) } else { Spacer() }
                controls(columns: 2)
            }
            .padding()
        }
    }

    @ViewBuilder
    private func statePanel(_ screen: DriveScreen) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let drive = trip.replayingDrive {
                Label("Replaying \(drive)", systemImage: "play.circle")
                    .font(.headline)
                    .foregroundStyle(Palette.caution(scheme))
            }
            switch screen {
            case .story: storyPanel
            case .quiet: quietPanel
            case .weakSignal: weakSignalPanel
            default: betweenPanel
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 40

    /// Side arrow with words, the title on a highway sign, and progress.
    @ViewBuilder
    private var storyPanel: some View {
        if let n = trip.current {
            if trip.isSignalWeak {
                statusLine("Weak GPS: sides paused", systemImage: "location.slash")
            } else {
                SideArrow(side: n.side, isCrossing: n.isCrossing == true)
                    .foregroundStyle(Palette.ink(scheme))
            }
            HighwaySign {
                Text(n.displayTitle ?? n.title)
                    .font(.system(size: titleSize, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .accessibilityAddTraits(.isHeader)
            }
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                ProgressView(value: trip.narrator.progress())
                    .tint(Palette.sign)
                    .accessibilityLabel("Story progress")
                    .accessibilityValue("\(Int(trip.narrator.progress() * 100)) percent")
            }
            Button("I'm a passenger: show more") { trip.showMore() }
                .font(.headline)
                .foregroundStyle(Palette.ink(scheme))
                .underline()
                .frame(minHeight: 44)
        }
    }

    /// Calm: the next place and how far off, the speed, one status line.
    private var betweenPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HighwaySign {
                VStack(alignment: .leading, spacing: 4) {
                    if let next = trip.upcomingText {
                        Text(next)
                            .font(.system(size: 26, weight: .bold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    } else {
                        Text("Listening for places")
                            .font(.system(size: 26, weight: .bold))
                    }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                if let state = trip.location.lastState {
                    Text(Format.speed(state.speed, units: trip.preferences.value.units))
                        .font(.system(size: 34, weight: .heavy).monospacedDigit())
                        .foregroundStyle(Palette.ink(scheme))
                }
                Spacer()
            }
            statusLine(statusText, systemImage: statusSymbol)
        }
    }

    private var quietPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HighwaySign {
                Label("Quiet until \(Format.time(trip.quietUntil ?? .now))", systemImage: "moon.zzz.fill")
                    .font(.system(size: 30, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            Button { trip.resume() } label: { Label("Resume", systemImage: "speaker.wave.2.fill") }
                .buttonStyle(DrivingButtonStyle(prominent: true))
        }
    }

    private var weakSignalPanel: some View {
        statusLine("Weak GPS. Stories wait until the signal is back.", systemImage: "location.slash")
            .font(.title2.bold())
    }

    private func statusLine(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.headline)
            .foregroundStyle(Palette.dim(scheme))
            .lineLimit(2)
    }

    /// One line: a notice, offline, or how many places are nearby.
    private var statusText: String {
        if let notice = trip.noticeText { return notice }
        let repo = trip.repository
        if !trip.preferences.value.includeWikipedia { return "Hand-picked stories only" }
        if repo.lastError != nil { return "Offline: hand-picked stories only" }
        guard repo.lastLookupAt != nil else { return "Looking for places nearby…" }
        return "\(repo.lastLookupCount) places nearby"
    }

    private var statusSymbol: String {
        if trip.noticeText != nil { return "info.circle" }
        return trip.repository.lastError == nil ? "dot.radiowaves.up.forward" : "wifi.slash"
    }

    // MARK: - The four controls

    private func controls(columns: Int) -> some View {
        let grid = Array(repeating: GridItem(.flexible(), spacing: 12), count: columns)
        return LazyVGrid(columns: grid, spacing: 12) {
            Button { trip.replay() } label: { Label("Replay", systemImage: "arrow.counterclockwise") }
                .disabled(trip.current == nil)
            Button { trip.skip() } label: { Label("Skip", systemImage: "forward.fill") }
                .disabled(!trip.isTellingStory)
            Button { trip.quiet(minutes: 30) } label: { Label("Quiet", systemImage: "moon.zzz") }
                .accessibilityHint("No stories for 30 minutes")
            Button { trip.whatsAround() } label: { Label("What's around?", systemImage: "binoculars.fill") }
                .accessibilityLabel("What's around here?")
        }
        .buttonStyle(DrivingButtonStyle())
    }

    // MARK: - Map and toolbar

    private var map: some View {
        DriveMap()
    }

    /// The trip log, End trip and settings are always up here, unless "Lock while moving" is on,
    /// which hides the log and settings until the car stops. End trip never hides.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        let locked = lockWhileMoving && trip.motion == .moving && trip.isActive
        if !locked {
            ToolbarItem(placement: .topBarLeading) {
                Button { showingLog = true } label: { Image(systemName: "list.bullet.rectangle") }
                    .accessibilityLabel("Trip log")
            }
        }
        ToolbarItem(placement: .principal) {
            if trip.isActive {
                Button("End trip", role: .destructive) { trip.endTrip() }
                    .font(.headline)
            } else {
                Text("Roadtrip Guide").font(.headline)
            }
        }
        if !locked {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                    .accessibilityLabel("Preferences")
            }
        }
    }

    private var onboardingBinding: Binding<Bool> {
        Binding(get: { !trip.preferences.hasOnboarded },
                set: { trip.preferences.hasOnboarded = !$0 })
    }
}

/// The map: follows the car, heading up, with nearby places marked.
struct DriveMap: View {
    @Environment(TripModel.self) private var trip
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)

    var body: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(trip.repository.pois) { poi in
                Annotation(poi.displayTitle, coordinate: CLLocationCoordinate2D(poi.coordinate)) {
                    Image(systemName: poi.kind.symbol)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(poi.source == .curated ? Palette.sign : Color.blue, in: Circle())
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .accessibilityLabel("Map of nearby places")
    }
}
