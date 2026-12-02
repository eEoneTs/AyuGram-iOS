import Foundation

public final class AyuGramProfileDesigner {
    public static let shared = AyuGramProfileDesigner()
    public static let didChange = Notification.Name("AyuGram.ProfileDesigner.didChange")

    public private(set) var activePeerId: Int64?
    public private(set) var draft: [String: AyuGramProfileLayoutItem] = [:]
    public private(set) var original: [String: AyuGramProfileLayoutItem] = [:]
    public var selected: String? {
        didSet {
            if oldValue != self.selected {
                self.notify()
            }
        }
    }

    private init() {
    }

    private func notify() {
        NotificationCenter.default.post(name: AyuGramProfileDesigner.didChange, object: nil)
    }

    public func isActive(peerId: Int64) -> Bool {
        return self.activePeerId == peerId
    }

    public func begin(peerId: Int64, layout: [String: AyuGramProfileLayoutItem]) {
        self.activePeerId = peerId
        self.draft = layout
        self.original = layout
        self.selected = nil
        self.notify()
    }

    public func end() {
        self.activePeerId = nil
        self.draft = [:]
        self.original = [:]
        self.selected = nil
        self.notify()
    }

    public var hasChanges: Bool {
        return self.draft != self.original
    }

    public func item(_ element: String) -> AyuGramProfileLayoutItem {
        return self.draft[element] ?? .identity
    }

    public func update(_ element: String, _ transform: (inout AyuGramProfileLayoutItem) -> Void) {
        var item = self.item(element)
        transform(&item)
        let normalized = AyuGramProfileLayoutItem(x: item.x, y: item.y, scale: item.scale, alpha: item.alpha, hidden: item.hidden)
        if normalized.isIdentity {
            self.draft.removeValue(forKey: element)
        } else {
            self.draft[element] = normalized
        }
        self.notify()
    }

    public func reset(_ element: String) {
        self.draft.removeValue(forKey: element)
        self.notify()
    }

    public func resetAll() {
        self.draft = [:]
        self.notify()
    }
}
