import SwiftUI

/// Recorded drives: replay one through the guide at a desk, share it, or delete it.
struct DrivesView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @State private var drives: [URL] = []

    private var samples: [URL] {
        Bundle.main.urls(forResourcesWithExtension: "gpx", subdirectory: nil) ?? []
    }

    var body: some View {
        List {
            Section {
                if drives.isEmpty {
                    Text("Every trip you start is recorded here, so you can replay it later.")
                        .foregroundStyle(.secondary)
                }
                ForEach(drives, id: \.self) { url in
                    row(url, canShare: true)
                }
                .onDelete { offsets in
                    for i in offsets { try? FileManager.default.removeItem(at: drives[i]) }
                    drives = DriveRecorder.drives()
                }
            } header: {
                Text("Your drives")
            } footer: {
                Text("A replay uses its own memory: it won't use up or repeat stories on your real trip.")
            }

            if !samples.isEmpty {
                Section("Sample routes") {
                    ForEach(samples, id: \.self) { url in
                        row(url, canShare: false)
                    }
                }
            }
        }
        .navigationTitle("Recorded drives")
        .onAppear { drives = DriveRecorder.drives() }
    }

    private func row(_ url: URL, canShare: Bool) -> some View {
        HStack {
            Text(url.deletingPathExtension().lastPathComponent)
            Spacer()
            if canShare {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                    .buttonStyle(.borderless)
            }
            Menu {
                ForEach([1.0, 4.0, 8.0], id: \.self) { factor in
                    Button("Replay at \(Int(factor))×") {
                        trip.replayDrive(url, speedFactor: factor)
                        dismiss()
                    }
                }
            } label: {
                Label("Replay", systemImage: "play.fill")
            }
            .buttonStyle(.bordered)
        }
    }
}
