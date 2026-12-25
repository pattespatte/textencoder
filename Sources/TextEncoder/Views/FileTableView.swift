import SwiftUI
import TextEncoderCore

/// The list of dropped files with encoding, target, status and per-file options.
struct FileTableView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(state.sortedEntries) { entry in
                        FileRow(entry: entry, isSelected: state.selectedURL == entry.url)
                            .contextMenu {
                                contextMenu(for: entry)
                            }
                    }
                }
            }
        }
        .frame(minWidth: 480)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button("File\(sortIndicator(for: .file))") { state.toggleSort(on: .file) }
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Encoding\(sortIndicator(for: .encoding))") { state.toggleSort(on: .encoding) }
                .frame(width: 110, alignment: .leading)
            Button("Target\(sortIndicator(for: .target))") { state.toggleSort(on: .target) }
                .frame(width: 90, alignment: .leading)
            Button("Status\(sortIndicator(for: .status))") { state.toggleSort(on: .status) }
                .frame(width: 150, alignment: .leading)
            Button("Size\(sortIndicator(for: .size))") { state.toggleSort(on: .size) }
                .frame(width: 56, alignment: .trailing)
        }
        .font(.headline)
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func sortIndicator(for column: SortColumn) -> String {
        guard state.sortColumn == column else { return "" }
        return state.sortOrder == .ascending ? " ▲" : " ▼"
    }

    @ViewBuilder
    private func contextMenu(for entry: FileEntry) -> some View {
        Button("Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([entry.url])
        }
        if let plan = entry.plan, plan.status == .ready || plan.status == .noChangeNeeded {
            Button("Preview") {
                state.selectedURL = entry.url
            }
        }
        Divider()
        sourceOverrideMenu(for: entry)
        Divider()
        Button("Remove from List", role: .destructive) {
            state.remove(entry)
        }
    }

    @ViewBuilder
    private func sourceOverrideMenu(for entry: FileEntry) -> some View {
        Menu("Decode as") {
            ForEach(TextEncoding.allCases, id: \.self) { encoding in
                Button {
                    state.setSourceOverride(encoding, for: entry.url)
                } label: {
                    if encoding == entry.sourceOverride {
                        Label(encoding.displayName, systemImage: "checkmark")
                    } else {
                        Text(encoding.displayName)
                    }
                }
            }
            Divider()
            if entry.sourceOverride != nil {
                Button("Detect automatically") {
                    state.setSourceOverride(nil, for: entry.url)
                }
            }
        }
    }
}

/// One row: name, detected encoding with confidence, target encoding and status.
struct FileRow: View {
    @Environment(AppState.self) private var state
    let entry: FileEntry
    let isSelected: Bool

    var body: some View {
        let plan = entry.plan
        HStack(spacing: 10) {
            Text(entry.url.lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(entry.url.path)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Text(detectionLabel)
                    .foregroundStyle(.secondary)
                if let confidence = plan?.detection?.confidence {
                    Text("\(Int(confidence * 100))%")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(confidenceColor(confidence))
                        .help("How sure the detection is")
                }
            }
            .frame(width: 110, alignment: .leading)

            Text(targetLabel)
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .leading)

            Text(statusText)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(statusHelp)
                .foregroundStyle(statusColor)
                .frame(width: 150, alignment: .leading)

            Text(ByteCountFormatter.string(fromByteCount: Int64(plan?.size ?? 0), countStyle: .file))
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color.accentColor.opacity(0.15) : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectedURL = entry.url
        }
    }

    private var detectionLabel: String {
        if let source = entry.sourceOverride {
            return source.displayName + " 􀉩"
        }
        if let detection = entry.plan?.detection {
            return detection.label
        }
        return "—"
    }

    private var targetLabel: String {
        guard let plan = entry.plan, plan.status == .ready || plan.status == .noChangeNeeded else { return "—" }
        return state.settings.target.displayName
    }

    private var statusText: String {
        state.statusText(for: entry)
    }

    private var statusHelp: String {
        guard let plan = entry.plan else { return "" }
        var lines = [statusText]
        for warning in plan.warnings {
            switch warning {
            case .replacedCharacters(let count, let samples):
                lines.append("\(count) character\(count == 1 ? "" : "s") (\(samples.joined(separator: " "))) cannot be written in the target encoding and will become “?”.")
            case .uncertainEncoding(let message):
                lines.append(message)
            case .jsonNotUnicode:
                lines.append("JSON files must be Unicode; the chosen target would make this file invalid.")
            }
        }
        return lines.joined(separator: "\n")
    }

    private var statusColor: Color {
        guard let plan = entry.plan else { return .secondary }
        switch plan.status {
        case .ready: return .green
        case .noChangeNeeded, .skippedBinary, .skippedEmpty: return .secondary
        case .failed: return .red
        }
    }

    private func confidenceColor(_ value: Double) -> Color {
        switch value {
        case ..<0.6: return .red
        case ..<0.85: return .orange
        default: return .green
        }
    }
}
