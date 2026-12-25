import Foundation

/// Turns what was dropped (files, folders or a mix) into one flat list of files.
public enum FileCollector {
    private static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]

    /// The files in and below `urls`, sorted by path, each listed once. Hidden items, packages and symbolic links inside the folders are left out; an item dropped by itself is always taken.
public static func collect(_ urls: [URL], includeSubfolders: Bool) -> [URL] {
    var seen = Set<String>()
    var files = [URL]()
    for url in urls {
        for file in expand(url, includeSubfolders: includeSubfolders) {
            let key = file.resolvingSymlinksInPath().path
            guard seen.insert(key).inserted else { continue }
            files.append(file)
        }
    }
    return files.sorted {
        $0.resolvingSymlinksInPath().path.localizedStandardCompare($1.resolvingSymlinksInPath().path) == .orderedAscending
    }
}

    /// What one dropped item stands for.
    static func expand(_ url: URL, includeSubfolders: Bool) -> [URL] {
        let fileManager = FileManager.default
        let url = pathURL(for: url)
        guard let values = try? url.resourceValues(forKeys: keys) else { return [] }

        // A symbolic link can lead anywhere, and replacing it would break it.
        guard values.isSymbolicLink != true else { return [] }
        guard values.isDirectory == true else { return [url] }
        // A package such as an app or a bundle is one object; its insides are not for converting.
        guard values.isPackage != true else { return [] }

        guard includeSubfolders else {
            let children = (try? fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: [])) ?? []
            return children.filter(isListedFile)
        }

        guard let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) else {
            return []
        }
        var files = [URL]()
        for case let child as URL in enumerator {
            let childURL = pathURL(for: child)
            if childURL.lastPathComponent.hasPrefix(".") {
                if (try? childURL.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            let childValues = try? childURL.resourceValues(forKeys: keys)
            if childValues?.isPackage == true {
                // Packages are one object; their contents are not for converting.
                if childValues?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            if isListedFile(childURL) {
                files.append(childURL)
            }
        }
        return files
    }

    /// Whether a file found inside a dropped folder may be listed.
    private static func isListedFile(_ url: URL) -> Bool {
        if url.lastPathComponent.hasPrefix(".") { return false }
        guard let values = try? url.resourceValues(forKeys: keys) else { return false }
        if values.isSymbolicLink == true || values.isDirectory == true { return false }
        return true
    }

    /// The Finder hands out file reference URLs (`/.file/id=…`) for some drops; these are turned into plain path URLs.
    private static func pathURL(for url: URL) -> URL {
        guard url.isFileURL, url.path.hasPrefix("/.file/") else { return url }
        return (url as NSURL).filePathURL ?? url
    }
}
