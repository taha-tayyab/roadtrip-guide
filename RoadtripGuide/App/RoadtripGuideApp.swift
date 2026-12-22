import SwiftUI

@main
struct RoadtripGuideApp: App {
    @State private var trip = TripModel.shared

    var body: some Scene {
        WindowGroup {
            DriveView()
                .environment(trip)
        }
    }
}
