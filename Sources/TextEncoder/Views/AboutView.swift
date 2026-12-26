import AppKit
import SwiftUI

/// The app's About window: icon, name, version and a link to the source repository.
struct AboutView: View {
    private static let sourceURL = URL(string: "https://github.com/pattespatte/textencoder")!

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .padding(.bottom, 4)

            Text(appName)
                .font(.title2.bold())

            if let versionDescription {
                Text(versionDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 4) {
                Text("Source:")
                    .foregroundStyle(.secondary)
                Link(Self.sourceURL.absoluteString, destination: Self.sourceURL)
            }
            .font(.callout)
        }
        .padding(28)
        .fixedSize()
    }

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "TextEncoder"
    }

    /// "Version 1.0.1 (2)", like the standard About panel shows it; nil when the bundle has no version.
    private var versionDescription: String? {
        guard let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return nil
        }
        guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
            return "Version \(short)"
        }
        return "Version \(short) (\(build))"
    }
}
