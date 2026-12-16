import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import AyuSpotify

private final class InsuMusicPickerCell: UITableViewCell {
    static let reuseId = "InsuMusicPickerCell"

    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let durationLabel = UILabel()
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

        self.durationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .regular)
        self.durationLabel.textAlignment = .right
        self.durationLabel.translatesAutoresizingMaskIntoConstraints = false

        self.contentView.addSubview(self.coverView)
        self.contentView.addSubview(self.titleLabel)
        self.contentView.addSubview(self.subtitleLabel)
        self.contentView.addSubview(self.durationLabel)

        NSLayoutConstraint.activate([
            self.coverView.leadingAnchor.constraint(equalTo: self.contentView.leadingAnchor, constant: 16.0),
            self.coverView.centerYAnchor.constraint(equalTo: self.contentView.centerYAnchor),
            self.coverView.widthAnchor.constraint(equalToConstant: 46.0),
            self.coverView.heightAnchor.constraint(equalToConstant: 46.0),

            self.titleLabel.leadingAnchor.constraint(equalTo: self.coverView.trailingAnchor, constant: 12.0),
            self.titleLabel.topAnchor.constraint(equalTo: self.coverView.topAnchor, constant: 3.0),
            self.titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.contentView.trailingAnchor, constant: -16.0),

            self.subtitleLabel.leadingAnchor.constraint(equalTo: self.titleLabel.leadingAnchor),
            self.subtitleLabel.bottomAnchor.constraint(equalTo: self.coverView.bottomAnchor, constant: -3.0),
            self.subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.durationLabel.leadingAnchor, constant: -8.0),

            self.durationLabel.trailingAnchor.constraint(equalTo: self.contentView.trailingAnchor, constant: -16.0),
            self.durationLabel.centerYAnchor.constraint(equalTo: self.subtitleLabel.centerYAnchor),
            self.durationLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 36.0)
        ])
    }

    func configure(track: InsuMusicTrack, theme: PresentationTheme) {
        self.currentTrackId = track.id
        self.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.titleLabel.text = track.title
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.subtitleLabel.text = track.artist
        self.subtitleLabel.textColor = theme.list.itemSecondaryTextColor

        let mins = track.duration / 60
        let secs = track.duration % 60
        self.durationLabel.text = track.duration > 0 ? String(format: "%d:%02d", mins, secs) : ""
        self.durationLabel.textColor = theme.list.itemSecondaryTextColor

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

final class InsuMusicPickerController: ViewController, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private var presentationData: PresentationData
    private let onPick: ([AnyMediaReference]) -> Void

    private let searchBar = UISearchBar()
    private let segmentedControl = UISegmentedControl(items: ["Чарты", "Избранное"])
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var chartsTracks: [InsuMusicTrack] = []
    private var searchResults: [InsuMusicTrack] = []
    private var searchWorkItem: DispatchWorkItem?
    private var lastQuery = ""
    private var isBusy = false
    private var currentLayout: ContainerViewLayout?

    init(context: AccountContext, onPick: @escaping ([AnyMediaReference]) -> Void) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.onPick = onPick
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))

        self.title = "InsuMusic"
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: self.presentationData.strings.Common_Cancel, style: .plain, target: self, action: #selector(self.cancelTapped))
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNodeDidLoad()

        let theme = self.presentationData.theme
        self.displayNode.backgroundColor = theme.list.plainBackgroundColor

        self.searchBar.delegate = self
        self.searchBar.placeholder = "Поиск треков"
        self.searchBar.searchBarStyle = .minimal
        self.searchBar.barStyle = theme.overallDarkAppearance ? .black : .default
        self.searchBar.tintColor = theme.list.itemAccentColor
        self.searchBar.searchTextField.clearButtonMode = .always

        self.segmentedControl.selectedSegmentIndex = 0
        self.segmentedControl.addTarget(self, action: #selector(self.segmentChanged), for: .valueChanged)

        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.rowHeight = 62.0
        self.tableView.keyboardDismissMode = .onDrag
        self.tableView.backgroundColor = theme.list.plainBackgroundColor
        self.tableView.separatorColor = theme.list.itemPlainSeparatorColor
        self.tableView.register(InsuMusicPickerCell.self, forCellReuseIdentifier: InsuMusicPickerCell.reuseId)

        self.statusLabel.font = UIFont.systemFont(ofSize: 15.0)
        self.statusLabel.textAlignment = .center
        self.statusLabel.numberOfLines = 0
        self.statusLabel.textColor = theme.list.itemSecondaryTextColor

        self.spinner.hidesWhenStopped = true
        self.spinner.color = theme.list.itemAccentColor

        self.displayNode.view.addSubview(self.searchBar)
        self.displayNode.view.addSubview(self.segmentedControl)
        self.displayNode.view.addSubview(self.tableView)
        self.displayNode.view.addSubview(self.statusLabel)
        self.displayNode.view.addSubview(self.spinner)

        self.loadCharts()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.currentLayout = layout
        let navLayout = self.navigationLayout(layout: layout)
        let top = navLayout.navigationFrame.maxY
        let bottom = layout.intrinsicInsets.bottom
        let width = layout.size.width
        let searchHeight: CGFloat = 50.0
        let showSegment = self.lastQuery.isEmpty
        let segmentHeight: CGFloat = showSegment ? 40.0 : 0.0

        self.searchBar.frame = CGRect(x: 8.0, y: top, width: max(0.0, width - 16.0), height: searchHeight)
        self.segmentedControl.isHidden = !showSegment
        self.segmentedControl.frame = CGRect(x: 16.0, y: top + searchHeight + 2.0, width: max(0.0, width - 32.0), height: 32.0)

        let tableTop = top + searchHeight + segmentHeight
        self.tableView.frame = CGRect(x: 0.0, y: tableTop, width: width, height: max(0.0, layout.size.height - tableTop - bottom))
        self.statusLabel.frame = CGRect(x: 24.0, y: tableTop + 40.0, width: max(0.0, width - 48.0), height: 80.0)
        self.spinner.center = CGPoint(x: width / 2.0, y: tableTop + 56.0)
    }

    private var displayedTracks: [InsuMusicTrack] {
        if !self.lastQuery.isEmpty {
            return self.searchResults
        }
        return self.segmentedControl.selectedSegmentIndex == 1 ? InsuMusicEngine.shared.savedTracks : self.chartsTracks
    }

    private func loadCharts() {
        self.spinner.startAnimating()
        self.statusLabel.isHidden = true
        InsuMusicEngine.shared.fetchCharts { [weak self] tracks, error in
            guard let self else { return }
            self.spinner.stopAnimating()
            self.chartsTracks = tracks
            self.tableView.reloadData()
            if let error, tracks.isEmpty && self.lastQuery.isEmpty && self.segmentedControl.selectedSegmentIndex == 0 {
                self.statusLabel.isHidden = false
                self.statusLabel.text = error
            } else {
                self.updateEmptyState()
            }
        }
    }

    private func updateEmptyState() {
        let empty = self.displayedTracks.isEmpty
        self.statusLabel.isHidden = !empty
        if empty {
            if !self.lastQuery.isEmpty {
                self.statusLabel.text = "Ничего не найдено"
            } else if self.segmentedControl.selectedSegmentIndex == 1 {
                self.statusLabel.text = "Нет избранных треков"
            } else {
                self.statusLabel.text = "Чарты недоступны"
            }
        }
    }

    @objc private func cancelTapped() {
        self.dismiss()
    }

    @objc private func segmentChanged() {
        self.tableView.reloadData()
        self.updateEmptyState()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        self.searchWorkItem?.cancel()
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let wasEmpty = self.lastQuery.isEmpty
        self.lastQuery = trimmed
        if trimmed.isEmpty {
            self.searchResults = []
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

    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        searchBar.setShowsCancelButton(true, animated: true)
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        searchBar.text = ""
        searchBar.resignFirstResponder()
        searchBar.setShowsCancelButton(false, animated: true)
        self.searchBar(searchBar, textDidChange: "")
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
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
        self.spinner.startAnimating()
        self.statusLabel.isHidden = true
        InsuMusicEngine.shared.search(query: query) { [weak self] tracks, error in
            guard let self, self.lastQuery == query else { return }
            self.spinner.stopAnimating()
            self.searchResults = tracks
            self.tableView.reloadData()
            if let error, tracks.isEmpty {
                self.statusLabel.isHidden = false
                self.statusLabel.text = error
            } else {
                self.updateEmptyState()
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.displayedTracks.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: InsuMusicPickerCell.reuseId, for: indexPath) as! InsuMusicPickerCell
        cell.configure(track: self.displayedTracks[indexPath.row], theme: self.presentationData.theme)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !self.isBusy, indexPath.row < self.displayedTracks.count else { return }
        let track = self.displayedTracks[indexPath.row]
        self.isBusy = true
        self.spinner.startAnimating()
        self.tableView.isUserInteractionEnabled = false
        InsuMusicEngine.shared.downloadTrackFile(track: track) { [weak self] fileURL, error in
            guard let self else { return }
            self.isBusy = false
            self.spinner.stopAnimating()
            self.tableView.isUserInteractionEnabled = true
            guard let fileURL else {
                self.statusLabel.isHidden = false
                self.statusLabel.text = error ?? "Не удалось загрузить трек"
                return
            }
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
                    .Audio(isVoice: false, duration: Int32(max(1, track.duration)), title: track.title, performer: track.artist.isEmpty ? nil : track.artist, waveform: nil),
                    .FileName(fileName: fileURL.lastPathComponent)
                ],
                alternativeRepresentations: []
            )
            self.onPick([.standalone(media: file)])
            self.dismiss()
        }
    }
}
