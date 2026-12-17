import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import Postbox
import TelegramCore
import AyuSpotify

private final class InsuMusicTrackCell: UITableViewCell {
    static let reuseId = "InsuMusicTrackCell"

    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let durationLabel = UILabel()
    private let saveButton = UIButton(type: .system)
    private let playingIcon = UIImageView()
    var currentTrackId: String?
    var onToggleSave: (() -> Void)?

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

        self.durationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .regular)
        self.durationLabel.textAlignment = .right
        self.durationLabel.translatesAutoresizingMaskIntoConstraints = false

        self.saveButton.addTarget(self, action: #selector(self.saveTapped), for: .touchUpInside)
        self.saveButton.translatesAutoresizingMaskIntoConstraints = false

        self.playingIcon.image = UIImage(systemName: "speaker.wave.2.fill")
        self.playingIcon.contentMode = .scaleAspectFit
        self.playingIcon.translatesAutoresizingMaskIntoConstraints = false

        self.contentView.addSubview(self.coverView)
        self.contentView.addSubview(self.titleLabel)
        self.contentView.addSubview(self.subtitleLabel)
        self.contentView.addSubview(self.durationLabel)
        self.contentView.addSubview(self.saveButton)
        self.contentView.addSubview(self.playingIcon)

        NSLayoutConstraint.activate([
            self.coverView.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor, constant: 16.0),
            self.coverView.centerYAnchor.constraint(equalTo: self.contentView.centerYAnchor),
            self.coverView.widthAnchor.constraint(equalToConstant: 46.0),
            self.coverView.heightAnchor.constraint(equalToConstant: 46.0),

            self.titleLabel.leadingAnchor.constraint(equalTo: self.coverView.trailingAnchor, constant: 12.0),
            self.titleLabel.topAnchor.constraint(equalTo: self.coverView.topAnchor, constant: 3.0),
            self.titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.playingIcon.leadingAnchor, constant: -6.0),

            self.subtitleLabel.leadingAnchor.constraint(equalTo: self.titleLabel.leadingAnchor),
            self.subtitleLabel.bottomAnchor.constraint(equalTo: self.coverView.bottomAnchor, constant: -3.0),
            self.subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.durationLabel.leadingAnchor, constant: -8.0),

            self.saveButton.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -12.0),
            self.saveButton.centerYAnchor.constraint(equalTo: self.contentView.centerYAnchor),
            self.saveButton.widthAnchor.constraint(equalToConstant: 32.0),
            self.saveButton.heightAnchor.constraint(equalToConstant: 32.0),

            self.durationLabel.trailingAnchor.constraint(equalTo: self.saveButton.leadingAnchor, constant: -4.0),
            self.durationLabel.centerYAnchor.constraint(equalTo: self.subtitleLabel.centerYAnchor),
            self.durationLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 36.0),

            self.playingIcon.trailingAnchor.constraint(equalTo: self.saveButton.leadingAnchor, constant: -6.0),
            self.playingIcon.centerYAnchor.constraint(equalTo: self.titleLabel.centerYAnchor),
            self.playingIcon.widthAnchor.constraint(equalToConstant: 16.0),
            self.playingIcon.heightAnchor.constraint(equalToConstant: 16.0)
        ])
    }

    @objc private func saveTapped() {
        self.onToggleSave?()
    }

    func configure(track: InsuMusicTrack, isCurrent: Bool, isSaved: Bool, theme: PresentationTheme) {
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

        let heartName = isSaved ? "heart.fill" : "heart"
        self.saveButton.setImage(UIImage(systemName: heartName), for: .normal)
        self.saveButton.tintColor = isSaved ? theme.list.itemAccentColor : theme.list.itemSecondaryTextColor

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
    private enum SectionMode: Int {
        case charts = 0
        case saved = 1
        case queue = 2
    }

    private let context: AccountContext
    private var presentationData: PresentationData
    private var presentationDisposable: Disposable?
    private var stateObserver: NSObjectProtocol?

    private let searchBar = UISearchBar()
    private let segmentedControl = UISegmentedControl(items: ["Чарты", "Избранное", "Очередь"])
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private let miniPlayerView = UIView()
    private let miniSeparator = UIView()
    private let miniCoverView = UIImageView()
    private let miniTitleLabel = UILabel()
    private let miniArtistLabel = UILabel()
    private let miniPlayButton = UIButton(type: .system)
    private let miniNextButton = UIButton(type: .system)

    private var currentLayout: ContainerViewLayout?
    private var sectionMode: SectionMode = .charts
    private var chartsTracks: [InsuMusicTrack] = []
    private var searchResults: [InsuMusicTrack] = []
    private var isLoadingCharts = false
    private var isSearching = false
    private var searchWorkItem: DispatchWorkItem?
    private var lastQuery = ""
    private var miniTrackId: String?

    public init(context: AccountContext) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))

        self.title = "Музыка"
        self.tabBarItem.title = "Музыка"
        let icon = UIImage(systemName: "music.note")
        self.tabBarItem.image = icon
        self.tabBarItem.selectedImage = icon
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Моя волна", style: .plain, target: self, action: #selector(self.myWaveTapped))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Плеер", style: .plain, target: self, action: #selector(self.openPlayerTapped))
        self.updateTheme()

        self.presentationDisposable = (context.sharedContext.presentationData
        |> deliverOnMainQueue).start(next: { [weak self] data in
            guard let self else { return }
            self.presentationData = data
            self.updateTheme()
        })

        self.stateObserver = NotificationCenter.default.addObserver(forName: InsuMusicEngine.stateDidChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.tableView.reloadData()
            self.updateEmptyState()
            self.updateMiniPlayer()
            if let layout = self.currentLayout {
                self.containerLayoutUpdated(layout, transition: .immediate)
            }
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
        self.searchBar.searchTextField.clearButtonMode = .whileEditing

        self.segmentedControl.selectedSegmentIndex = 0
        self.segmentedControl.addTarget(self, action: #selector(self.segmentChanged), for: .valueChanged)

        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.rowHeight = 62.0
        self.tableView.keyboardDismissMode = .onDrag
        self.tableView.register(InsuMusicTrackCell.self, forCellReuseIdentifier: InsuMusicTrackCell.reuseId)
        self.refreshControl.addTarget(self, action: #selector(self.refreshPulled), for: .valueChanged)
        self.tableView.refreshControl = self.refreshControl

        self.statusLabel.font = UIFont.systemFont(ofSize: 15.0)
        self.statusLabel.textAlignment = .center
        self.statusLabel.numberOfLines = 0

        self.spinner.hidesWhenStopped = true

        self.setupMiniPlayer()

        self.displayNode.view.addSubview(self.searchBar)
        self.displayNode.view.addSubview(self.segmentedControl)
        self.displayNode.view.addSubview(self.tableView)
        self.displayNode.view.addSubview(self.statusLabel)
        self.displayNode.view.addSubview(self.spinner)
        self.displayNode.view.addSubview(self.miniPlayerView)

        self.updateTheme()
        self.updateMiniPlayer()
        self.loadCharts()
    }

    private func setupMiniPlayer() {
        self.miniPlayerView.isHidden = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(self.openPlayerTapped))
        self.miniPlayerView.addGestureRecognizer(tap)

        self.miniCoverView.contentMode = .scaleAspectFill
        self.miniCoverView.clipsToBounds = true
        self.miniCoverView.layer.cornerRadius = 6.0
        self.miniCoverView.translatesAutoresizingMaskIntoConstraints = false

        self.miniTitleLabel.font = UIFont.systemFont(ofSize: 14.5, weight: .semibold)
        self.miniTitleLabel.numberOfLines = 1
        self.miniTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        self.miniArtistLabel.font = UIFont.systemFont(ofSize: 12.5, weight: .regular)
        self.miniArtistLabel.numberOfLines = 1
        self.miniArtistLabel.translatesAutoresizingMaskIntoConstraints = false

        self.miniPlayButton.addTarget(self, action: #selector(self.miniPlayTapped), for: .touchUpInside)
        self.miniPlayButton.translatesAutoresizingMaskIntoConstraints = false

        self.miniNextButton.setImage(UIImage(systemName: "forward.fill"), for: .normal)
        self.miniNextButton.addTarget(self, action: #selector(self.miniNextTapped), for: .touchUpInside)
        self.miniNextButton.translatesAutoresizingMaskIntoConstraints = false

        self.miniSeparator.translatesAutoresizingMaskIntoConstraints = false

        self.miniPlayerView.addSubview(self.miniSeparator)
        self.miniPlayerView.addSubview(self.miniCoverView)
        self.miniPlayerView.addSubview(self.miniTitleLabel)
        self.miniPlayerView.addSubview(self.miniArtistLabel)
        self.miniPlayerView.addSubview(self.miniPlayButton)
        self.miniPlayerView.addSubview(self.miniNextButton)

        NSLayoutConstraint.activate([
            self.miniSeparator.topAnchor.constraint(equalTo: self.miniPlayerView.topAnchor),
            self.miniSeparator.leadingAnchor.constraint(equalTo: self.miniPlayerView.leadingAnchor),
            self.miniSeparator.trailingAnchor.constraint(equalTo: self.miniPlayerView.trailingAnchor),
            self.miniSeparator.heightAnchor.constraint(equalToConstant: 0.5),

            self.miniCoverView.leadingAnchor.constraint(equalTo: self.miniPlayerView.leadingAnchor, constant: 14.0),
            self.miniCoverView.centerYAnchor.constraint(equalTo: self.miniPlayerView.centerYAnchor),
            self.miniCoverView.widthAnchor.constraint(equalToConstant: 40.0),
            self.miniCoverView.heightAnchor.constraint(equalToConstant: 40.0),

            self.miniTitleLabel.leadingAnchor.constraint(equalTo: self.miniCoverView.trailingAnchor, constant: 10.0),
            self.miniTitleLabel.topAnchor.constraint(equalTo: self.miniCoverView.topAnchor, constant: 2.0),
            self.miniTitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.miniPlayButton.leadingAnchor, constant: -8.0),

            self.miniArtistLabel.leadingAnchor.constraint(equalTo: self.miniTitleLabel.leadingAnchor),
            self.miniArtistLabel.bottomAnchor.constraint(equalTo: self.miniCoverView.bottomAnchor, constant: -2.0),
            self.miniArtistLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.miniPlayButton.leadingAnchor, constant: -8.0),

            self.miniNextButton.trailingAnchor.constraint(equalTo: self.miniPlayerView.trailingAnchor, constant: -12.0),
            self.miniNextButton.centerYAnchor.constraint(equalTo: self.miniPlayerView.centerYAnchor),
            self.miniNextButton.widthAnchor.constraint(equalToConstant: 36.0),
            self.miniNextButton.heightAnchor.constraint(equalToConstant: 36.0),

            self.miniPlayButton.trailingAnchor.constraint(equalTo: self.miniNextButton.leadingAnchor, constant: -4.0),
            self.miniPlayButton.centerYAnchor.constraint(equalTo: self.miniPlayerView.centerYAnchor),
            self.miniPlayButton.widthAnchor.constraint(equalToConstant: 36.0),
            self.miniPlayButton.heightAnchor.constraint(equalToConstant: 36.0)
        ])
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.currentLayout = layout

        let navLayout = self.navigationLayout(layout: layout)
        let top = navLayout.navigationFrame.maxY
        let bottom = layout.intrinsicInsets.bottom
        let width = layout.size.width
        let searchHeight: CGFloat = 50.0
        let showSegment = self.lastQuery.isEmpty
        let segmentHeight: CGFloat = showSegment ? 40.0 : 0.0
        let miniHeight: CGFloat = self.miniPlayerView.isHidden ? 0.0 : 58.0

        self.searchBar.frame = CGRect(x: 8.0, y: top, width: max(0.0, width - 16.0), height: searchHeight)
        self.segmentedControl.isHidden = !showSegment
        self.segmentedControl.frame = CGRect(x: 16.0, y: top + searchHeight + 2.0, width: max(0.0, width - 32.0), height: 32.0)

        let tableTop = top + searchHeight + segmentHeight
        let tableHeight = max(0.0, layout.size.height - tableTop - bottom - miniHeight)
        self.tableView.frame = CGRect(x: 0.0, y: tableTop, width: width, height: tableHeight)
        self.miniPlayerView.frame = CGRect(x: 0.0, y: layout.size.height - bottom - miniHeight, width: width, height: miniHeight)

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
            self.segmentedControl.selectedSegmentTintColor = theme.list.itemBlocksBackgroundColor
            self.statusLabel.textColor = theme.list.itemSecondaryTextColor
            self.spinner.color = theme.list.itemAccentColor

            self.miniPlayerView.backgroundColor = theme.rootController.tabBar.backgroundColor
            self.miniSeparator.backgroundColor = theme.list.itemPlainSeparatorColor
            self.miniTitleLabel.textColor = theme.list.itemPrimaryTextColor
            self.miniArtistLabel.textColor = theme.list.itemSecondaryTextColor
            self.miniPlayButton.tintColor = theme.list.itemAccentColor
            self.miniNextButton.tintColor = theme.list.itemPrimaryTextColor
            self.miniCoverView.backgroundColor = theme.list.mediaPlaceholderColor

            self.tableView.reloadData()
        }
    }

    private var displayedTracks: [InsuMusicTrack] {
        if !self.lastQuery.isEmpty {
            return self.searchResults
        }
        switch self.sectionMode {
        case .charts:
            return self.chartsTracks
        case .saved:
            return InsuMusicEngine.shared.savedTracks
        case .queue:
            return InsuMusicEngine.shared.queue
        }
    }

    private func loadCharts() {
        guard !self.isLoadingCharts else { return }
        self.isLoadingCharts = true
        if self.chartsTracks.isEmpty && self.lastQuery.isEmpty && self.sectionMode == .charts {
            self.spinner.startAnimating()
            self.statusLabel.isHidden = true
        }
        InsuMusicEngine.shared.fetchCharts { [weak self] tracks, error in
            guard let self else { return }
            self.isLoadingCharts = false
            self.refreshControl.endRefreshing()
            self.spinner.stopAnimating()
            if !tracks.isEmpty {
                self.chartsTracks = tracks
            }
            self.tableView.reloadData()
            if let error, self.chartsTracks.isEmpty && self.lastQuery.isEmpty && self.sectionMode == .charts {
                self.statusLabel.isHidden = false
                self.statusLabel.text = "Не удалось загрузить чарты: \(error)"
            } else {
                self.updateEmptyState()
            }
        }
    }

    private func updateEmptyState() {
        if self.isSearching || (self.isLoadingCharts && self.lastQuery.isEmpty && self.sectionMode == .charts && self.chartsTracks.isEmpty) {
            self.statusLabel.isHidden = true
            return
        }
        let tracks = self.displayedTracks
        if tracks.isEmpty {
            self.statusLabel.isHidden = false
            if !self.lastQuery.isEmpty {
                self.statusLabel.text = "Ничего не найдено"
            } else {
                switch self.sectionMode {
                case .charts:
                    self.statusLabel.text = "Потяните вниз для обновления чартов"
                case .saved:
                    self.statusLabel.text = "Нет избранных треков.\nНажмите сердечко рядом с любым треком."
                case .queue:
                    self.statusLabel.text = "Очередь воспроизведения пуста"
                }
            }
        } else {
            self.statusLabel.isHidden = true
        }
    }

    private func updateMiniPlayer() {
        guard self.isNodeLoaded else { return }
        guard let track = InsuMusicEngine.shared.currentTrack else {
            self.miniPlayerView.isHidden = true
            self.miniTrackId = nil
            return
        }
        self.miniPlayerView.isHidden = false
        self.miniTitleLabel.text = track.title
        self.miniArtistLabel.text = track.artist
        let playIcon = InsuMusicEngine.shared.isPlaying ? "pause.fill" : "play.fill"
        self.miniPlayButton.setImage(UIImage(systemName: playIcon), for: .normal)
        self.miniNextButton.isEnabled = InsuMusicEngine.shared.queue.count > 1

        if self.miniTrackId != track.id {
            self.miniTrackId = track.id
            self.miniCoverView.image = UIImage(systemName: "music.note")
            let expectedId = track.id
            InsuMusicEngine.shared.loadArtwork(urlString: track.coverUrl) { [weak self] image in
                guard let self, self.miniTrackId == expectedId, let image else { return }
                self.miniCoverView.image = image
            }
        }
    }

    @objc private func segmentChanged() {
        self.sectionMode = SectionMode(rawValue: self.segmentedControl.selectedSegmentIndex) ?? .charts
        self.tableView.reloadData()
        self.updateEmptyState()
        if self.sectionMode == .charts && self.chartsTracks.isEmpty {
            self.loadCharts()
        }
    }

    @objc private func refreshPulled() {
        if self.lastQuery.isEmpty && self.sectionMode == .charts {
            self.loadCharts()
        } else if !self.lastQuery.isEmpty {
            self.performSearch(query: self.lastQuery)
        } else {
            self.refreshControl.endRefreshing()
        }
    }

    @objc private func miniPlayTapped() {
        if InsuMusicEngine.shared.isPlaying {
            InsuMusicEngine.shared.pause()
        } else {
            InsuMusicEngine.shared.resume()
        }
    }

    @objc private func miniNextTapped() {
        InsuMusicEngine.shared.skipNext()
    }

    @objc private func myWaveTapped() {
        self.spinner.startAnimating()
        InsuMusicEngine.shared.startMyWave { [weak self] _ in
            self?.spinner.stopAnimating()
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
        let wasEmpty = self.lastQuery.isEmpty
        self.lastQuery = trimmed
        if trimmed.isEmpty {
            self.searchResults = []
            self.isSearching = false
            self.spinner.stopAnimating()
            self.tableView.reloadData()
            self.updateEmptyState()
            if !wasEmpty, let layout = self.currentLayout {
                self.containerLayoutUpdated(layout, transition: .immediate)
            }
            return
        }
        if wasEmpty, let layout = self.currentLayout {
            self.containerLayoutUpdated(layout, transition: .immediate)
        }
        let work = DispatchWorkItem { [weak self] in
            self?.performSearch(query: trimmed)
        }
        self.searchWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    public func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        searchBar.setShowsCancelButton(true, animated: true)
    }

    public func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        searchBar.setShowsCancelButton(false, animated: true)
    }

    public func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        searchBar.setShowsCancelButton(false, animated: true)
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
            self.refreshControl.endRefreshing()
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
        let isSaved = InsuMusicEngine.shared.isTrackSaved(track.id)
        cell.configure(track: track, isCurrent: isCurrent, isSaved: isSaved, theme: self.presentationData.theme)
        cell.onToggleSave = {
            InsuMusicEngine.shared.toggleSaved(track: track)
        }
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tracks = self.displayedTracks
        guard indexPath.row < tracks.count else { return }
        if self.lastQuery.isEmpty && self.sectionMode == .queue {
            InsuMusicEngine.shared.playAtQueueIndex(indexPath.row)
        } else {
            InsuMusicEngine.shared.play(track: tracks[indexPath.row], queue: tracks)
        }
    }

    public func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let tracks = self.displayedTracks
        guard indexPath.row < tracks.count else { return nil }
        let track = tracks[indexPath.row]
        let sendAction = UIContextualAction(style: .normal, title: "Отправить") { [weak self] _, _, done in
            self?.shareTrackInTelegram(track)
            done(true)
        }
        sendAction.image = UIImage(systemName: "paperplane.fill")
        sendAction.backgroundColor = self.presentationData.theme.list.itemAccentColor
        return UISwipeActionsConfiguration(actions: [sendAction])
    }

    public func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        let tracks = self.displayedTracks
        guard indexPath.row < tracks.count else { return nil }
        let track = tracks[indexPath.row]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            let radio = UIAction(title: "Радио по треку", image: UIImage(systemName: "dot.radiowaves.left.and.right")) { _ in
                InsuMusicEngine.shared.playRadio(basedOn: track)
            }
            let send = UIAction(title: "Отправить в Telegram", image: UIImage(systemName: "paperplane")) { _ in
                self?.shareTrackInTelegram(track)
            }
            let save = UIAction(title: "Загрузить на устройство", image: UIImage(systemName: "arrow.down.circle")) { _ in
                self?.saveTrackToDevice(track)
            }
            let isSaved = InsuMusicEngine.shared.isTrackSaved(track.id)
            let fav = UIAction(title: isSaved ? "Убрать из избранного" : "В избранное", image: UIImage(systemName: isSaved ? "heart.slash" : "heart")) { _ in
                InsuMusicEngine.shared.toggleSaved(track: track)
            }
            return UIMenu(title: track.title, children: [radio, send, save, fav])
        }
    }

    private func shareTrackInTelegram(_ track: InsuMusicTrack) {
        self.spinner.startAnimating()
        InsuMusicEngine.shared.downloadTrackFile(track: track) { [weak self] fileURL, _ in
            guard let self else { return }
            self.spinner.stopAnimating()
            guard let fileURL else { return }
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int64) ?? nil
            let randomId = Int64.random(in: Int64.min ... Int64.max)
            let resource = LocalFileReferenceMediaResource(localFilePath: fileURL.path, randomId: randomId)
            let file = TelegramMediaFile(
                fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: randomId),
                partialReference: nil,
                resource: resource,
                previewRepresentations: [],
                videoThumbnails: [],
                immediateThumbnailData: nil,
                mimeType: "audio/mp4",
                size: fileSize,
                attributes: [
                    .Audio(isVoice: false, duration: max(1, track.duration), title: track.title, performer: track.artist.isEmpty ? nil : track.artist, waveform: nil),
                    .FileName(fileName: fileURL.lastPathComponent)
                ],
                alternativeRepresentations: []
            )
            let controller = self.context.sharedContext.makeShareScreen(context: self.context, params: ShareControllerParams(subject: .media(.standalone(media: file), nil), externalShare: false))
            self.present(controller, in: .window(.root))
        }
    }

    private func saveTrackToDevice(_ track: InsuMusicTrack) {
        self.spinner.startAnimating()
        InsuMusicEngine.shared.downloadTrackFile(track: track) { [weak self] fileURL, _ in
            guard let self else { return }
            self.spinner.stopAnimating()
            guard let fileURL else { return }
            let activity = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = self.view
                popover.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 1.0, height: 1.0)
            }
            self.view.window?.rootViewController?.present(activity, animated: true)
        }
    }
}
