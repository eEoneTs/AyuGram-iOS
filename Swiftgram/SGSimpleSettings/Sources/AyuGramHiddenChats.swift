import Foundation
import CryptoKit

public final class AyuGramHiddenChats {
    public static let shared = AyuGramHiddenChats()
    public static let didChangeNotification = Notification.Name("AyuGramHiddenChatsDidChange")

    public struct PhraseInfo: Equatable {
        public let id: String
        public let index: Int
        public let peerIds: [Int64]
        public let revealed: Bool
    }

    private struct Phrase: Codable {
        var id: String
        var salt: String
        var hash: String
        var peers: [Int64]
    }

    private struct Storage: Codable {
        var phrases: [Phrase]
        var mutedBefore: [String: Bool]
    }

    private let key = "ayugram.hiddenchats.v1"
    private let lock = NSLock()
    private var storage: Storage
    private var revealed: Set<String> = []
    private var hiddenCache: Set<Int64> = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: self.key), let decoded = try? JSONDecoder().decode(Storage.self, from: data) {
            self.storage = decoded
        } else {
            self.storage = Storage(phrases: [], mutedBefore: [:])
        }
        self.hiddenCache = self.computeHidden()
        let _ = NotificationCenter.default.addObserver(forName: Notification.Name("UIApplicationDidEnterBackgroundNotification"), object: nil, queue: .main, using: { [weak self] _ in
            self?.concealAll()
        })
    }

    private func computeHidden() -> Set<Int64> {
        var result = Set<Int64>()
        for phrase in self.storage.phrases where !self.revealed.contains(phrase.id) {
            result.formUnion(phrase.peers)
        }
        return result
    }

    private func commit(persist: Bool) {
        self.hiddenCache = self.computeHidden()
        if persist, let data = try? JSONEncoder().encode(self.storage) {
            UserDefaults.standard.set(data, forKey: self.key)
        }
    }

    private func notify() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: AyuGramHiddenChats.didChangeNotification, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: AyuGramHiddenChats.didChangeNotification, object: nil)
            }
        }
    }

    private static func normalize(_ text: String) -> String {
        return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func digest(salt: String, phrase: String) -> String {
        let data = Data((salt + ":" + phrase).utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func makeSalt() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        for index in 0 ..< bytes.count {
            bytes[index] = UInt8.random(in: 0 ... 255)
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private func matchLocked(_ normalized: String) -> String? {
        for phrase in self.storage.phrases {
            if AyuGramHiddenChats.digest(salt: phrase.salt, phrase: normalized) == phrase.hash {
                return phrase.id
            }
        }
        return nil
    }

    public static let minimumPhraseLength = 4

    public var hiddenPeerIds: Set<Int64> {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.hiddenCache
    }

    public func isHidden(_ peerId: Int64) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.hiddenCache.contains(peerId)
    }

    public func phraseId(for peerId: Int64) -> String? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.storage.phrases.first(where: { $0.peers.contains(peerId) })?.id
    }

    public var phrases: [PhraseInfo] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.storage.phrases.enumerated().map { PhraseInfo(id: $0.element.id, index: $0.offset + 1, peerIds: $0.element.peers, revealed: self.revealed.contains($0.element.id)) }
    }

    public var isRevealing: Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return !self.revealed.isEmpty
    }

    public func addPhrase(_ text: String) -> String? {
        let normalized = AyuGramHiddenChats.normalize(text)
        guard normalized.count >= AyuGramHiddenChats.minimumPhraseLength else {
            return nil
        }
        self.lock.lock()
        if self.matchLocked(normalized) != nil {
            self.lock.unlock()
            return nil
        }
        let salt = AyuGramHiddenChats.makeSalt()
        let id = UUID().uuidString
        self.storage.phrases.append(Phrase(id: id, salt: salt, hash: AyuGramHiddenChats.digest(salt: salt, phrase: normalized), peers: []))
        self.revealed.insert(id)
        self.commit(persist: true)
        self.lock.unlock()
        self.notify()
        return id
    }

    public func removePhrase(id: String) -> [Int64] {
        self.lock.lock()
        guard let index = self.storage.phrases.firstIndex(where: { $0.id == id }) else {
            self.lock.unlock()
            return []
        }
        let peers = self.storage.phrases[index].peers
        self.storage.phrases.remove(at: index)
        self.revealed.remove(id)
        self.commit(persist: true)
        self.lock.unlock()
        self.notify()
        return peers
    }

    public func match(_ text: String) -> String? {
        let normalized = AyuGramHiddenChats.normalize(text)
        guard normalized.count >= AyuGramHiddenChats.minimumPhraseLength else {
            return nil
        }
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.matchLocked(normalized)
    }

    public func reveal(id: String) {
        self.lock.lock()
        let inserted = self.revealed.insert(id).inserted
        if inserted {
            self.commit(persist: false)
        }
        self.lock.unlock()
        if inserted {
            self.notify()
        }
    }

    public func concealAll() {
        self.lock.lock()
        let changed = !self.revealed.isEmpty
        self.revealed.removeAll()
        if changed {
            self.commit(persist: false)
        }
        self.lock.unlock()
        if changed {
            self.notify()
        }
    }

    public func hide(peerId: Int64, phraseId: String, wasMuted: Bool) {
        self.lock.lock()
        for index in self.storage.phrases.indices {
            self.storage.phrases[index].peers.removeAll(where: { $0 == peerId })
        }
        if let index = self.storage.phrases.firstIndex(where: { $0.id == phraseId }) {
            self.storage.phrases[index].peers.append(peerId)
            self.storage.mutedBefore["\(peerId)"] = wasMuted
        }
        self.commit(persist: true)
        self.lock.unlock()
        self.notify()
    }

    public func unhide(peerId: Int64) -> Bool? {
        self.lock.lock()
        var found = false
        for index in self.storage.phrases.indices {
            if self.storage.phrases[index].peers.contains(peerId) {
                self.storage.phrases[index].peers.removeAll(where: { $0 == peerId })
                found = true
            }
        }
        let wasMuted = self.storage.mutedBefore.removeValue(forKey: "\(peerId)")
        self.commit(persist: true)
        self.lock.unlock()
        self.notify()
        return found ? (wasMuted ?? false) : nil
    }

    public func wasMutedBefore(peerId: Int64) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.storage.mutedBefore["\(peerId)"] ?? false
    }
}
