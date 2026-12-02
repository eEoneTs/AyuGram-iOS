import Foundation
import UIKit
import AVFoundation
import Photos
import CoreImage
import AccountContext
import TelegramPresentationData
import SGStrings

private enum AyuRoundStudioRing: Int, CaseIterable {
    case none
    case solid
    case gradient
    case neon
}

private enum AyuRoundStudioBackground: Int, CaseIterable {
    case black
    case white
    case blur
    case color
}

private struct AyuRoundStudioStyle {
    var ring: AyuRoundStudioRing = .gradient
    var ringColor: UIColor = UIColor(red: 1.0, green: 0.27, blue: 0.47, alpha: 1.0)
    var ringWidth: CGFloat = 0.035
    var rotate: Bool = true
    var background: AyuRoundStudioBackground = .blur
    var backgroundColor: UIColor = UIColor(red: 0.08, green: 0.08, blue: 0.1, alpha: 1.0)
    var padding: CGFloat = 0.12
}

private let ayuRoundStudioPalette: [UIColor] = [
    UIColor(red: 1.0, green: 0.27, blue: 0.47, alpha: 1.0),
    UIColor(red: 0.2, green: 0.55, blue: 1.0, alpha: 1.0),
    UIColor(red: 0.2, green: 0.85, blue: 0.55, alpha: 1.0),
    UIColor(red: 1.0, green: 0.78, blue: 0.2, alpha: 1.0),
    UIColor(red: 0.65, green: 0.35, blue: 1.0, alpha: 1.0),
    UIColor.white,
    UIColor.black
]

private func ayuRoundStudioGradientColors(_ base: UIColor) -> [CGColor] {
    var hue: CGFloat = 0.0
    var saturation: CGFloat = 0.0
    var brightness: CGFloat = 0.0
    var alpha: CGFloat = 0.0
    base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
    let saturationValue = max(0.55, saturation)
    let brightnessValue = max(0.75, brightness)
    let first = UIColor(hue: hue, saturation: saturationValue, brightness: brightnessValue, alpha: 1.0)
    let second = UIColor(hue: (hue + 0.16).truncatingRemainder(dividingBy: 1.0), saturation: saturationValue, brightness: brightnessValue, alpha: 1.0)
    let third = UIColor(hue: (hue + 0.33).truncatingRemainder(dividingBy: 1.0), saturation: saturationValue, brightness: brightnessValue, alpha: 1.0)
    return [first.cgColor, second.cgColor, third.cgColor, first.cgColor]
}

private func ayuRoundStudioBuildLayers(style: AyuRoundStudioStyle, size: CGFloat, blurImage: UIImage?, videoLayer: CALayer, beginTime: CFTimeInterval) -> CALayer {
    let parent = CALayer()
    parent.frame = CGRect(x: 0.0, y: 0.0, width: size, height: size)
    parent.masksToBounds = true

    switch style.background {
    case .black:
        parent.backgroundColor = UIColor.black.cgColor
    case .white:
        parent.backgroundColor = UIColor.white.cgColor
    case .color:
        parent.backgroundColor = style.backgroundColor.cgColor
    case .blur:
        parent.backgroundColor = UIColor.black.cgColor
        if let blurImage {
            let imageLayer = CALayer()
            imageLayer.frame = parent.bounds
            imageLayer.contents = blurImage.cgImage
            imageLayer.contentsGravity = .resizeAspectFill
            parent.addSublayer(imageLayer)
            let dim = CALayer()
            dim.frame = parent.bounds
            dim.backgroundColor = UIColor(white: 0.0, alpha: 0.25).cgColor
            parent.addSublayer(dim)
        }
    }

    let ringWidth = style.ring == .none ? 0.0 : max(1.0, floor(size * style.ringWidth))
    let circleSide = floor(size * (1.0 - style.padding * 2.0))
    let circleRect = CGRect(x: floor((size - circleSide) / 2.0), y: floor((size - circleSide) / 2.0), width: circleSide, height: circleSide)

    videoLayer.frame = circleRect
    let mask = CAShapeLayer()
    mask.path = UIBezierPath(ovalIn: CGRect(origin: .zero, size: circleRect.size)).cgPath
    videoLayer.mask = mask
    parent.addSublayer(videoLayer)

    if style.ring != .none {
        let ringRect = circleRect.insetBy(dx: -ringWidth * 0.5 - 1.0, dy: -ringWidth * 0.5 - 1.0)
        let ringPath = UIBezierPath(ovalIn: ringRect).cgPath
        switch style.ring {
        case .none:
            break
        case .solid, .neon:
            let ring = CAShapeLayer()
            ring.frame = parent.bounds
            ring.path = ringPath
            ring.fillColor = UIColor.clear.cgColor
            ring.strokeColor = style.ringColor.cgColor
            ring.lineWidth = ringWidth
            if style.ring == .neon {
                ring.shadowColor = style.ringColor.cgColor
                ring.shadowOpacity = 1.0
                ring.shadowRadius = max(6.0, ringWidth * 1.6)
                ring.shadowOffset = .zero
                let glow = CAShapeLayer()
                glow.frame = parent.bounds
                glow.path = ringPath
                glow.fillColor = UIColor.clear.cgColor
                glow.strokeColor = UIColor.white.withAlphaComponent(0.85).cgColor
                glow.lineWidth = max(1.0, ringWidth * 0.3)
                parent.addSublayer(ring)
                parent.addSublayer(glow)
            } else {
                parent.addSublayer(ring)
            }
        case .gradient:
            let gradient = CAGradientLayer()
            gradient.type = .conic
            gradient.frame = parent.bounds
            gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            gradient.endPoint = CGPoint(x: 0.5, y: 0.0)
            gradient.colors = ayuRoundStudioGradientColors(style.ringColor)
            let ringMask = CAShapeLayer()
            ringMask.frame = parent.bounds
            ringMask.path = ringPath
            ringMask.fillColor = UIColor.clear.cgColor
            ringMask.strokeColor = UIColor.black.cgColor
            ringMask.lineWidth = ringWidth
            let container = CALayer()
            container.frame = parent.bounds
            container.addSublayer(gradient)
            container.mask = ringMask
            if style.rotate {
                let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
                rotation.fromValue = 0.0
                rotation.toValue = Double.pi * 2.0
                rotation.duration = 4.0
                rotation.repeatCount = .infinity
                rotation.beginTime = beginTime
                rotation.isRemovedOnCompletion = false
                gradient.add(rotation, forKey: "rotation")
            }
            parent.addSublayer(container)
        }
    }
    return parent
}

private func ayuRoundStudioBlurredFrame(asset: AVAsset) -> UIImage? {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 480.0, height: 480.0)
    guard let cgImage = try? generator.copyCGImage(at: CMTime(seconds: 0.2, preferredTimescale: 600), actualTime: nil) else {
        return nil
    }
    let input = CIImage(cgImage: cgImage)
    guard let filter = CIFilter(name: "CIGaussianBlur") else {
        return nil
    }
    filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
    filter.setValue(36.0, forKey: kCIInputRadiusKey)
    guard let output = filter.outputImage?.cropped(to: input.extent) else {
        return nil
    }
    let ciContext = CIContext(options: nil)
    guard let result = ciContext.createCGImage(output, from: input.extent) else {
        return nil
    }
    return UIImage(cgImage: result)
}

private final class AyuRoundStudioPreviewView: UIView {
    let playerLayer = AVPlayerLayer()
    private var built: CALayer?

    func apply(style: AyuRoundStudioStyle, blurImage: UIImage?) {
        self.built?.removeFromSuperlayer()
        self.playerLayer.removeFromSuperlayer()
        self.playerLayer.videoGravity = .resizeAspectFill
        let side = min(self.bounds.width, self.bounds.height)
        guard side > 0.0 else {
            return
        }
        let layer = ayuRoundStudioBuildLayers(style: style, size: side, blurImage: blurImage, videoLayer: self.playerLayer, beginTime: CACurrentMediaTime())
        layer.frame = CGRect(x: floor((self.bounds.width - side) / 2.0), y: floor((self.bounds.height - side) / 2.0), width: side, height: side)
        layer.cornerRadius = 18.0
        self.layer.addSublayer(layer)
        self.built = layer
    }
}

private final class AyuRoundStudioViewController: UIViewController {
    private let videoURL: URL
    private let locale: String
    private let theme: PresentationTheme
    private var style = AyuRoundStudioStyle()
    private let asset: AVAsset
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var blurImage: UIImage?

    private let scrollView = UIScrollView()
    private let preview = AyuRoundStudioPreviewView()
    private let ringControl = UISegmentedControl()
    private let backgroundControl = UISegmentedControl()
    private let paletteStack = UIStackView()
    private let colorWell = UIColorWell()
    private let widthSlider = UISlider()
    private let paddingSlider = UISlider()
    private let rotateSwitch = UISwitch()
    private let saveButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var labels: [UILabel] = []
    private var exportSession: AVAssetExportSession?

    init(videoURL: URL, locale: String, theme: PresentationTheme) {
        self.videoURL = videoURL
        self.locale = locale
        self.theme = theme
        self.asset = AVURLAsset(url: videoURL)
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .pageSheet
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func label(_ key: String) -> UILabel {
        let label = UILabel()
        label.text = i18n(key, self.locale)
        label.font = UIFont.systemFont(ofSize: 13.0, weight: .semibold)
        label.textColor = self.theme.list.itemSecondaryTextColor
        self.labels.append(label)
        return label
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = self.theme.list.blocksBackgroundColor
        self.overrideUserInterfaceStyle = self.theme.overallDarkAppearance ? .dark : .light

        let title = UILabel()
        title.text = i18n("Ayu.RoundStudio.Title", self.locale)
        title.font = UIFont.systemFont(ofSize: 20.0, weight: .bold)
        title.textColor = self.theme.list.itemPrimaryTextColor
        title.textAlignment = .center

        let closeButton = UIButton(type: .system)
        closeButton.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24.0)), for: .normal)
        closeButton.tintColor = self.theme.list.itemSecondaryTextColor
        closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)

        for (index, key) in ["Ayu.RoundStudio.RingNone", "Ayu.RoundStudio.RingSolid", "Ayu.RoundStudio.RingGradient", "Ayu.RoundStudio.RingNeon"].enumerated() {
            self.ringControl.insertSegment(withTitle: i18n(key, self.locale), at: index, animated: false)
        }
        self.ringControl.selectedSegmentIndex = self.style.ring.rawValue
        self.ringControl.addTarget(self, action: #selector(self.changed), for: .valueChanged)

        for (index, key) in ["Ayu.RoundStudio.BgBlack", "Ayu.RoundStudio.BgWhite", "Ayu.RoundStudio.BgBlur", "Ayu.RoundStudio.BgColor"].enumerated() {
            self.backgroundControl.insertSegment(withTitle: i18n(key, self.locale), at: index, animated: false)
        }
        self.backgroundControl.selectedSegmentIndex = self.style.background.rawValue
        self.backgroundControl.addTarget(self, action: #selector(self.changed), for: .valueChanged)

        self.paletteStack.axis = .horizontal
        self.paletteStack.spacing = 10.0
        self.paletteStack.alignment = .center
        for (index, color) in ayuRoundStudioPalette.enumerated() {
            let button = UIButton(type: .custom)
            button.backgroundColor = color
            button.layer.cornerRadius = 15.0
            button.layer.borderWidth = 1.0
            button.layer.borderColor = self.theme.list.itemPlainSeparatorColor.cgColor
            button.tag = index
            button.widthAnchor.constraint(equalToConstant: 30.0).isActive = true
            button.heightAnchor.constraint(equalToConstant: 30.0).isActive = true
            button.addTarget(self, action: #selector(self.palettePressed(_:)), for: .touchUpInside)
            self.paletteStack.addArrangedSubview(button)
        }
        self.colorWell.supportsAlpha = false
        self.colorWell.selectedColor = self.style.ringColor
        self.colorWell.addTarget(self, action: #selector(self.colorWellChanged), for: .valueChanged)
        self.paletteStack.addArrangedSubview(self.colorWell)

        self.widthSlider.minimumValue = 0.01
        self.widthSlider.maximumValue = 0.08
        self.widthSlider.value = Float(self.style.ringWidth)
        self.widthSlider.addTarget(self, action: #selector(self.changed), for: .valueChanged)

        self.paddingSlider.minimumValue = 0.02
        self.paddingSlider.maximumValue = 0.3
        self.paddingSlider.value = Float(self.style.padding)
        self.paddingSlider.addTarget(self, action: #selector(self.changed), for: .valueChanged)

        self.rotateSwitch.isOn = self.style.rotate
        self.rotateSwitch.onTintColor = self.theme.list.itemAccentColor
        self.rotateSwitch.addTarget(self, action: #selector(self.changed), for: .valueChanged)
        let rotateRow = UIStackView(arrangedSubviews: [self.label("Ayu.RoundStudio.Rotate"), self.rotateSwitch])
        rotateRow.axis = .horizontal
        rotateRow.distribution = .equalSpacing

        self.saveButton.setTitle(i18n("Ayu.RoundStudio.Save", self.locale), for: .normal)
        self.saveButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.saveButton.backgroundColor = self.theme.list.itemAccentColor
        self.saveButton.setTitleColor(.white, for: .normal)
        self.saveButton.layer.cornerRadius = 14.0
        self.saveButton.layer.cornerCurve = .continuous
        self.saveButton.heightAnchor.constraint(equalToConstant: 52.0).isActive = true
        self.saveButton.addTarget(self, action: #selector(self.savePressed), for: .touchUpInside)
        self.spinner.color = .white
        self.spinner.hidesWhenStopped = true
        self.saveButton.addSubview(self.spinner)

        self.preview.translatesAutoresizingMaskIntoConstraints = false
        self.preview.heightAnchor.constraint(equalTo: self.preview.widthAnchor).isActive = true

        let stack = UIStackView(arrangedSubviews: [
            self.preview,
            self.label("Ayu.RoundStudio.Ring"), self.ringControl,
            self.label("Ayu.RoundStudio.Color"), self.paletteStack,
            self.label("Ayu.RoundStudio.Width"), self.widthSlider,
            rotateRow,
            self.label("Ayu.RoundStudio.Background"), self.backgroundControl,
            self.label("Ayu.RoundStudio.Padding"), self.paddingSlider,
            self.saveButton
        ])
        stack.axis = .vertical
        stack.spacing = 10.0
        stack.setCustomSpacing(18.0, after: self.preview)
        stack.setCustomSpacing(22.0, after: self.paddingSlider)
        stack.translatesAutoresizingMaskIntoConstraints = false

        title.translatesAutoresizingMaskIntoConstraints = false
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        self.scrollView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(title)
        self.view.addSubview(closeButton)
        self.view.addSubview(self.scrollView)
        self.scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 14.0),
            title.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
            closeButton.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -16.0),
            self.scrollView.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12.0),
            self.scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.scrollView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: self.scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: self.scrollView.contentLayoutGuide.bottomAnchor, constant: -24.0),
            stack.leadingAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.leadingAnchor, constant: 20.0),
            stack.trailingAnchor.constraint(equalTo: self.scrollView.frameLayoutGuide.trailingAnchor, constant: -20.0)
        ])

        let item = AVPlayerItem(asset: self.asset)
        let player = AVQueuePlayer()
        self.looper = AVPlayerLooper(player: player, templateItem: item)
        self.player = player
        self.preview.playerLayer.player = player
        player.play()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                return
            }
            let image = ayuRoundStudioBlurredFrame(asset: self.asset)
            DispatchQueue.main.async {
                self.blurImage = image
                self.refreshPreview()
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.spinner.center = CGPoint(x: self.saveButton.bounds.midX, y: self.saveButton.bounds.midY)
        self.refreshPreview()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.player?.pause()
    }

    private func refreshPreview() {
        self.preview.apply(style: self.style, blurImage: self.blurImage)
    }

    @objc private func closePressed() {
        self.exportSession?.cancelExport()
        self.dismiss(animated: true)
    }

    @objc private func palettePressed(_ sender: UIButton) {
        if sender.tag < ayuRoundStudioPalette.count {
            let color = ayuRoundStudioPalette[sender.tag]
            self.style.ringColor = color
            self.colorWell.selectedColor = color
            if self.style.background == .color {
                self.style.backgroundColor = color.ayuRoundStudioDarkened
            }
            self.refreshPreview()
        }
    }

    @objc private func colorWellChanged() {
        if let color = self.colorWell.selectedColor {
            self.style.ringColor = color
            if self.style.background == .color {
                self.style.backgroundColor = color.ayuRoundStudioDarkened
            }
            self.refreshPreview()
        }
    }

    @objc private func changed() {
        self.style.ring = AyuRoundStudioRing(rawValue: self.ringControl.selectedSegmentIndex) ?? .gradient
        self.style.background = AyuRoundStudioBackground(rawValue: self.backgroundControl.selectedSegmentIndex) ?? .blur
        if self.style.background == .color {
            self.style.backgroundColor = self.style.ringColor.ayuRoundStudioDarkened
        }
        self.style.ringWidth = CGFloat(self.widthSlider.value)
        self.style.padding = CGFloat(self.paddingSlider.value)
        self.style.rotate = self.rotateSwitch.isOn
        self.rotateSwitch.isEnabled = self.style.ring == .gradient
        self.widthSlider.isEnabled = self.style.ring != .none
        self.refreshPreview()
    }

    private func setBusy(_ busy: Bool) {
        self.saveButton.isEnabled = !busy
        self.saveButton.setTitle(busy ? "" : i18n("Ayu.RoundStudio.Save", self.locale), for: .normal)
        if busy {
            self.spinner.startAnimating()
        } else {
            self.spinner.stopAnimating()
        }
    }

    private func showMessage(_ key: String) {
        let alert = UIAlertController(title: nil, message: i18n(key, self.locale), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(alert, animated: true)
    }

    @objc private func savePressed() {
        self.setBusy(true)
        let style = self.style
        let blurImage = self.blurImage
        let asset = self.asset
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                guard status == .authorized || status == .limited else {
                    self.setBusy(false)
                    self.showMessage("Ayu.RoundStudio.NoAccess")
                    return
                }
                self.export(asset: asset, style: style, blurImage: blurImage)
            }
        }
    }

    private func export(asset: AVAsset, style: AyuRoundStudioStyle, blurImage: UIImage?) {
        guard let videoTrack = asset.tracks(withMediaType: .video).first else {
            self.setBusy(false)
            self.showMessage("Ayu.RoundStudio.Failed")
            return
        }
        let composition = AVMutableComposition()
        let duration = asset.duration
        let range = CMTimeRange(start: .zero, duration: duration)
        guard let compositionVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid), (try? compositionVideo.insertTimeRange(range, of: videoTrack, at: .zero)) != nil else {
            self.setBusy(false)
            self.showMessage("Ayu.RoundStudio.Failed")
            return
        }
        if let audioTrack = asset.tracks(withMediaType: .audio).first, let compositionAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let _ = try? compositionAudio.insertTimeRange(range, of: audioTrack, at: .zero)
        }

        let renderSide: CGFloat = 1080.0
        let natural = videoTrack.naturalSize.applying(videoTrack.preferredTransform)
        let naturalSize = CGSize(width: abs(natural.width), height: abs(natural.height))
        let scale = renderSide / max(1.0, min(naturalSize.width, naturalSize.height))

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = range
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compositionVideo)
        var transform = videoTrack.preferredTransform.concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let scaledWidth = naturalSize.width * scale
        let scaledHeight = naturalSize.height * scale
        transform = transform.concatenating(CGAffineTransform(translationX: (renderSide - scaledWidth) / 2.0, y: (renderSide - scaledHeight) / 2.0))
        layerInstruction.setTransform(transform, at: .zero)
        instruction.layerInstructions = [layerInstruction]

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = CGSize(width: renderSide, height: renderSide)
        let frameRate = videoTrack.nominalFrameRate > 0 ? videoTrack.nominalFrameRate : 30.0
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(24.0, min(60.0, frameRate.rounded()))))
        videoComposition.instructions = [instruction]

        let videoLayer = CALayer()
        let parent = ayuRoundStudioBuildLayers(style: style, size: renderSide, blurImage: blurImage, videoLayer: videoLayer, beginTime: AVCoreAnimationBeginTimeAtZero)
        parent.isGeometryFlipped = true
        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)

        let outputURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ayu-round-\(UUID().uuidString).mp4")
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            self.setBusy(false)
            self.showMessage("Ayu.RoundStudio.Failed")
            return
        }
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.videoComposition = videoComposition
        session.shouldOptimizeForNetworkUse = true
        self.exportSession = session
        session.exportAsynchronously { [weak self] in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                self.exportSession = nil
                guard session.status == .completed else {
                    self.setBusy(false)
                    if session.status != .cancelled {
                        self.showMessage("Ayu.RoundStudio.Failed")
                    }
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    let _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outputURL)
                }, completionHandler: { success, _ in
                    DispatchQueue.main.async {
                        try? FileManager.default.removeItem(at: outputURL)
                        self.setBusy(false)
                        self.showMessage(success ? "Ayu.RoundStudio.Saved" : "Ayu.RoundStudio.Failed")
                    }
                })
            }
        }
    }
}

private extension UIColor {
    var ayuRoundStudioDarkened: UIColor {
        var hue: CGFloat = 0.0
        var saturation: CGFloat = 0.0
        var brightness: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        self.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return UIColor(hue: hue, saturation: min(1.0, saturation * 0.8), brightness: brightness * 0.35, alpha: 1.0)
    }
}

public func ayuGramPresentRoundStudio(context: AccountContext, videoPath: String) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let sourceURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ayu-round-src-\(UUID().uuidString).mp4")
    let videoURL: URL
    if (try? FileManager.default.copyItem(at: URL(fileURLWithPath: videoPath), to: sourceURL)) != nil {
        videoURL = sourceURL
    } else {
        videoURL = URL(fileURLWithPath: videoPath)
    }
    let controller = AyuRoundStudioViewController(videoURL: videoURL, locale: presentationData.strings.baseLanguageCode, theme: presentationData.theme)
    context.sharedContext.mainWindow?.presentNative(controller)
}
