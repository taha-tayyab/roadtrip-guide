import MapKit
import RoadtripCore
import SwiftUI

/// The driving screen. One state at a time (see `DriveScreen`); while moving it shows at most a
/// direction, a title and one status line, with four big controls and no pop-ups. The map fills
/// the screen and everything else floats over it on Liquid Glass.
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
                .toolbar(isDriving ? .hidden : .visible, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $showingSettings) { PreferencesView() }
                .sheet(isPresented: $showingLog) { TripLogView() }
                .fullScreenCover(isPresented: onboardingBinding) { OnboardingView() }
        }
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

    private var isDriving: Bool {
        switch trip.screen {
        case .between, .story, .quiet, .weakSignal: true
        case .ready, .ended, .detail: false
        }
    }

    // MARK: - Moving layouts

    /// Portrait: the top bar, then the state card and the four controls along the bottom.
    /// Landscape: state on the left, controls on the passenger edge. Large text drops the map,
    /// never the title.
    @ViewBuilder
    private func driving(_ screen: DriveScreen) -> some View {
        let showMap = !typeSize.isAccessibilitySize
        ZStack {
            if showMap { DriveMap().ignoresSafeArea() }
            if verticalSize == .compact {
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 12) {
                        topBar
                        Spacer(minLength: 0)
                        GlassGroup { stateCard(screen) }
                    }
                    .frame(maxWidth: 460)
                    Spacer(minLength: 0)
                    GlassGroup { controls(columns: 1) }
                        .frame(width: 140)
                }
                .padding(12)
            } else {
                VStack(spacing: 10) {
                    topBar
                    Spacer(minLength: 0)
                    GlassGroup {
                        VStack(spacing: 10) {
                            stateCard(screen)
                            controls(columns: typeSize > .xLarge ? 2 : 4)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
    }

    /// End trip, the speed, the trip log and settings. "Lock settings while moving" hides the
    /// log and settings while moving; End trip never hides.
    private var topBar: some View {
        let locked = lockWhileMoving && trip.motion == .moving && trip.isActive
        return GlassGroup {
            HStack(spacing: 8) {
                if trip.isActive {
                    Button { trip.endTrip() } label: {
                        Label("End trip", systemImage: "xmark")
                            .font(.headline)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .contentShape(Capsule())
                    }
                    .glass(Capsule(), interactive: true)
                }
                Spacer(minLength: 0)
                if let state = trip.location.lastState {
                    Text(Format.speed(state.speed, units: trip.preferences.value.units))
                        .font(.system(size: 22, weight: .heavy).monospacedDigit())
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .glass(Capsule())
                        .accessibilityLabel("Speed")
                        .accessibilityValue(Format.speed(state.speed, units: trip.preferences.value.units))
                }
                Spacer(minLength: 0)
                if !locked {
                    roundButton("list.bullet", label: "Trip log") { showingLog = true }
                    roundButton("slider.horizontal.3", label: "Preferences") { showingSettings = true }
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.ink(scheme))
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .glass(Circle(), interactive: true)
        .accessibilityLabel(label)
    }

    /// The one card over the map: what's next, the story playing, or Quiet.
    private func stateCard(_ screen: DriveScreen) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let drive = trip.replayingDrive {
                eyebrow("Replaying \(drive)", color: Palette.caution(scheme))
            }
            switch screen {
            case .story: storyPanel
            case .quiet: quietPanel
            case .weakSignal: weakSignalPanel
            default: betweenPanel
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Palette.ink(scheme))
        .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private func eyebrow(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .bold))
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(color)
            .lineLimit(1)
    }

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 36

    /// The place's photo, the side badge with words, the title, and progress. The badge's arrow
    /// points at the place as the car moves, not just at the side it started on.
    @ViewBuilder
    private var storyPanel: some View {
        if let n = trip.current {
            if verticalSize != .compact {
                PlacePhoto(narration: n)
            }
            if trip.isSignalWeak {
                statusLine("Weak GPS: sides paused", systemImage: "location.slash")
            } else {
                let crossing = n.isCrossing == true
                let bearing = crossing ? nil : n.coordinate.flatMap { trip.liveBearing(to: $0) }
                HStack(spacing: 12) {
                    Group {
                        if let bearing {
                            Image(systemName: "arrow.up")
                                .rotationEffect(.degrees(bearing))
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: bearing)
                        } else {
                            Image(systemName: SideArrow.symbol(side: n.side, isCrossing: crossing))
                        }
                    }
                        .font(.system(size: 28, weight: .black))
                        .foregroundStyle(Palette.onAccent(scheme))
                        .frame(width: 56, height: 56)
                        .background(Palette.accent(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityHidden(true)
                    Text(SideArrow.words(side: n.side, isCrossing: crossing))
                        .font(.system(size: 22, weight: .heavy))
                        .textCase(.uppercase)
                        .foregroundStyle(Palette.accent(scheme))
                }
                .accessibilityElement(children: .combine)
            }
            Text(n.displayTitle ?? n.title)
                .font(.system(size: titleSize, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                ProgressView(value: trip.narrator.progress())
                    .tint(Palette.accent(scheme))
                    .accessibilityLabel("Story progress")
                    .accessibilityValue("\(Int(trip.narrator.progress() * 100)) percent")
            }
            Button("I'm a passenger: show more") { trip.showMore() }
                .font(.headline)
                .foregroundStyle(Palette.dim(scheme))
                .frame(minHeight: 44)
        }
    }

    /// Calm: the next place, one status line.
    private var betweenPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            eyebrow("Up next", color: Palette.accent(scheme))
            Text(trip.upcomingText ?? "Listening for places")
                .font(.system(size: 28, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            statusLine(statusText, systemImage: statusSymbol)
        }
    }

    private var quietPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            eyebrow("Quiet", color: Palette.dim(scheme))
            Label("Until \(Format.time(trip.quietUntil ?? .now))", systemImage: "moon.zzz.fill")
                .font(.system(size: 28, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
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
        let grid = Array(repeating: GridItem(.flexible(), spacing: 8), count: columns)
        return LazyVGrid(columns: grid, spacing: 8) {
            Button { trip.replay() } label: { Label("Replay", systemImage: "arrow.counterclockwise") }
                .disabled(trip.current == nil)
            Button { trip.skip() } label: { Label("Skip", systemImage: "forward.fill") }
                .disabled(!trip.isTellingStory)
            Button { trip.quiet(minutes: 30) } label: { Label("Quiet", systemImage: "moon.zzz") }
                .accessibilityHint("No stories for 30 minutes")
            Button { trip.whatsAround() } label: { Label("Around", systemImage: "binoculars.fill") }
                .buttonStyle(DrivingButtonStyle(prominent: true))
                .accessibilityLabel("What's around here?")
        }
        .buttonStyle(DrivingButtonStyle())
    }

    // MARK: - Map and toolbar

    /// The bar for the start, recap and detail screens; while driving, `topBar` replaces it.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        let locked = lockWhileMoving && trip.motion == .moving && trip.isActive
        if !locked {
            ToolbarItem(placement: .topBarLeading) {
                Button { showingLog = true } label: { Image(systemName: "list.bullet.rectangle") }
                    .accessibilityLabel("Trip log")
            }
        }
        if trip.isActive {
            ToolbarItem(placement: .principal) {
                Button("End trip", role: .destructive) { trip.endTrip() }
                    .font(.headline)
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

/// The place's lead photo from Wikipedia, across the top of the story card. Shows nothing when
/// there isn't one, and nothing offline.
struct PlacePhoto: View {
    let narration: Narration
    @State private var photo: WikipediaPhoto?

    var body: some View {
        Group {
            if let photo {
                AsyncImage(url: photo.imageURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
                .transition(.opacity)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task(id: narration.id) {
            photo = nil
            photo = await WikipediaPhoto.load(for: narration.sourceURL)
        }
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
                        .overlay(Circle().stroke(.white, lineWidth: 1.5))
                }
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls { }
        .accessibilityLabel("Map of nearby places")
    }
}
