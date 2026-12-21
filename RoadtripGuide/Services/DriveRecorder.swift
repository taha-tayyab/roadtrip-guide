import Foundation
import RoadtripCore

/// Saves each real drive's GPS trail as a GPX file in the app's Documents/Drives folder,
/// so it can be replayed later at a desk, or shared and opened in Xcode or a map tool.
/// Fixes are appended in batches; a drive cut short by a crash is still readable.
@MainActor
final class DriveRecorder {
    private var handle: FileHandle?
    private var pending: [TrackPoint] = []
    private var count = 0
    private var fileURL: URL?

    static var folder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Drives", isDirectory: true)
    }

    /// Recorded drives, newest first.
    static func drives() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return files.filter { $0.pathExtension == "gpx" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return a > b
        }
    }

    func begin(at date: Date = Date()) {
        finish()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HHmm"
        let name = "Drive \(formatter.string(from: date))"
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            let url = Self.folder.appendingPathComponent("\(name).gpx")
            try GPX.header(name: name).write(to: url, atomically: true, encoding: .utf8)
            handle = try FileHandle(forWritingTo: url)
            try handle?.seekToEnd()
            fileURL = url
            count = 0
        } catch {
            print("Drive recorder: \(error.localizedDescription)")
            handle = nil
        }
    }

    func add(_ state: VehicleState) {
        guard handle != nil else { return }
        pending.append(TrackPoint(coordinate: state.coordinate, time: state.timestamp,
                                  speed: state.speed >= 0 ? state.speed : nil,
                                  course: state.course >= 0 ? state.course : nil))
        count += 1
        if pending.count >= 20 { flush() }
    }

    /// Closes the file. Drives with almost nothing in them aren't kept.
    func finish() {
        guard let handle else { return }
        flush()
        try? handle.write(contentsOf: Data(GPX.footer.utf8))
        try? handle.close()
        self.handle = nil
        if count < 10, let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        fileURL = nil
    }

    private func flush() {
        guard let handle, !pending.isEmpty else { return }
        try? handle.write(contentsOf: Data(pending.map(GPX.line).joined().utf8))
        pending.removeAll()
    }
}
