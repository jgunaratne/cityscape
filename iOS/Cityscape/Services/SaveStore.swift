import Combine
import Foundation

private final class SaveStoreEntryBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]

    func all() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func replace(_ next: [String: String]) {
        lock.lock()
        storage = next
        lock.unlock()
    }

    func get(_ key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    @discardableResult
    func set(_ key: String, _ value: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if storage[key] == value { return false }
        storage[key] = value
        return true
    }

    @discardableResult
    func remove(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.removeValue(forKey: key) != nil
    }
}

/// Mirrors Cityscape's `localStorage` keys into `Application Support/Cityscape/Saves`
/// so player cities, regions, and preferences survive WebKit data eviction or
/// loopback port changes, and supports exporting/importing portable backups.
@MainActor
final class SaveStore: ObservableObject, KeyValueStorage {
    /// Keys mirrored to disk and included in user-exported `.json` backups.
    nonisolated static let exportableKeys: Set<String> = [
        "cityscape.city.v1",
        "cityscape.regions.v1",
        "cityscape.prefs.v1",
    ]

    /// Private per-device keys mirrored locally so server approval and Autopilot
    /// recovery survive restarts, but NEVER included in exported backups.
    nonisolated static let privateKeys: Set<String> = [
        "cityscape.browser.v1",
        "cityscape.away.v1",
    ]

    nonisolated static var mirroredKeys: Set<String> {
        exportableKeys.union(privateKeys)
    }

    enum SaveError: LocalizedError {
        case nothingToExport
        case invalidBackup
        case unsupportedFormat

        var errorDescription: String? {
            switch self {
            case .nothingToExport:
                return "There is no saved city to export yet. Save your city first and try again."
            case .invalidBackup:
                return "That file is not a valid Cityscape backup."
            case .unsupportedFormat:
                return "This backup was created with an unsupported format."
            }
        }
    }

    @Published private(set) var lastSavedAt: Date?
    @Published private(set) var activeCityName: String = "Port Azure"
    @Published private(set) var totalBytes: Int = 0

    private let directory: URL
    private let fileURL: URL
    private let privateFileURL: URL
    private let entryBox = SaveStoreEntryBox()
    private var entries: [String: String] {
        get { entryBox.all() }
        set { entryBox.replace(newValue) }
    }
    private var pendingWrite: Task<Void, Never>?

    init(fileManager: FileManager = .default) {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.directory = appSupport.appendingPathComponent("Cityscape/Saves", isDirectory: true)
        self.fileURL = directory.appendingPathComponent("storage.json")
        self.privateFileURL = directory.appendingPathComponent("device-private.json")
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        loadFromDisk()
    }

    var snapshot: [String: String] {
        entries
    }

    var hasSavedCity: Bool {
        entries["cityscape.city.v1"] != nil || entries["cityscape.regions.v1"] != nil
    }

    // MARK: KeyValueStorage

    nonisolated func getItem(_ key: String) -> String? {
        entryBox.get(key)
    }

    nonisolated func setItem(_ key: String, _ value: String) {
        guard Self.mirroredKeys.contains(key) else { return }
        guard entryBox.set(key, value) else { return }
        Task { @MainActor [weak self] in
            self?.refreshMetadata()
            self?.scheduleWrite()
        }
    }

    nonisolated func removeItem(_ key: String) {
        guard Self.mirroredKeys.contains(key) else { return }
        guard entryBox.remove(key) else { return }
        Task { @MainActor [weak self] in
            self?.refreshMetadata()
            self?.scheduleWrite()
        }
    }

    func set(key: String, value: String) {
        guard Self.mirroredKeys.contains(key) else { return }
        guard entryBox.set(key, value) else { return }
        refreshMetadata()
        scheduleWrite()
    }

    func remove(key: String) {
        guard Self.mirroredKeys.contains(key) else { return }
        guard entryBox.remove(key) else { return }
        refreshMetadata()
        scheduleWrite()
    }

    func merge(snapshot incoming: [String: String]) {
        var changed = false
        for (key, value) in incoming where Self.mirroredKeys.contains(key) {
            if entries[key] != value {
                entries[key] = value
                changed = true
            }
        }
        if changed {
            refreshMetadata()
            flushNow()
        }
    }

    func flushNow() {
        pendingWrite?.cancel()
        pendingWrite = nil
        writeToDisk()
    }

    func makeBackupDocument() throws -> (document: CityBackupDocument, suggestedFilename: String) {
        let exportable = entries.filter { Self.exportableKeys.contains($0.key) }
        guard !exportable.isEmpty,
              exportable["cityscape.city.v1"] != nil || exportable["cityscape.regions.v1"] != nil else {
            throw SaveError.nothingToExport
        }
        let formatter = ISO8601DateFormatter()
        let payload = CityBackupPayload(
            format: CityBackupPayload.currentFormat,
            exportedAt: formatter.string(from: Date()),
            cityName: activeCityName,
            entries: exportable
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(payload)

        let slug = activeCityName
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let base = slug.isEmpty ? "cityscape" : slug
        return (CityBackupDocument(data: data), "\(base)-\(dayFormatter.string(from: Date())).cityscape.json")
    }

    /// Validates and applies an imported backup to the store. Returns the new
    /// exportable entries so the web view can overwrite `localStorage` and reload.
    func importBackup(data: Data) throws -> [String: String] {
        let decoder = JSONDecoder()
        guard let payload = try? decoder.decode(CityBackupPayload.self, from: data) else {
            throw SaveError.invalidBackup
        }
        guard payload.format == CityBackupPayload.currentFormat else {
            throw SaveError.unsupportedFormat
        }
        let filtered = payload.entries.filter { Self.exportableKeys.contains($0.key) }
        guard filtered["cityscape.city.v1"] != nil || filtered["cityscape.regions.v1"] != nil else {
            throw SaveError.invalidBackup
        }
        // Sanity-check that each stored value is valid JSON.
        for value in filtered.values {
            guard let raw = value.data(using: .utf8),
                  (try? JSONSerialization.jsonObject(with: raw)) != nil else {
                throw SaveError.invalidBackup
            }
        }
        for key in Self.exportableKeys {
            if let value = filtered[key] {
                entries[key] = value
            } else {
                entries.removeValue(forKey: key)
            }
        }
        // Clear any stale Autopilot token when restoring a different solo save.
        entries.removeValue(forKey: "cityscape.away.v1")
        refreshMetadata()
        flushNow()
        return filtered
    }

    func updateCityName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != activeCityName {
            activeCityName = trimmed
        }
    }

    /// JSON string literal encoding the current mirrored snapshot for `atDocumentStart` hydration.
    func hydrationJSON() -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: entries, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    private func scheduleWrite() {
        pendingWrite?.cancel()
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.writeToDisk()
        }
    }

    private func loadFromDisk() {
        var loaded: [String: String] = [:]
        for url in [fileURL, privateFileURL] {
            if let data = try? Data(contentsOf: url),
               let dict = try? JSONDecoder().decode([String: String].self, from: data) {
                for (k, v) in dict where Self.mirroredKeys.contains(k) {
                    loaded[k] = v
                }
            }
        }
        entries = loaded
        if let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
           let modified = attrs[.modificationDate] as? Date {
            lastSavedAt = modified
        }
        refreshMetadata()
    }

    private func writeToDisk() {
        let publicEntries = entries.filter { Self.exportableKeys.contains($0.key) }
        let privateEntries = entries.filter { Self.privateKeys.contains($0.key) }
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(publicEntries) {
            try? data.write(to: fileURL, options: .atomic)
            lastSavedAt = Date()
        }
        if let data = try? encoder.encode(privateEntries) {
            try? data.write(to: privateFileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var resourceURL = privateFileURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? resourceURL.setResourceValues(values)
        }
    }

    private func refreshMetadata() {
        totalBytes = entries
            .filter { Self.exportableKeys.contains($0.key) }
            .values
            .reduce(0) { $0 + $1.utf8.count }
        if let rawCity = entries["cityscape.city.v1"],
           let data = rawCity.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let name = obj["name"] as? String,
           !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            activeCityName = name
        }
    }
}
