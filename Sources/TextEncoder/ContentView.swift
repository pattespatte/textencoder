import SwiftUI
import TextEncoderCore

/// The main window: settings on top, file list and preview below.
struct ContentView: View {
    @Environment(AppState.self) private var state
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
            SettingsBarView()
                .padding(10)
            Divider()
            Group {
                if state.entries.isEmpty {
                    DropZoneView(isTargeted: isDropTargeted)
                } else {
                    HStack(spacing: 0) {
                        FileTableView()
                        Divider()
                        PreviewView()
                    }
                }
            }
            .frame(maxHeight: .infinity)
            Divider()
            bottomBar
        }
        .background(
            // Accept drops anywhere in the window.
            RoundedRectangle(cornerRadius: 8)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : .clear)
        )
        .dropDestination(for: URL.self) { urls, _ in
            state.add(urls: urls)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .sheet(isPresented: $state.showResults) {
            ResultsSheet()
                .environment(state)
        }
        .confirmationDialog(
            "Replace \(state.readyFiles.count) original files without backups?",
            isPresented: $state.showReplaceConfirmation,
            titleVisibility: .visible
        ) {
            Button("Replace without backups", role: .destructive) {
                state.confirmConversion()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The original files will be gone. There is no way to undo this.")
        }
    }

    private var bottomBar: some View {
        HStack {
            if state.isAnalyzing {
                ProgressView()
                    .controlSize(.small)
                Text("Reading files…")
                    .foregroundStyle(.secondary)
            }
            if state.isConverting {
                ProgressView()
                    .controlSize(.small)
                Text("Converting…")
                    .foregroundStyle(.secondary)
                Button("Stop") {
                    state.cancelConversion()
                }
            }
            Spacer()
            if !state.entries.isEmpty {
                let ready = state.readyFiles.count
                let total = state.entries.count
                Text("\(total) file\(total == 1 ? "" : "s"), \(ready) to convert")
                    .foregroundStyle(.secondary)
                Button("Clear") {
                    state.clear()
                }
            }
            Button("Convert\(state.readyFiles.isEmpty ? "" : " \(state.readyFiles.count) Files")") {
                state.requestConversion()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!state.canConvert)
        }
        .padding(10)
    }
}

/// The empty state, inviting a drag and drop.
struct DropZoneView: View {
    var isTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.hierarchical)
            Text("Drop text files or folders here")
                .font(.title2)
            Text("Or choose Open Files… from the File menu.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.4),
                    style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                )
                .padding(24)
        )
    }
}
