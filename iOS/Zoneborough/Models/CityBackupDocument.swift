import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Portable backup of a player's Cityscape saves and preferences.
/// Intentionally excludes `cityscape.browser.v1` and `cityscape.away.v1`
/// so private device approval credentials and Autopilot recovery tokens
/// are never shared or exported.
struct CityBackupPayload: Codable {
    static let currentFormat = "cityscape.ipad.backup.v1"

    let format: String
    let exportedAt: String
    let cityName: String?
    let entries: [String: String]
}

struct CityBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    static var writableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
