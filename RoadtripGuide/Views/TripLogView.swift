import RoadtripCore
import SwiftUI

/// Everything narrated this trip, newest first.
struct TripLogView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if trip.log.isEmpty {
                    ContentUnavailableView("Nothing yet", systemImage: "car",
                                           description: Text("Stories you hear on this trip will show up here."))
                } else {
                    List(trip.log) { narration in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(narration.title).font(.headline)
                                Spacer()
                                Text(narration.timestamp, style: .time)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(narration.text).font(.subheadline)
                            if let url = narration.sourceURL {
                                Link("Read more", destination: url).font(.caption)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Trip log")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { DrivesView() } label: { Label("Recorded drives", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                }
            }
        }
    }
}
