import Foundation

/// One recorded GPS fix.
public struct TrackPoint: Equatable, Sendable {
    public var coordinate: Coordinate
    public var time: Date
    /// Meters per second, when the phone reported it.
    public var speed: Double?
    /// Degrees from true north, when the phone reported it.
    public var course: Double?

    public init(coordinate: Coordinate, time: Date, speed: Double? = nil, course: Double? = nil) {
        self.coordinate = coordinate
        self.time = time
        self.speed = speed
        self.course = course
    }
}

/// Reads and writes drives as GPX, the format Xcode, Maps tools and most GPS apps use.
/// Speed and course go in each point's `<extensions>`, so a replay is exactly what the phone saw.
public enum GPX {
    public static func document(name: String, points: [TrackPoint]) -> String {
        header(name: name) + points.map(line).joined() + footer
    }

    /// The start of a file, for writing a drive as it happens: `header`, then a `line` per fix, then `footer`.
    public static func header(name: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Roadtrip Guide" xmlns="http://www.topografix.com/GPX/1/1">
          <trk><name>\(escape(name))</name><trkseg>

        """
    }

    public static let footer = "  </trkseg></trk>\n</gpx>\n"

    public static func line(_ p: TrackPoint) -> String {
        var out = String(format: "    <trkpt lat=\"%.6f\" lon=\"%.6f\">", p.coordinate.latitude, p.coordinate.longitude)
        out += "<time>\(timeFormatter.string(from: p.time))</time>"
        if p.speed != nil || p.course != nil {
            out += "<extensions>"
            if let speed = p.speed { out += String(format: "<speed>%.2f</speed>", speed) }
            if let course = p.course { out += String(format: "<course>%.1f</course>", course) }
            out += "</extensions>"
        }
        return out + "</trkpt>\n"
    }

    /// Track or waypoint fixes, in order. Points without a time are spaced one second apart.
    public static func parse(_ text: String) -> [TrackPoint] {
        var points: [TrackPoint] = []
        let pattern = #"<(trkpt|wpt|rtept)\s+([^>]*?)/?>(.*?)(</\1>|(?=<(?:trkpt|wpt|rtept)\b)|$)"#
        let attrs = #"(lat|lon)\s*=\s*["']([-0-9.]+)["']"#
        for match in text.gpxMatches(pattern, dotAll: true) {
            var lat: Double?, lon: Double?
            for a in match[2].gpxMatches(attrs) {
                if a[1] == "lat" { lat = Double(a[2]) } else { lon = Double(a[2]) }
            }
            guard let lat, let lon else { continue }
            let body = match[3]
            let time = tag("time", in: body).flatMap(parseTime)
                ?? points.last.map { $0.time.addingTimeInterval(1) } ?? Date(timeIntervalSince1970: 0)
            points.append(TrackPoint(coordinate: Coordinate(latitude: lat, longitude: lon), time: time,
                                     speed: tag("speed", in: body).flatMap(Double.init),
                                     course: tag("course", in: body).flatMap(Double.init)))
        }
        return points
    }

    /// Fills gaps longer than `maxGap` seconds with evenly spaced points, so a sparse route
    /// (one point a minute, like Xcode's sample files) replays as a smooth drive.
    public static func densify(_ points: [TrackPoint], maxGap: TimeInterval = 2) -> [TrackPoint] {
        guard var previous = points.first else { return [] }
        var out = [previous]
        for p in points.dropFirst() {
            let gap = p.time.timeIntervalSince(previous.time)
            if gap > maxGap {
                let steps = Int((gap / maxGap).rounded(.up))
                for i in 1..<steps {
                    let f = Double(i) / Double(steps)
                    let c = Coordinate(latitude: previous.coordinate.latitude + (p.coordinate.latitude - previous.coordinate.latitude) * f,
                                       longitude: previous.coordinate.longitude + (p.coordinate.longitude - previous.coordinate.longitude) * f)
                    out.append(TrackPoint(coordinate: c, time: previous.time.addingTimeInterval(gap * f)))
                }
            }
            out.append(p)
            previous = p
        }
        return out
    }

    /// Vehicle states for replay. Fills in speed and course from neighboring points when missing.
    public static func states(from points: [TrackPoint]) -> [VehicleState] {
        var states: [VehicleState] = []
        for (i, p) in points.enumerated() {
            var speed = p.speed ?? -1
            var course = p.course ?? -1
            if i > 0 {
                let prev = points[i - 1]
                let moved = Geo.distance(prev.coordinate, p.coordinate)
                let elapsed = p.time.timeIntervalSince(prev.time)
                if speed < 0, elapsed > 0 { speed = moved / elapsed }
                if course < 0, moved > 5 { course = Geo.bearing(from: prev.coordinate, to: p.coordinate) }
                if course < 0, let last = states.last, last.course >= 0 { course = last.course }
            }
            states.append(VehicleState(coordinate: p.coordinate, speed: speed, course: course, timestamp: p.time))
        }
        return states
    }

    private static func tag(_ name: String, in body: String) -> String? {
        body.gpxMatches("<\(name)>\\s*([^<]*?)\\s*</\(name)>").first?[1]
    }

    private static func parseTime(_ s: String) -> Date? {
        timeFormatter.date(from: s) ?? fractionalFormatter.date(from: s)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
    }

    nonisolated(unsafe) private static let timeFormatter = ISO8601DateFormatter()
    nonisolated(unsafe) private static let fractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

private extension String {
    /// Every match's capture groups (index 0 is the whole match).
    func gpxMatches(_ pattern: String, dotAll: Bool = false) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: dotAll ? [.dotMatchesLineSeparators] : []) else { return [] }
        let ns = self as NSString
        return re.matches(in: self, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }
}
