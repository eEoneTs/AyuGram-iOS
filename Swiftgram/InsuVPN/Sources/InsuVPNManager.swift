import Foundation
import UIKit
import Network
import CFNetwork
import SwiftSignalKit
import Postbox
import TelegramCore
import AccountContext

public enum InsuVPNState: Equatable {
    case off
    case connecting
    case connected(wsCount: Int, otherCount: Int, port: Int)
    case pausedSystemVPN
    case error(String)
}

public final class InsuVPNManager {
    public static let shared = InsuVPNManager()
    public static let didChange = Notification.Name("InsuVPN.didChange")

    private enum Keys {
        static let enabled = "insuvpn.enabled"
        static let autoPause = "insuvpn.autoPauseSystemVPN"
        static let preferCDN = "insuvpn.preferCDNFirst"
        static let subURL = "insuvpn.subscriptionURL"
        static let authToken = "insuvpn.authToken"
        static let deviceHWID = "insuvpn.deviceHWID"
        static let customHWID = "insuvpn.customHWID"
        static let cachedJSON = "insuvpn.cachedSubscriptionJSON"
        static let lastUpdated = "insuvpn.lastUpdatedAt"
    }

    private let queue = DispatchQueue(label: "insuvpn.manager.queue")
    private let defaults = UserDefaults.standard
    private var pathMonitor: NWPathMonitor?
    private weak var sharedContext: SharedAccountContext?
    private var activePort: Int?
    private var isSystemVPNActive = false
    private var isAppInBackground = false
    private var backgroundStopWorkItem: DispatchWorkItem?
    private var lifecycleObserversRegistered = false
    private var isRefreshing = false

    public private(set) var state: InsuVPNState = .off {
        didSet {
            if self.state != oldValue {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: Self.didChange, object: nil)
                }
            }
        }
    }

    private init() {}

    // MARK: - Settings

    public var isEnabled: Bool {
        get { return self.defaults.bool(forKey: Keys.enabled) }
        set {
            self.defaults.set(newValue, forKey: Keys.enabled)
            self.applyState()
        }
    }

    public var autoPauseOnSystemVPN: Bool {
        get {
            if self.defaults.object(forKey: Keys.autoPause) == nil {
                return true
            }
            return self.defaults.bool(forKey: Keys.autoPause)
        }
        set {
            self.defaults.set(newValue, forKey: Keys.autoPause)
            self.applyState()
        }
    }

    public var preferCDNFirst: Bool {
        get {
            if self.defaults.object(forKey: Keys.preferCDN) == nil {
                return true
            }
            return self.defaults.bool(forKey: Keys.preferCDN)
        }
        set {
            self.defaults.set(newValue, forKey: Keys.preferCDN)
            if self.isEnabled {
                self.restartCore()
            } else {
                self.notifyChanged()
            }
        }
    }

    public var subscriptionURL: String {
        get { return self.defaults.string(forKey: Keys.subURL) ?? "" }
        set {
            self.defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.subURL)
            self.notifyChanged()
        }
    }

    public var authToken: String {
        get { return self.defaults.string(forKey: Keys.authToken) ?? "" }
        set {
            self.defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.authToken)
            self.notifyChanged()
        }
    }

    public var customHWID: String {
        get { return self.defaults.string(forKey: Keys.customHWID) ?? "" }
        set {
            self.defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.customHWID)
            self.notifyChanged()
        }
    }

    public var effectiveHWID: String {
        let custom = self.customHWID
        if !custom.isEmpty {
            return custom
        }
        if let saved = self.defaults.string(forKey: Keys.deviceHWID), !saved.isEmpty {
            return saved
        }
        let generated = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        self.defaults.set(generated, forKey: Keys.deviceHWID)
        return generated
    }

    public var lastUpdatedAt: TimeInterval {
        return self.defaults.double(forKey: Keys.lastUpdated)
    }

    public var hasCachedConfig: Bool {
        guard let cached = self.defaults.string(forKey: Keys.cachedJSON), !cached.isEmpty else {
            return false
        }
        return InsuVPNConfigBuilder.parseNodes(from: cached).totalCount > 0
    }

    public var cachedNodeSummary: (ws: Int, other: Int) {
        guard let cached = self.defaults.string(forKey: Keys.cachedJSON), !cached.isEmpty else {
            return (0, 0)
        }
        let parsed = InsuVPNConfigBuilder.parseNodes(from: cached)
        return (parsed.wsCount, parsed.otherCount)
    }

    // MARK: - Lifecycle

    public func attach(sharedContext: SharedAccountContext) {
        self.queue.async {
            self.sharedContext = sharedContext
            self.startPathMonitorIfNeeded()
            self.registerLifecycleObserversIfNeeded()
            self.isSystemVPNActive = Self.detectSystemVPN()
            self.applyStateOnQueue()
        }
    }

    private func registerLifecycleObserversIfNeeded() {
        guard !self.lifecycleObserversRegistered else {
            return
        }
        self.lifecycleObserversRegistered = true
        DispatchQueue.main.async {
            NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.queue.async {
                    guard let self else { return }
                    self.isAppInBackground = true
                    self.backgroundStopWorkItem?.cancel()
                    let item = DispatchWorkItem { [weak self] in
                        guard let self, self.isAppInBackground, self.isEnabled, InsuVPNLibXrayBridge.isRunning() else {
                            return
                        }
                        InsuVPNLibXrayBridge.stopXray()
                        self.activePort = nil
                    }
                    self.backgroundStopWorkItem = item
                    self.queue.asyncAfter(deadline: .now() + 15.0, execute: item)
                }
            }
            NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.queue.async {
                    guard let self else { return }
                    self.isAppInBackground = false
                    self.backgroundStopWorkItem?.cancel()
                    self.backgroundStopWorkItem = nil
                    self.isSystemVPNActive = Self.detectSystemVPN()
                    self.applyStateOnQueue()
                }
            }
        }
    }

    public func toggle() {
        self.isEnabled = !self.isEnabled
    }

    public func restartCore() {
        self.queue.async {
            InsuVPNLibXrayBridge.stopXray()
            self.activePort = nil
            self.applyStateOnQueue()
        }
    }

    public func applyState() {
        self.queue.async {
            self.isSystemVPNActive = Self.detectSystemVPN()
            self.applyStateOnQueue()
        }
    }

    private func startPathMonitorIfNeeded() {
        guard self.pathMonitor == nil else {
            return
        }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            guard let self else {
                return
            }
            self.queue.async {
                let vpnNow = Self.detectSystemVPN()
                if vpnNow != self.isSystemVPNActive {
                    self.isSystemVPNActive = vpnNow
                    self.applyStateOnQueue()
                }
            }
        }
        monitor.start(queue: self.queue)
        self.pathMonitor = monitor
    }

    private static func detectSystemVPN() -> Bool {
        guard let cfDict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
              let scoped = cfDict["__SCOPED__"] as? [String: Any] else {
            return false
        }
        for key in scoped.keys {
            let lower = key.lowercased()
            if lower.hasPrefix("utun") || lower.hasPrefix("ppp") || lower.hasPrefix("ipsec") || lower.hasPrefix("tap") || lower.hasPrefix("tun") {
                return true
            }
        }
        return false
    }

    private func applyStateOnQueue() {
        guard self.isEnabled else {
            self.stopCoreAndClearProxy()
            self.state = .off
            return
        }

        if self.autoPauseOnSystemVPN && self.isSystemVPNActive {
            self.stopCoreAndClearProxy()
            self.state = .pausedSystemVPN
            return
        }

        if self.isAppInBackground {
            return
        }

        if let cached = self.defaults.string(forKey: Keys.cachedJSON), !cached.isEmpty {
            let parsed = InsuVPNConfigBuilder.parseNodes(from: cached)
            if parsed.totalCount > 0 {
                self.ensureCoreRunning(nodes: parsed)
                if Date().timeIntervalSince1970 - self.lastUpdatedAt > 3600.0 && !self.subscriptionURL.isEmpty {
                    self.refreshSubscriptionInBackground()
                }
                return
            }
        }

        guard !self.subscriptionURL.isEmpty else {
            self.stopCoreAndClearProxy()
            self.state = .error("No subscription URL")
            return
        }

        self.state = .connecting
        self.fetchSubscriptionOnQueue(useLocalProxyFallback: false) { [weak self] error in
            guard let self else {
                return
            }
            if let error {
                self.state = .error(error)
            } else {
                self.applyStateOnQueue()
            }
        }
    }

    private func ensureCoreRunning(nodes: InsuVPNParsedNodes) {
        if let port = self.activePort, InsuVPNLibXrayBridge.isRunning() {
            self.applyTelegramProxy(port: port)
            self.state = .connected(wsCount: nodes.wsCount, otherCount: nodes.otherCount, port: port)
            return
        }

        self.state = .connecting
        guard let port = InsuVPNLibXrayBridge.getFreePort(),
              let configJSON = InsuVPNConfigBuilder.buildXrayConfig(nodes: nodes, socksPort: port, preferCDNFirst: self.preferCDNFirst) else {
            self.state = .error("Failed to build Xray config")
            return
        }

        if let err = InsuVPNLibXrayBridge.runXray(configJSON: configJSON) {
            self.state = .error(err)
            return
        }

        self.activePort = port
        self.applyTelegramProxy(port: port)
        self.state = .connected(wsCount: nodes.wsCount, otherCount: nodes.otherCount, port: port)
    }

    private func stopCoreAndClearProxy() {
        if InsuVPNLibXrayBridge.isRunning() {
            InsuVPNLibXrayBridge.stopXray()
        }
        self.activePort = nil
        self.clearTelegramProxy()
    }

    private func applyTelegramProxy(port: Int) {
        guard let sharedContext = self.sharedContext else {
            return
        }
        let localProxy = ProxyServerSettings(host: "127.0.0.1", port: Int32(port), connection: .socks5(username: nil, password: nil))
        let _ = updateProxySettingsInteractively(accountManager: sharedContext.accountManager, { current in
            var servers = current.servers.filter { $0.host != "127.0.0.1" }
            servers.insert(localProxy, at: 0)
            return ProxySettings(enabled: true, servers: servers, activeServer: localProxy, useForCalls: true)
        }).startStandalone()
    }

    private func clearTelegramProxy() {
        guard let sharedContext = self.sharedContext else {
            return
        }
        let _ = updateProxySettingsInteractively(accountManager: sharedContext.accountManager, { current in
            let servers = current.servers.filter { $0.host != "127.0.0.1" }
            let wasLocal = current.activeServer?.host == "127.0.0.1"
            return ProxySettings(
                enabled: wasLocal ? false : current.enabled,
                servers: servers,
                activeServer: wasLocal ? nil : current.activeServer,
                useForCalls: current.useForCalls
            )
        }).startStandalone()
    }

    // MARK: - Subscription & Web API

    public func refreshSubscription(completion: @escaping (String?) -> Void) {
        self.queue.async {
            self.fetchSubscriptionOnQueue(useLocalProxyFallback: self.activePort != nil) { [weak self] error in
                if error == nil, let self, self.isEnabled {
                    InsuVPNLibXrayBridge.stopXray()
                    self.activePort = nil
                    self.applyStateOnQueue()
                }
                DispatchQueue.main.async {
                    completion(error)
                }
            }
        }
    }

    private func refreshSubscriptionInBackground() {
        guard !self.isRefreshing else {
            return
        }
        self.isRefreshing = true
        self.fetchSubscriptionOnQueue(useLocalProxyFallback: true) { [weak self] _ in
            self?.isRefreshing = false
        }
    }

    private func fetchSubscriptionOnQueue(useLocalProxyFallback: Bool, completion: @escaping (String?) -> Void) {
        let subString = self.subscriptionURL
        guard !subString.isEmpty, let url = URL(string: subString) else {
            completion("Invalid subscription URL")
            return
        }

        self.performSubscriptionRequest(url: url, socksPort: nil) { [weak self] normalized, error in
            guard let self else {
                return
            }
            if let normalized {
                self.saveNormalizedSubscription(normalized)
                completion(nil)
                return
            }
            if useLocalProxyFallback, let port = self.activePort {
                self.performSubscriptionRequest(url: url, socksPort: port) { [weak self] proxyNorm, proxyErr in
                    if let proxyNorm, let self {
                        self.saveNormalizedSubscription(proxyNorm)
                        completion(nil)
                    } else {
                        completion(proxyErr ?? error ?? "Failed to load subscription")
                    }
                }
            } else {
                completion(error ?? "Failed to load subscription")
            }
        }
    }

    private func performSubscriptionRequest(url: URL, socksPort: Int?, completion: @escaping (String?, String?) -> Void) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15.0
        config.timeoutIntervalForResource = 25.0
        if let socksPort {
            config.connectionProxyDictionary = [
                "SOCKSEnable": 1,
                "SOCKSProxy": "127.0.0.1",
                "SOCKSPort": socksPort
            ]
        }
        var request = URLRequest(url: url)
        request.setValue("InsuVPN-AyuGram/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue(self.effectiveHWID, forHTTPHeaderField: "x-hwid")
        request.setValue("iOS", forHTTPHeaderField: "x-device-os")
        request.setValue(UIDevice.current.systemVersion, forHTTPHeaderField: "x-ver-os")
        request.setValue(UIDevice.current.model, forHTTPHeaderField: "x-device-model")

        let session = URLSession(configuration: config)
        session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else {
                return
            }
            self.queue.async {
                if let error {
                    completion(nil, error.localizedDescription)
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status >= 200 && status < 300, let data, let text = String(data: data, encoding: .utf8) else {
                    completion(nil, "HTTP \(status)")
                    return
                }
                guard let normalized = InsuVPNConfigBuilder.normalizeSubscriptionPayload(text),
                      InsuVPNConfigBuilder.parseNodes(from: normalized).totalCount > 0 else {
                    completion(nil, "No supported nodes in subscription")
                    return
                }
                completion(normalized, nil)
            }
        }.resume()
    }

    private func saveNormalizedSubscription(_ json: String) {
        self.defaults.set(json, forKey: Keys.cachedJSON)
        self.defaults.set(Date().timeIntervalSince1970, forKey: Keys.lastUpdated)
        self.notifyChanged()
    }

    public func loginWithEmail(email: String, password: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://web.insuteam.xyz/api/login") else {
            completion("Invalid API URL")
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["email": email.trimmingCharacters(in: .whitespacesAndNewlines), "password": password]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            if let error {
                DispatchQueue.main.async { completion(error.localizedDescription) }
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status >= 200 && status < 300,
                  let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let token = (json["access_token"] as? String) ?? (json["token"] as? String),
                  !token.isEmpty else {
                let detail = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["detail"] as? String
                DispatchQueue.main.async { completion(detail ?? "Login failed (HTTP \(status))") }
                return
            }
            self?.authToken = token
            self?.fetchProfileSubscription(token: token, completion: completion)
        }.resume()
    }

    public func startBotAuth(completion: @escaping (String?, String?) -> Void) {
        guard let url = URL(string: "https://web.insuteam.xyz/api/auth/init") else {
            completion(nil, "Invalid API URL")
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, error in
            if let error {
                DispatchQueue.main.async { completion(nil, error.localizedDescription) }
                return
            }
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rid = json["rid"] as? String, !rid.isEmpty else {
                DispatchQueue.main.async { completion(nil, "Failed to init bot auth") }
                return
            }
            DispatchQueue.main.async { completion(rid, nil) }
        }.resume()
    }

    public func pollBotAuth(rid: String, completion: @escaping (Bool, String?) -> Void) {
        guard let url = URL(string: "https://web.insuteam.xyz/api/auth/check/\(rid)") else {
            completion(false, "Invalid API URL")
            return
        }
        URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            if let error {
                DispatchQueue.main.async { completion(false, error.localizedDescription) }
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 {
                DispatchQueue.main.async { completion(false, "Auth request expired") }
                return
            }
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let authStatus = json["status"] as? String else {
                DispatchQueue.main.async { completion(false, nil) }
                return
            }
            if authStatus == "confirmed", let token = json["token"] as? String, !token.isEmpty {
                self?.authToken = token
                self?.fetchProfileSubscription(token: token) { err in
                    DispatchQueue.main.async { completion(err == nil, err) }
                }
            } else {
                DispatchQueue.main.async { completion(false, nil) }
            }
        }.resume()
    }

    private func fetchProfileSubscription(token: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://web.insuteam.xyz/api/profile") else {
            completion("Invalid profile URL")
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15.0
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            if let error {
                DispatchQueue.main.async { completion(error.localizedDescription) }
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status >= 200 && status < 300,
                  let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async { completion("Profile HTTP \(status)") }
                return
            }
            if let subUrl = Self.extractSubscriptionURL(from: json) {
                self?.subscriptionURL = subUrl
                self?.refreshSubscription(completion: completion)
            } else {
                DispatchQueue.main.async { completion("No active subscription found in profile") }
            }
        }.resume()
    }

    private static func extractSubscriptionURL(from json: [String: Any]) -> String? {
        let candidateKeys = ["subscription_url", "sub_url", "config", "vless_link", "subscription_url_wl"]
        for key in candidateKeys {
            if let val = json[key] as? String, val.hasPrefix("http") {
                return val
            }
        }
        if let configs = json["configs"] as? [[String: Any]] {
            for item in configs {
                if let val = item["vless_link"] as? String ?? item["config"] as? String, val.hasPrefix("http") {
                    return val
                }
            }
        }
        if let subs = json["subscriptions"] as? [String], let first = subs.first(where: { $0.hasPrefix("http") }) {
            return first
        }
        return nil
    }

    private func notifyChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }
}
