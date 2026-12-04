import Foundation
import QuartzCore
import ObjectiveC
import SGSimpleSettings

private var ayuGramDisplayLinkWantsPausedKey: UInt8 = 0

private final class AyuGramDisplayLinkRegistry {
    static let shared = AyuGramDisplayLinkRegistry()

    private let lock = NSLock()
    private let links = NSHashTable<CADisplayLink>.weakObjects()
    private var observer: NSObjectProtocol?

    func register(_ link: CADisplayLink) {
        self.lock.lock()
        self.links.add(link)
        self.lock.unlock()
    }

    func start() {
        if self.observer != nil {
            return
        }
        self.observer = AyuGramBackgroundLean.observe({ [weak self] isSuspended in
            self?.apply(isSuspended: isSuspended)
        })
    }

    private func apply(isSuspended: Bool) {
        self.lock.lock()
        let links = self.links.allObjects
        self.lock.unlock()
        for link in links {
            link.ayuGramApplyGate(isSuspended: isSuspended)
        }
    }
}

extension CADisplayLink {
    fileprivate var ayuGramWantsPaused: Bool {
        return (objc_getAssociatedObject(self, &ayuGramDisplayLinkWantsPausedKey) as? NSNumber)?.boolValue ?? false
    }

    fileprivate func ayuGramApplyGate(isSuspended: Bool) {
        self.ayuGram_setPaused(isSuspended || self.ayuGramWantsPaused)
    }

    @objc fileprivate func ayuGram_setPaused(_ paused: Bool) {
        objc_setAssociatedObject(self, &ayuGramDisplayLinkWantsPausedKey, NSNumber(value: paused), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        self.ayuGram_setPaused(paused || AyuGramBackgroundLean.isActive)
    }

    @objc fileprivate func ayuGram_add(to runloop: RunLoop, forMode mode: RunLoop.Mode) {
        AyuGramDisplayLinkRegistry.shared.register(self)
        self.ayuGram_add(to: runloop, forMode: mode)
        if AyuGramBackgroundLean.isActive {
            self.ayuGramApplyGate(isSuspended: true)
        }
    }
}

public enum AyuGramRenderGate {
    private static var isInstalled = false

    public static var isSuspended: Bool {
        return AyuGramBackgroundLean.isActive
    }

    public static func observe(_ f: @escaping (Bool) -> Void) -> NSObjectProtocol {
        return AyuGramBackgroundLean.observe(f)
    }

    public static func install() {
        if AyuGramRenderGate.isInstalled {
            return
        }
        AyuGramRenderGate.isInstalled = true
        let pairs: [(Selector, Selector)] = [
            (#selector(setter: CADisplayLink.isPaused), #selector(CADisplayLink.ayuGram_setPaused(_:))),
            (#selector(CADisplayLink.add(to:forMode:)), #selector(CADisplayLink.ayuGram_add(to:forMode:)))
        ]
        for (original, replacement) in pairs {
            guard let originalMethod = class_getInstanceMethod(CADisplayLink.self, original), let replacementMethod = class_getInstanceMethod(CADisplayLink.self, replacement) else {
                continue
            }
            method_exchangeImplementations(originalMethod, replacementMethod)
        }
        AyuGramDisplayLinkRegistry.shared.start()
        AyuGramSilentVideoGate.isSuspended = { AyuGramBackgroundLean.isActive }
    }
}
