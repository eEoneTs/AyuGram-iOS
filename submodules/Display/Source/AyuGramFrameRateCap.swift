import Foundation
import UIKit
import ObjectiveC
import SGSimpleSettings

public enum AyuGramFrameRateCap {
    private static var installed = false
    private static let capFps: Float = 60.0

    public static var isActive: Bool {
        return AyuGramPower.cap60 && UIScreen.main.maximumFramesPerSecond > 60
    }

    public static func clamp(_ range: CAFrameRateRange) -> CAFrameRateRange {
        guard AyuGramFrameRateCap.isActive else {
            return range
        }
        let cap = AyuGramFrameRateCap.capFps
        let maximum = min(range.maximum, cap)
        let minimum = min(range.minimum, maximum)
        var preferred = range.preferred ?? 0.0
        if preferred > cap {
            preferred = cap
        }
        if preferred > 0.0 {
            return CAFrameRateRange(minimum: minimum, maximum: maximum, preferred: max(minimum, preferred))
        }
        return CAFrameRateRange(minimum: minimum, maximum: maximum)
    }

    private typealias RangeSetter = @convention(c) (AnyObject, Selector, CAFrameRateRange) -> Void
    private typealias IntSetter = @convention(c) (AnyObject, Selector, Int) -> Void

    private static func hookRange(_ cls: AnyClass, _ selector: Selector) {
        guard let method = class_getInstanceMethod(cls, selector) else {
            return
        }
        let original = unsafeBitCast(method_getImplementation(method), to: RangeSetter.self)
        let block: @convention(block) (AnyObject, CAFrameRateRange) -> Void = { object, range in
            original(object, selector, AyuGramFrameRateCap.clamp(range))
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookFps(_ cls: AnyClass, _ selector: Selector) {
        guard let method = class_getInstanceMethod(cls, selector) else {
            return
        }
        let original = unsafeBitCast(method_getImplementation(method), to: IntSetter.self)
        let block: @convention(block) (AnyObject, Int) -> Void = { object, value in
            var effective = value
            if AyuGramFrameRateCap.isActive && (effective == 0 || effective > Int(AyuGramFrameRateCap.capFps)) {
                effective = Int(AyuGramFrameRateCap.capFps)
            }
            original(object, selector, effective)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private typealias LinkFactory = @convention(c) (AnyObject, Selector, AnyObject, Selector) -> CADisplayLink

    private static func hookFactory() {
        let selector = NSSelectorFromString("displayLinkWithTarget:selector:")
        guard let method = class_getClassMethod(CADisplayLink.self, selector) else {
            return
        }
        let original = unsafeBitCast(method_getImplementation(method), to: LinkFactory.self)
        let block: @convention(block) (AnyObject, AnyObject, Selector) -> CADisplayLink = { cls, target, action in
            let link = original(cls, selector, target, action)
            if AyuGramFrameRateCap.isActive {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30.0, maximum: AyuGramFrameRateCap.capFps, preferred: AyuGramFrameRateCap.capFps)
            }
            return link
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    public static func install() {
        if AyuGramFrameRateCap.installed {
            return
        }
        AyuGramFrameRateCap.installed = true
        AyuGramFrameRateCap.hookRange(CADisplayLink.self, NSSelectorFromString("setPreferredFrameRateRange:"))
        AyuGramFrameRateCap.hookRange(CAAnimation.self, NSSelectorFromString("setPreferredFrameRateRange:"))
        AyuGramFrameRateCap.hookFps(CADisplayLink.self, NSSelectorFromString("setPreferredFramesPerSecond:"))
        AyuGramFrameRateCap.hookFactory()
    }
}
