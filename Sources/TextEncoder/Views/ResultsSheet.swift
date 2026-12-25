import SwiftUI
import TextEncoderCore

/// Shown after a conversion run: what was converted, what stayed untouched and what failed.
struct ResultsSheet: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Conversion complete")
                .font(.title2)
                .fontWeight(.semibold)

            let results = state.results
            let converted = results?.convertedCount ?? 0
            let failed = results?.failed.count ?? 0
            let skipped = results?.skipped ?? 0

            HStack(spacing: 24) {
                stat("\(converted) converted", color: .green)
                stat("\(failed) failed", color: failed > 0 ? .red : .secondary)
                stat("\(skipped) skipped", color: .secondary)
            }

            if let failed = results?.failed, !failed.isEmpty {
                Divider()
                Text("Failed files")
                    .font(.headline)
                List(failed, id: \.url) { failure in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(failure.url.lastPathComponent)
                            .font(.body)
                            .help(failure.url.path)
                        Text(failure.message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 120)
            }

            HStack {
                Spacer()
                if let results, !results.written.isEmpty {
                    Button("Show in Finder") {
                        state.showInFinder()
                    }
                    .keyboardShortcut(.defaultAction)
                }
                Button("Done") {
                    state.showResults = false
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 300)
    }

    @ViewBuilder
    private func stat(_ text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(color)
        }
    }
}
