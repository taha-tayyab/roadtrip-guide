import RoadtripCore
import SwiftUI

/// The whole story, for when the car is parked or a passenger asks: photo and credit, full text,
/// Read more, Save, Open in Maps, and Wikipedia's attribution and license.
struct StoryDetailView: View {
    let narration: Narration
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @State private var photo: WikipediaPhoto?

    init(narration: Narration) {
        self.narration = narration
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let photo {
                    AsyncImage(url: photo.imageURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Palette.panel(scheme)
                    }
                    .frame(maxWidth: .infinity, minHeight: 200, maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .accessibilityLabel("Photo of \(title)")
                    if let filePage = photo.filePage {
                        Link("Photo: Wikimedia Commons (author and license)", destination: filePage)
                            .font(.footnote)
                            .foregroundStyle(Palette.dim(scheme))
                    }
                }

                HighwaySign {
                    Text(title)
                        .font(.system(size: 34, weight: .bold))
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                }

                Text(narration.fullText ?? narration.text)
                    .font(.title3)
                    .foregroundStyle(Palette.ink(scheme))
                    .fixedSize(horizontal: false, vertical: true)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    Button { trip.toggleSaved(narration) } label: {
                        trip.isSaved(narration.poiID) ? Label("Saved", systemImage: "bookmark.fill")
                                                      : Label("Save", systemImage: "bookmark")
                    }
                    Button { trip.replay(narration) } label: { Label("Replay", systemImage: "arrow.counterclockwise") }
                    if let c = narration.coordinate, let maps = Format.mapsURL(title: title, at: c) {
                        Button { openURL(maps) } label: { Label("Open in Maps", systemImage: "map") }
                    }
                    if let url = narration.sourceURL {
                        Button { openURL(url) } label: { Label("Read more", systemImage: "book") }
                    }
                }
                .buttonStyle(DrivingButtonStyle())

                Attribution(narration: narration)

                Button { trip.closeDetail() } label: { Label("Close", systemImage: "xmark") }
                    .buttonStyle(DrivingButtonStyle(prominent: true))
            }
            .padding()
        }
        .task(id: narration.id) {
            photo = await WikipediaPhoto.load(for: narration.sourceURL)
        }
    }

    private var title: String { narration.displayTitle ?? narration.title }
}

/// Wikipedia's license asks for credit and a link wherever its text is shown.
struct Attribution: View {
    let narration: Narration
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if narration.source == .wikipedia {
                Text("Text from Wikipedia, available under CC BY-SA 4.0.")
            } else {
                Text("Story written for Roadtrip Guide. Photo and Read more from Wikipedia.")
            }
            HStack(spacing: 16) {
                if let url = narration.sourceURL { Link("Wikipedia article", destination: url) }
                Link("License", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
            }
        }
        .font(.footnote)
        .foregroundStyle(Palette.dim(scheme))
    }
}

/// A place's lead photo, from Wikipedia's page summary.
struct WikipediaPhoto: Equatable {
    var imageURL: URL
    /// The image's own page, which names its author and license.
    var filePage: URL?

    private struct Summary: Decodable {
        struct Image: Decodable { var source: URL }
        var thumbnail: Image?
        var originalimage: Image?
    }

    static func load(for article: URL?) async -> WikipediaPhoto? {
        guard let article, article.host?.hasSuffix("wikipedia.org") == true,
              let title = article.pathComponents.last,
              let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(encoded)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("RoadtripGuide/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let response = try? await URLSession.shared.data(for: request),
              let summary = try? JSONDecoder().decode(Summary.self, from: response.0),
              let image = summary.thumbnail?.source ?? summary.originalimage?.source else { return nil }
        return WikipediaPhoto(imageURL: image, filePage: filePage(for: summary.originalimage?.source ?? image))
    }

    /// upload.wikimedia.org/wikipedia/commons/a/ab/Name.jpg → commons.wikimedia.org/wiki/File:Name.jpg
    static func filePage(for image: URL) -> URL? {
        let parts = image.pathComponents
        guard let wiki = parts.firstIndex(of: "wikipedia"), wiki + 1 < parts.count else { return nil }
        let project = parts[wiki + 1]   // "commons" or "en"
        // Thumbnails end in ".../Name.jpg/320px-Name.jpg": the file name is the folder before.
        let name = parts.contains("thumb") ? parts[parts.count - 2] : parts[parts.count - 1]
        let host = project == "commons" ? "commons.wikimedia.org" : "\(project).wikipedia.org"
        guard let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://\(host)/wiki/File:\(encoded)")
    }
}
