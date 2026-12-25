import AppKit
import Observation
import TextEncoderCore

/// One file dropped into the app, with its current analysis and any per-file override.
struct FileEntry: Identifiable, Equatable {
    var url: URL
    var plan: FilePlan?
    var sourceOverride: TextEncoding?

    var id: URL { url }
}

/// Column of the file table that the rows can be sorted by.
enum SortColumn: CaseIterable, Hashable {
    case file, encoding, target, status, size

    var label: String {
        switch self {
        case .file: return "File"
        case .encoding: return "Encoding"
        case .target: return "Target"
        case .status: return "Status"
        case .size: return "Size"
        }
    }
}

/// Sort direction applied by a column header click.
enum SortOrder: CaseIterable, Hashable {
    case ascending, descending
}

/// One piece of conversion result.
struct ConversionFailure: Equatable, Sendable {
    var url: URL
    var message: String
}

/// The result of one conversion run.
struct BatchResult: Equatable {
    var written: [WrittenFile] = []
    var unchanged: [URL] = []
    var failed: [ConversionFailure] = []
    var skipped: Int = 0

    var convertedCount: Int { written.count + unchanged.count }
}

/// How much of a file's start is decoded for the preview pane.
private let previewLimit = 256 * 1024

/// The app's state: the dropped files, their plans, the settings and the conversion progress.
@Observable
@MainActor
final class AppState {
    static let shared = AppState()

    /// Everything the user dropped; entries are derived from these via FileCollector.
    private(set) var roots: [URL] = []
    private(set) var entries: [FileEntry] = []
    /// Column the file list is currently sorted by, or nil when unsorted.
    var sortColumn: SortColumn? = .file
    /// Direction of the active sort column.
    var sortOrder: SortOrder = .ascending

    /// Entries sorted by the active sort column and order (for the file table).
    var sortedEntries: [FileEntry] {
        entries.sorted { lhs, rhs in
            let result: ComparisonResult
            switch sortColumn ?? .file {
            case .file:
                result = lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent)
            case .encoding:
                result = encodingLabel(for: lhs).localizedStandardCompare(encodingLabel(for: rhs))
            case .target:
                result = targetLabel(for: lhs).localizedStandardCompare(targetLabel(for: rhs))
            case .status:
                result = statusText(for: lhs).localizedStandardCompare(statusText(for: rhs))
            case .size:
                let left = lhs.plan?.size ?? 0
                let right = rhs.plan?.size ?? 0
                result = left == right ? .orderedSame : (left < right ? .orderedAscending : .orderedDescending)
            }
            return sortOrder == .ascending ? result == .orderedAscending : result == .orderedDescending
        }
    }
    /// URL of the file whose preview is shown, or nil when nothing is selected.
    var selectedURL: URL?
    /// The preview currently shown in the preview pane.
    var preview: PreviewData?
    /// Per-file encoding overrides set from the context menu.
    var overrides: [URL: TextEncoding] = [:]

    var settings: ConversionSettings {
        didSet {
            guard settings != oldValue else { return }
            persist()
            if settings.convertsDifferently(than: oldValue) {
                reanalyzeAll()
            }
        }
    }
    /// Show line breaks as visible markers in the preview.
    var showLineEndingMarkers = false {
        didSet { UserDefaults.standard.set(showLineEndingMarkers, forKey: "TextEncoder.showLineEndingMarkers") }
    }

    var isAnalyzing = false
    var isConverting = false
    var results: BatchResult?
    var showResults = false
    var showReplaceConfirmation = false

    private let userDefaults = UserDefaults.standard
    private let settingsKey = "TextEncoder.settings"
    private var analysisTask: Task<Void, Never>?
    private var conversionTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?

    private init() {
        if let data = userDefaults.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(ConversionSettings.self, from: data) {
            settings = decoded
        } else {
            settings = ConversionSettings()
        }
        showLineEndingMarkers = userDefaults.bool(forKey: "TextEncoder.showLineEndingMarkers")
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(settings) {
            userDefaults.set(data, forKey: settingsKey)
        }
    }

    // MARK: - Dropping files

    func add(urls: [URL]) {
        guard !urls.isEmpty else { return }
        roots.append(contentsOf: urls)
        // A file reference URL such as /.file/id=… resolves to its real path below.
        roots = roots.map { $0.resolvingSymlinksInPath() }
        collect()
    }

    func clear() {
        roots.removeAll()
        entries.removeAll()
        overrides.removeAll()
        selectedURL = nil
        results = nil
        showResults = false
    }

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.prompt = "Convert"
        panel.begin { response in
            guard response == .OK else { return }
            Task { @MainActor in
                self.add(urls: panel.urls)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    private func collect() {
        let urls = FileCollector.collect(roots, includeSubfolders: settings.includeSubfolders)
        let known = Dictionary(uniqueKeysWithValues: entries.map { ($0.url, $0) })
        entries = urls.map { url in
            var entry = known[url] ?? FileEntry(url: url, plan: nil, sourceOverride: nil)
            entry.sourceOverride = known[url]?.sourceOverride
            return entry
        }
        if let selected = selectedURL, entries.contains(where: { $0.url == selected }) == false {
            selectedURL = nil
        }
        reanalyzeAll()
    }

    func toggleSubfolders() {
        settings.includeSubfolders.toggle()
    }

    /// Remove one file from the list (and its per-file override).
    func remove(_ entry: FileEntry) {
        roots.removeAll { $0 == entry.url }
        entries.removeAll { $0.url == entry.url }
        overrides.removeValue(forKey: entry.url)
        if selectedURL == entry.url {
            selectedURL = nil
            preview = nil
        }
    }

    /// Cycle the sort state for a column header click.
    func toggleSort(on column: SortColumn) {
        if sortColumn == column {
            sortOrder = sortOrder == .ascending ? .descending : .ascending
        } else {
            sortColumn = column
            sortOrder = .ascending
        }
    }

    /// Sort key matching the Encoding column text.
    private func encodingLabel(for entry: FileEntry) -> String {
        if let source = entry.sourceOverride { return source.displayName + " 􀉩" }
        if let detection = entry.plan?.detection { return detection.label }
        return "—"
    }

    /// Sort key matching the Target column text.
    private func targetLabel(for entry: FileEntry) -> String {
        guard let plan = entry.plan,
              plan.status == .ready || plan.status == .noChangeNeeded
        else { return "—" }
        return settings.target.displayName
    }

    // MARK: - Analysis

    private func reanalyzeAll() {
        analysisTask?.cancel()
        let urls = entries.map(\.url)
        guard !urls.isEmpty else {
            isAnalyzing = false
            return
        }
        let settings = self.settings
        let overrides = self.overrides
        isAnalyzing = true
        analysisTask = Task {
            let plans = await Task.detached(priority: .userInitiated) {
                urls.map { url in
                    ConversionEngine.analyze(url, settings: settings, override: overrides[url])
                }
            }.value
            guard !Task.isCancelled else { return }
            Task { @MainActor in
                applyPlans(plans)
                isAnalyzing = false
                reloadPreviewIfNeeded()
            }
        }
    }

    private func applyPlans(_ plans: [FilePlan]) {
        let known = Dictionary(uniqueKeysWithValues: entries.map { ($0.url, $0) })
        entries = plans.compactMap { plan in
            var entry = known[plan.url] ?? FileEntry(url: plan.url, plan: nil, sourceOverride: nil)
            entry.plan = plan
            return entry
        }.sorted { lhs, rhs in
            lhs.url.path.localizedStandardCompare(rhs.url.path) == .orderedAscending
        }
    }

    /// Change how one file is read: `nil` means "detect again".
    func setSourceOverride(_ encoding: TextEncoding?, for url: URL) {
        overrides[url] = encoding
        guard entries.contains(where: { $0.url == url }) else { return }
        let settings = self.settings
        Task {
            let plan = await Task.detached(priority: .userInitiated) {
                ConversionEngine.analyze(url, settings: settings, override: encoding)
            }.value
            guard !Task.isCancelled else { return }
            Task { @MainActor in
                if let i = entries.firstIndex(where: { $0.url == url }) {
                    entries[i].plan = plan
                    entries[i].sourceOverride = encoding
                }
                reloadPreviewIfNeeded()
            }
        }
    }

    func statusText(for entry: FileEntry) -> String {
        guard let plan = entry.plan else { return "Reading…" }
        switch plan.status {
        case .ready: return "Ready"
        case .noChangeNeeded: return "No change needed"
        case .skippedBinary: return "Binary file - will be skipped"
        case .skippedEmpty: return "Empty file"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    // MARK: - Conversion

    var readyFiles: [FileEntry] {
        entries.filter { $0.plan?.status == .ready }
    }

    var canConvert: Bool {
        !readyFiles.isEmpty && !isConverting
    }

    func requestConversion() {
        guard canConvert else { return }
        if settings.output == .replace {
            showReplaceConfirmation = true
        } else {
            runConversion()
        }
    }

    func confirmConversion() {
        showReplaceConfirmation = false
        runConversion()
    }

    private func runConversion() {
        let entries = readyFiles
        let settings = self.settings
        isConverting = true
        results = nil
        showResults = false
        conversionTask = Task {
            var written: [WrittenFile] = []
            var unchanged: [URL] = []
            var failed: [ConversionFailure] = []
            var skipped = 0

            for entry in entries where !Task.isCancelled {
                let plan = entry.plan!
                guard plan.status == .ready else {
                    skipped += 1
                    continue
                }
                let outcome = ConversionEngine.apply(plan, settings: settings)
                switch outcome {
                case .written(let file): written.append(file)
                case .unchanged: unchanged.append(plan.url)
                case .failed(let message): failed.append(ConversionFailure(url: plan.url, message: message))
                }
            }

            guard !Task.isCancelled else {
                Task { @MainActor in isConverting = false }
                return
            }
            Task { @MainActor in
                self.results = BatchResult(written: written, unchanged: unchanged, failed: failed, skipped: skipped)
                self.isConverting = false
                self.showResults = true
                self.reanalyzeAll()
            }
        }
    }

    func cancelConversion() {
        conversionTask?.cancel()
        conversionTask = nil
        isConverting = false
    }

    func showInFinder() {
        guard let results else { return }
        let urls = results.written.map(\.converted) + results.unchanged
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Preview

    func reloadPreviewIfNeeded() {
        guard let selected = selectedURL else { return }
        if preview?.url == selected,
           preview?.settings.convertsDifferently(than: settings) == false {
            return
        }
        loadPreview(for: selected)
    }

    func loadPreview(for url: URL) {
        previewTask?.cancel()
        previewTask = Task {
            let settings = self.settings
            let showMarkers = self.showLineEndingMarkers
            let preview = await Task.detached(priority: .userInitiated) {
                PreviewBuilder.build(for: url, settings: settings, showLineEndingMarkers: showMarkers)
            }.value
            guard !Task.isCancelled else { return }
            Task { @MainActor in
                self.preview = preview
            }
        }
    }
}

/// Information shown in the preview pane for one file.
struct PreviewData: Equatable {
    var url: URL
    var settings: ConversionSettings
    var originalText: String
    var convertedText: String
    var replacedPositions: Set<Int>
    var truncated: Bool
    var message: String?
}

enum PreviewBuilder {
    static func build(for url: URL, settings: ConversionSettings, showLineEndingMarkers: Bool) -> PreviewData {
        let plan: FilePlan?
        // The preview is built off the main actor; read the file again so it reflects the current disk state.
        let data: Data?
        do {
            let handle = try FileHandle(forReadingFrom: url)
            data = try handle.read(upToCount: previewLimit + 1)
            try handle.close()
        } catch {
            return PreviewData(url: url, settings: settings, originalText: "", convertedText: "", replacedPositions: [], truncated: false, message: "The file could not be read.")
        }
        guard let data, !data.isEmpty else {
            return PreviewData(url: url, settings: settings, originalText: "", convertedText: "", replacedPositions: [], truncated: false, message: "Empty file")
        }
        let truncated = data.count > previewLimit
        let previewBytes = truncated ? Array(data.prefix(previewLimit)) : Array(data)

        plan = ConversionEngine.analyze(Data(previewBytes), url: url, settings: settings)

        guard let plan, let source = plan.source else {
            let message: String
            if BinaryDetector.classify(Data(previewBytes)) == .binary {
                message = "Binary file - will be skipped"
            } else if EncodingDetector.hasUTF32ByteOrderMark(in: Data(previewBytes)) {
                message = "UTF-32 files are not supported"
            } else {
                message = "The encoding could not be worked out. Choose one under Source."
            }
            return PreviewData(url: url, settings: settings, originalText: "", convertedText: "", replacedPositions: [], truncated: truncated, message: message)
        }

        let originalText: String
        do {
            originalText = try decodePrefix(previewBytes, source: source)
        } catch {
            return PreviewData(url: url, settings: settings, originalText: "", convertedText: "", replacedPositions: [], truncated: truncated, message: "The file could not be decoded as \(source.displayName).")
        }

        guard let result = TextConverter.convert(originalText, input: Data(previewBytes), target: settings.target, lineEndings: settings.lineEndings) else {
            return PreviewData(url: url, settings: settings, originalText: originalText, convertedText: originalText, replacedPositions: [], truncated: truncated, message: "Not valid \(source.displayName). Choose another source encoding.")
        }

        let convertedText = lineEndingMarkersApplied(result.convertedText, show: showLineEndingMarkers)
        let originalShown = lineEndingMarkersApplied(originalText, show: showLineEndingMarkers)
        return PreviewData(
            url: url,
            settings: settings,
            originalText: originalShown,
            convertedText: convertedText,
            replacedPositions: Set(result.replacedPositions),
            truncated: truncated,
            message: nil
        )
    }

    private static func decodePrefix(_ bytes: [UInt8], source: TextEncoding) throws -> String {
        guard let decoded = source.decode(Data(bytes)) else {
            // A multi-byte encoding cut off mid-character at the preview limit; trim a few bytes and retry.
            var trimmed = bytes
            while !trimmed.isEmpty {
                trimmed.removeLast()
                if let decoded = source.decode(Data(trimmed)) { return decoded.text }
            }
            throw ConversionError.cannotDecode
        }
        return decoded.text
    }

    private static func lineEndingMarkersApplied(_ text: String, show: Bool) -> String {
        guard show else { return text }
        var out = ""
        out.reserveCapacity(text.count * 2)
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            if ch == "\r", text.index(after: index) < text.endIndex, text[text.index(after: index)] == "\n" {
                out += "␍␊"
                index = text.index(after: index)
            } else if ch == "\n" {
                out += "␊"
            } else if ch == "\r" {
                out += "␍"
            } else {
                out.append(ch)
            }
            index = text.index(after: index)
        }
        return out
    }
}

private enum ConversionError: Error {
    case cannotDecode
}
