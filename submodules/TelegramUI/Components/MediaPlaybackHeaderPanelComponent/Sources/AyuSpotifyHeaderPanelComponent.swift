import Foundation
import UIKit
import Display
import TelegramPresentationData
import ComponentFlow
import ComponentDisplayAdapters
import AccountContext
import TelegramCore
import GlobalControlPanelsContext
import SwiftSignalKit
import UniversalMediaPlayer
import TelegramUIPreferences
import AyuSpotify

public var ayuSpotifyHeaderOpenPlayer: ((AccountContext, ViewController) -> Void)?

private struct AyuSpotifyPlaylistItemId: SharedMediaPlaylistItemId {
    let uri: String

    func isEqual(to: SharedMediaPlaylistItemId) -> Bool {
        return (to as? AyuSpotifyPlaylistItemId)?.uri == self.uri
    }
}

private final class AyuSpotifyPlaylistItem: SharedMediaPlaylistItem {
    let uri: String
    let title: String
    let artist: String

    init(uri: String, title: String, artist: String) {
        self.uri = uri
        self.title = title
        self.artist = artist
    }

    var stableId: AnyHashable {
        return self.uri
    }

    var id: SharedMediaPlaylistItemId {
        return AyuSpotifyPlaylistItemId(uri: self.uri)
    }

    var playbackData: SharedMediaPlaybackData? {
        return nil
    }

    var displayData: SharedMediaPlaybackDisplayData? {
        return .music(title: self.title, performer: self.artist, albumArt: nil, long: false, caption: nil)
    }
}

public final class AyuSpotifyHeaderPanelComponent: Component {
    public let context: AccountContext
    public let theme: PresentationTheme
    public let strings: PresentationStrings
    public let data: GlobalControlPanelsContext.SpotifyPlayback
    public let controller: () -> ViewController?

    public init(
        context: AccountContext,
        theme: PresentationTheme,
        strings: PresentationStrings,
        data: GlobalControlPanelsContext.SpotifyPlayback,
        controller: @escaping () -> ViewController?
    ) {
        self.context = context
        self.theme = theme
        self.strings = strings
        self.data = data
        self.controller = controller
    }

    public static func ==(lhs: AyuSpotifyHeaderPanelComponent, rhs: AyuSpotifyHeaderPanelComponent) -> Bool {
        if lhs.context !== rhs.context {
            return false
        }
        if lhs.theme !== rhs.theme {
            return false
        }
        if lhs.strings !== rhs.strings {
            return false
        }
        if lhs.data != rhs.data {
            return false
        }
        return true
    }

    private static func presentationData(theme: PresentationTheme, strings: PresentationStrings) -> PresentationData {
        return PresentationData(
            strings: strings,
            theme: theme,
            autoNightModeTriggered: false,
            chatWallpaper: .builtin(WallpaperSettings()),
            chatFontSize: .regular,
            chatBubbleCorners: PresentationChatBubbleCorners(mainRadius: 0.0, auxiliaryRadius: 0.0, mergeBubbleCorners: true),
            listsFontSize: .regular,
            dateTimeFormat: PresentationDateTimeFormat(),
            nameDisplayOrder: .firstLast,
            nameSortOrder: .firstLast,
            reduceMotion: false,
            largeEmoji: false
        )
    }

    public final class View: UIView {
        private var panel: MediaNavigationAccessoryPanel?
        private var component: AyuSpotifyHeaderPanelComponent?

        public override init(frame: CGRect) {
            super.init(frame: frame)
        }

        required public init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func update(component: AyuSpotifyHeaderPanelComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
            let themeUpdated = self.component?.theme !== component.theme
            self.component = component

            let panel: MediaNavigationAccessoryPanel
            if let current = self.panel {
                panel = current
            } else {
                panel = MediaNavigationAccessoryPanel(context: component.context, presentationData: AyuSpotifyHeaderPanelComponent.presentationData(theme: component.theme, strings: component.strings))
                self.panel = panel
                self.addSubview(panel.view)

                panel.containerNode.headerNode.playbackStatus = AyuSpotify.shared.stateSignal
                |> map { state -> MediaPlayerStatus in
                    guard let state else {
                        return MediaPlayerStatus(generationTimestamp: 0.0, duration: 0.0, dimensions: CGSize(), timestamp: 0.0, baseRate: 1.0, seekId: 0, status: .paused, soundEnabled: true)
                    }
                    let speed = state.playbackSpeed > 0.0 ? state.playbackSpeed : 1.0
                    return MediaPlayerStatus(generationTimestamp: state.receivedAt, duration: Double(max(0, state.track.durationMs)) / 1000.0, dimensions: CGSize(), timestamp: Double(max(0, state.positionMs)) / 1000.0, baseRate: speed, seekId: 0, status: state.isPaused ? .paused : .playing, soundEnabled: true)
                }
                |> deliverOnMainQueue
                panel.containerNode.headerNode.displayScrubber = true
                panel.getController = { [weak self] in
                    return self?.component?.controller()
                }
                panel.presentInGlobalOverlay = { [weak self] c in
                    self?.component?.controller()?.presentInGlobalOverlay(c)
                }
                panel.togglePlayPause = {
                    if let state = AyuSpotify.shared.state, !state.isPaused {
                        AyuSpotify.shared.pause()
                    } else {
                        AyuSpotify.shared.resume()
                    }
                }
                panel.playPrevious = {
                    AyuSpotify.shared.skipPrevious()
                }
                panel.playNext = {
                    AyuSpotify.shared.skipNext()
                }
                panel.close = { [weak self] in
                    guard let self, let component = self.component else {
                        return
                    }
                    AyuSpotify.shared.pause()
                    GlobalControlPanelsContext.ayuDismissSpotifyPanel(uri: component.data.uri)
                }
                panel.longPressAction = { [weak self] in
                    guard let self, let component = self.component, let controller = component.controller() else {
                        return
                    }
                    AyuMusicIslandPresenter.shared.presentSpotify(
                        hostController: controller,
                        openPlayer: { [weak self] in
                            self?.panel?.tapAction?()
                        }
                    )
                }
                panel.tapAction = { [weak self] in
                    guard let self, let component = self.component, let controller = component.controller() else {
                        return
                    }
                    self.window?.endEditing(true)
                    ayuSpotifyHeaderOpenPlayer?(component.context, controller)
                }
            }

            let size = CGSize(width: availableSize.width, height: 40.0)
            let panelFrame = CGRect(origin: CGPoint(), size: size)
            transition.setFrame(view: panel.view, frame: panelFrame)
            panel.updateLayout(size: panelFrame.size, leftInset: 0.0, rightInset: 0.0, transition: transition.containedViewLayoutTransition)
            panel.containerNode.headerNode.playbackItems = (AyuSpotifyPlaylistItem(uri: component.data.uri, title: component.data.title, artist: component.data.artist), nil, nil)

            if themeUpdated {
                panel.containerNode.updatePresentationData(AyuSpotifyHeaderPanelComponent.presentationData(theme: component.theme, strings: component.strings))
            }

            return size
        }
    }

    public func makeView() -> View {
        return View(frame: CGRect())
    }

    public func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}
