import SwiftUI

@main
struct RoadtripGuideApp: App {
    @State private var trip = TripModel()

    var body: some Scene {
        WindowGroup {
            DriveView()
                .environment(trip)
        }
    }
}
