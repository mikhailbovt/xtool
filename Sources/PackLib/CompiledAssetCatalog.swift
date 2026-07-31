import Foundation
import XUtils

/// Validates and packages the flat output produced by `actool --compile`.
///
/// A compiled catalog is more than `Assets.car`: depending on the deployment
/// target, `actool` also emits thinned app icon PNGs that must live beside the
/// catalog at the root of the application bundle.
enum CompiledAssetCatalog {
    private static let catalogFilename = "Assets.car"
    private static let pngSignature = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])

    static func copyOutput(from sourceDirectory: URL, to destinationDirectory: URL) throws {
        let entries = try validatedEntries(in: sourceDirectory)
        let fileManager = FileManager.default

        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        let destinations = entries.map {
            destinationDirectory.appendingPathComponent($0.lastPathComponent, isDirectory: false)
        }
        for destination in destinations where fileManager.fileExists(atPath: destination.path) {
            throw StringError(
                "Compiled asset output would overwrite an existing app bundle item: "
                    + "\(destination.lastPathComponent)"
            )
        }

        var copiedDestinations: [URL] = []
        do {
            for (source, destination) in zip(entries, destinations) {
                try fileManager.copyItem(at: source, to: destination)
                copiedDestinations.append(destination)
            }
        } catch {
            for destination in copiedDestinations {
                try? fileManager.removeItem(at: destination)
            }
            throw error
        }
    }

    static func validatedEntries(in sourceDirectory: URL) throws -> [URL] {
        let fileManager = FileManager.default
        let directoryValues = try sourceDirectory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard directoryValues.isDirectory == true, directoryValues.isSymbolicLink != true else {
            throw StringError(
                "compiledAssetsDirectoryPath must point to a real directory, not a file or symbolic link: "
                    + "\(sourceDirectory.path)"
            )
        }

        let entries = try fileManager.contentsOfDirectory(
            at: sourceDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ).sorted { $0.lastPathComponent < $1.lastPathComponent }

        var foundCatalog = false
        for entry in entries {
            let values = try entry.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw StringError(
                    "Compiled asset output may contain only regular files; found '\(entry.lastPathComponent)'."
                )
            }

            let isCatalog = entry.lastPathComponent == catalogFilename
            let isPNG = entry.pathExtension.lowercased() == "png"
            guard isCatalog || isPNG else {
                throw StringError(
                    "Unexpected file in compiled asset output: '\(entry.lastPathComponent)'. "
                        + "Use a clean actool output directory containing only Assets.car and generated PNGs."
                )
            }
            guard let fileSize = values.fileSize, fileSize > 0 else {
                throw StringError("Compiled asset output file is empty: '\(entry.lastPathComponent)'.")
            }

            if isCatalog {
                foundCatalog = true
            } else {
                let handle = try FileHandle(forReadingFrom: entry)
                defer { try? handle.close() }
                let signature = try handle.read(upToCount: pngSignature.count) ?? Data()
                guard signature == pngSignature else {
                    throw StringError(
                        "Generated app icon is not a valid PNG file: '\(entry.lastPathComponent)'."
                    )
                }
            }
        }

        guard foundCatalog else {
            throw StringError(
                "compiledAssetsDirectoryPath does not contain a non-empty Assets.car: \(sourceDirectory.path)"
            )
        }
        return entries
    }
}
