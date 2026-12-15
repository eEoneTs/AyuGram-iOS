import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import AyuSpotify

private final class InsuMusicTrackCell: UITableViewCell {
    static let reuseId = "InsuMusicTrackCell"

    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let durationLabel = UILabel()
    private let playingIcon = UIImageView()
    var currentTrackId: String?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        self.coverView.contentMode = .scaleAspectFill
        self.coverView.clipsToBounds = true
        self.coverView.layer.cornerRadius = 8.0
        self.coverView.translatesAutoresizingMaskIntoConstraints = false

        self.titleLabel.font = UIFont.systemFont(ofSize: 16.0, weight: .medium)
        self.titleLabel.numberOfLines = 1
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = false

        self.subtitleLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .regular)
        self.subtitleLabel.numberOfLines = 1
        self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        self.durationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
        self.durationLabel.textAlignment = .right
        self.durationLabel.translatesAutoresizingMaskIntoConstraints = false

        self.playingIcon.image = UIImage(systemName: "speaker.wave.2.fill")
        self.playingIcon.contentMode = .scaleAspectFit
        self.playingIcon.translatesAutoresizingMaskIntoConstraints = false

        self.contentView.addSubview(self.coverView)
        self.contentView.addSubview(self.titleLabel)
        self.contentView.addSubview(self.subtitleLabel)
        self.contentView.addSubview(self.durationLabel)
        self.contentView.addSubview(self.playingIcon)

        NSLayoutConstraint.activate([
            self.coverView.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor, constant: 16.0),
            self.coverView.centerYAnchor.constraint(equalTo: self.contentView.centerYAnchor),
            self.coverView.widthAnchor.constraint(equalToConstant: 46.0),
            self.coverView.heightAnchor.constraint(equalToConstant: 46.0),

            self.titleLabel.leadingAnchor.constraint(equalTo: self.coverView.trailingAnchor, constant: 12.0),
            self.titleLabel.topAnchor.constraint(equalTo: self.coverView.topAnchor, constant: 3.0),
            self.titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.playingIcon.leadingAnchor, constant: -8.0),

            self.subtitleLabel.leadingAnchor.constraint(equalTo: self.titleLabel.leadingAnchor),
            self.subtitleLabel.bottomAnchor.constraint(equalTo: self.coverView.bottomAnchor, constant: -3.0),
            self.subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.durationLabel.leadingAnchor, constant: -8.0),

            self.durationLabel.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -16.0),
            self.durationLabel.centerYAnchor.constraint(equalTo: self.subtitleLabel.centerYAnchor),
            self.durationLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 36.0),

            self.playingIcon.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -16.0),
            self.playingIcon.centerYAnchor.constraint(equalTo: self.titleLabel.centerYAnchor),
            self.playingIcon.widthAnchor.constraint(equalToConstant: 18.0),
            self.playingIcon.heightAnchor.constraint(equalToConstant: 18.0)
        ])
    }

    func configure(track: InsuMusicTrack, isCurrent: Bool, theme: PresentationTheme) {
        self.currentTrackId = track.id
        self.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.titleLabel.text = track.title
        self.titleLabel.textColor = isCurrent ? theme.list.itemAccentColor : theme.list.itemPrimaryTextColor
        self.subtitleLabel.text = track.artist
        self.subtitleLabel.textColor = theme.list.itemSecondaryTextColor

        let mins = track.duration / 60
        let secs = track.duration % 60
        self.durationLabel.text = track.duration > 0 ? String(format: "%d:%02d", mins, secs) : ""
        self.durationLabel.textColor = theme.list.itemSecondaryTextColor

        self.playingIcon.isHidden = !isCurrent
        self.playingIcon.tintColor = theme.list.itemAccentColor

        self.coverView.backgroundColor = theme.list.mediaPlaceholderColor
        self.coverView.image = UIImage(systemName: "music.note")
        self.coverView.tintColor = theme.list.itemSecondaryTextColor

        let expectedId = track.id
        InsuMusicEngine.shared.loadArtwork(urlString: track.coverUrl) { [weak self] image in
            guard let self, self.currentTrackId == expectedId, let image else {
                return
            }
            self.coverView.image = image
        }
    }
}

public final class InsuMusicTabController: ViewController, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private var presentationData: PresentationData
    private var presentationDisposable: Disposable?
    private var stateObserver: NSObjectProtocol?

    private let searchBar = UISearchBar()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var searchResults: [InsuMusicTrack] = []
    private var isSearching = false
    private var searchWorkItem: DispatchWorkItem?
    private var lastQuery = ""

    public init(context: AccountContext) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))

        self.title = "Музыка"
        self.tabBarItem.title = "Музыка"
        let icon = UIImage(systemName: "music.note")
        self.tabBarItem.image = icon
        self.tabBarItem.selectedImage = icon
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Плеер", style: .plain, target: self, action: #selector(self.openPlayerTapped))
        self.updateTheme()

        self.presentationDisposable = (context.sharedContext.presentationData
        |> deliverOnMainQueue).start(next: { [weak self] data in
            guard let self else { return }
            self.presentationData = data
            self.updateTheme()
        })

        self.stateObserver = NotificationCenter.default.addObserver(forName: InsuMusicEngine.stateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.tableView.reloadData()
            self?.updateEmptyState()
        }
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.presentationDisposable?.dispose()
        if let stateObserver = self.stateObserver {
            NotificationCenter.default.removeObserver(stateObserver)
        }
    }

    override public func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNodeDidLoad()

        self.searchBar.delegate = self
        self.searchBar.placeholder = "Поиск треков и исполнителей"
        self.searchBar.searchBarStyle = .minimal
        self.searchBar.returnKeyType = .search

        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.rowHeight = 62.0
        self.tableView.keyboardDismissMode = .onDrag
        self.tableView.register(InsuMusicTrackCell.self, forCellReuseIdentifier: InsuMusicTrackCell.reuseId)

        self.statusLabel.font = UIFont.systemFont(ofSize: 15.0)
        self.statusLabel.textAlignment = .center
        self.statusLabel.numberOfLines = 0

        self.spinner.hidesWhenStopped = true

        self.displayNode.view.addSubview(self.searchBar)
        self.displayNode.view.addSubview(self.tableView)
        self.displayNode.view.addSubview(self.statusLabel)
        self.displayNode.view.addSubview(self.spinner)

        self.updateTheme()
        self.updateEmptyState()
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        let navLayout = self.navigationLayout(layout: layout)
        let top = navLayout.navigationFrame.maxY
        let bottom = layout.intrinsicInsets.bottom
        let width = layout.size.width
        let searchHeight: CGFloat = 52.0

        self.searchBar.frame = CGRect(x: 8.0, y: top, width: max(0.0, width - 16.0), height: searchHeight)
        let tableTop = top + searchHeight
        self.tableView.frame = CGRect(x: 0.0, y: tableTop, width: width, height: max(0.0, layout.size.height - tableTop - bottom))
        self.statusLabel.frame = CGRect(x: 24.0, y: tableTop + 40.0, width: max(0.0, width - 48.0), height: 80.0)
        self.spinner.center = CGPoint(x: width / 2.0, y: tableTop + 56.0)
    }

    private func updateTheme() {
        let theme = self.presentationData.theme
        self.statusBar.statusBarStyle = theme.rootController.statusBarStyle.style
        self.navigationBar?.updatePresentationData(NavigationBarPresentationData(presentationData: self.presentationData), transition: .immediate)
        if self.isNodeLoaded {
            self.displayNode.backgroundColor = theme.list.plainBackgroundColor
            self.tableView.backgroundColor = theme.list.plainBackgroundColor
            self.tableView.separatorColor = theme.list.itemPlainSeparatorColor
            self.searchBar.barStyle = theme.overallDarkAppearance ? .black : .default
            self.searchBar.tintColor = theme.list.itemAccentColor
            self.statusLabel.textColor = theme.list.itemSecondaryTextColor
            self.spinner.color = theme.list.itemAccentColor
            self.tableView.reloadData()
        }
    }

    private var displayedTracks: [InsuMusicTrack] {
        return self.lastQuery.isEmpty ? InsuMusicEngine.shared.savedTracks : self.searchResults
    }

    private func updateEmptyState() {
        if self.isSearching {
            self.statusLabel.isHidden = true
            return
        }
        let tracks = self.displayedTracks
        if tracks.isEmpty {
            self.statusLabel.isHidden = false
            self.statusLabel.text = self.lastQuery.isEmpty
                ? "Введите название трека или исполнителя для поиска"
                : "Ничего не найдено"
        } else {
            self.statusLabel.isHidden = true
        }
    }

    @objc private func openPlayerTapped() {
        if InsuMusicEngine.shared.currentTrack == nil {
            if let first = self.displayedTracks.first {
                InsuMusicEngine.shared.play(track: first, queue: self.displayedTracks)
            } else {
                return
            }
        }
        let nav = self.navigationController as? NavigationController
        if let make = ayuGramMakeSpotifyPlayer {
            let player = make(self.context, nav)
            self.present(player, in: .window(.root))
        }
    }

    // MARK: - UISearchBarDelegate

    public func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        self.searchWorkItem?.cancel()
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastQuery = trimmed
        if trimmed.isEmpty {
            self.searchResults = []
            self.isSearching = false
            self.spinner.stopAnimating()
            self.tableView.reloadData()
            self.updateEmptyState()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.performSearch(query: trimmed)
        }
        self.searchWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    public func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        self.searchWorkItem?.cancel()
        let trimmed = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastQuery = trimmed
        if !trimmed.isEmpty {
            self.performSearch(query: trimmed)
        }
    }

    private func performSearch(query: String) {
        self.isSearching = true
        self.statusLabel.isHidden = true
        self.spinner.startAnimating()
        InsuMusicEngine.shared.search(query: query) { [weak self] tracks, error in
            guard let self, self.lastQuery == query else { return }
            self.isSearching = false
            self.spinner.stopAnimating()
            self.searchResults = tracks
            self.tableView.reloadData()
            if let error, tracks.isEmpty {
                self.statusLabel.isHidden = false
                self.statusLabel.text = "Ошибка поиска: \(error)"
            } else {
                self.updateEmptyState()
            }
        }
    }

    // MARK: - UITableViewDataSource / UITableViewDelegate

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.displayedTracks.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: InsuMusicTrackCell.reuseId, for: indexPath) as! InsuMusicTrackCell
        let track = self.displayedTracks[indexPath.row]
        let isCurrent = InsuMusicEngine.shared.currentTrack?.id == track.id
        cell.configure(track: track, isCurrent: isCurrent, theme: self.presentationData.theme)
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tracks = self.displayedTracks
        guard indexPath.row < tracks.count else { return }
        InsuMusicEngine.shared.play(track: tracks[indexPath.row], queue: tracks)
    }
}
