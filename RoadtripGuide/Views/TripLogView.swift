import RoadtripCore
import SwiftUI

/// Everything narrated this trip, newest first, with Replay, Save and Open in Maps.
/// Saved places stay at the top, across trips.
struct TripLogView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                if trip.log.isEmpty && trip.saved.isEmpty {
                    ContentUnavailableView("Nothing yet", systemImage: "car",
                                           description: Text("Stories you hear on this trip will show up here."))
                } else {
                    List {
                        if !trip.saved.isEmpty {
                            Section("Saved places") {
                                ForEach(trip.saved) { place in savedRow(place) }
                                    .onDelete { trip.unsave(at: $0) }
                            }
                        }
                        if !trip.log.isEmpty {
                            Section("This trip") {
                                ForEach(trip.log) { narration in storyRow(narration) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Trip log")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { DrivesView() } label: {
                        Label("Recorded drives", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                }
            }
        }
    }

    private func storyRow(_ n: Narration) -> some View {
        let title = n.displayTitle ?? n.title
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text(n.timestamp, style: .time).font(.caption)
            }
            Text(n.fullText ?? n.text).font(.subheadline)
            HStack(spacing: 20) {
                Button { trip.replay(n) } label: { Label("Replay", systemImage: "arrow.counterclockwise") }
                Button { trip.toggleSaved(n) } label: {
                    trip.isSaved(n.poiID) ? Label("Saved", systemImage: "bookmark.fill") : Label("Save", systemImage: "bookmark")
                }
                if let c = n.coordinate, let maps = Format.mapsURL(title: title, at: c) {
                    Button { openURL(maps) } label: { Label("Maps", systemImage: "map") }
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.semibold))
            .labelStyle(.titleAndIcon)
            Attribution(narration: n)
        }
        .padding(.vertical, 4)
    }

    private func savedRow(_ place: SavedPlace) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.title).font(.headline)
                Text("Saved \(place.savedAt.formatted(date: .abbreviated, time: .omitted))").font(.caption)
            }
            Spacer()
            if let c = place.coordinate, let maps = Format.mapsURL(title: place.title, at: c) {
                Button { openURL(maps) } label: { Image(systemName: "map") }
                    .accessibilityLabel("Open \(place.title) in Maps")
                    .buttonStyle(.borderless)
            }
            if let url = place.url {
                Button { openURL(url) } label: { Image(systemName: "book") }
                    .accessibilityLabel("Read more about \(place.title)")
                    .buttonStyle(.borderless)
            }
        }
    }
}
