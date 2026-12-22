import CryptoKit
import Foundation
import Observation
import RoadtripCore
import Security

/// Natural audio for stories that have no recording (Wikipedia places, towns), made by the
/// Roadtrip Guide voice server (server/voice_server.py) in the same voice as the recorded stops,
/// so the voice never switches mid-trip while online (A3).
///
/// Audio is asked for a few minutes before it's needed and kept on the phone, so replays and the
/// drive home work offline (E9). With no server, or offline and not yet cached, the phone's voice reads it.
@MainActor
@Observable
final class VoiceService {
    /// The server's address, e.g. https://voice.example.com. Empty means phone voice only.
    var serverURL: String {
        didSet {
            UserDefaults.standard.set(serverURL, forKey: Self.serverKey)
            failedAt = nil
        }
    }

    /// Optional access token, if the server sets ROADTRIP_VOICE_TOKEN. Kept in the Keychain.
    var token: String {
        get { Keychain.read(Self.tokenAccount) ?? "" }
        set { Keychain.write(newValue, account: Self.tokenAccount); tokenVersion += 1 }
    }

    /// When the server last failed, and why, for the status line in Preferences.
    private(set) var lastError: String?
    private(set) var tokenVersion = 0

    var isConfigured: Bool { endpoint != nil }

    /// After a failure, don't ask again for a little while: offline, the phone's voice takes over
    /// at once instead of every story waiting for a request that won't work.
    @ObservationIgnored private var failedAt: Date?
    private static let retryAfter: TimeInterval = 20
    @ObservationIgnored private var inFlight: [String: Task<String?, Never>] = [:]
    @ObservationIgnored private var index: [String: ClipTiming] = [:]
    @ObservationIgnored private let folder: URL

    private static let serverKey = "voice.server"
    private static let tokenAccount = "voice.token"
    /// Keep at most this many generated clips (about 60 KB each).
    private static let maxClips = 3000

    init() {
        let bundled = Bundle.main.object(forInfoDictionaryKey: "RoadtripVoiceServer") as? String ?? ""
        serverURL = UserDefaults.standard.string(forKey: Self.serverKey) ?? bundled
        folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([String: ClipTiming].self, from: data) {
            // Drop entries whose file iOS has cleared from the cache.
            index = saved.filter { FileManager.default.fileExists(atPath: fileURL($0.key).path) }
        }
    }

    // MARK: - Clips

    /// The clip name for this text, read at this speed. Same text, same clip.
    static func clipName(text: String, speed: Double) -> String {
        let digest = SHA256.hash(data: Data("af_heart|\(String(format: "%.2f", speed))|\(text)".utf8))
        return "gen." + digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// File and timing of a generated clip already on the phone.
    func clip(_ name: String) -> (url: URL, timing: ClipTiming)? {
        guard let timing = index[name] else { return nil }
        return (fileURL(name), timing)
    }

    /// The clip's name if it's already on the phone.
    func cached(text: String, speed: Double) -> String? {
        let name = Self.clipName(text: text, speed: speed)
        return index[name] != nil ? name : nil
    }

    /// Makes sure the clip is on the phone, asking the server if needed. Nil if it can't be had.
    /// Asking twice for the same text waits for the same request.
    @discardableResult
    func prepare(text: String, speed: Double) async -> String? {
        let name = Self.clipName(text: text, speed: speed)
        if index[name] != nil { return name }
        if let running = inFlight[name] { return await running.value }
        guard let endpoint else { return nil }
        if let failedAt, Date().timeIntervalSince(failedAt) < Self.retryAfter { return nil }
        let token = self.token
        let task = Task<String?, Never> { [weak self] in
            guard let self else { return nil }
            defer { self.inFlight[name] = nil }
            do {
                let (audio, timing) = try await Self.fetch(endpoint: endpoint, token: token, text: text, speed: speed)
                try audio.write(to: self.fileURL(name), options: .atomic)
                self.index[name] = timing
                self.lastError = nil
                self.failedAt = nil
                self.saveIndex()
                return name
            } catch {
                self.lastError = error.localizedDescription
                self.failedAt = Date()
                return nil
            }
        }
        inFlight[name] = task
        return await task.value
    }

    /// Every clip, or nil if any can't be had within `timeout` seconds.
    func prepareAll(_ texts: [String], speed: Double, timeout: Double) async -> [String]? {
        await withTaskGroup(of: [String]?.self) { group in
            group.addTask { @MainActor in
                var names: [String] = []
                for text in texts {
                    guard let name = await self.prepare(text: text, speed: speed) else { return nil }
                    names.append(name)
                }
                return names
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeout))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    // MARK: - Server

    private var endpoint: URL? {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var url = URL(string: trimmed), url.scheme == "https" || url.scheme == "http" else {
            return nil
        }
        url.append(path: "v1/speech")
        return url
    }

    enum VoiceError: LocalizedError {
        case server(Int)
        var errorDescription: String? {
            switch self {
            case .server(401): "The voice server wants a token"
            case .server(429): "The voice server is busy"
            case .server(let code): "The voice server answered \(code)"
            }
        }
    }

    private nonisolated static func fetch(endpoint: URL, token: String, text: String,
                                          speed: Double) async throws -> (Data, ClipTiming) {
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text, "speed": speed])
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        guard let http, http.statusCode == 200, !data.isEmpty else { throw VoiceError.server(http?.statusCode ?? 0) }
        let duration = Double(http.value(forHTTPHeaderField: "X-Duration") ?? "") ?? 0
        let starts = (http.value(forHTTPHeaderField: "X-Sentence-Starts") ?? "0")
            .split(separator: ",").compactMap { Double($0) }
        return (data, ClipTiming(d: duration, s: starts.isEmpty ? [0] : starts))
    }

    // MARK: - Files

    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    private func fileURL(_ name: String) -> URL { folder.appendingPathComponent(name + ".mp3") }

    private func saveIndex() {
        if index.count > Self.maxClips { evictOldest() }
        if let data = try? JSONEncoder().encode(index) { try? data.write(to: indexURL, options: .atomic) }
    }

    private func evictOldest() {
        let dated = index.keys.map { name -> (String, Date) in
            let date = (try? fileURL(name).resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            return (name, date)
        }
        for (name, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(index.count - Self.maxClips) {
            try? FileManager.default.removeItem(at: fileURL(name))
            index[name] = nil
        }
    }
}

/// The voice server token, kept in the Keychain rather than in settings.
enum Keychain {
    private static let service = "RoadtripGuide"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}
