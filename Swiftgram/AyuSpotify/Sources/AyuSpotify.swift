import Foundation
import UIKit
import SwiftSignalKit

public struct AyuSpotifyTrack: Equatable {
    public let uri: String
    public let name: String
    public let artist: String
    public let album: String
    public let durationMs: Int
    public let isSaved: Bool
    public let isEpisode: Bool
    public let isAdvertisement: Bool

    public init(uri: String, name: String, artist: String, album: String, durationMs: Int, isSaved: Bool, isEpisode: Bool, isAdvertisement: Bool) {
        self.uri = uri
        self.name = name
        self.artist = artist
        self.album = album
        self.durationMs = durationMs
        self.isSaved = isSaved
        self.isEpisode = isEpisode
        self.isAdvertisement = isAdvertisement
    }
}

public enum AyuSpotifyRepeatMode: Equatable {
    case off
    case track
    case context
}

public struct AyuSpotifyPlayerState: Equatable {
    public let track: AyuSpotifyTrack
    public let positionMs: Int
    public let receivedAt: Double
    public let isPaused: Bool
    public let playbackSpeed: Double
    public let contextTitle: String
    public let contextURI: String
    public let isShuffling: Bool
    public let repeatMode: AyuSpotifyRepeatMode
    public let canSkipNext: Bool
    public let canSkipPrevious: Bool
    public let canSeek: Bool
    public let canToggleShuffle: Bool
    public let canRepeatTrack: Bool
    public let canRepeatContext: Bool

    public init(track: AyuSpotifyTrack, positionMs: Int, receivedAt: Double, isPaused: Bool, playbackSpeed: Double, contextTitle: String, contextURI: String, isShuffling: Bool, repeatMode: AyuSpotifyRepeatMode, canSkipNext: Bool, canSkipPrevious: Bool, canSeek: Bool, canToggleShuffle: Bool, canRepeatTrack: Bool, canRepeatContext: Bool) {
        self.track = track
        self.positionMs = positionMs
        self.receivedAt = receivedAt
        self.isPaused = isPaused
        self.playbackSpeed = playbackSpeed
        self.contextTitle = contextTitle
        self.contextURI = contextURI
        self.isShuffling = isShuffling
        self.repeatMode = repeatMode
        self.canSkipNext = canSkipNext
        self.canSkipPrevious = canSkipPrevious
        self.canSeek = canSeek
        self.canToggleShuffle = canToggleShuffle
        self.canRepeatTrack = canRepeatTrack
        self.canRepeatContext = canRepeatContext
    }

    public func withTrack(_ track: AyuSpotifyTrack) -> AyuSpotifyPlayerState {
        return AyuSpotifyPlayerState(track: track, positionMs: self.positionMs, receivedAt: self.receivedAt, isPaused: self.isPaused, playbackSpeed: self.playbackSpeed, contextTitle: self.contextTitle, contextURI: self.contextURI, isShuffling: self.isShuffling, repeatMode: self.repeatMode, canSkipNext: self.canSkipNext, canSkipPrevious: self.canSkipPrevious, canSeek: self.canSeek, canToggleShuffle: self.canToggleShuffle, canRepeatTrack: self.canRepeatTrack, canRepeatContext: self.canRepeatContext)
    }

    public func withPosition(_ positionMs: Int, receivedAt: Double) -> AyuSpotifyPlayerState {
        return AyuSpotifyPlayerState(track: self.track, positionMs: positionMs, receivedAt: receivedAt, isPaused: self.isPaused, playbackSpeed: self.playbackSpeed, contextTitle: self.contextTitle, contextURI: self.contextURI, isShuffling: self.isShuffling, repeatMode: self.repeatMode, canSkipNext: self.canSkipNext, canSkipPrevious: self.canSkipPrevious, canSeek: self.canSeek, canToggleShuffle: self.canToggleShuffle, canRepeatTrack: self.canRepeatTrack, canRepeatContext: self.canRepeatContext)
    }
}

public enum AyuSpotifyConnection: Equatable {
    case unavailable
    case notConfigured
    case disconnected
    case connecting
    case connected
}

public enum AyuSpotifyError: Equatable {
    case notInstalled
    case authorization(String)
    case connection
}

public protocol AyuSpotifyBackend: AnyObject {
    var isSpotifyInstalled: Bool { get }
    func configure(clientId: String, redirectURL: URL)
    func authorize() -> Bool
    func authorizationResult(from url: URL) -> (token: String?, error: String?)
    func connect(token: String)
    func disconnect()
    func resume()
    func pause()
    func skipNext()
    func skipPrevious()
    func seek(positionMs: Int)
    func setShuffle(_ value: Bool)
    func setRepeat(_ mode: AyuSpotifyRepeatMode)
    func setSaved(uri: String, saved: Bool, completion: @escaping (Bool) -> Void)
    func fetchArtwork(trackURI: String, side: CGFloat, completion: @escaping (UIImage?) -> Void)
    func openSpotify(uri: String?)
}

public final class AyuSpotify {
    public static let shared = AyuSpotify()
    public static let redirectURL = URL(string: "ayugram://spotify-auth")!
    public static let didChange = Notification.Name("Swiftgram.AyuGramSettings.didChange")

    private let clientIdKey = "ayu.spotify.clientId"
    private let tokenKey = "ayu.spotify.token"
    private let tokenDateKey = "ayu.spotify.tokenDate"
    private let enabledKey = "ayu.spotify.enabled"

    public private(set) var backend: AyuSpotifyBackend?
    public private(set) var state: AyuSpotifyPlayerState?
    public private(set) var connection: AyuSpotifyConnection = .unavailable
    public private(set) var lastError: AyuSpotifyError?

    private let stateValue = ValuePromise<AyuSpotifyPlayerState?>(nil, ignoreRepeated: true)
    private let connectionValue = ValuePromise<AyuSpotifyConnection>(.unavailable, ignoreRepeated: true)
    private var configuredClientId: String?
    private var observers: [NSObjectProtocol] = []
    private var isActive = true

    private init() {
    }

    public var stateSignal: Signal<AyuSpotifyPlayerState?, NoError> {
        return self.stateValue.get()
    }

    public var connectionSignal: Signal<AyuSpotifyConnection, NoError> {
        return self.connectionValue.get()
    }

    public var isAvailable: Bool {
        return self.backend != nil
    }

    public var clientId: String {
        get {
            return UserDefaults.standard.string(forKey: self.clientIdKey) ?? ""
        }
        set {
            let value = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if value == self.clientId {
                return
            }
            if value.isEmpty {
                UserDefaults.standard.removeObject(forKey: self.clientIdKey)
            } else {
                UserDefaults.standard.set(value, forKey: self.clientIdKey)
            }
            self.clearToken()
            self.backend?.disconnect()
            self.updateState(nil)
            self.configuredClientId = nil
            self.reconfigure()
        }
    }

    public var isEnabled: Bool {
        get {
            return UserDefaults.standard.bool(forKey: self.enabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: self.enabledKey)
        }
    }

    private var validToken: String? {
        guard let token = UserDefaults.standard.string(forKey: self.tokenKey), !token.isEmpty else {
            return nil
        }
        let date = UserDefaults.standard.double(forKey: self.tokenDateKey)
        if Date().timeIntervalSince1970 - date > 3300.0 {
            return nil
        }
        return token
    }

    private func storeToken(_ token: String) {
        UserDefaults.standard.set(token, forKey: self.tokenKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.tokenDateKey)
    }

    private func clearToken() {
        UserDefaults.standard.removeObject(forKey: self.tokenKey)
        UserDefaults.standard.removeObject(forKey: self.tokenDateKey)
    }

    public func register(backend: AyuSpotifyBackend) {
        assert(Thread.isMainThread)
        self.backend = backend
        self.reconfigure()
        if self.observers.isEmpty {
            let center = NotificationCenter.default
            self.observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
                self?.applicationDidBecomeActive()
            }))
            self.observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
                self?.applicationWillResignActive()
            }))
        }
    }

    private func reconfigure() {
        guard let backend = self.backend else {
            self.setConnection(.unavailable)
            return
        }
        let clientId = self.clientId
        if clientId.isEmpty {
            self.setConnection(.notConfigured)
            return
        }
        if self.configuredClientId != clientId {
            self.configuredClientId = clientId
            backend.configure(clientId: clientId, redirectURL: AyuSpotify.redirectURL)
        }
        if self.connection == .unavailable || self.connection == .notConfigured {
            self.setConnection(.disconnected)
        }
    }

    private func setConnection(_ connection: AyuSpotifyConnection) {
        if self.connection == connection {
            return
        }
        self.connection = connection
        self.connectionValue.set(connection)
        NotificationCenter.default.post(name: AyuSpotify.didChange, object: nil)
    }

    private func updateState(_ state: AyuSpotifyPlayerState?) {
        self.state = state
        self.stateValue.set(state)
    }

    private func applicationDidBecomeActive() {
        self.isActive = true
        guard self.isEnabled, self.connection == .disconnected, let backend = self.backend, let token = self.validToken else {
            return
        }
        self.setConnection(.connecting)
        backend.connect(token: token)
    }

    private func applicationWillResignActive() {
        self.isActive = false
        if self.connection == .connected || self.connection == .connecting {
            self.backend?.disconnect()
            self.setConnection(.disconnected)
        }
    }

    public var isConfigured: Bool {
        return self.backend != nil && !self.clientId.isEmpty
    }

    public var isSpotifyInstalled: Bool {
        return self.backend?.isSpotifyInstalled ?? false
    }

    public func reconnectIfPossible() {
        self.reconfigure()
        guard self.isEnabled, self.connection == .disconnected, let backend = self.backend, let token = self.validToken else {
            return
        }
        self.setConnection(.connecting)
        backend.connect(token: token)
    }

    public func connect() {
        self.reconfigure()
        guard let backend = self.backend, !self.clientId.isEmpty else {
            return
        }
        self.isEnabled = true
        self.lastError = nil
        if let token = self.validToken {
            self.setConnection(.connecting)
            backend.connect(token: token)
        } else {
            self.authorize()
        }
    }

    public func authorize() {
        self.reconfigure()
        guard let backend = self.backend, !self.clientId.isEmpty else {
            return
        }
        self.isEnabled = true
        self.lastError = nil
        if !backend.isSpotifyInstalled {
            self.lastError = .notInstalled
            self.setConnection(.disconnected)
            NotificationCenter.default.post(name: AyuSpotify.didChange, object: nil)
            return
        }
        self.setConnection(.connecting)
        if !backend.authorize() {
            self.lastError = .notInstalled
            self.setConnection(.disconnected)
        }
    }

    public func disconnect() {
        self.isEnabled = false
        self.backend?.disconnect()
        self.updateState(nil)
        if self.connection == .connected || self.connection == .connecting {
            self.setConnection(.disconnected)
        }
    }

    public func handleOpenURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "ayugram", url.host?.lowercased() == "spotify-auth" else {
            return false
        }
        guard let backend = self.backend else {
            return true
        }
        let result = backend.authorizationResult(from: url)
        if let token = result.token, !token.isEmpty {
            self.storeToken(token)
            self.isEnabled = true
            self.lastError = nil
            self.setConnection(.connecting)
            backend.connect(token: token)
        } else {
            self.lastError = .authorization(result.error ?? "")
            self.setConnection(.disconnected)
            NotificationCenter.default.post(name: AyuSpotify.didChange, object: nil)
        }
        return true
    }

    public func backendDidConnect() {
        self.lastError = nil
        self.setConnection(.connected)
    }

    public func backendDidFail(authorizationExpired: Bool) {
        if authorizationExpired {
            self.clearToken()
        }
        if self.isActive {
            self.lastError = .connection
        }
        self.updateState(nil)
        self.setConnection(self.backend == nil ? .unavailable : (self.clientId.isEmpty ? .notConfigured : .disconnected))
    }

    public func backendDidUpdate(state: AyuSpotifyPlayerState) {
        self.updateState(state)
    }

    public func resume() {
        self.backend?.resume()
        if let state = self.state {
            self.updateState(AyuSpotifyPlayerState(track: state.track, positionMs: state.positionMs, receivedAt: CACurrentMediaTime(), isPaused: false, playbackSpeed: state.playbackSpeed, contextTitle: state.contextTitle, contextURI: state.contextURI, isShuffling: state.isShuffling, repeatMode: state.repeatMode, canSkipNext: state.canSkipNext, canSkipPrevious: state.canSkipPrevious, canSeek: state.canSeek, canToggleShuffle: state.canToggleShuffle, canRepeatTrack: state.canRepeatTrack, canRepeatContext: state.canRepeatContext))
        }
    }

    public func pause() {
        self.backend?.pause()
        if let state = self.state {
            let position = self.currentPositionMs(state)
            self.updateState(AyuSpotifyPlayerState(track: state.track, positionMs: position, receivedAt: CACurrentMediaTime(), isPaused: true, playbackSpeed: state.playbackSpeed, contextTitle: state.contextTitle, contextURI: state.contextURI, isShuffling: state.isShuffling, repeatMode: state.repeatMode, canSkipNext: state.canSkipNext, canSkipPrevious: state.canSkipPrevious, canSeek: state.canSeek, canToggleShuffle: state.canToggleShuffle, canRepeatTrack: state.canRepeatTrack, canRepeatContext: state.canRepeatContext))
        }
    }

    public func seek(positionMs: Int) {
        guard let state = self.state else {
            return
        }
        let clamped = max(0, min(positionMs, max(0, state.track.durationMs - 500)))
        self.backend?.seek(positionMs: clamped)
        self.updateState(state.withPosition(clamped, receivedAt: CACurrentMediaTime()))
    }

    public func skipNext() {
        self.backend?.skipNext()
    }

    public func skipPrevious() {
        self.backend?.skipPrevious()
    }

    public func setShuffle(_ value: Bool) {
        self.backend?.setShuffle(value)
    }

    public func setRepeat(_ mode: AyuSpotifyRepeatMode) {
        self.backend?.setRepeat(mode)
    }

    public func setSaved(_ saved: Bool) {
        guard let state = self.state, let backend = self.backend else {
            return
        }
        let track = state.track
        let updated = AyuSpotifyTrack(uri: track.uri, name: track.name, artist: track.artist, album: track.album, durationMs: track.durationMs, isSaved: saved, isEpisode: track.isEpisode, isAdvertisement: track.isAdvertisement)
        self.updateState(state.withTrack(updated))
        backend.setSaved(uri: track.uri, saved: saved, completion: { [weak self] success in
            guard let self, !success, let current = self.state, current.track.uri == track.uri else {
                return
            }
            self.updateState(current.withTrack(track))
        })
    }

    public func fetchArtwork(side: CGFloat, completion: @escaping (UIImage?) -> Void) {
        guard let state = self.state, let backend = self.backend else {
            completion(nil)
            return
        }
        backend.fetchArtwork(trackURI: state.track.uri, side: side, completion: completion)
    }

    public func openSpotify() {
        self.backend?.openSpotify(uri: self.state?.track.uri)
    }

    public func currentPositionMs(_ state: AyuSpotifyPlayerState) -> Int {
        if state.isPaused {
            return state.positionMs
        }
        let elapsed = (CACurrentMediaTime() - state.receivedAt) * 1000.0 * max(0.1, state.playbackSpeed)
        return min(state.track.durationMs, state.positionMs + Int(elapsed))
    }
}
