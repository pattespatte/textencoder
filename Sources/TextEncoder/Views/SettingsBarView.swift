import SwiftUI
import TextEncoderCore

/// Conversion settings shown under the toolbar: source, target, line endings and output mode.
struct SettingsBarView: View {
    @Environment(AppState.self) private var state
    @Bindable private var bindableState: AppState

    init() {
        _bindableState = Bindable(wrappedValue: AppState.shared)
    }

    var body: some View {
        @Bindable var state = bindableState
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Picker("Source", selection: $state.settings.source) {
                    Text("Detect automatically").tag(SourceChoice.auto)
                    Divider()
                    ForEach(TextEncoding.allCases, id: \.self) { encoding in
                        Text(encoding.displayName).tag(SourceChoice.fixed(encoding))
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 150)
                .help("The encoding the files are read with. Detect automatically works out each file’s encoding on its own.")

                Picker("Target", selection: $state.settings.target) {
                    ForEach(TextEncoding.allCases, id: \.self) { encoding in
                        Text(encoding.displayName).tag(encoding)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 130)
                .help("The encoding the files are converted to.")

                Picker("Line endings", selection: $state.settings.lineEndings) {
                    ForEach(LineEnding.allCases, id: \.self) { ending in
                        Text(ending.displayName).tag(ending)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 130)
            }

            HStack(spacing: 14) {
                Picker("Output", selection: $state.settings.output) {
                    Text(OutputMode.replaceWithBackup.displayName).tag(OutputMode.replaceWithBackup)
                    Text(OutputMode.replace.displayName).tag(OutputMode.replace)
                    Text(OutputMode.saveCopy.displayName).tag(OutputMode.saveCopy)
                }
                .pickerStyle(.menu)
                .frame(width: 150)

                if state.settings.output == .replaceWithBackup {
                    Picker("Backups", selection: $state.settings.backupNaming) {
                        ForEach(BackupNaming.allCases, id: \.self) { naming in
                            Text(naming.displayName).tag(naming)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                    .help("Backup files sit beside the originals. A name already taken gets “ 2”, “ 3” and so on.")
                }

                Toggle("Include subfolders", isOn: $state.settings.includeSubfolders)
                    .help("When a folder is dropped, its subfolders are searched recursively.")

                Toggle("Keep modification date", isOn: $state.settings.keepModifiedDate)
                    .help("Converted files keep the original file’s modification date.")

                Toggle("Show line endings", isOn: $state.showLineEndingMarkers)
                    .help("Shows line breaks as visible markers (␍␊, ␊, ␍) in the preview pane.")
            }
        }
    }
}
