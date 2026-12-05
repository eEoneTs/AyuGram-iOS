import Foundation
import UIKit
import AVKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import Postbox
import AccountContext
import TelegramPresentationData
import TelegramUIPreferences
import TelegramStringFormatting
import UniversalMediaPlayer
import GlobalControlPanelsContext
import AyuSpotify
import SGSimpleSettings
import PhotoResources

enum AyuMusicIslandMediaKind: Equatable {
    case music
    case voice
    case instantVideo
}

private struct AyuMusicIslandSnapshot: Equatable {
    let trackId: String
    let title: String
    let subtitle: String
    let isExplicit: Bool
    let isPlaying: Bool
    let duration: Double
    let timestamp: Double
    let generationTimestamp: Double
    let baseRate: Double
    let kind: AyuMusicIslandMediaKind
    let canSeek: Bool
    let canSkipPrevious: Bool
    let canSkipNext: Bool

    func livePosition(at now: Double = CACurrentMediaTime()) -> Double {
        guard self.duration > 0.0 else {
            return max(0.0, self.timestamp)
        }
        if self.isPlaying && self.generationTimestamp > 0.0 {
            let elapsed = max(0.0, now - self.generationTimestamp) * max(0.1, self.baseRate)
            return max(0.0, min(self.duration, self.timestamp + elapsed))
        }
        return max(0.0, min(self.duration, self.timestamp))
    }
}

private func ayuIslandFormatTime(_ seconds: Double, negative: Bool = false) -> String {
    let clamped = max(0, Int(seconds.rounded(.down)))
    let hours = clamped / 3600
    let minutes = (clamped % 3600) / 60
    let secs = clamped % 60
    let prefix = negative ? "-" : ""
    if hours > 0 {
        return String(format: "%@%d:%02d:%02d", prefix, hours, minutes, secs)
    }
    return String(format: "%@%d:%02d", prefix, minutes, secs)
}

private func ayuIslandIsThermallyConstrained() -> Bool {
    let state = ProcessInfo.processInfo.thermalState
    return state == .serious || state == .critical
}

private func ayuIslandMakeGaussianBlurFilter(radius: CGFloat) -> NSObject? {
    guard let filterClass = NSClassFromString("CAFilter") as? NSObject.Type else {
        return nil
    }
    let selector = Selector(("filterWithType:"))
    guard filterClass.responds(to: selector),
          let unmanaged = filterClass.perform(selector, with: "gaussianBlur"),
          let filter = unmanaged.takeUnretainedValue() as? NSObject else {
        return nil
    }
    filter.setValue("gaussianBlur", forKey: "name")
    filter.setValue(radius, forKey: "inputRadius")
    filter.setValue(true, forKey: "inputNormalizeEdges")
    return filter
}

private func ayuIslandSpringAnimation(keyPath: String, from: Any, to: Any, dampingRatio: CGFloat, response: CGFloat) -> CASpringAnimation {
    let animation = CASpringAnimation(keyPath: keyPath)
    let mass: CGFloat = 1.0
    let stiffness = pow(2.0 * CGFloat.pi / response, 2.0) * mass
    let damping = 4.0 * CGFloat.pi * dampingRatio * mass / response
    animation.mass = mass
    animation.stiffness = stiffness
    animation.damping = damping
    animation.initialVelocity = 0.0
    animation.fromValue = from
    animation.toValue = to
    animation.duration = animation.settlingDuration
    animation.isRemovedOnCompletion = true
    return animation
}

private func ayuIslandMakeFallbackArtwork(kind: AyuMusicIslandMediaKind, title: String) -> UIImage {
    let size = CGSize(width: 112.0, height: 112.0)
    let renderer = UIGraphicsImageRenderer(size: size)
    return renderer.image { ctx in
        let rect = CGRect(origin: .zero, size: size)
        UIColor(white: 1.0, alpha: 0.14).setFill()
        ctx.fill(rect)

        if kind == .voice || kind == .instantVideo {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let words = trimmed.split(separator: " ")
            let initials: String
            if words.count >= 2, let first = words[0].first, let second = words[1].first {
                initials = String([first, second]).uppercased()
            } else if let first = trimmed.first {
                initials = String(first).uppercased()
            } else {
                initials = ""
            }
            if !initials.isEmpty {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 42.0, weight: .semibold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.9)
                ]
                let textSize = (initials as NSString).size(withAttributes: attrs)
                let point = CGPoint(x: (size.width - textSize.width) * 0.5, y: (size.height - textSize.height) * 0.5)
                (initials as NSString).draw(at: point, withAttributes: attrs)
                return
            }
        }

        let symbolName: String
        switch kind {
        case .music:
            symbolName = "music.note"
        case .voice:
            symbolName = "waveform"
        case .instantVideo:
            symbolName = "video.fill"
        }
        let config = UIImage.SymbolConfiguration(pointSize: 38.0, weight: .medium)
        if let symbol = UIImage(systemName: symbolName, withConfiguration: config)?.withTintColor(UIColor.white.withAlphaComponent(0.75), renderingMode: .alwaysOriginal) {
            let symbolSize = symbol.size
            let origin = CGPoint(x: (size.width - symbolSize.width) * 0.5, y: (size.height - symbolSize.height) * 0.5)
            symbol.draw(in: CGRect(origin: origin, size: symbolSize))
        }
    }
}

private final class AyuIslandEqualizerView: UIView {
    private var barLayers: [CALayer] = []
    private var displayLink: CADisplayLink?
    private var phase: Double = 0.0
    private let weights: [CGFloat] = [0.55, 0.85, 1.0, 0.82, 0.52]
    private let speeds: [Double] = [5.2, 6.8, 7.6, 6.1, 4.9]
    private let offsets: [Double] = [0.0, 1.1, 2.3, 3.6, 4.7]

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        for _ in 0..<5 {
            let bar = CALayer()
            bar.backgroundColor = UIColor.white.withAlphaComponent(0.88).cgColor
            bar.cornerRadius = 1.25
            self.layer.addSublayer(bar)
            self.barLayers.append(bar)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.stopDisplayLink()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.applyBarHeights(animated: false, active: self.displayLink != nil)
    }

    func update(isPlaying: Bool, isActive: Bool) {
        let shouldAnimate = isPlaying && isActive && !UIAccessibility.isReduceMotionEnabled && !ayuIslandIsThermallyConstrained()
        if shouldAnimate {
            self.startDisplayLink()
        } else {
            self.stopDisplayLink()
            self.applyBarHeights(animated: true, active: false)
        }
    }

    func stop() {
        self.stopDisplayLink()
    }

    private func startDisplayLink() {
        guard self.displayLink == nil else {
            return
        }
        let link = CADisplayLink(target: self, selector: #selector(self.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.displayLink = link
    }

    private func stopDisplayLink() {
        self.displayLink?.invalidate()
        self.displayLink = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        self.phase += link.duration
        self.applyBarHeights(animated: false, active: true)
    }

    private func applyBarHeights(animated: Bool, active: Bool) {
        let count = self.barLayers.count
        guard count > 0, self.bounds.width > 0.0, self.bounds.height > 0.0 else {
            return
        }
        let barWidth: CGFloat = 2.5
        let spacing: CGFloat = 3.0
        let totalWidth = CGFloat(count) * barWidth + CGFloat(count - 1) * spacing
        let startX = floor((self.bounds.width - totalWidth) * 0.5)
        let maxHeight = self.bounds.height
        let minHeight: CGFloat = 3.5

        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated {
            CATransaction.setAnimationDuration(0.22)
        }
        for i in 0..<count {
            let height: CGFloat
            if active {
                let primary = sin(self.phase * self.speeds[i] + self.offsets[i])
                let secondary = sin(self.phase * (self.speeds[i] * 0.63) + self.offsets[i] * 1.7)
                let normalized = CGFloat((primary * 0.65 + secondary * 0.35 + 1.0) * 0.5)
                let targetMax = minHeight + (maxHeight - minHeight) * self.weights[i]
                height = minHeight + (targetMax - minHeight) * normalized
            } else {
                height = minHeight
            }
            let x = startX + CGFloat(i) * (barWidth + spacing)
            let y = (maxHeight - height) * 0.5
            self.barLayers[i].frame = CGRect(x: x, y: y, width: barWidth, height: height)
        }
        CATransaction.commit()
    }
}

private final class AyuIslandMarqueeTitleView: UIView {
    private let clipContainer = UIView()
    private let scrollContainer = UIView()
    private let primaryLabel = UILabel()
    private let secondaryLabel = UILabel()
    private let fadeMaskLayer = CAGradientLayer()
    private let explicitBadge = UILabel()

    private var textValue = ""
    private var isExplicitValue = false
    private var isActiveValue = false
    private var needsMarquee = false
    private var textWidth: CGFloat = 0.0
    private let gap: CGFloat = 32.0
    private var pendingStart: DispatchWorkItem?
    private var isScrolling = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false

        self.clipContainer.clipsToBounds = true
        self.addSubview(self.clipContainer)
        self.clipContainer.addSubview(self.scrollContainer)

        let font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.primaryLabel.font = font
        self.primaryLabel.textColor = .white
        self.primaryLabel.lineBreakMode = .byClipping

        self.secondaryLabel.font = font
        self.secondaryLabel.textColor = .white
        self.secondaryLabel.lineBreakMode = .byClipping
        self.secondaryLabel.isHidden = true

        self.scrollContainer.addSubview(self.primaryLabel)
        self.scrollContainer.addSubview(self.secondaryLabel)

        self.fadeMaskLayer.colors = [
            UIColor.clear.cgColor,
            UIColor.white.cgColor,
            UIColor.white.cgColor,
            UIColor.clear.cgColor
        ]
        self.fadeMaskLayer.locations = [0.0, 0.06, 0.92, 1.0]
        self.fadeMaskLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        self.fadeMaskLayer.endPoint = CGPoint(x: 1.0, y: 0.5)

        self.explicitBadge.text = "E"
        self.explicitBadge.font = UIFont.systemFont(ofSize: 9.5, weight: .bold)
        self.explicitBadge.textColor = .black
        self.explicitBadge.textAlignment = .center
        self.explicitBadge.backgroundColor = UIColor.white.withAlphaComponent(0.55)
        self.explicitBadge.layer.cornerRadius = 3.0
        self.explicitBadge.layer.masksToBounds = true
        self.explicitBadge.isHidden = true
        self.addSubview(self.explicitBadge)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.stopMarquee()
    }

    func update(title: String, isExplicit: Bool, animated: Bool) {
        let changed = self.textValue != title || self.isExplicitValue != isExplicit
        self.textValue = title
        self.isExplicitValue = isExplicit
        guard changed else {
            return
        }
        let apply = {
            self.primaryLabel.text = title
            self.secondaryLabel.text = title
            self.explicitBadge.isHidden = !isExplicit
            self.stopMarquee()
            self.setNeedsLayout()
            self.layoutIfNeeded()
            self.updateMarqueeState()
        }
        if animated {
            UIView.transition(with: self, duration: 0.22, options: .transitionCrossDissolve, animations: apply, completion: nil)
        } else {
            apply()
        }
    }

    func setActive(_ active: Bool) {
        self.isActiveValue = active
        self.updateMarqueeState()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let badgeSize: CGFloat = 14.0
        let badgeSpacing: CGFloat = self.isExplicitValue ? 6.0 : 0.0
        let reservedBadge = self.isExplicitValue ? (badgeSize + badgeSpacing) : 0.0
        let maxTextWidth = max(0.0, self.bounds.width - reservedBadge)

        let measured = self.primaryLabel.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: self.bounds.height))
        self.textWidth = ceil(measured.width)
        self.needsMarquee = self.textWidth > maxTextWidth + 1.0 && maxTextWidth > 0.0

        let clipWidth = self.needsMarquee ? maxTextWidth : min(self.textWidth, maxTextWidth)
        self.clipContainer.frame = CGRect(x: 0.0, y: 0.0, width: clipWidth, height: self.bounds.height)

        if self.isExplicitValue {
            self.explicitBadge.frame = CGRect(
                x: clipWidth + badgeSpacing,
                y: floor((self.bounds.height - badgeSize) * 0.5) + 0.5,
                width: badgeSize,
                height: badgeSize
            )
        }

        let labelHeight = ceil(measured.height)
        let labelY = floor((self.bounds.height - labelHeight) * 0.5)
        self.primaryLabel.frame = CGRect(x: 0.0, y: labelY, width: self.textWidth, height: labelHeight)
        self.secondaryLabel.frame = CGRect(x: self.textWidth + self.gap, y: labelY, width: self.textWidth, height: labelHeight)
        self.secondaryLabel.isHidden = !self.needsMarquee
        self.scrollContainer.frame = CGRect(x: 0.0, y: 0.0, width: self.needsMarquee ? (self.textWidth * 2.0 + self.gap) : clipWidth, height: self.bounds.height)

        if self.needsMarquee {
            self.fadeMaskLayer.frame = self.clipContainer.bounds
            self.clipContainer.layer.mask = self.fadeMaskLayer
        } else {
            self.clipContainer.layer.mask = nil
        }

        self.updateMarqueeState()
    }

    private func updateMarqueeState() {
        let allow = self.isActiveValue && self.needsMarquee && !UIAccessibility.isReduceMotionEnabled && !ayuIslandIsThermallyConstrained()
        if allow {
            if !self.isScrolling && self.pendingStart == nil {
                self.scheduleMarqueeCycle(delay: 1.5)
            }
        } else {
            self.stopMarquee()
        }
    }

    private func scheduleMarqueeCycle(delay: TimeInterval) {
        self.pendingStart?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }
            self.pendingStart = nil
            self.runMarqueeAnimation()
        }
        self.pendingStart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func runMarqueeAnimation() {
        guard self.isActiveValue && self.needsMarquee && !UIAccessibility.isReduceMotionEnabled && !ayuIslandIsThermallyConstrained() else {
            self.stopMarquee()
            return
        }
        let distance = self.textWidth + self.gap
        guard distance > 1.0 else {
            return
        }
        self.isScrolling = true
        let duration = max(2.5, Double(distance) / 30.0)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.isScrolling else {
                return
            }
            self.isScrolling = false
            self.scrollContainer.layer.removeAnimation(forKey: "marquee")
            if self.isActiveValue && self.needsMarquee && !UIAccessibility.isReduceMotionEnabled && !ayuIslandIsThermallyConstrained() {
                self.scheduleMarqueeCycle(delay: 1.5)
            }
        }
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        animation.fromValue = 0.0
        animation.toValue = -distance
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.isRemovedOnCompletion = false
        animation.fillMode = .forwards
        self.scrollContainer.layer.add(animation, forKey: "marquee")
        CATransaction.commit()
    }

    func stopMarquee() {
        self.pendingStart?.cancel()
        self.pendingStart = nil
        self.isScrolling = false
        self.scrollContainer.layer.removeAnimation(forKey: "marquee")
    }
}

private final class AyuIslandScrubberView: UIView {
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    private let trackBackground = UIView()
    private let trackFill = UIView()

    private var duration: Double = 0.0
    private var currentTime: Double = 0.0
    private var scrubbingTime: Double = 0.0
    private var isTracking = false
    private var canSeek = true

    var onTrackingChanged: ((Bool) -> Void)?
    var onSeek: ((Double) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        let font = UIFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .medium)
        self.elapsedLabel.font = font
        self.elapsedLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        self.elapsedLabel.textAlignment = .left
        self.elapsedLabel.text = "0:00"

        self.remainingLabel.font = font
        self.remainingLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        self.remainingLabel.textAlignment = .right
        self.remainingLabel.text = "-0:00"

        self.trackBackground.backgroundColor = UIColor.white.withAlphaComponent(0.22)
        self.trackBackground.clipsToBounds = true
        self.trackBackground.layer.cornerCurve = .continuous

        self.trackFill.backgroundColor = UIColor.white.withAlphaComponent(0.88)
        self.trackFill.layer.cornerCurve = .continuous

        self.addSubview(self.elapsedLabel)
        self.addSubview(self.remainingLabel)
        self.addSubview(self.trackBackground)
        self.trackBackground.addSubview(self.trackFill)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(self.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        self.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: self, action: #selector(self.handleTap(_:)))
        self.addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(currentTime: Double, duration: Double, canSeek: Bool) {
        self.canSeek = canSeek && duration > 0.0
        self.duration = max(0.0, duration)
        if !self.isTracking {
            self.currentTime = max(0.0, min(self.duration, currentTime))
            self.updateLabelsAndTrack(animated: false)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.layoutTrack(height: self.isTracking ? 8.0 : 4.0)
    }

    private func layoutTrack(height: CGFloat) {
        let labelWidth: CGFloat = 44.0
        let spacing: CGFloat = 8.0
        self.elapsedLabel.frame = CGRect(x: 0.0, y: 0.0, width: labelWidth, height: self.bounds.height)
        self.remainingLabel.frame = CGRect(x: self.bounds.width - labelWidth, y: 0.0, width: labelWidth, height: self.bounds.height)

        let trackX = labelWidth + spacing
        let trackWidth = max(0.0, self.bounds.width - (labelWidth + spacing) * 2.0)
        let trackY = (self.bounds.height - height) * 0.5
        self.trackBackground.frame = CGRect(x: trackX, y: trackY, width: trackWidth, height: height)
        self.trackBackground.layer.cornerRadius = height * 0.5

        let displayedTime = self.isTracking ? self.scrubbingTime : self.currentTime
        let progress = self.duration > 0.0 ? CGFloat(max(0.0, min(1.0, displayedTime / self.duration))) : 0.0
        self.trackFill.frame = CGRect(x: 0.0, y: 0.0, width: trackWidth * progress, height: height)
        self.trackFill.layer.cornerRadius = height * 0.5
    }

    private func updateLabelsAndTrack(animated: Bool) {
        let displayedTime = self.isTracking ? self.scrubbingTime : self.currentTime
        let remaining = max(0.0, self.duration - displayedTime)
        self.elapsedLabel.text = ayuIslandFormatTime(displayedTime, negative: false)
        self.remainingLabel.text = ayuIslandFormatTime(remaining, negative: true)
        let targetHeight: CGFloat = self.isTracking ? 8.0 : 4.0
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.22, delay: 0.0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.0, options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                self.layoutTrack(height: targetHeight)
                self.trackFill.backgroundColor = UIColor.white.withAlphaComponent(self.isTracking ? 1.0 : 0.88)
            }, completion: nil)
        } else {
            self.layoutTrack(height: targetHeight)
            self.trackFill.backgroundColor = UIColor.white.withAlphaComponent(self.isTracking ? 1.0 : 0.88)
        }
    }

    private func time(for locationX: CGFloat) -> Double {
        let trackFrame = self.trackBackground.frame
        guard trackFrame.width > 0.0, self.duration > 0.0 else {
            return 0.0
        }
        let fraction = max(0.0, min(1.0, (locationX - trackFrame.minX) / trackFrame.width))
        return Double(fraction) * self.duration
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard self.canSeek, recognizer.state == .ended else {
            return
        }
        let location = recognizer.location(in: self)
        let target = self.time(for: location.x)
        self.currentTime = target
        self.updateLabelsAndTrack(animated: false)
        self.onSeek?(target)
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard self.canSeek else {
            return
        }
        let location = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            self.isTracking = true
            self.scrubbingTime = self.time(for: location.x)
            self.onTrackingChanged?(true)
            self.updateLabelsAndTrack(animated: true)
        case .changed:
            self.scrubbingTime = self.time(for: location.x)
            self.updateLabelsAndTrack(animated: false)
        case .ended:
            let target = self.time(for: location.x)
            self.isTracking = false
            self.currentTime = target
            self.onTrackingChanged?(false)
            self.updateLabelsAndTrack(animated: true)
            self.onSeek?(target)
        case .cancelled, .failed:
            self.isTracking = false
            self.onTrackingChanged?(false)
            self.updateLabelsAndTrack(animated: true)
        default:
            break
        }
    }
}

private final class AyuMusicIslandOverlayNode: ASDisplayNode, UIGestureRecognizerDelegate {
    private let backdropView = UIView()
    private let metaballBridgeLayer = CAShapeLayer()
    private let compactBubbleView = UIView()
    private let compactBubbleImageView = UIImageView()
    private let compactPillIndicator = UIView()

    private let islandView = UIView()
    private let contentContainer = UIView()

    private let artworkImageView = UIImageView()
    private let titleView = AyuIslandMarqueeTitleView()
    private let subtitleLabel = UILabel()
    private let equalizerView = AyuIslandEqualizerView()
    private let scrubberView = AyuIslandScrubberView()

    private let controlsContainer = UIView()
    private let speedButton = UIButton(type: .system)
    private let backwardButton = UIButton(type: .system)
    private let playPauseButton = UIButton(type: .custom)
    private let playPauseImageView = UIImageView()
    private let forwardButton = UIButton(type: .system)
    private let routePickerView = AVRoutePickerView()

    private var currentLayout: ContainerViewLayout?
    private var snapshot: AyuMusicIslandSnapshot?
    private var currentArtworkTrackId: String?
    private var currentPlayPauseState: Bool?
    private var currentKind: AyuMusicIslandMediaKind?
    private var isPresented = false
    private var isDismissing = false
    private var isAppActive = true
    private var isScrubbing = false
    private var isHoldingSeek = false

    private var autoDismissTimer: Foundation.Timer?
    private var progressTimer: Foundation.Timer?
    private var holdSeekTimer: Foundation.Timer?
    private var holdSeekDirection: Double = 0.0
    private var lifecycleObservers: [NSObjectProtocol] = []

    var onTogglePlayPause: (() -> Void)?
    var onSkipPrevious: (() -> Void)?
    var onSkipNext: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    var onCycleRate: (() -> Void)?
    var onRequestDismiss: ((Bool) -> Void)?

    private let pillSize = CGSize(width: 126.0, height: 36.0)
    private let cardHeight: CGFloat = 186.0
    private let expandedCornerRadius: CGFloat = 42.0

    override init() {
        super.init()
        self.backgroundColor = .clear
    }

    deinit {
        self.stopTimers()
        for observer in self.lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        self.lifecycleObservers.removeAll()
    }

    override func didLoad() {
        super.didLoad()

        self.backdropView.backgroundColor = UIColor.black.withAlphaComponent(0.15)
        self.backdropView.alpha = 0.0
        self.view.addSubview(self.backdropView)

        let backdropTap = UITapGestureRecognizer(target: self, action: #selector(self.backdropTapped))
        self.backdropView.addGestureRecognizer(backdropTap)

        let backdropPan = UIPanGestureRecognizer(target: self, action: #selector(self.backdropPanned(_:)))
        self.backdropView.addGestureRecognizer(backdropPan)

        self.metaballBridgeLayer.fillColor = UIColor.black.cgColor
        self.metaballBridgeLayer.isHidden = true
        self.view.layer.addSublayer(self.metaballBridgeLayer)

        self.compactBubbleView.backgroundColor = .black
        self.compactBubbleView.layer.cornerRadius = 18.0
        self.compactBubbleView.layer.cornerCurve = .continuous
        self.compactBubbleView.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        self.compactBubbleView.layer.borderWidth = UIScreenPixel
        self.compactBubbleView.clipsToBounds = true
        self.compactBubbleView.isHidden = true
        self.view.addSubview(self.compactBubbleView)

        self.compactBubbleImageView.contentMode = .scaleAspectFill
        self.compactBubbleImageView.layer.cornerRadius = 13.0
        self.compactBubbleImageView.layer.cornerCurve = .continuous
        self.compactBubbleImageView.clipsToBounds = true
        self.compactBubbleView.addSubview(self.compactBubbleImageView)

        self.islandView.backgroundColor = .black
        self.islandView.layer.cornerCurve = .continuous
        self.islandView.layer.cornerRadius = self.pillSize.height * 0.5
        self.islandView.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        self.islandView.layer.borderWidth = UIScreenPixel
        self.islandView.layer.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        self.islandView.clipsToBounds = true
        self.view.addSubview(self.islandView)

        self.compactPillIndicator.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        self.compactPillIndicator.layer.cornerRadius = 4.0
        self.compactPillIndicator.isUserInteractionEnabled = false
        self.islandView.addSubview(self.compactPillIndicator)

        self.contentContainer.alpha = 0.0
        self.islandView.addSubview(self.contentContainer)

        self.artworkImageView.contentMode = .scaleAspectFill
        self.artworkImageView.layer.cornerRadius = 12.0
        self.artworkImageView.layer.cornerCurve = .continuous
        self.artworkImageView.clipsToBounds = true
        self.artworkImageView.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        self.contentContainer.addSubview(self.artworkImageView)

        self.contentContainer.addSubview(self.titleView)

        self.subtitleLabel.font = UIFont.systemFont(ofSize: 15.0, weight: .regular)
        self.subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        self.subtitleLabel.lineBreakMode = .byTruncatingTail
        self.contentContainer.addSubview(self.subtitleLabel)

        self.contentContainer.addSubview(self.equalizerView)

        self.scrubberView.onTrackingChanged = { [weak self] tracking in
            guard let self else {
                return
            }
            self.isScrubbing = tracking
            if tracking {
                self.cancelAutoDismiss()
            } else {
                self.resetAutoDismissTimer()
            }
        }
        self.scrubberView.onSeek = { [weak self] targetTime in
            self?.onSeek?(targetTime)
            self?.resetAutoDismissTimer()
        }
        self.contentContainer.addSubview(self.scrubberView)

        self.contentContainer.addSubview(self.controlsContainer)

        self.speedButton.setTitleColor(.white, for: .normal)
        self.speedButton.titleLabel?.font = UIFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .semibold)
        self.speedButton.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        self.speedButton.layer.cornerRadius = 13.0
        self.speedButton.layer.cornerCurve = .continuous
        self.speedButton.addTarget(self, action: #selector(self.speedPressed), for: .touchUpInside)
        self.speedButton.isHidden = true
        self.controlsContainer.addSubview(self.speedButton)

        self.backwardButton.tintColor = .white
        self.backwardButton.addTarget(self, action: #selector(self.backwardPressed), for: .touchUpInside)
        let backwardHold = UILongPressGestureRecognizer(target: self, action: #selector(self.backwardHeld(_:)))
        backwardHold.minimumPressDuration = 0.35
        self.backwardButton.addGestureRecognizer(backwardHold)
        self.controlsContainer.addSubview(self.backwardButton)

        self.playPauseImageView.tintColor = .white
        self.playPauseImageView.contentMode = .center
        self.playPauseButton.addSubview(self.playPauseImageView)
        self.playPauseButton.addTarget(self, action: #selector(self.playPausePressed), for: .touchUpInside)
        self.controlsContainer.addSubview(self.playPauseButton)

        self.forwardButton.tintColor = .white
        self.forwardButton.addTarget(self, action: #selector(self.forwardPressed), for: .touchUpInside)
        let forwardHold = UILongPressGestureRecognizer(target: self, action: #selector(self.forwardHeld(_:)))
        forwardHold.minimumPressDuration = 0.35
        self.forwardButton.addGestureRecognizer(forwardHold)
        self.controlsContainer.addSubview(self.forwardButton)

        self.routePickerView.tintColor = .white
        self.routePickerView.activeTintColor = .white
        self.routePickerView.prioritizesVideoDevices = false
        self.controlsContainer.addSubview(self.routePickerView)

        let cardTap = UITapGestureRecognizer(target: self, action: #selector(self.islandTapped))
        cardTap.delegate = self
        self.islandView.addGestureRecognizer(cardTap)

        let cardPan = UIPanGestureRecognizer(target: self, action: #selector(self.islandPanned(_:)))
        cardPan.delegate = self
        self.islandView.addGestureRecognizer(cardPan)

        let center = NotificationCenter.default
        self.lifecycleObservers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.handleAppActiveChanged(false)
        }))
        self.lifecycleObservers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.handleAppActiveChanged(true)
        }))
        self.lifecycleObservers.append(center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.refreshActiveAnimations()
        }))

        if let snapshot = self.snapshot {
            self.applySnapshot(snapshot, animated: false)
        }
    }

    func updateLayout(layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        self.currentLayout = layout
        self.backdropView.frame = CGRect(origin: .zero, size: layout.size)
        let topY = self.topAnchorY(for: layout)
        let cardWidth = self.expandedCardWidth(for: layout)
        self.contentContainer.frame = CGRect(origin: .zero, size: CGSize(width: cardWidth, height: self.cardHeight))
        self.layoutExpandedContent(size: CGSize(width: cardWidth, height: self.cardHeight))

        if self.isPresented && !self.isDismissing {
            self.islandView.layer.position = CGPoint(x: layout.size.width * 0.5, y: topY)
            self.islandView.layer.bounds = CGRect(origin: .zero, size: CGSize(width: cardWidth, height: self.cardHeight))
        } else if !self.isPresented {
            self.islandView.layer.position = CGPoint(x: layout.size.width * 0.5, y: topY)
            self.islandView.layer.bounds = CGRect(origin: .zero, size: self.pillSize)
            self.compactPillIndicator.frame = CGRect(x: 14.0, y: 14.0, width: 8.0, height: 8.0)
        }
    }

    private func topAnchorY(for layout: ContainerViewLayout) -> CGFloat {
        return max(10.0, layout.safeInsets.top)
    }

    private func expandedCardWidth(for layout: ContainerViewLayout) -> CGFloat {
        let horizontalInset: CGFloat = 10.0
        return min(max(280.0, layout.size.width - horizontalInset * 2.0), 420.0)
    }

    private func layoutExpandedContent(size: CGSize) {
        let sidePadding: CGFloat = 20.0
        let topPadding: CGFloat = 18.0
        let artworkSize: CGFloat = 56.0
        self.artworkImageView.frame = CGRect(x: sidePadding, y: topPadding, width: artworkSize, height: artworkSize)

        let eqSize = CGSize(width: 28.0, height: 20.0)
        self.equalizerView.frame = CGRect(
            x: size.width - sidePadding - eqSize.width,
            y: topPadding + floor((artworkSize - eqSize.height) * 0.5),
            width: eqSize.width,
            height: eqSize.height
        )

        let textX = sidePadding + artworkSize + 14.0
        let textWidth = max(40.0, self.equalizerView.frame.minX - textX - 12.0)
        self.titleView.frame = CGRect(x: textX, y: topPadding + 6.0, width: textWidth, height: 22.0)
        self.subtitleLabel.frame = CGRect(x: textX, y: topPadding + 30.0, width: textWidth, height: 20.0)

        let scrubberY = topPadding + artworkSize + 14.0
        self.scrubberView.frame = CGRect(x: sidePadding, y: scrubberY, width: size.width - sidePadding * 2.0, height: 26.0)

        let controlsY = scrubberY + 26.0 + 10.0
        let controlsHeight: CGFloat = 44.0
        self.controlsContainer.frame = CGRect(x: sidePadding, y: controlsY, width: size.width - sidePadding * 2.0, height: controlsHeight)
        self.layoutControls(in: self.controlsContainer.bounds)
    }

    private func layoutControls(in bounds: CGRect) {
        let centerX = bounds.width * 0.5
        let centerY = bounds.height * 0.5
        let playSize: CGFloat = 48.0
        let skipSize: CGFloat = 44.0
        let routeSize: CGFloat = 34.0

        self.playPauseButton.frame = CGRect(x: centerX - playSize * 0.5, y: centerY - playSize * 0.5, width: playSize, height: playSize)
        self.playPauseImageView.frame = self.playPauseButton.bounds

        let isVoice = self.currentKind == .voice || self.currentKind == .instantVideo
        let skipOffset: CGFloat = isVoice ? 68.0 : 72.0
        self.backwardButton.frame = CGRect(x: centerX - skipOffset - skipSize * 0.5, y: centerY - skipSize * 0.5, width: skipSize, height: skipSize)
        self.forwardButton.frame = CGRect(x: centerX + skipOffset - skipSize * 0.5, y: centerY - skipSize * 0.5, width: skipSize, height: skipSize)
        self.routePickerView.frame = CGRect(x: bounds.width - routeSize, y: centerY - routeSize * 0.5, width: routeSize, height: routeSize)

        let speedWidth: CGFloat = 44.0
        let speedHeight: CGFloat = 26.0
        self.speedButton.frame = CGRect(x: 0.0, y: centerY - speedHeight * 0.5, width: speedWidth, height: speedHeight)
        self.speedButton.isHidden = !isVoice
    }

    func applySnapshot(_ snapshot: AyuMusicIslandSnapshot, animated: Bool) {
        let trackChanged = self.snapshot?.trackId != snapshot.trackId
        let kindChanged = self.currentKind != snapshot.kind
        self.snapshot = snapshot
        self.currentKind = snapshot.kind

        guard self.isNodeLoaded else {
            return
        }

        let crossfade = animated && trackChanged && self.isPresented
        self.titleView.update(title: snapshot.title, isExplicit: snapshot.isExplicit, animated: crossfade)

        let updateSubtitle = {
            self.subtitleLabel.text = snapshot.subtitle
        }
        if crossfade {
            UIView.transition(with: self.subtitleLabel, duration: 0.22, options: .transitionCrossDissolve, animations: updateSubtitle, completion: nil)
        } else {
            updateSubtitle()
        }

        if kindChanged {
            let skipConfig = UIImage.SymbolConfiguration(pointSize: 23.0, weight: .semibold)
            let isVoice = snapshot.kind == .voice || snapshot.kind == .instantVideo
            self.backwardButton.setImage(UIImage(systemName: isVoice ? "gobackward.15" : "backward.fill", withConfiguration: skipConfig), for: .normal)
            self.forwardButton.setImage(UIImage(systemName: isVoice ? "goforward.15" : "forward.fill", withConfiguration: skipConfig), for: .normal)
            self.layoutControls(in: self.controlsContainer.bounds)
        }

        let rate = AudioPlaybackRate(snapshot.baseRate)
        self.speedButton.setTitle(rate.stringValue.uppercased(), for: .normal)

        self.backwardButton.alpha = snapshot.canSkipPrevious ? 1.0 : 0.4
        self.backwardButton.isEnabled = snapshot.canSkipPrevious
        self.forwardButton.alpha = snapshot.canSkipNext ? 1.0 : 0.4
        self.forwardButton.isEnabled = snapshot.canSkipNext

        self.updatePlayPauseIcon(isPlaying: snapshot.isPlaying, animated: animated && self.isPresented)
        self.scrubberView.update(currentTime: snapshot.livePosition(), duration: snapshot.duration, canSeek: snapshot.canSeek)

        if trackChanged && self.currentArtworkTrackId != snapshot.trackId {
            let fallback = ayuIslandMakeFallbackArtwork(kind: snapshot.kind, title: snapshot.title)
            self.setArtworkImage(fallback, animated: crossfade)
        }

        self.refreshActiveAnimations()
    }

    func applyArtwork(_ image: UIImage?, forTrackId trackId: String) {
        guard self.snapshot?.trackId == trackId else {
            return
        }
        self.currentArtworkTrackId = trackId
        let finalImage = image ?? ayuIslandMakeFallbackArtwork(kind: self.snapshot?.kind ?? .music, title: self.snapshot?.title ?? "")
        guard self.isNodeLoaded else {
            return
        }
        self.setArtworkImage(finalImage, animated: self.isPresented)
    }

    private func setArtworkImage(_ image: UIImage, animated: Bool) {
        self.compactBubbleImageView.image = image
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: self.artworkImageView, duration: 0.22, options: .transitionCrossDissolve, animations: {
                self.artworkImageView.image = image
            }, completion: nil)
        } else {
            self.artworkImageView.image = image
        }
    }

    private func updatePlayPauseIcon(isPlaying: Bool, animated: Bool) {
        guard self.currentPlayPauseState != isPlaying else {
            return
        }
        self.currentPlayPauseState = isPlaying
        let config = UIImage.SymbolConfiguration(pointSize: 30.0, weight: .bold)
        guard let image = UIImage(systemName: isPlaying ? "pause.fill" : "play.fill", withConfiguration: config) else {
            return
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            if #available(iOS 17.0, *) {
                self.playPauseImageView.setSymbolImage(image, contentTransition: .replace)
            } else {
                UIView.transition(with: self.playPauseImageView, duration: 0.18, options: .transitionCrossDissolve, animations: {
                    self.playPauseImageView.image = image
                }, completion: nil)
            }
        } else {
            self.playPauseImageView.image = image
        }
    }

    func animateIn() {
        guard let layout = self.currentLayout, !self.isPresented else {
            return
        }
        self.isPresented = true
        let topY = self.topAnchorY(for: layout)
        let cardWidth = self.expandedCardWidth(for: layout)
        let targetSize = CGSize(width: cardWidth, height: self.cardHeight)

        self.contentContainer.frame = CGRect(origin: .zero, size: targetSize)
        self.layoutExpandedContent(size: targetSize)

        if UIAccessibility.isReduceMotionEnabled {
            self.compactBubbleView.isHidden = true
            self.metaballBridgeLayer.isHidden = true
            self.compactPillIndicator.isHidden = true

            self.islandView.layer.position = CGPoint(x: layout.size.width * 0.5, y: topY)
            self.islandView.layer.bounds = CGRect(origin: .zero, size: targetSize)
            self.islandView.layer.cornerRadius = self.expandedCornerRadius
            self.islandView.alpha = 0.0
            self.islandView.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
            self.contentContainer.alpha = 1.0
            self.contentContainer.transform = .identity

            UIView.animate(withDuration: 0.22, delay: 0.0, options: [.curveEaseOut], animations: {
                self.backdropView.alpha = 1.0
                self.islandView.alpha = 1.0
                self.islandView.transform = .identity
            }, completion: { [weak self] _ in
                self?.didFinishPresenting()
            })
            return
        }

        let pillCenterX = layout.size.width * 0.5
        self.islandView.layer.position = CGPoint(x: pillCenterX, y: topY)
        self.islandView.layer.bounds = CGRect(origin: .zero, size: self.pillSize)
        self.islandView.layer.cornerRadius = self.pillSize.height * 0.5
        self.islandView.transform = .identity
        self.islandView.alpha = 1.0

        self.compactPillIndicator.isHidden = false
        self.compactPillIndicator.alpha = 1.0
        self.compactPillIndicator.frame = CGRect(x: 14.0, y: 14.0, width: 8.0, height: 8.0)

        let bubbleSize: CGFloat = 36.0
        let bubbleGap: CGFloat = 8.0
        let pillRightX = pillCenterX + self.pillSize.width * 0.5
        let bubbleStartFrame = CGRect(x: pillRightX + bubbleGap, y: topY, width: bubbleSize, height: bubbleSize)
        self.compactBubbleView.isHidden = false
        self.compactBubbleView.alpha = 1.0
        self.compactBubbleView.frame = bubbleStartFrame
        self.compactBubbleImageView.frame = CGRect(x: 5.0, y: 5.0, width: 26.0, height: 26.0)

        self.metaballBridgeLayer.isHidden = false
        self.metaballBridgeLayer.opacity = 1.0
        self.metaballBridgeLayer.path = self.makeMetaballBridgePath(pillRightX: pillRightX, bubbleLeftX: bubbleStartFrame.minX, topY: topY, height: bubbleSize)

        self.contentContainer.alpha = 0.0
        self.contentContainer.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)

        let thermalConstrained = ayuIslandIsThermallyConstrained()

        UIView.animate(withDuration: 0.13, delay: 0.0, options: [.curveEaseIn], animations: {
            self.backdropView.alpha = 1.0
            self.compactBubbleView.frame = CGRect(x: pillRightX - bubbleSize, y: topY, width: bubbleSize, height: bubbleSize)
            self.compactBubbleView.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
            self.compactPillIndicator.alpha = 0.0
        }, completion: { [weak self] _ in
            guard let self, !self.isDismissing else {
                return
            }
            self.compactBubbleView.isHidden = true
            self.compactBubbleView.transform = .identity
            self.metaballBridgeLayer.isHidden = true
            self.compactPillIndicator.isHidden = true

            UIView.animate(withDuration: 0.10, delay: 0.0, options: [.curveEaseInOut], animations: {
                self.islandView.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
            }, completion: { [weak self] _ in
                guard let self, !self.isDismissing else {
                    return
                }
                let boundsAnim = ayuIslandSpringAnimation(
                    keyPath: "bounds.size",
                    from: NSValue(cgSize: self.pillSize),
                    to: NSValue(cgSize: targetSize),
                    dampingRatio: 0.72,
                    response: 0.42
                )
                let radiusAnim = ayuIslandSpringAnimation(
                    keyPath: "cornerRadius",
                    from: self.pillSize.height * 0.5,
                    to: self.expandedCornerRadius,
                    dampingRatio: 0.72,
                    response: 0.42
                )
                let scaleAnim = ayuIslandSpringAnimation(
                    keyPath: "transform",
                    from: NSValue(caTransform3D: CATransform3DMakeScale(0.96, 0.96, 1.0)),
                    to: NSValue(caTransform3D: CATransform3DIdentity),
                    dampingRatio: 0.72,
                    response: 0.42
                )

                self.islandView.layer.bounds = CGRect(origin: .zero, size: targetSize)
                self.islandView.layer.cornerRadius = self.expandedCornerRadius
                self.islandView.transform = .identity

                self.islandView.layer.add(boundsAnim, forKey: "islandExpandBounds")
                self.islandView.layer.add(radiusAnim, forKey: "islandExpandRadius")
                self.islandView.layer.add(scaleAnim, forKey: "islandExpandScale")

                if !thermalConstrained, let blurFilter = ayuIslandMakeGaussianBlurFilter(radius: 20.0) {
                    self.contentContainer.layer.filters = [blurFilter]
                    let blurAnim = CABasicAnimation(keyPath: "filters.gaussianBlur.inputRadius")
                    blurAnim.fromValue = 20.0
                    blurAnim.toValue = 0.0
                    blurAnim.beginTime = CACurrentMediaTime() + 0.06
                    blurAnim.duration = 0.30
                    blurAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    blurAnim.fillMode = .backwards
                    self.contentContainer.layer.setValue(0.0, forKeyPath: "filters.gaussianBlur.inputRadius")
                    self.contentContainer.layer.add(blurAnim, forKey: "contentRevealBlur")
                }

                UIView.animate(withDuration: 0.30, delay: 0.06, options: [.curveEaseOut], animations: {
                    self.contentContainer.alpha = 1.0
                    self.contentContainer.transform = .identity
                }, completion: { [weak self] _ in
                    guard let self else {
                        return
                    }
                    self.contentContainer.layer.filters = nil
                    if !self.isDismissing {
                        self.didFinishPresenting()
                    }
                })
            })
        })
    }

    private func makeMetaballBridgePath(pillRightX: CGFloat, bubbleLeftX: CGFloat, topY: CGFloat, height: CGFloat) -> CGPath {
        let pinch: CGFloat = 7.0
        let leftX = pillRightX - 10.0
        let rightX = bubbleLeftX + 10.0
        let midX = (leftX + rightX) * 0.5
        let path = UIBezierPath()
        path.move(to: CGPoint(x: leftX, y: topY + 2.0))
        path.addQuadCurve(to: CGPoint(x: rightX, y: topY + 2.0), controlPoint: CGPoint(x: midX, y: topY + pinch))
        path.addLine(to: CGPoint(x: rightX, y: topY + height - 2.0))
        path.addQuadCurve(to: CGPoint(x: leftX, y: topY + height - 2.0), controlPoint: CGPoint(x: midX, y: topY + height - pinch))
        path.close()
        return path.cgPath
    }

    private func didFinishPresenting() {
        self.startProgressTimer()
        self.refreshActiveAnimations()
        self.resetAutoDismissTimer()
    }

    func animateOut(completion: @escaping () -> Void) {
        guard !self.isDismissing else {
            return
        }
        self.isDismissing = true
        self.stopTimers()
        self.equalizerView.stop()
        self.titleView.setActive(false)
        self.compactBubbleView.isHidden = true
        self.metaballBridgeLayer.isHidden = true

        if UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.18, delay: 0.0, options: [.curveEaseIn], animations: {
                self.backdropView.alpha = 0.0
                self.islandView.alpha = 0.0
                self.islandView.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
            }, completion: { _ in
                completion()
            })
            return
        }

        let currentSize = self.islandView.layer.presentation()?.bounds.size ?? self.islandView.layer.bounds.size
        let currentRadius = self.islandView.layer.presentation()?.cornerRadius ?? self.islandView.layer.cornerRadius

        if !ayuIslandIsThermallyConstrained(), let blurFilter = ayuIslandMakeGaussianBlurFilter(radius: 0.0) {
            self.contentContainer.layer.filters = [blurFilter]
            let blurAnim = CABasicAnimation(keyPath: "filters.gaussianBlur.inputRadius")
            blurAnim.fromValue = 0.0
            blurAnim.toValue = 14.0
            blurAnim.duration = 0.14
            blurAnim.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.contentContainer.layer.setValue(14.0, forKeyPath: "filters.gaussianBlur.inputRadius")
            self.contentContainer.layer.add(blurAnim, forKey: "contentHideBlur")
        }

        UIView.animate(withDuration: 0.14, delay: 0.0, options: [.curveEaseIn], animations: {
            self.contentContainer.alpha = 0.0
            self.contentContainer.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        }, completion: nil)

        let boundsAnim = ayuIslandSpringAnimation(
            keyPath: "bounds.size",
            from: NSValue(cgSize: currentSize),
            to: NSValue(cgSize: self.pillSize),
            dampingRatio: 1.0,
            response: 0.28
        )
        let radiusAnim = ayuIslandSpringAnimation(
            keyPath: "cornerRadius",
            from: currentRadius,
            to: self.pillSize.height * 0.5,
            dampingRatio: 1.0,
            response: 0.28
        )

        self.islandView.layer.bounds = CGRect(origin: .zero, size: self.pillSize)
        self.islandView.layer.cornerRadius = self.pillSize.height * 0.5
        self.islandView.layer.add(boundsAnim, forKey: "islandCollapseBounds")
        self.islandView.layer.add(radiusAnim, forKey: "islandCollapseRadius")

        UIView.animate(withDuration: 0.25, delay: 0.0, options: [.curveEaseOut], animations: {
            self.backdropView.alpha = 0.0
            self.islandView.transform = .identity
        }, completion: nil)

        UIView.animate(withDuration: 0.09, delay: 0.26, options: [.curveEaseIn], animations: {
            self.islandView.alpha = 0.0
        }, completion: { _ in
            self.contentContainer.layer.filters = nil
            completion()
        })
    }

    private func handleAppActiveChanged(_ active: Bool) {
        self.isAppActive = active
        if active && self.isPresented && !self.isDismissing {
            self.startProgressTimer()
            self.resetAutoDismissTimer()
        } else {
            self.progressTimer?.invalidate()
            self.progressTimer = nil
            self.cancelAutoDismiss()
        }
        self.refreshActiveAnimations()
    }

    private func refreshActiveAnimations() {
        let active = self.isPresented && !self.isDismissing && self.isAppActive
        let isPlaying = self.snapshot?.isPlaying ?? false
        self.equalizerView.update(isPlaying: isPlaying, isActive: active)
        self.titleView.setActive(active)
    }

    private func startProgressTimer() {
        guard self.progressTimer == nil else {
            return
        }
        self.progressTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true, block: { [weak self] _ in
            guard let self, let snapshot = self.snapshot, !self.isScrubbing else {
                return
            }
            self.scrubberView.update(currentTime: snapshot.livePosition(), duration: snapshot.duration, canSeek: snapshot.canSeek)
        })
    }

    private func resetAutoDismissTimer() {
        self.cancelAutoDismiss()
        guard self.isPresented && !self.isDismissing && self.isAppActive && !self.isScrubbing && !self.isHoldingSeek else {
            return
        }
        self.autoDismissTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 6.0, repeats: false, block: { [weak self] _ in
            self?.onRequestDismiss?(false)
        })
    }

    private func cancelAutoDismiss() {
        self.autoDismissTimer?.invalidate()
        self.autoDismissTimer = nil
    }

    private func stopTimers() {
        self.cancelAutoDismiss()
        self.progressTimer?.invalidate()
        self.progressTimer = nil
        self.holdSeekTimer?.invalidate()
        self.holdSeekTimer = nil
    }

    @objc private func backdropTapped() {
        self.onRequestDismiss?(false)
    }

    @objc private func backdropPanned(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .changed else {
            return
        }
        let translation = recognizer.translation(in: self.backdropView)
        if abs(translation.y) > 12.0 || abs(translation.x) > 16.0 {
            self.onRequestDismiss?(false)
        }
    }

    @objc private func islandTapped() {
        self.onRequestDismiss?(true)
    }

    @objc private func islandPanned(_ recognizer: UIPanGestureRecognizer) {
        guard self.isPresented && !self.isDismissing else {
            return
        }
        let translation = recognizer.translation(in: self.view)
        let velocity = recognizer.velocity(in: self.view)
        switch recognizer.state {
        case .began:
            self.cancelAutoDismiss()
        case .changed:
            let dampened = translation.y >= 0.0 ? pow(translation.y, 0.82) : -pow(-translation.y, 0.82)
            self.islandView.transform = CGAffineTransform(translationX: 0.0, y: dampened)
        case .ended, .cancelled:
            if translation.y < -28.0 || velocity.y < -300.0 {
                self.onRequestDismiss?(false)
            } else if translation.y > 36.0 || velocity.y > 350.0 {
                self.onRequestDismiss?(true)
            } else {
                UIView.animate(withDuration: 0.28, delay: 0.0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.0, options: [.allowUserInteraction], animations: {
                    self.islandView.transform = .identity
                }, completion: nil)
                self.resetAutoDismissTimer()
            }
        default:
            break
        }
    }

    @objc private func playPausePressed() {
        self.resetAutoDismissTimer()
        self.onTogglePlayPause?()
    }

    @objc private func backwardPressed() {
        self.resetAutoDismissTimer()
        if let snapshot = self.snapshot, snapshot.kind == .voice || snapshot.kind == .instantVideo {
            let target = max(0.0, snapshot.livePosition() - 15.0)
            self.onSeek?(target)
        } else {
            self.onSkipPrevious?()
        }
    }

    @objc private func forwardPressed() {
        self.resetAutoDismissTimer()
        if let snapshot = self.snapshot, snapshot.kind == .voice || snapshot.kind == .instantVideo {
            let target = min(snapshot.duration, snapshot.livePosition() + 15.0)
            self.onSeek?(target)
        } else {
            self.onSkipNext?()
        }
    }

    @objc private func speedPressed() {
        self.resetAutoDismissTimer()
        self.onCycleRate?()
    }

    @objc private func backwardHeld(_ recognizer: UILongPressGestureRecognizer) {
        self.handleHoldSeek(recognizer: recognizer, direction: -1.0)
    }

    @objc private func forwardHeld(_ recognizer: UILongPressGestureRecognizer) {
        self.handleHoldSeek(recognizer: recognizer, direction: 1.0)
    }

    private func handleHoldSeek(recognizer: UILongPressGestureRecognizer, direction: Double) {
        guard let snapshot = self.snapshot, snapshot.kind == .music, snapshot.canSeek else {
            return
        }
        switch recognizer.state {
        case .began:
            self.isHoldingSeek = true
            self.holdSeekDirection = direction
            self.cancelAutoDismiss()
            self.performHoldSeekStep()
            self.holdSeekTimer?.invalidate()
            self.holdSeekTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true, block: { [weak self] _ in
                self?.performHoldSeekStep()
            })
        case .ended, .cancelled, .failed:
            self.isHoldingSeek = false
            self.holdSeekTimer?.invalidate()
            self.holdSeekTimer = nil
            self.resetAutoDismissTimer()
        default:
            break
        }
    }

    private func performHoldSeekStep() {
        guard let snapshot = self.snapshot, snapshot.duration > 0.0 else {
            return
        }
        let target = max(0.0, min(snapshot.duration, snapshot.livePosition() + self.holdSeekDirection * 5.0))
        self.onSeek?(target)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let touchedView = touch.view {
            if touchedView.isDescendant(of: self.controlsContainer) || touchedView.isDescendant(of: self.scrubberView) {
                return false
            }
        }
        return true
    }
}

private enum AyuMusicIslandSource {
    case telegram(
        context: AccountContext,
        initialData: GlobalControlPanelsContext.MediaPlayback,
        strings: PresentationStrings,
        nameDisplayOrder: PresentationPersonNameOrder,
        dateTimeFormat: PresentationDateTimeFormat,
        openPlayer: () -> Void,
        setRate: (AudioPlaybackRate, MediaNavigationAccessoryPanel.ChangeType) -> Void,
        playPrevious: () -> Void,
        playNext: () -> Void
    )
    case spotify(
        openPlayer: () -> Void
    )
}

private final class AyuMusicIslandOverlayController: ViewController {
    private let source: AyuMusicIslandSource
    private var didAppearOnce = false
    private var isDismissing = false
    private var stateDisposable: Disposable?
    private var artworkDisposable: Disposable?
    private var artworkFetchDisposable: Disposable?
    private var currentTelegramType: MediaManagerPlayerType = .music
    private var currentTelegramRate: AudioPlaybackRate = .x1
    private var loadedArtworkKey: String?
    var onDismissed: (() -> Void)?

    private var islandNode: AyuMusicIslandOverlayNode {
        return self.displayNode as! AyuMusicIslandOverlayNode
    }

    init(source: AyuMusicIslandSource) {
        self.source = source
        super.init(navigationBarPresentationData: nil)
        self.statusBar.statusBarStyle = .Ignore
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.stateDisposable?.dispose()
        self.artworkDisposable?.dispose()
        self.artworkFetchDisposable?.dispose()
    }

    override func loadDisplayNode() {
        let node = AyuMusicIslandOverlayNode()
        self.displayNode = node
        self.displayNodeDidLoad()

        node.onRequestDismiss = { [weak self] openPlayerAfter in
            self?.dismissIsland(openPlayerAfter: openPlayerAfter)
        }

        switch self.source {
        case let .telegram(context, initialData, strings, nameDisplayOrder, dateTimeFormat, _, setRate, playPrevious, playNext):
            self.currentTelegramType = initialData.kind
            node.onTogglePlayPause = { [weak self] in
                guard let self else {
                    return
                }
                context.sharedContext.mediaManager.playlistControl(.playback(.togglePlayPause), type: self.currentTelegramType)
            }
            node.onSkipPrevious = {
                playPrevious()
            }
            node.onSkipNext = {
                playNext()
            }
            node.onSeek = { [weak self] seconds in
                guard let self else {
                    return
                }
                context.sharedContext.mediaManager.playlistControl(.seek(seconds), type: self.currentTelegramType)
            }
            node.onCycleRate = { [weak self] in
                guard let self else {
                    return
                }
                let nextRate: AudioPlaybackRate
                switch self.currentTelegramRate {
                case .x1:
                    nextRate = .x1_5
                case .x1_5:
                    nextRate = .x2
                default:
                    nextRate = .x1
                }
                self.currentTelegramRate = nextRate
                setRate(nextRate, .preset)
            }

            let initialSnapshot = self.makeTelegramSnapshot(
                item: initialData.item,
                status: MediaPlayerStatus(generationTimestamp: 0.0, duration: 0.0, dimensions: CGSize(), timestamp: 0.0, baseRate: 1.0, seekId: 0, status: .paused, soundEnabled: true),
                strings: strings,
                nameDisplayOrder: nameDisplayOrder,
                dateTimeFormat: dateTimeFormat
            )
            node.applySnapshot(initialSnapshot, animated: false)
            self.loadTelegramArtwork(account: initialData.account, item: initialData.item, trackId: initialSnapshot.trackId)

            self.stateDisposable = (context.sharedContext.mediaManager.globalMediaPlayerState
            |> deliverOnMainQueue).start(next: { [weak self] value in
                guard let self, !self.isDismissing else {
                    return
                }
                guard let (account, stateOrLoading, type) = value else {
                    self.dismissIsland(openPlayerAfter: false)
                    return
                }
                self.currentTelegramType = type
                guard case let .state(state) = stateOrLoading else {
                    return
                }
                self.currentTelegramRate = AudioPlaybackRate(state.status.baseRate)
                let snapshot = self.makeTelegramSnapshot(
                    item: state.item,
                    status: state.status,
                    strings: strings,
                    nameDisplayOrder: nameDisplayOrder,
                    dateTimeFormat: dateTimeFormat
                )
                self.islandNode.applySnapshot(snapshot, animated: true)
                self.loadTelegramArtwork(account: account, item: state.item, trackId: snapshot.trackId)
            })

        case .spotify:
            node.onTogglePlayPause = {
                if let state = AyuSpotify.shared.state, !state.isPaused {
                    AyuSpotify.shared.pause()
                } else {
                    AyuSpotify.shared.resume()
                }
            }
            node.onSkipPrevious = {
                AyuSpotify.shared.skipPrevious()
            }
            node.onSkipNext = {
                AyuSpotify.shared.skipNext()
            }
            node.onSeek = { seconds in
                AyuSpotify.shared.seek(positionMs: Int(max(0.0, seconds) * 1000.0))
            }

            if let current = AyuSpotify.shared.state, !current.track.isAdvertisement, !current.track.uri.isEmpty {
                let snapshot = self.makeSpotifySnapshot(state: current)
                node.applySnapshot(snapshot, animated: false)
                self.loadSpotifyArtwork(trackURI: current.track.uri)
            }

            self.stateDisposable = (AyuSpotify.shared.stateSignal
            |> deliverOnMainQueue).start(next: { [weak self] state in
                guard let self, !self.isDismissing else {
                    return
                }
                guard let state, !state.track.isAdvertisement, !state.track.uri.isEmpty else {
                    self.dismissIsland(openPlayerAfter: false)
                    return
                }
                let snapshot = self.makeSpotifySnapshot(state: state)
                self.islandNode.applySnapshot(snapshot, animated: true)
                self.loadSpotifyArtwork(trackURI: state.track.uri)
            })
        }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.islandNode.updateLayout(layout: layout, transition: transition)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !self.didAppearOnce {
            self.didAppearOnce = true
            self.islandNode.animateIn()
        }
    }

    func dismissIsland(openPlayerAfter: Bool) {
        guard !self.isDismissing else {
            return
        }
        self.isDismissing = true
        self.stateDisposable?.dispose()
        self.stateDisposable = nil
        self.artworkDisposable?.dispose()
        self.artworkDisposable = nil
        self.artworkFetchDisposable?.dispose()
        self.artworkFetchDisposable = nil

        self.islandNode.animateOut(completion: { [weak self] in
            guard let self else {
                return
            }
            let openAction: (() -> Void)?
            if openPlayerAfter {
                switch self.source {
                case let .telegram(_, _, _, _, _, openPlayer, _, _, _):
                    openAction = openPlayer
                case let .spotify(openPlayer):
                    openAction = openPlayer
                }
            } else {
                openAction = nil
            }
            self.dismiss()
            self.onDismissed?()
            openAction?()
        })
    }

    private func makeSpotifySnapshot(state: AyuSpotifyPlayerState) -> AyuMusicIslandSnapshot {
        let speed = state.playbackSpeed > 0.0 ? state.playbackSpeed : 1.0
        return AyuMusicIslandSnapshot(
            trackId: state.track.uri,
            title: state.track.name,
            subtitle: state.track.artist,
            isExplicit: state.track.isExplicit,
            isPlaying: !state.isPaused,
            duration: Double(max(0, state.track.durationMs)) / 1000.0,
            timestamp: Double(max(0, state.positionMs)) / 1000.0,
            generationTimestamp: state.receivedAt,
            baseRate: speed,
            kind: .music,
            canSeek: state.canSeek,
            canSkipPrevious: state.canSkipPrevious,
            canSkipNext: state.canSkipNext
        )
    }

    private func makeTelegramSnapshot(
        item: SharedMediaPlaylistItem,
        status: MediaPlayerStatus,
        strings: PresentationStrings,
        nameDisplayOrder: PresentationPersonNameOrder,
        dateTimeFormat: PresentationDateTimeFormat
    ) -> AyuMusicIslandSnapshot {
        var title = strings.MediaPlayer_UnknownTrack
        var subtitle = strings.MediaPlayer_UnknownArtist
        var kind: AyuMusicIslandMediaKind = .music

        if let displayData = item.displayData {
            switch displayData {
            case let .music(trackTitle, performer, _, _, _):
                kind = .music
                title = trackTitle ?? strings.MediaPlayer_UnknownTrack
                subtitle = performer ?? strings.MediaPlayer_UnknownArtist
            case let .voice(author, peer):
                kind = .voice
                title = author?.displayTitle(strings: strings, displayOrder: nameDisplayOrder) ?? ""
                if let peer {
                    if case let .channel(channel) = peer, case .broadcast = channel.info {
                        subtitle = strings.MusicPlayer_VoiceNote
                    } else if case .legacyGroup = peer {
                        subtitle = peer.displayTitle(strings: strings, displayOrder: nameDisplayOrder)
                    } else if case .channel = peer {
                        subtitle = peer.displayTitle(strings: strings, displayOrder: nameDisplayOrder)
                    } else {
                        subtitle = strings.MusicPlayer_VoiceNote
                    }
                } else {
                    subtitle = strings.MusicPlayer_VoiceNote
                }
            case let .instantVideo(author, peer, timestamp):
                kind = .instantVideo
                title = author?.displayTitle(strings: strings, displayOrder: nameDisplayOrder) ?? ""
                if let peer {
                    switch peer {
                    case .legacyGroup, .channel:
                        subtitle = peer.displayTitle(strings: strings, displayOrder: nameDisplayOrder)
                    default:
                        subtitle = strings.Message_VideoMessage
                    }
                } else {
                    subtitle = strings.Message_VideoMessage
                }
                if title == subtitle {
                    subtitle = humanReadableStringForTimestamp(strings: strings, dateTimeFormat: dateTimeFormat, timestamp: timestamp).string
                }
            }
        }

        let isPlaying: Bool
        switch status.status {
        case .playing:
            isPlaying = true
        case let .buffering(_, whilePlaying, _, _):
            isPlaying = whilePlaying
        case .paused:
            isPlaying = false
        }

        let canSeek = item.playbackData?.type != .instantVideo && status.duration > 0.0
        return AyuMusicIslandSnapshot(
            trackId: String(describing: item.stableId),
            title: title,
            subtitle: subtitle,
            isExplicit: false,
            isPlaying: isPlaying,
            duration: status.duration,
            timestamp: status.timestamp,
            generationTimestamp: status.generationTimestamp,
            baseRate: status.baseRate > 0.0 ? status.baseRate : 1.0,
            kind: kind,
            canSeek: canSeek,
            canSkipPrevious: true,
            canSkipNext: true
        )
    }

    private func loadSpotifyArtwork(trackURI: String) {
        guard self.loadedArtworkKey != trackURI else {
            return
        }
        self.loadedArtworkKey = trackURI
        AyuSpotify.shared.fetchArtwork(side: 168.0, completion: { [weak self] image in
            guard let self, self.loadedArtworkKey == trackURI else {
                return
            }
            self.islandNode.applyArtwork(image, forTrackId: trackURI)
        })
    }

    private func loadTelegramArtwork(account: Account, item: SharedMediaPlaylistItem, trackId: String) {
        guard self.loadedArtworkKey != trackId else {
            return
        }
        self.loadedArtworkKey = trackId
        self.artworkDisposable?.dispose()
        self.artworkDisposable = nil
        self.artworkFetchDisposable?.dispose()
        self.artworkFetchDisposable = nil

        guard let displayData = item.displayData else {
            self.islandNode.applyArtwork(nil, forTrackId: trackId)
            return
        }

        switch displayData {
        case let .music(_, _, albumArt, _, _):
            guard let albumArt else {
                self.islandNode.applyArtwork(nil, forTrackId: trackId)
                return
            }
            let side = CGSize(width: 168.0, height: 168.0)
            self.artworkDisposable = (playerAlbumArt(engine: TelegramEngine(account: account), fileReference: nil, albumArt: albumArt, thumbnail: false, drawPlaceholderWhenEmpty: false)
            |> map { generator -> UIImage? in
                return generator(TransformImageArguments(corners: ImageCorners(), imageSize: side, boundingSize: side, intrinsicInsets: UIEdgeInsets()))?.generateImage()
            }
            |> deliverOnMainQueue).start(next: { [weak self] image in
                guard let self, self.loadedArtworkKey == trackId, let image else {
                    return
                }
                self.islandNode.applyArtwork(image, forTrackId: trackId)
            })

        case let .voice(author, peer):
            if let targetPeer = author ?? peer, let representation = targetPeer.smallProfileImage {
                let reference: MediaResourceReference
                if let peerRef = PeerReference(targetPeer._asPeer()) {
                    reference = .avatar(peer: peerRef, resource: representation.resource)
                } else {
                    reference = .standalone(resource: representation.resource)
                }
                self.fetchAndApplyResource(
                    mediaBox: account.postbox.mediaBox,
                    resource: representation.resource,
                    reference: reference,
                    contentType: .avatar,
                    trackId: trackId
                )
            } else {
                self.islandNode.applyArtwork(nil, forTrackId: trackId)
            }

        case let .instantVideo(author, peer, _):
            if let itemId = item.id as? PeerMessagesMediaPlaylistItemId {
                self.artworkDisposable = (account.postbox.transaction { transaction -> (Message, TelegramMediaFile, TelegramMediaImageRepresentation)? in
                    guard let message = transaction.getMessage(itemId.messageId) else {
                        return nil
                    }
                    for media in message.media {
                        if let file = media as? TelegramMediaFile, let rep = file.previewRepresentations.last ?? file.previewRepresentations.first {
                            return (message, file, rep)
                        }
                    }
                    return nil
                }
                |> deliverOnMainQueue).start(next: { [weak self] found in
                    guard let self, self.loadedArtworkKey == trackId else {
                        return
                    }
                    if let (message, file, rep) = found {
                        let ref = FileMediaReference.message(message: MessageReference(message), media: file).resourceReference(rep.resource)
                        self.fetchAndApplyResource(
                            mediaBox: account.postbox.mediaBox,
                            resource: rep.resource,
                            reference: ref,
                            contentType: .image,
                            trackId: trackId
                        )
                    } else if let targetPeer = author ?? peer, let representation = targetPeer.smallProfileImage {
                        let reference: MediaResourceReference
                        if let peerRef = PeerReference(targetPeer._asPeer()) {
                            reference = .avatar(peer: peerRef, resource: representation.resource)
                        } else {
                            reference = .standalone(resource: representation.resource)
                        }
                        self.fetchAndApplyResource(
                            mediaBox: account.postbox.mediaBox,
                            resource: representation.resource,
                            reference: reference,
                            contentType: .avatar,
                            trackId: trackId
                        )
                    } else {
                        self.islandNode.applyArtwork(nil, forTrackId: trackId)
                    }
                })
            } else if let targetPeer = author ?? peer, let representation = targetPeer.smallProfileImage {
                let reference: MediaResourceReference
                if let peerRef = PeerReference(targetPeer._asPeer()) {
                    reference = .avatar(peer: peerRef, resource: representation.resource)
                } else {
                    reference = .standalone(resource: representation.resource)
                }
                self.fetchAndApplyResource(
                    mediaBox: account.postbox.mediaBox,
                    resource: representation.resource,
                    reference: reference,
                    contentType: .avatar,
                    trackId: trackId
                )
            } else {
                self.islandNode.applyArtwork(nil, forTrackId: trackId)
            }
        }
    }

    private func fetchAndApplyResource(
        mediaBox: MediaBox,
        resource: MediaResource,
        reference: MediaResourceReference,
        contentType: MediaResourceUserContentType,
        trackId: String
    ) {
        self.artworkFetchDisposable?.dispose()
        self.artworkFetchDisposable = fetchedMediaResource(
            mediaBox: mediaBox,
            userLocation: .other,
            userContentType: contentType,
            reference: reference
        ).start()

        self.artworkDisposable?.dispose()
        self.artworkDisposable = (mediaBox.resourceData(resource)
        |> map { data -> UIImage? in
            guard data.complete else {
                return nil
            }
            return UIImage(contentsOfFile: data.path)
        }
        |> deliverOnMainQueue).start(next: { [weak self] image in
            guard let self, self.loadedArtworkKey == trackId, let image else {
                return
            }
            self.islandNode.applyArtwork(image, forTrackId: trackId)
        })
    }
}

final class AyuMusicIslandPresenter {
    static let shared = AyuMusicIslandPresenter()

    private weak var activeController: AyuMusicIslandOverlayController?

    private init() {}

    func presentTelegram(
        context: AccountContext,
        hostController: ViewController,
        data: GlobalControlPanelsContext.MediaPlayback,
        strings: PresentationStrings,
        nameDisplayOrder: PresentationPersonNameOrder,
        dateTimeFormat: PresentationDateTimeFormat,
        openPlayer: @escaping () -> Void,
        setRate: @escaping (AudioPlaybackRate, MediaNavigationAccessoryPanel.ChangeType) -> Void,
        playPrevious: @escaping () -> Void,
        playNext: @escaping () -> Void
    ) {
        guard AyuGramSettings.shared.extra.musicIsland else {
            return
        }
        self.activeController?.dismissIsland(openPlayerAfter: false)

        let source = AyuMusicIslandSource.telegram(
            context: context,
            initialData: data,
            strings: strings,
            nameDisplayOrder: nameDisplayOrder,
            dateTimeFormat: dateTimeFormat,
            openPlayer: openPlayer,
            setRate: setRate,
            playPrevious: playPrevious,
            playNext: playNext
        )
        let overlay = AyuMusicIslandOverlayController(source: source)
        overlay.onDismissed = { [weak self, weak overlay] in
            if self?.activeController === overlay {
                self?.activeController = nil
            }
        }
        self.activeController = overlay
        hostController.present(overlay, in: .window(.root))
    }

    func presentSpotify(
        hostController: ViewController,
        openPlayer: @escaping () -> Void
    ) {
        guard AyuGramSettings.shared.extra.musicIsland else {
            return
        }
        self.activeController?.dismissIsland(openPlayerAfter: false)

        let source = AyuMusicIslandSource.spotify(
            openPlayer: openPlayer
        )
        let overlay = AyuMusicIslandOverlayController(source: source)
        overlay.onDismissed = { [weak self, weak overlay] in
            if self?.activeController === overlay {
                self?.activeController = nil
            }
        }
        self.activeController = overlay
        hostController.present(overlay, in: .window(.root))
    }
}
