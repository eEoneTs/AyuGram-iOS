import Foundation
import UIKit
import AVFoundation
import MediaPlayer

public struct InsuMusicTrack: Codable, Equatable {
    public let id: String
    public let title: String
    public let artist: String
    public let album: String
    public let duration: Int
    public let coverUrl: String
    public let streamUrl: String

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case artist
        case album
        case duration
        case coverUrl = "cover_url"
        case streamUrl = "stream_url"
    }

    public init(id: String, title: String, artist: String, album: String, duration: Int, coverUrl: String, streamUrl: String) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.coverUrl = coverUrl
        self.streamUrl = streamUrl
    }
}

private struct InsuMusicSearchResponse: Codable {
    let tracks: [InsuMusicTrack]
}

public final class InsuMusicEngine: NSObject, AyuSpotifyBackend {
    public static let shared = InsuMusicEngine()
    public static let stateDidChange = Notification.Name("InsuMusic.stateDidChange")
    public static let tabVisibilityDidChange = Notification.Name("InsuMusic.tabVisibilityDidChange")
    public static let willStartPlayback = Notification.Name("InsuMusic.willStartPlayback")

    private static let baseURL = "https://music.insuteam.xyz"
    private static let apiKey = "__INSU_MUSIC_KEY__"
    private static let savedDefaultsKey = "insumusic.savedTracks"

    private let imageCache = NSCache<NSString, UIImage>()
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var timeControlObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var preloadedTrackId: String?
    private var preloadedItem: AVPlayerItem?
    private var isExtendingQueueForPreload = false
    private var remoteCommandsConfigured = false

    public private(set) var queue: [InsuMusicTrack] = []
    public private(set) var currentIndex: Int = 0
    public private(set) var isPlaying: Bool = false
    public private(set) var isShuffling: Bool = false
    public private(set) var repeatMode: AyuSpotifyRepeatMode = .off
    public private(set) var contextTitle: String = "InsuMusic"

    public var currentTrack: InsuMusicTrack? {
        guard self.currentIndex >= 0, self.currentIndex < self.queue.count else {
            return nil
        }
        return self.queue[self.currentIndex]
    }

    public var savedTracks: [InsuMusicTrack] {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.savedDefaultsKey),
                  let decoded = try? JSONDecoder().decode([InsuMusicTrack].self, from: data) else {
                return []
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.savedDefaultsKey)
            }
            NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
        }
    }

    private override init() {
        super.init()
    }

    // MARK: - Search & Artwork

    public func search(query: String, completion: @escaping ([InsuMusicTrack], String?) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(Self.baseURL)/search?q=\(encoded)&limit=40") else {
            DispatchQueue.main.async { completion([], nil) }
            return
        }
        self.fetchTracks(from: url, completion: completion)
    }

    public func fetchCharts(completion: @escaping ([InsuMusicTrack], String?) -> Void) {
        guard let url = URL(string: "\(Self.baseURL)/charts?limit=30") else {
            DispatchQueue.main.async { completion([], nil) }
            return
        }
        self.fetchTracks(from: url, completion: completion)
    }

    public func fetchRadio(seedTrackId: String, completion: @escaping ([InsuMusicTrack], String?) -> Void) {
        guard let encoded = seedTrackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(Self.baseURL)/radio/\(encoded)?limit=25") else {
            DispatchQueue.main.async { completion([], nil) }
            return
        }
        self.fetchTracks(from: url, completion: completion)
    }

    private func fetchTracks(from url: URL, completion: @escaping ([InsuMusicTrack], String?) -> Void) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15.0
        request.setValue(Self.apiKey, forHTTPHeaderField: "X-Music-Key")

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error {
                DispatchQueue.main.async { completion([], error.localizedDescription) }
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status >= 200 && status < 300, let data else {
                DispatchQueue.main.async { completion([], "HTTP \(status)") }
                return
            }
            do {
                let decoded = try JSONDecoder().decode(InsuMusicSearchResponse.self, from: data)
                DispatchQueue.main.async { completion(decoded.tracks, nil) }
            } catch {
                DispatchQueue.main.async { completion([], "Decode error") }
            }
        }.resume()
    }

    public func loadArtwork(urlString: String, completion: @escaping (UIImage?) -> Void) {
        guard !urlString.isEmpty else {
            completion(nil)
            return
        }
        if let cached = self.imageCache.object(forKey: urlString as NSString) {
            completion(cached)
            return
        }
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let image = data.flatMap { UIImage(data: $0) }
            if let image {
                self?.imageCache.setObject(image, forKey: urlString as NSString)
            }
            DispatchQueue.main.async {
                completion(image)
            }
        }.resume()
    }

    public func downloadTrackFile(track: InsuMusicTrack, completion: @escaping (URL?, String?) -> Void) {
        guard let url = URL(string: track.streamUrl) else {
            DispatchQueue.main.async { completion(nil, "Invalid stream URL") }
            return
        }
        let rawName = track.artist.isEmpty ? track.title : "\(track.artist) - \(track.title)"
        let invalidChars = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let safeBase = rawName.components(separatedBy: invalidChars).joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = (safeBase.isEmpty ? track.id : String(safeBase.prefix(100))) + ".m4a"
        let destURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fileName)

        if FileManager.default.fileExists(atPath: destURL.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: destURL.path),
           let size = attrs[.size] as? NSNumber, size.intValue > 1024 {
            DispatchQueue.main.async { completion(destURL, nil) }
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 60.0
        request.setValue(Self.apiKey, forHTTPHeaderField: "X-Music-Key")

        URLSession.shared.downloadTask(with: request) { tempURL, response, error in
            if let error {
                DispatchQueue.main.async { completion(nil, error.localizedDescription) }
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status >= 200 && status < 300, let tempURL else {
                DispatchQueue.main.async { completion(nil, "HTTP \(status)") }
                return
            }
            do {
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.moveItem(at: tempURL, to: destURL)
                DispatchQueue.main.async { completion(destURL, nil) }
            } catch {
                DispatchQueue.main.async { completion(nil, error.localizedDescription) }
            }
        }.resume()
    }

    // MARK: - Playback

    public func play(track: InsuMusicTrack, queue: [InsuMusicTrack]) {
        self.contextTitle = "InsuMusic"
        self.queue = queue.isEmpty ? [track] : queue
        self.currentIndex = self.queue.firstIndex(where: { $0.id == track.id }) ?? 0
        self.startCurrentTrack()
    }

    public func playAtQueueIndex(_ index: Int) {
        guard index >= 0, index < self.queue.count else {
            return
        }
        self.currentIndex = index
        self.startCurrentTrack()
    }

    public func playRadio(basedOn track: InsuMusicTrack, title: String? = nil) {
        self.contextTitle = title ?? "Радио · \(track.artist)"
        if self.currentTrack?.id != track.id {
            self.queue = [track]
            self.currentIndex = 0
            self.startCurrentTrack()
        } else {
            self.queue = [track]
            self.currentIndex = 0
            self.publishPlayerState()
            NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
        }
        self.fetchRadio(seedTrackId: track.id) { [weak self] tracks, _ in
            guard let self, self.currentTrack?.id == track.id else { return }
            let extra = tracks.filter { $0.id != track.id }
            if !extra.isEmpty {
                self.queue = [track] + extra
                self.currentIndex = 0
                self.publishPlayerState()
                NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
            }
        }
    }

    public func startMyWave(completion: ((String?) -> Void)? = nil) {
        if let seed = self.savedTracks.randomElement() {
            self.playRadio(basedOn: seed, title: "Моя волна · \(seed.artist)")
            completion?(nil)
            return
        }
        if let current = self.currentTrack {
            self.playRadio(basedOn: current, title: "Моя волна · \(current.artist)")
            completion?(nil)
            return
        }
        self.fetchCharts { [weak self] tracks, error in
            guard let self else { return }
            if let seed = tracks.prefix(15).randomElement() {
                self.playRadio(basedOn: seed, title: "Моя волна · \(seed.artist)")
                completion?(nil)
            } else {
                completion?(error ?? "Не удалось запустить волну")
            }
        }
    }

    private func startCurrentTrack() {
        guard let track = self.currentTrack, let url = URL(string: track.streamUrl) else {
            return
        }

        self.configureAudioSession()
        self.configureRemoteCommandsIfNeeded()
        NotificationCenter.default.post(name: Self.willStartPlayback, object: nil)

        AyuSpotify.shared.register(backend: self)
        AyuSpotify.shared.backendDidConnect()

        self.cleanupObservers()

        let item: AVPlayerItem
        if self.preloadedTrackId == track.id, let readyItem = self.preloadedItem {
            item = readyItem
            self.preloadedItem = nil
            self.preloadedTrackId = nil
        } else {
            let asset = AVURLAsset(url: url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": ["X-Music-Key": Self.apiKey]
            ])
            item = AVPlayerItem(asset: asset)
        }
        item.preferredForwardBufferDuration = 5.0
        if self.player == nil {
            self.player = AVPlayer(playerItem: item)
        } else {
            self.player?.replaceCurrentItem(with: item)
        }
        self.player?.play()
        self.isPlaying = true

        self.timeControlObservation = self.player?.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.publishPlayerState()
                self?.updateNowPlayingInfo()
            }
        }

        self.itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if item.status == .failed {
                    self.isPlaying = false
                }
                self.publishPlayerState()
                self.updateNowPlayingInfo()
            }
        }

        self.endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            self?.handleTrackEnded()
        }

        self.timeObserver = self.player?.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1.0, preferredTimescale: 1), queue: .main) { [weak self] _ in
            guard let self else { return }
            self.publishPlayerState()
            self.checkPreloadNextTrack()
            if self.isPlaying, let current = self.currentTrack, current.duration > 0,
               self.currentPositionMs() >= (current.duration * 1000 + 1500) {
                self.handleTrackEnded()
            }
        }

        self.publishPlayerState()
        self.updateNowPlayingInfo()
        NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
    }

    private func checkPreloadNextTrack() {
        guard self.isPlaying, let current = self.currentTrack else {
            return
        }
        let durMs = self.durationMs(for: current)
        let posMs = self.currentPositionMs()
        let remainingSec = Double(durMs - posMs) / 1000.0
        guard durMs > 15000, remainingSec > 0, remainingSec <= 25.0 else {
            return
        }

        if self.currentIndex + 1 < self.queue.count {
            let nextTrack = self.queue[self.currentIndex + 1]
            self.preloadTrack(nextTrack)
        } else if self.repeatMode == .off && !self.isExtendingQueueForPreload {
            self.isExtendingQueueForPreload = true
            self.fetchRadio(seedTrackId: current.id) { [weak self] tracks, _ in
                guard let self else { return }
                self.isExtendingQueueForPreload = false
                let existing = Set(self.queue.map { $0.id })
                let fresh = tracks.filter { !existing.contains($0.id) }
                if !fresh.isEmpty {
                    self.queue.append(contentsOf: fresh)
                    NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
                    if self.currentIndex + 1 < self.queue.count {
                        self.preloadTrack(self.queue[self.currentIndex + 1])
                    }
                }
            }
        }
    }

    private func preloadTrack(_ track: InsuMusicTrack) {
        guard self.preloadedTrackId != track.id, let streamUrl = URL(string: track.streamUrl) else {
            return
        }
        self.preloadedTrackId = track.id

        if let encoded = track.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let prewarmUrl = URL(string: "\(Self.baseURL)/prewarm/\(encoded)") {
            var req = URLRequest(url: prewarmUrl)
            req.timeoutInterval = 15.0
            req.setValue(Self.apiKey, forHTTPHeaderField: "X-Music-Key")
            URLSession.shared.dataTask(with: req).resume()
        }

        let asset = AVURLAsset(url: streamUrl, options: [
            "AVURLAssetHTTPHeaderFieldsKey": ["X-Music-Key": Self.apiKey]
        ])
        asset.loadValuesAsynchronously(forKeys: ["playable", "duration"]) { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.preloadedTrackId == track.id else { return }
                let item = AVPlayerItem(asset: asset)
                item.preferredForwardBufferDuration = 10.0
                self.preloadedItem = item
            }
        }
    }

    private func handleTrackEnded() {
        switch self.repeatMode {
        case .track:
            self.seek(positionMs: 0)
            self.resume()
        case .context, .off:
            if self.currentIndex + 1 < self.queue.count {
                self.skipNext()
            } else if self.repeatMode == .context && !self.queue.isEmpty {
                self.currentIndex = 0
                self.startCurrentTrack()
            } else if let current = self.currentTrack {
                self.extendQueueWithRadioAndAdvance(seed: current)
            } else {
                self.isPlaying = false
                self.publishPlayerState()
                self.updateNowPlayingInfo()
                NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
            }
        }
    }

    private func extendQueueWithRadioAndAdvance(seed: InsuMusicTrack) {
        self.fetchRadio(seedTrackId: seed.id) { [weak self] tracks, _ in
            guard let self else { return }
            let existing = Set(self.queue.map { $0.id })
            let fresh = tracks.filter { !existing.contains($0.id) }
            if !fresh.isEmpty {
                let nextIdx = self.queue.count
                self.queue.append(contentsOf: fresh)
                self.currentIndex = nextIdx
                self.startCurrentTrack()
            } else {
                self.isPlaying = false
                self.publishPlayerState()
                self.updateNowPlayingInfo()
                NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
            }
        }
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
        }
    }

    private func configureRemoteCommandsIfNeeded() {
        guard !self.remoteCommandsConfigured else {
            return
        }
        self.remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.skipNext()
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.skipPrevious()
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let posEvent = event as? MPChangePlaybackPositionCommandEvent {
                self?.seek(positionMs: Int(posEvent.positionTime * 1000.0))
                return .success
            }
            return .commandFailed
        }
    }

    private func cleanupObservers() {
        self.timeControlObservation?.invalidate()
        self.timeControlObservation = nil
        self.itemStatusObservation?.invalidate()
        self.itemStatusObservation = nil
        if let endObserver = self.endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let timeObserver = self.timeObserver {
            self.player?.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
    }

    private func currentPositionMs() -> Int {
        guard let time = self.player?.currentTime(), time.isNumeric else {
            return 0
        }
        let sec = CMTimeGetSeconds(time)
        return sec.isFinite && sec > 0 ? Int(sec * 1000.0) : 0
    }

    private func durationMs(for track: InsuMusicTrack) -> Int {
        let metaMs = track.duration > 0 ? track.duration * 1000 : 0
        if let dur = self.player?.currentItem?.duration, dur.isNumeric {
            let sec = CMTimeGetSeconds(dur)
            if sec.isFinite && sec > 0 {
                let itemMs = Int(sec * 1000.0)
                return metaMs > 0 ? min(itemMs, metaMs + 2000) : itemMs
            }
        }
        return max(1000, metaMs)
    }

    public func isTrackSaved(_ trackId: String) -> Bool {
        return self.savedTracks.contains(where: { $0.id == trackId })
    }

    public func toggleSaved(track: InsuMusicTrack) {
        var list = self.savedTracks
        if let idx = list.firstIndex(where: { $0.id == track.id }) {
            list.remove(at: idx)
        } else {
            list.insert(track, at: 0)
        }
        self.savedTracks = list
        self.publishPlayerState()
    }

    private func publishPlayerState() {
        guard let track = self.currentTrack else {
            return
        }
        let uri = "insumusic:track:\(track.id)"
        let ayuTrack = AyuSpotifyTrack(
            uri: uri,
            name: track.title,
            artist: track.artist,
            album: track.album.isEmpty ? "InsuMusic" : track.album,
            durationMs: self.durationMs(for: track),
            isSaved: self.isTrackSaved(track.id),
            isEpisode: false,
            isAdvertisement: false,
            isExplicit: false
        )
        let effectiveRate: Double = (self.isPlaying && self.player?.timeControlStatus == .playing) ? 1.0 : 0.0
        let state = AyuSpotifyPlayerState(
            track: ayuTrack,
            positionMs: self.currentPositionMs(),
            receivedAt: CACurrentMediaTime(),
            isPaused: !self.isPlaying,
            playbackSpeed: effectiveRate,
            contextTitle: self.contextTitle,
            contextURI: "insumusic:search",
            isShuffling: self.isShuffling,
            repeatMode: self.repeatMode,
            canSkipNext: self.queue.count > 1,
            canSkipPrevious: self.queue.count > 1,
            canSeek: true,
            canToggleShuffle: self.queue.count > 1,
            canRepeatTrack: true,
            canRepeatContext: true
        )
        AyuSpotify.shared.backendDidUpdate(state: state)
    }

    private func updateNowPlayingInfo() {
        guard let track = self.currentTrack else {
            return
        }
        let effectiveRate = (self.isPlaying && self.player?.timeControlStatus == .playing) ? 1.0 : 0.0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album.isEmpty ? "InsuMusic" : track.album,
            MPMediaItemPropertyPlaybackDuration: Double(self.durationMs(for: track)) / 1000.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(self.currentPositionMs()) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: effectiveRate
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        self.loadArtwork(urlString: track.coverUrl) { [weak self] image in
            guard let self, let image, self.currentTrack?.id == track.id else {
                return
            }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            info[MPMediaItemPropertyArtwork] = artwork
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(self.currentPositionMs()) / 1000.0
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    // MARK: - AyuSpotifyBackend

    public var isSpotifyInstalled: Bool {
        return true
    }

    public func configure(clientId: String, redirectURL: URL) {}
    public func authorize() -> Bool { return false }
    public func authorizationResult(from url: URL) -> (token: String?, error: String?) { return (nil, nil) }
    public func connect(token: String) {}
    public func openSpotify(uri: String?) {}

    public func disconnect() {
        self.player?.pause()
        self.isPlaying = false
        self.cleanupObservers()
    }

    public func resume() {
        NotificationCenter.default.post(name: Self.willStartPlayback, object: nil)
        self.configureAudioSession()
        self.player?.play()
        self.isPlaying = true
        self.publishPlayerState()
        self.updateNowPlayingInfo()
        NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
    }

    public func pause() {
        self.player?.pause()
        self.isPlaying = false
        self.publishPlayerState()
        self.updateNowPlayingInfo()
        NotificationCenter.default.post(name: Self.stateDidChange, object: nil)
    }

    public func seek(positionMs: Int) {
        let target = CMTime(seconds: Double(max(0, positionMs)) / 1000.0, preferredTimescale: 1000)
        self.player?.seek(to: target) { [weak self] _ in
            self?.publishPlayerState()
            self?.updateNowPlayingInfo()
        }
    }

    public func skipNext() {
        guard !self.queue.isEmpty else {
            return
        }
        if self.isShuffling && self.queue.count > 1 {
            var next = Int.random(in: 0..<self.queue.count)
            if next == self.currentIndex {
                next = (self.currentIndex + 1) % self.queue.count
            }
            self.currentIndex = next
        } else {
            self.currentIndex = (self.currentIndex + 1) % self.queue.count
        }
        self.startCurrentTrack()
    }

    public func skipPrevious() {
        guard !self.queue.isEmpty else {
            return
        }
        if self.currentPositionMs() > 3000 {
            self.seek(positionMs: 0)
            return
        }
        self.currentIndex = (self.currentIndex - 1 + self.queue.count) % self.queue.count
        self.startCurrentTrack()
    }

    public func setShuffle(_ value: Bool) {
        self.isShuffling = value
        self.publishPlayerState()
    }

    public func setRepeat(_ mode: AyuSpotifyRepeatMode) {
        self.repeatMode = mode
        self.publishPlayerState()
    }

    public func setSaved(uri: String, saved: Bool, completion: @escaping (Bool) -> Void) {
        let trackId = uri.replacingOccurrences(of: "insumusic:track:", with: "")
        var list = self.savedTracks
        if saved {
            if !list.contains(where: { $0.id == trackId }),
               let track = self.queue.first(where: { $0.id == trackId }) ?? self.currentTrack {
                list.insert(track, at: 0)
            }
        } else {
            list.removeAll(where: { $0.id == trackId })
        }
        self.savedTracks = list
        self.publishPlayerState()
        completion(true)
    }

    public func fetchArtwork(trackURI: String, side: CGFloat, completion: @escaping (UIImage?) -> Void) {
        let trackId = trackURI.replacingOccurrences(of: "insumusic:track:", with: "")
        let urlString = self.queue.first(where: { $0.id == trackId })?.coverUrl
            ?? self.savedTracks.first(where: { $0.id == trackId })?.coverUrl
            ?? self.currentTrack?.coverUrl
            ?? ""
        self.loadArtwork(urlString: urlString, completion: completion)
    }
}
