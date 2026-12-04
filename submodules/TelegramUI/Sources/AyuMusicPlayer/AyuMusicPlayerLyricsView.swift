import Foundation
import UIKit
import CoreImage
import Display

private func ayuSmooth(_ value: CGFloat) -> CGFloat {
    let t = max(0.0, min(1.0, value))
    return t * t * (3.0 - 2.0 * t)
}

private let ayuLyricsRenderQueue = DispatchQueue(label: "ayu.lyrics.render", qos: .userInitiated)
private let ayuLyricsCIContext = CIContext(options: [.useSoftwareRenderer: false])

private final class AyuLyricWordLayer {
    let word: AyuLyricWord
    let frame: CGRect
    let container = CALayer()
    let dim = CALayer()
    let lit = CALayer()
    let mask = CAGradientLayer()
    let fade: CGFloat
    var appliedProgress: CGFloat = -1.0
    var appliedLift: CGFloat = -1.0
    var appliedGlow: Float = -1.0
    let isLong: Bool

    init(word: AyuLyricWord, frame: CGRect, image: CGImage, scale: CGFloat) {
        self.word = word
        self.frame = frame
        self.fade = min(18.0, max(8.0, frame.width * 0.35))
        self.isLong = word.end - word.start >= 1.1 && word.text.count <= 14

        self.container.frame = frame
        self.container.contentsScale = scale

        let bounds = CGRect(origin: CGPoint(), size: frame.size)
        self.dim.frame = bounds
        self.dim.contents = image
        self.dim.contentsScale = scale
        self.dim.opacity = 0.32

        self.lit.frame = bounds
        self.lit.contents = image
        self.lit.contentsScale = scale
        self.lit.shadowColor = UIColor.white.cgColor
        self.lit.shadowOffset = CGSize()
        self.lit.shadowRadius = 9.0
        self.lit.shadowOpacity = 0.0

        self.mask.startPoint = CGPoint(x: 0.0, y: 0.5)
        self.mask.endPoint = CGPoint(x: 1.0, y: 0.5)
        self.mask.colors = [UIColor.white.cgColor, UIColor.white.cgColor, UIColor.white.withAlphaComponent(0.0).cgColor]
        let total = frame.width * 2.0 + self.fade * 2.0
        self.mask.locations = [0.0, NSNumber(value: Double((frame.width * 2.0 + self.fade) / total)), 1.0]
        self.mask.bounds = CGRect(x: 0.0, y: 0.0, width: total, height: frame.height + 12.0)
        self.mask.anchorPoint = CGPoint()
        self.lit.mask = self.mask

        self.container.addSublayer(self.dim)
        self.container.addSublayer(self.lit)
        self.apply(progress: 0.0, lift: 0.0, glow: 0.0)
    }

    func apply(progress: CGFloat, lift: CGFloat, glow: Float) {
        let roundedProgress = (progress * 400.0).rounded() / 400.0
        if roundedProgress != self.appliedProgress {
            self.appliedProgress = roundedProgress
            let width = self.frame.width
            let x = -(width * 2.0 + self.fade * 2.0) + roundedProgress * (width + self.fade * 2.0)
            self.mask.position = CGPoint(x: x, y: -6.0)
        }
        let roundedLift = (lift * 20.0).rounded() / 20.0
        if roundedLift != self.appliedLift {
            self.appliedLift = roundedLift
            self.container.transform = CATransform3DMakeTranslation(0.0, -roundedLift, 0.0)
        }
        let roundedGlow = (glow * 50.0).rounded() / 50.0
        if roundedGlow != self.appliedGlow {
            self.appliedGlow = roundedGlow
            self.lit.shadowOpacity = roundedGlow
        }
    }

    func setDimAlpha(_ alpha: Float) {
        if self.dim.opacity != alpha {
            self.dim.opacity = alpha
        }
    }
}

final class AyuLyricLineView: UIView {
    let index: Int
    let line: AyuLyricLine
    private let crispView = UIView()
    private let blurredView = UIImageView()
    private var words: [AyuLyricWordLayer] = []
    private var dots: [CALayer] = []
    private let dotsContainer = CALayer()
    private(set) var contentHeight: CGFloat = 0.0
    private var layoutWidth: CGFloat = 0.0
    private var blurGeneration = 0
    private var blurInsets = UIEdgeInsets()
    private var appliedBlur: CGFloat = -1.0
    private var appliedDim: Float = -1.0
    private var isLit = false
    var isUnsynced = false

    static let interludeHeight: CGFloat = 58.0

    init(line: AyuLyricLine, index: Int) {
        self.line = line
        self.index = index
        super.init(frame: CGRect())
        self.isOpaque = false
        self.blurredView.alpha = 0.0
        self.blurredView.isUserInteractionEnabled = false
        self.addSubview(self.blurredView)
        self.crispView.isUserInteractionEnabled = false
        self.addSubview(self.crispView)
        if line.isInterlude {
            self.crispView.layer.addSublayer(self.dotsContainer)
            for _ in 0 ..< 3 {
                let dot = CALayer()
                dot.backgroundColor = UIColor.white.cgColor
                dot.cornerRadius = 7.0
                dot.bounds = CGRect(x: 0.0, y: 0.0, width: 14.0, height: 14.0)
                dot.opacity = 0.32
                self.dotsContainer.addSublayer(dot)
                self.dots.append(dot)
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func layout(width: CGFloat, font: UIFont, scale: CGFloat) -> CGFloat {
        if self.line.isInterlude {
            self.layoutWidth = width
            self.contentHeight = AyuLyricLineView.interludeHeight
            self.dotsContainer.frame = CGRect(x: 2.0, y: (AyuLyricLineView.interludeHeight - 14.0) / 2.0, width: 70.0, height: 14.0)
            for (index, dot) in self.dots.enumerated() {
                dot.position = CGPoint(x: 7.0 + CGFloat(index) * 24.0, y: 7.0)
            }
            return self.contentHeight
        }
        if abs(width - self.layoutWidth) < 0.5 && !self.words.isEmpty {
            return self.contentHeight
        }
        self.layoutWidth = width
        for word in self.words {
            word.container.removeFromSuperlayer()
        }
        self.words = []
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
        let spaceWidth = ceil(NSAttributedString(string: " ", attributes: attributes).size().width)
        let rowHeight = ceil(font.lineHeight * 1.08)
        var x: CGFloat = 0.0
        var y: CGFloat = 0.0
        var placed: [(AyuLyricWord, CGRect, CGImage)] = []
        for word in self.line.words {
            let string = NSAttributedString(string: word.text, attributes: attributes)
            let size = string.size()
            let wordSize = CGSize(width: ceil(size.width) + 2.0, height: rowHeight)
            if x > 0.0 && x + wordSize.width > width {
                x = 0.0
                y += rowHeight
            }
            let renderer = UIGraphicsImageRenderer(size: wordSize, format: {
                let format = UIGraphicsImageRendererFormat()
                format.scale = scale
                format.opaque = false
                return format
            }())
            let image = renderer.image { _ in
                string.draw(at: CGPoint(x: 1.0, y: (rowHeight - size.height) / 2.0))
            }
            if let cgImage = image.cgImage {
                placed.append((word, CGRect(origin: CGPoint(x: x, y: y), size: wordSize), cgImage))
            }
            x += wordSize.width - 2.0 + spaceWidth
        }
        for (word, frame, image) in placed {
            let layer = AyuLyricWordLayer(word: word, frame: frame, image: image, scale: scale)
            self.crispView.layer.addSublayer(layer.container)
            self.words.append(layer)
        }
        self.contentHeight = y + rowHeight
        self.appliedDim = -1.0
        self.generateBlur(placed: placed.map { ($0.1, $0.2) }, size: CGSize(width: width, height: self.contentHeight), scale: scale)
        return self.contentHeight
    }

    private func generateBlur(placed: [(CGRect, CGImage)], size: CGSize, scale: CGFloat) {
        self.blurGeneration += 1
        let generation = self.blurGeneration
        let radius: CGFloat = 5.0
        let margin = radius * 3.0
        self.blurInsets = UIEdgeInsets(top: -margin, left: -margin, bottom: -margin, right: -margin)
        ayuLyricsRenderQueue.async { [weak self] in
            let canvas = CGSize(width: size.width + margin * 2.0, height: size.height + margin * 2.0)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = false
            let renderScale = max(1.0, scale / 2.0)
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: canvas.width * renderScale, height: canvas.height * renderScale), format: format)
            let source = renderer.image { context in
                let cg = context.cgContext
                cg.scaleBy(x: renderScale, y: renderScale)
                cg.translateBy(x: 0.0, y: canvas.height)
                cg.scaleBy(x: 1.0, y: -1.0)
                for (frame, image) in placed {
                    let rect = CGRect(x: frame.minX + margin, y: canvas.height - frame.maxY - margin, width: frame.width, height: frame.height)
                    cg.draw(image, in: rect)
                }
            }
            guard let input = source.cgImage.map({ CIImage(cgImage: $0) }), let filter = CIFilter(name: "CIGaussianBlur") else {
                return
            }
            filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
            filter.setValue(radius * renderScale, forKey: kCIInputRadiusKey)
            guard let output = filter.outputImage?.cropped(to: input.extent), let blurred = ayuLyricsCIContext.createCGImage(output, from: input.extent) else {
                return
            }
            let image = UIImage(cgImage: blurred, scale: renderScale, orientation: .up)
            DispatchQueue.main.async {
                guard let self, self.blurGeneration == generation else {
                    return
                }
                self.blurredView.image = image
                self.setNeedsLayout()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.crispView.frame = CGRect(origin: CGPoint(), size: CGSize(width: self.bounds.width, height: self.contentHeight))
        self.blurredView.frame = CGRect(origin: CGPoint(), size: CGSize(width: self.bounds.width, height: self.contentHeight)).inset(by: self.blurInsets)
    }

    func setAppearance(blur: CGFloat, isActive: Bool, animated: Bool) {
        let dim: Float = self.isUnsynced ? 1.0 : (isActive ? 0.42 : 0.32)
        if dim != self.appliedDim {
            self.appliedDim = dim
            for word in self.words {
                word.setDimAlpha(dim)
            }
        }
        let value = (blur * 20.0).rounded() / 20.0
        if value == self.appliedBlur {
            return
        }
        self.appliedBlur = value
        let changes = {
            self.crispView.alpha = 1.0 - 0.92 * value
            self.blurredView.alpha = 0.36 * value
        }
        if animated {
            UIView.animate(withDuration: 0.45, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: changes)
        } else {
            changes()
        }
    }

    func resetProgress() {
        if !self.isLit {
            return
        }
        self.isLit = false
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.35)
        for word in self.words {
            word.apply(progress: 0.0, lift: 0.0, glow: 0.0)
        }
        CATransaction.commit()
        for dot in self.dots {
            dot.opacity = 0.32
            dot.transform = CATransform3DIdentity
        }
        self.dotsContainer.transform = CATransform3DIdentity
    }

    func fillAll() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for word in self.words {
            word.apply(progress: 1.0, lift: 0.0, glow: 0.0)
        }
        CATransaction.commit()
    }

    func update(time: Double) {
        self.isLit = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if self.line.isInterlude {
            let span = max(0.4, self.line.end - self.line.start)
            let progress = CGFloat(max(0.0, min(1.0, (time - self.line.start) / span)))
            let breathing = 1.0 + 0.09 * CGFloat(sin(time * 2.6 * Double.pi / 1.6))
            let exit = ayuSmooth((CGFloat(self.line.end - time) / 0.45))
            let scale = breathing * max(0.0, exit)
            self.dotsContainer.transform = CATransform3DMakeScale(scale, scale, 1.0)
            for (index, dot) in self.dots.enumerated() {
                let local = ayuSmooth((progress - CGFloat(index) / 3.0) * 3.0)
                dot.opacity = Float(0.32 + 0.68 * local)
            }
        } else {
            let lineEnd = self.line.end
            for word in self.words {
                let start = word.word.start
                let end = max(start + 0.05, word.word.end)
                let raw = CGFloat((time - start) / (end - start))
                let progress = max(0.0, min(1.0, raw))
                var lift: CGFloat = 0.0
                if time >= start {
                    let settle = ayuSmooth(CGFloat((lineEnd + 0.25 - time) / 0.35))
                    lift = 2.2 * ayuSmooth(progress * 1.6) * settle
                }
                var glow: Float = 0.0
                if word.isLong && progress > 0.0 && progress < 1.0 {
                    glow = Float(0.55 * sin(Double(progress) * Double.pi))
                }
                word.apply(progress: progress, lift: lift, glow: glow)
            }
        }
        CATransaction.commit()
    }

    func contains(lineTime time: Double) -> Bool {
        return time >= self.line.start && time < self.line.end
    }
}

final class AyuMusicPlayerLyricsView: UIView, UIScrollViewDelegate {
    enum State: Equatable {
        case loading
        case missing
        case lyrics(AyuLyrics)
    }

    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let messageLabel = UILabel()
    private let noteLabel = UILabel()
    private var lineViews: [AyuLyricLineView] = []
    private var lineFrames: [CGRect] = []
    private var lyrics: AyuLyrics?
    private var state: State?
    private var activeIndex: Int?
    private var litIndex: Int?
    private var isUserScrolling = false
    private var resumeTime: Double = 0.0
    private var layoutSize = CGSize()
    private let font = UIFont.systemFont(ofSize: 31.0, weight: .bold)

    var topInset: CGFloat = 0.0 {
        didSet {
            if oldValue != self.topInset {
                self.layoutSize = CGSize()
                self.setNeedsLayout()
            }
        }
    }
    var bottomInset: CGFloat = 0.0 {
        didSet {
            if oldValue != self.bottomInset {
                self.layoutSize = CGSize()
                self.setNeedsLayout()
            }
        }
    }
    var seek: ((Double) -> Void)?
    var interactionChanged: ((Bool) -> Void)?

    private let sideInset: CGFloat = 28.0
    private let trailingInset: CGFloat = 44.0
    private let lineSpacing: CGFloat = 22.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.clipsToBounds = true
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.alwaysBounceVertical = true
        self.scrollView.delegate = self
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.decelerationRate = .normal
        self.addSubview(self.scrollView)
        self.scrollView.addSubview(self.contentView)

        self.messageLabel.numberOfLines = 0
        self.messageLabel.textAlignment = .left
        self.messageLabel.font = UIFont.systemFont(ofSize: 31.0, weight: .bold)
        self.messageLabel.textColor = UIColor(white: 1.0, alpha: 0.42)
        self.messageLabel.isHidden = true
        self.addSubview(self.messageLabel)

        self.noteLabel.font = UIFont.systemFont(ofSize: 13.0, weight: .semibold)
        self.noteLabel.textColor = UIColor(white: 1.0, alpha: 0.45)
        self.noteLabel.isHidden = true

        let tap = UITapGestureRecognizer(target: self, action: #selector(self.tapped(_:)))
        self.scrollView.addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setState(_ state: State, loadingText: String, missingText: String, unsyncedText: String) {
        if self.state == state {
            return
        }
        self.state = state
        switch state {
        case .loading:
            self.apply(lyrics: nil)
            self.messageLabel.text = loadingText
            self.messageLabel.isHidden = false
            self.messageLabel.alpha = 1.0
        case .missing:
            self.apply(lyrics: nil)
            self.messageLabel.text = missingText
            self.messageLabel.isHidden = false
        case let .lyrics(lyrics):
            if lyrics.lines.isEmpty {
                self.apply(lyrics: nil)
                self.messageLabel.text = missingText
                self.messageLabel.isHidden = false
            } else {
                self.messageLabel.isHidden = true
                self.noteLabel.text = lyrics.isSynced ? nil : unsyncedText
                self.apply(lyrics: lyrics)
            }
        }
        self.setNeedsLayout()
    }

    var hasSyncedLyrics: Bool {
        return self.lyrics?.isSynced == true
    }

    private func apply(lyrics: AyuLyrics?) {
        for view in self.lineViews {
            view.removeFromSuperview()
        }
        self.lineViews = []
        self.lineFrames = []
        self.activeIndex = nil
        self.litIndex = nil
        self.lyrics = lyrics
        self.layoutSize = CGSize()
        self.noteLabel.removeFromSuperview()
        guard let lyrics else {
            return
        }
        for (index, line) in lyrics.lines.enumerated() {
            let view = AyuLyricLineView(line: line, index: index)
            view.isUnsynced = !lyrics.isSynced
            self.contentView.addSubview(view)
            self.lineViews.append(view)
        }
        if !lyrics.isSynced {
            self.contentView.addSubview(self.noteLabel)
            self.noteLabel.isHidden = false
        }
        self.scrollView.setContentOffset(CGPoint(), animated: false)
    }

    private var anchorY: CGFloat {
        return self.topInset + 26.0
    }

    private func lineHeight(_ view: AyuLyricLineView, active: Int?) -> CGFloat {
        if view.line.isInterlude {
            return view.index == active ? AyuLyricLineView.interludeHeight : 0.0
        }
        return view.contentHeight
    }

    private func computeFrames(active: Int?) -> [CGRect] {
        var y: CGFloat = 0.0
        var frames: [CGRect] = []
        let width = self.bounds.width - self.sideInset - self.trailingInset
        for view in self.lineViews {
            let height = self.lineHeight(view, active: active)
            frames.append(CGRect(x: self.sideInset, y: y, width: width, height: max(height, 0.0)))
            if height > 0.0 {
                y += height + self.lineSpacing
            }
        }
        return frames
    }

    private func contentHeight(frames: [CGRect]) -> CGFloat {
        return (frames.last?.maxY ?? 0.0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.scrollView.frame = self.bounds
        let size = self.bounds.size
        self.messageLabel.frame = CGRect(x: self.sideInset, y: self.anchorY, width: size.width - self.sideInset - self.trailingInset, height: 120.0)
        self.messageLabel.sizeToFit()
        guard size != self.layoutSize, size.width > 0.0 else {
            return
        }
        self.layoutSize = size
        let width = size.width - self.sideInset - self.trailingInset
        let scale = self.window?.screen.scale ?? UIScreen.main.scale
        for view in self.lineViews {
            _ = view.layout(width: width, font: self.font, scale: scale)
        }
        self.relayout(animated: false)
    }

    private func relayout(animated: Bool) {
        let frames = self.computeFrames(active: self.activeIndex)
        self.lineFrames = frames
        for (index, view) in self.lineViews.enumerated() {
            view.bounds = CGRect(origin: CGPoint(), size: frames[index].size)
            view.center = CGPoint(x: frames[index].midX, y: frames[index].midY)
            view.isHidden = frames[index].height <= 0.0
        }
        var noteHeight: CGFloat = 0.0
        if !self.noteLabel.isHidden, self.noteLabel.superview != nil {
            self.noteLabel.sizeToFit()
            let lastMaxY = self.contentHeight(frames: frames)
            self.noteLabel.frame = CGRect(x: self.sideInset, y: lastMaxY + 28.0, width: self.noteLabel.bounds.width, height: self.noteLabel.bounds.height)
            noteHeight = 28.0 + self.noteLabel.bounds.height
        }
        let height = self.contentHeight(frames: frames) + noteHeight
        self.contentView.frame = CGRect(x: 0.0, y: 0.0, width: self.bounds.width, height: height)
        self.scrollView.contentInset = UIEdgeInsets(top: self.anchorY, left: 0.0, bottom: max(self.bounds.height - self.anchorY - 60.0, self.bottomInset), right: 0.0)
        self.scrollView.contentSize = CGSize(width: self.bounds.width, height: height)
        self.updateAppearance(animated: animated)
        if let active = self.activeIndex, !self.isUserScrolling {
            self.scrollView.contentOffset = CGPoint(x: 0.0, y: self.targetOffset(for: active, frames: frames))
        } else if self.activeIndex == nil && !self.isUserScrolling && self.lyrics?.isSynced == true {
            self.scrollView.contentOffset = CGPoint(x: 0.0, y: -self.anchorY)
        }
    }

    private func targetOffset(for index: Int, frames: [CGRect]) -> CGFloat {
        guard index < frames.count else {
            return -self.anchorY
        }
        return frames[index].minY - self.anchorY
    }

    private func updateAppearance(animated: Bool) {
        guard let lyrics = self.lyrics else {
            return
        }
        for view in self.lineViews {
            if !lyrics.isSynced {
                view.setAppearance(blur: 0.0, isActive: true, animated: false)
                view.fillAll()
                continue
            }
            var blur: CGFloat = 0.0
            if !self.isUserScrolling {
                let reference = self.activeIndex ?? self.nextIndex(after: nil)
                let distance = abs(view.index - (reference ?? 0))
                if view.index != self.activeIndex {
                    blur = min(1.0, 0.45 + CGFloat(distance - 1) * 0.28)
                    if distance == 0 {
                        blur = 0.45
                    }
                }
            }
            view.setAppearance(blur: blur, isActive: view.index == self.activeIndex, animated: animated)
        }
    }

    private func nextIndex(after time: Double?) -> Int? {
        guard let lyrics else {
            return nil
        }
        return lyrics.lines.firstIndex(where: { !$0.isInterlude })
    }

    private func setActive(_ index: Int?, animated: Bool) {
        if index == self.activeIndex {
            return
        }
        let previous = self.activeIndex
        let oldFrames = self.lineFrames
        let oldOffset = self.scrollView.contentOffset.y
        self.activeIndex = index
        if let previous, previous < self.lineViews.count {
            self.lineViews[previous].resetProgress()
        }
        let frames = self.computeFrames(active: index)
        self.lineFrames = frames
        let follow = !self.isUserScrolling && CACurrentMediaTime() >= self.resumeTime
        let newOffset = follow ? (index.map { self.targetOffset(for: $0, frames: frames) } ?? oldOffset) : oldOffset

        let height = self.contentHeight(frames: frames)
        self.contentView.frame = CGRect(x: 0.0, y: 0.0, width: self.bounds.width, height: height)
        self.scrollView.contentSize = CGSize(width: self.bounds.width, height: height)
        if follow {
            self.scrollView.setContentOffset(CGPoint(x: 0.0, y: newOffset), animated: false)
        }

        let visibleTop = newOffset - 200.0
        let visibleBottom = newOffset + self.bounds.height + 200.0
        let pivot = index ?? previous ?? 0
        for (lineIndex, view) in self.lineViews.enumerated() {
            let frame = frames[lineIndex]
            let oldFrame = lineIndex < oldFrames.count ? oldFrames[lineIndex] : frame
            view.isHidden = frame.height <= 0.0 && !(view.line.isInterlude && lineIndex == previous)
            let delta = (oldFrame.minY - oldOffset) - (frame.minY - newOffset)
            let presentTy = (view.layer.presentation()?.value(forKeyPath: "transform.translation.y") as? CGFloat) ?? 0.0
            view.layer.removeAllAnimations()
            view.bounds = CGRect(origin: CGPoint(), size: CGSize(width: frame.width, height: max(frame.height, lineIndex == previous ? oldFrame.height : 0.0)))
            view.center = CGPoint(x: frame.midX, y: frame.minY + view.bounds.height / 2.0)
            let onScreen = frame.maxY >= visibleTop && frame.minY <= visibleBottom
            guard animated, onScreen, abs(delta + presentTy) > 0.5 else {
                view.transform = .identity
                continue
            }
            view.transform = CGAffineTransform(translationX: 0.0, y: delta + presentTy)
            let order = lineIndex - pivot + 1
            let delay = order <= 0 ? 0.0 : min(0.42, Double(order) * 0.045)
            UIView.animate(withDuration: 0.78, delay: delay, usingSpringWithDamping: 0.84, initialSpringVelocity: 0.0, options: [.allowUserInteraction, .curveEaseOut], animations: {
                view.transform = .identity
            }, completion: { [weak view, weak self] finished in
                guard finished, let view, let self else {
                    return
                }
                if view.line.isInterlude && view.index != self.activeIndex {
                    view.isHidden = true
                }
            })
        }
        self.updateAppearance(animated: animated)
    }

    func update(time: Double) {
        guard let lyrics, lyrics.isSynced, !self.lineViews.isEmpty else {
            return
        }
        if self.isUserScrolling == false, self.resumeTime > 0.0, CACurrentMediaTime() >= self.resumeTime {
            self.resumeTime = 0.0
            self.interactionChanged?(false)
            self.returnToActive()
        }
        let index = lyrics.lineIndex(at: time)
        if index != self.activeIndex {
            self.setActive(index, animated: self.window != nil)
        }
        if let index, index < self.lineViews.count {
            self.lineViews[index].update(time: time)
        }
    }

    func jump(to time: Double) {
        guard let lyrics, lyrics.isSynced else {
            return
        }
        let index = lyrics.lineIndex(at: time)
        self.isUserScrolling = false
        self.resumeTime = 0.0
        self.setActive(index, animated: true)
    }

    private func returnToActive() {
        guard let active = self.activeIndex, active < self.lineFrames.count else {
            self.updateAppearance(animated: true)
            return
        }
        let target = self.targetOffset(for: active, frames: self.lineFrames)
        UIView.animate(withDuration: 0.7, delay: 0.0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.0, options: [.allowUserInteraction], animations: {
            self.scrollView.contentOffset = CGPoint(x: 0.0, y: target)
        })
        self.updateAppearance(animated: true)
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard let lyrics, lyrics.isSynced else {
            return
        }
        let point = recognizer.location(in: self.contentView)
        for (index, frame) in self.lineFrames.enumerated() where frame.height > 0.0 {
            if frame.insetBy(dx: -self.sideInset, dy: -self.lineSpacing / 2.0).contains(point) {
                let line = lyrics.lines[index]
                self.seek?(line.start + 0.01)
                self.isUserScrolling = false
                self.resumeTime = 0.0
                self.interactionChanged?(false)
                if let active = self.activeIndex {
                    self.lineViews[active].resetProgress()
                }
                self.activeIndex = nil
                self.setActive(index, animated: true)
                return
            }
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard self.lyrics?.isSynced == true else {
            return
        }
        self.isUserScrolling = true
        self.resumeTime = 0.0
        for view in self.lineViews {
            view.layer.removeAllAnimations()
            view.transform = .identity
        }
        self.updateAppearance(animated: true)
        self.interactionChanged?(true)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard self.lyrics?.isSynced == true else {
            return
        }
        if !decelerate {
            self.isUserScrolling = false
            self.resumeTime = CACurrentMediaTime() + 3.0
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard self.lyrics?.isSynced == true else {
            return
        }
        self.isUserScrolling = false
        self.resumeTime = CACurrentMediaTime() + 3.0
    }
}
