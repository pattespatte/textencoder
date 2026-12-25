import SwiftUI
import TextEncoderCore

/// The preview pane: the selected file's original and converted text side by side.
struct PreviewView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
        }
        .frame(minWidth: 420)
        .onChange(of: state.selectedURL) { _, newValue in
            if let newValue {
                state.loadPreview(for: newValue)
            } else {
                state.preview = nil
            }
        }
        .onChange(of: state.showLineEndingMarkers) { _, _ in
            state.reloadPreviewIfNeeded()
        }
        .onChange(of: state.settings) { _, _ in
            state.reloadPreviewIfNeeded()
        }
    }

    private var header: some View {
        HStack {
            Text("Original — \(sourceLabel)")
                .font(.headline)
            Spacer()
            Text("Converted — \(targetLabel)")
                .font(.headline)
            if let preview = state.preview, preview.truncated {
                Text("(first part shown)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var content: some View {
        if let url = state.selectedURL {
            let entry = state.entries.first { $0.url == url }
            if let preview = state.preview, preview.url == url, preview.message == nil {
                HStack(spacing: 0) {
                    pane(text: preview.originalText, replaced: [], label: sourceLabel)
                    Divider()
                    pane(
                        text: preview.convertedText,
                        replaced: preview.replacedPositions,
                        label: targetLabel,
                        replacedCount: preview.replacedPositions.count
                    )
                }
            } else if let preview = state.preview, preview.url == url {
                Text(preview.message ?? "The file could not be previewed.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(.secondary)
            } else if entry != nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Select a file to preview it")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("Select a file to preview it")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(.secondary)
        }
    }

    private var sourceLabel: String {
        guard let url = state.selectedURL, let entry = state.entries.first(where: { $0.url == url }) else {
            return "Detected"
        }
        if let encoding = entry.sourceOverride {
            return encoding.displayName
        }
        if let detection = entry.plan?.detection {
            return detection.label
        }
        return "Detected"
    }

    private var targetLabel: String {
        state.preview?.message ?? state.settings.target.displayName
    }

    /// One side of the preview.
    private func pane(text: String, replaced: Set<Int>, label: String, replacedCount: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let count = replacedCount, count > 0 {
                    Text("\(count) character\(count == 1 ? "" : "s") become “?”")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .help("These characters cannot be written in the target encoding.")
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            ScrollView {
                Text(attributed(text, replaced: replaced))
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
        }
    }

    /// Builds the text with lost characters highlighted.
    private func attributed(_ text: String, replaced: Set<Int>) -> AttributedString {
        var result = AttributedString()
        for (index, character) in text.enumerated() {
            var piece = AttributedString(String(character))
            if replaced.contains(index) {
                piece.backgroundColor = Color.red.opacity(0.3)
                piece.foregroundColor = Color.red
            }
            result += piece
        }
        return result
    }
}

private let previewLimit = 256 * 1024
