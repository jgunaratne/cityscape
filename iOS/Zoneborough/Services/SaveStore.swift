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
/// loopback port changes, maintains rolling recovery checkpoints, and supports
/// exporting/importing portable backups.
@MainActor
final class SaveStore: ObservableObject, KeyValueStorage {
    /// Keys mirrored to disk and included in user-exported `.json` backups.
    nonisolated static let exportableKeys: Set<String> = [
        "cityscape.city.v1",
        "cityscape.regions.v1",
        "cityscape.prefs.v1",
    ]

    /// Private per-device keys mirrored locally so server approval and Autopilot
    /// recovery survive restarts, but NEVER included in exported backups or recovery snapshots.
    nonisolated static let privateKeys: Set<String> = [
        "cityscape.browser.v1",
        "cityscape.away.v1",
    ]

    nonisolated static var mirroredKeys: Set<String> {
        exportableKeys.union(privateKeys)
    }

    enum SaveError: LocalizedError, Equatable {
        case nothingToExport
        case invalidBackup
        case unsupportedFormat
        case recoveryUnavailable
        case recoveryWriteFailed(String)

        var errorDescription: String? {
            switch self {
            case .nothingToExport:
                return "There’s no city to export yet. Save your city, then try again."
            case .invalidBackup:
                return "That file isn’t a Zoneborough backup."
            case .unsupportedFormat:
                return "This backup is from a version we can’t open."
            case .recoveryUnavailable:
                return "That earlier save can’t be opened."
            case .recoveryWriteFailed(let reason):
                return "A safety copy couldn’t be saved. \(reason)"
            }
        }
    }

    enum RecoveryReason: String, Codable, Equatable {
        case automatic
        case beforeImport
        case beforeReplacement
        case beforeRestore

        var displayLabel: String {
            switch self {
            case .automatic:
                return "Automatic"
            case .beforeImport:
                return "Before import"
            case .beforeReplacement:
                return "Before new city"
            case .beforeRestore:
                return "Before restore"
            }
        }
    }

    struct RecoveryPoint: Identifiable, Equatable {
        let id: String
        let createdAt: Date
        let cityName: String
        let population: Int
        let month: Int
        let byteCount: Int
        let reason: RecoveryReason
        let isPreRestoreFallback: Bool
    }

    private struct ValidatedExportableState {
        let entries: [String: String]
        let cityName: String
        let population: Int
        let month: Int
        let meaningfulDigest: String
    }

    private struct RecoveryManifestEntry: Codable, Equatable {
        let id: String
        let filename: String
        let createdAt: Date
        let cityName: String
        let population: Int
        let month: Int
        let byteCount: Int
        let reason: RecoveryReason
        let meaningfulDigest: String
        let sequence: UInt64
    }

    private struct RecoveryManifest: Codable {
        var version: Int
        var lastAutomaticCheckpointAt: Date?
        var nextSequence: UInt64
        var rolling: [RecoveryManifestEntry]
        var preRestoreFallback: RecoveryManifestEntry?
    }

    private static let preRestoreFallbackID = "pre-restore-fallback"
    private static let preRestoreFallbackFilename = "pre-restore-fallback.zoneborough.json"
    private static let rollingPrefix = "rolling-"
    private static let rollingSuffix = ".zoneborough.json"

    @Published private(set) var lastSavedAt: Date?
    @Published private(set) var activeCityName: String = "Port Azure"
    @Published private(set) var totalBytes: Int = 0
    @Published private(set) var recoveryPoints: [RecoveryPoint] = []
    @Published private(set) var preRestoreFallback: RecoveryPoint? = nil

    private let fileManager: FileManager
    private let directory: URL
    private let recoveryDirectory: URL
    private let fileURL: URL
    private let privateFileURL: URL
    private let manifestURL: URL
    private let rollingInterval: TimeInterval
    private let maxRecoverySlots: Int
    private let now: () -> Date
    private let entryBox = SaveStoreEntryBox()
    private var entries: [String: String] {
        get { entryBox.all() }
        set { entryBox.replace(newValue) }
    }
    private var persistedPublicEntries: [String: String] = [:]
    private var rollingManifestEntries: [RecoveryManifestEntry] = []
    private var fallbackManifestEntry: RecoveryManifestEntry?
    private var lastAutomaticCheckpointAt: Date?
    private var nextRecoverySequence: UInt64 = 1
    private var pendingWrite: Task<Void, Never>?

    init(
        directory: URL? = nil,
        fileManager: FileManager = .default,
        rollingInterval: TimeInterval = 120,
        maxRecoverySlots: Int = 6,
        now: @escaping () -> Date = Date.init
    ) {
        self.fileManager = fileManager
        let baseDir: URL
        if let directory {
            baseDir = directory
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            baseDir = appSupport.appendingPathComponent("Cityscape/Saves", isDirectory: true)
        }
        self.directory = baseDir
        self.recoveryDirectory = baseDir.appendingPathComponent("Recovery", isDirectory: true)
        self.fileURL = baseDir.appendingPathComponent("storage.json")
        self.privateFileURL = baseDir.appendingPathComponent("device-private.json")
        self.manifestURL = self.recoveryDirectory.appendingPathComponent("manifest.json")
        self.rollingInterval = max(0, rollingInterval)
        self.maxRecoverySlots = max(1, maxRecoverySlots)
        self.now = now

        try? fileManager.createDirectory(at: self.directory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: self.recoveryDirectory, withIntermediateDirectories: true)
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

    @discardableResult
    func flushNow() -> Bool {
        pendingWrite?.cancel()
        pendingWrite = nil
        return writeToDisk(allowAutomaticRotation: true)
    }

    func makeBackupDocument() throws -> (document: CityBackupDocument, suggestedFilename: String) {
        let exportable = entries.filter { Self.exportableKeys.contains($0.key) }
        guard !exportable.isEmpty,
              exportable["cityscape.city.v1"] != nil || exportable["cityscape.regions.v1"] != nil else {
            throw SaveError.nothingToExport
        }
        let payload = makeBackupPayload(from: exportable, cityName: activeCityName, at: now())
        let data = try encodePayload(payload)

        let slug = activeCityName
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let base = slug.isEmpty ? "zoneborough" : slug
        return (CityBackupDocument(data: data), "\(base)-\(dayFormatter.string(from: now())).zoneborough.json")
    }

    /// Forces an immediate recovery checkpoint of the current valid exportable state
    /// before a destructive replacement (such as starting a new city or switching
    /// regions). No-ops cleanly if no save exists; throws if the existing save
    /// is invalid or cannot be written atomically.
    func checkpointNow(reason: RecoveryReason = .beforeReplacement) throws {
        let currentPublic = currentExportableEntries()
        let fallbackPublic = persistedPublicEntries.filter { Self.exportableKeys.contains($0.key) }

        let targetEntries: [String: String]
        if hasAnyCityOrRegion(currentPublic) {
            targetEntries = currentPublic
        } else if hasAnyCityOrRegion(fallbackPublic) {
            targetEntries = fallbackPublic
        } else {
            return
        }

        let validated: ValidatedExportableState
        do {
            validated = try validateAndNormalize(targetEntries, strictPrefs: false)
        } catch {
            throw SaveError.recoveryWriteFailed(error.localizedDescription)
        }

        do {
            try rotateRollingCheckpoint(validated, reason: reason, deduplicateLatest: true)
        } catch let saveError as SaveError {
            throw saveError
        } catch {
            throw SaveError.recoveryWriteFailed(error.localizedDescription)
        }
    }

    /// Validates and applies an imported backup to the store after capturing a
    /// forced checkpoint and pre-restore fallback of the current valid state.
    /// Returns the normalized exportable entries (always containing a non-empty,
    /// `City.load`-validated `cityscape.city.v1` and zero private tokens).
    func importBackup(data: Data) throws -> [String: String] {
        try applyValidatedBackupData(data, checkpointReason: .beforeImport)
    }

    /// Validates and applies a recovery snapshot to the store after saving the
    /// current valid state into the dedicated pre-restore fallback slot.
    /// Returns the normalized exportable entries (always containing a non-empty,
    /// `City.load`-validated `cityscape.city.v1` and zero private tokens).
    func restoreRecoveryBackup(data: Data) throws -> [String: String] {
        try applyValidatedBackupData(data, checkpointReason: .beforeRestore)
    }

    /// Validates and extracts the display city name from a backup payload
    /// without modifying store state.
    func previewBackupName(data: Data) throws -> String {
        try validateBackupData(data).cityName
    }

    /// Reads and re-validates the `.zoneborough.json` payload for a recovery point.
    func recoveryData(for point: RecoveryPoint) throws -> Data {
        let filename: String
        if point.isPreRestoreFallback {
            guard fallbackManifestEntry != nil else {
                throw SaveError.recoveryUnavailable
            }
            filename = Self.preRestoreFallbackFilename
        } else {
            guard let entry = rollingManifestEntries.first(where: { $0.id == point.id }) else {
                throw SaveError.recoveryUnavailable
            }
            filename = entry.filename
        }

        let url = recoveryDirectory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else {
            throw SaveError.recoveryUnavailable
        }
        do {
            _ = try validateBackupData(data)
        } catch {
            throw SaveError.recoveryUnavailable
        }
        return data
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

    // MARK: Private Write & Rotation Pipeline

    private func scheduleWrite() {
        pendingWrite?.cancel()
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.writeToDisk(allowAutomaticRotation: true)
        }
    }

    private func currentExportableEntries() -> [String: String] {
        entries.filter { Self.exportableKeys.contains($0.key) }
    }

    private func hasAnyCityOrRegion(_ dict: [String: String]) -> Bool {
        if let city = dict["cityscape.city.v1"], !city.isEmpty { return true }
        if let regions = dict["cityscape.regions.v1"], !regions.isEmpty { return true }
        return false
    }

    private func applyValidatedBackupData(
        _ data: Data,
        checkpointReason: RecoveryReason
    ) throws -> [String: String] {
        // Validate incoming backup completely BEFORE cancelling pending writes or mutating state.
        let validatedIncoming = try validateBackupData(data)

        pendingWrite?.cancel()
        pendingWrite = nil

        let previousEntries = entries
        let previousLastSavedAt = lastSavedAt
        let previousActiveCityName = activeCityName
        let previousTotalBytes = totalBytes
        let fallbackURL = recoveryDirectory.appendingPathComponent(Self.preRestoreFallbackFilename)
        let previousFallbackData = try? Data(contentsOf: fallbackURL)
        let previousFallbackEntry = fallbackManifestEntry
        let previousRollingEntries = rollingManifestEntries
        let previousNextSeq = nextRecoverySequence
        let previousLastAuto = lastAutomaticCheckpointAt
        var evictedRollingURLs: [URL] = []

        func rollbackRecoveryAndEntries() {
            let previousFilenames = Set(previousRollingEntries.map(\.filename))
            for entry in rollingManifestEntries where !previousFilenames.contains(entry.filename) {
                try? fileManager.removeItem(at: recoveryDirectory.appendingPathComponent(entry.filename))
            }
            if let previousFallbackData {
                try? previousFallbackData.write(to: fallbackURL, options: .atomic)
            } else {
                try? fileManager.removeItem(at: fallbackURL)
            }
            fallbackManifestEntry = previousFallbackEntry
            rollingManifestEntries = previousRollingEntries
            nextRecoverySequence = previousNextSeq
            lastAutomaticCheckpointAt = previousLastAuto
            try? writeManifest()
            publishRecoveryPoints()

            entries = previousEntries
            lastSavedAt = previousLastSavedAt
            activeCityName = previousActiveCityName
            totalBytes = previousTotalBytes
            refreshMetadata()
        }

        // Force-capture current valid state into pre-restore fallback + rolling recovery.
        let currentCandidate: [String: String]?
        let livePublic = currentExportableEntries()
        let diskPublic = persistedPublicEntries.filter { Self.exportableKeys.contains($0.key) }
        if hasAnyCityOrRegion(livePublic) {
            currentCandidate = livePublic
        } else if hasAnyCityOrRegion(diskPublic) {
            currentCandidate = diskPublic
        } else {
            currentCandidate = nil
        }

        if let candidate = currentCandidate,
           let currentValidated = try? validateAndNormalize(candidate, strictPrefs: false) {
            do {
                try writePreRestoreFallback(currentValidated, reason: checkpointReason)
                evictedRollingURLs = try rotateRollingCheckpoint(
                    currentValidated,
                    reason: checkpointReason,
                    deduplicateLatest: true,
                    deleteEvictedFiles: false
                )
            } catch let saveError as SaveError {
                rollbackRecoveryAndEntries()
                throw saveError
            } catch {
                rollbackRecoveryAndEntries()
                throw SaveError.recoveryWriteFailed(error.localizedDescription)
            }
        }

        for key in Self.exportableKeys {
            if let value = validatedIncoming.entries[key] {
                entries[key] = value
            } else {
                entries.removeValue(forKey: key)
            }
        }
        // Clear any stale Autopilot token when restoring a different solo save.
        entries.removeValue(forKey: "cityscape.away.v1")

        let newPublicEntries = entries.filter { Self.exportableKeys.contains($0.key) }
        let newPrivateEntries = entries.filter { Self.privateKeys.contains($0.key) }

        do {
            try writePublicEntriesToDiskOrThrow(newPublicEntries)
        } catch {
            rollbackRecoveryAndEntries()
            throw SaveError.recoveryWriteFailed(error.localizedDescription)
        }

        writePrivateEntriesBestEffort(newPrivateEntries)
        refreshMetadata()

        for oldURL in evictedRollingURLs {
            try? fileManager.removeItem(at: oldURL)
        }
        return validatedIncoming.entries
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
        persistedPublicEntries = loaded.filter { Self.exportableKeys.contains($0.key) }
        if let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path),
           let modified = attrs[.modificationDate] as? Date {
            lastSavedAt = modified
        }
        loadRecoveryFromDisk()
        refreshMetadata()
    }

    @discardableResult
    private func writeToDisk(allowAutomaticRotation: Bool) -> Bool {
        let publicEntries = entries.filter { Self.exportableKeys.contains($0.key) }
        let privateEntries = entries.filter { Self.privateKeys.contains($0.key) }

        if allowAutomaticRotation {
            maybeRotatePreviousStateBeforeOverwrite(incomingPublic: publicEntries)
        }

        var publicSucceeded = false
        do {
            try writePublicEntriesToDiskOrThrow(publicEntries)
            publicSucceeded = true
        } catch {
            // Keep previous persistedPublicEntries if atomic write failed.
        }
        writePrivateEntriesBestEffort(privateEntries)
        return publicSucceeded
    }

    private func writePublicEntriesToDiskOrThrow(_ publicEntries: [String: String]) throws {
        let data = try JSONEncoder().encode(publicEntries)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        persistedPublicEntries = publicEntries
        lastSavedAt = now()
    }

    private func writePrivateEntriesBestEffort(_ privateEntries: [String: String]) {
        if let data = try? JSONEncoder().encode(privateEntries) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: privateFileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var resourceURL = privateFileURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? resourceURL.setResourceValues(values)
        }
    }

    private func maybeRotatePreviousStateBeforeOverwrite(incomingPublic: [String: String]) {
        guard !persistedPublicEntries.isEmpty else { return }
        // Only consider rotating when city or regions actually changed (ignore prefs/private-only edits).
        let cityChanged = incomingPublic["cityscape.city.v1"] != persistedPublicEntries["cityscape.city.v1"]
        let regionsChanged = incomingPublic["cityscape.regions.v1"] != persistedPublicEntries["cityscape.regions.v1"]
        guard cityChanged || regionsChanged else { return }

        let currentTime = now()
        if let lastAuto = lastAutomaticCheckpointAt,
           currentTime.timeIntervalSince(lastAuto) < rollingInterval {
            return
        }

        // Validate the previous persisted state before promoting it to recovery.
        guard let previousValidated = try? validateAndNormalize(persistedPublicEntries, strictPrefs: false) else {
            return
        }

        // Ensure the incoming change is meaningful (not just volatile rng or identical state).
        if let incomingValidated = try? validateAndNormalize(incomingPublic, strictPrefs: false),
           incomingValidated.meaningfulDigest == previousValidated.meaningfulDigest {
            return
        }

        do {
            try rotateRollingCheckpoint(
                previousValidated,
                reason: .automatic,
                deduplicateLatest: true,
                timestamp: currentTime
            )
            lastAutomaticCheckpointAt = currentTime
            try? writeManifest()
        } catch {
            // Best-effort automatic rotation must not block foreground saving.
        }
    }

    @discardableResult
    private func rotateRollingCheckpoint(
        _ validated: ValidatedExportableState,
        reason: RecoveryReason,
        deduplicateLatest: Bool,
        timestamp: Date? = nil,
        deleteEvictedFiles: Bool = true
    ) throws -> [URL] {
        if deduplicateLatest,
           let latest = rollingManifestEntries.first,
           latest.meaningfulDigest == validated.meaningfulDigest {
            return []
        }

        let previousRolling = rollingManifestEntries
        let previousNextSeq = nextRecoverySequence
        let previousLastAuto = lastAutomaticCheckpointAt

        let createdAt = timestamp ?? now()
        let sequence = nextRecoverySequence
        nextRecoverySequence &+= 1
        if nextRecoverySequence == 0 { nextRecoverySequence = 1 }

        let millis = UInt64(max(0, createdAt.timeIntervalSince1970 * 1000.0))
        let filename = "\(Self.rollingPrefix)\(millis)-\(sequence)\(Self.rollingSuffix)"
        let targetURL = recoveryDirectory.appendingPathComponent(filename)

        let payload = makeBackupPayload(
            from: validated.entries,
            cityName: validated.cityName,
            at: createdAt
        )
        let data = try encodePayload(payload)

        try fileManager.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
        try data.write(to: targetURL, options: .atomic)

        let entry = RecoveryManifestEntry(
            id: filename,
            filename: filename,
            createdAt: createdAt,
            cityName: validated.cityName,
            population: validated.population,
            month: validated.month,
            byteCount: data.count,
            reason: reason,
            meaningfulDigest: validated.meaningfulDigest,
            sequence: sequence
        )

        rollingManifestEntries.insert(entry, at: 0)
        rollingManifestEntries.sort {
            if $0.createdAt != $1.createdAt {
                return $0.createdAt > $1.createdAt
            }
            return $0.sequence > $1.sequence
        }

        var evictedURLs: [URL] = []
        if rollingManifestEntries.count > maxRecoverySlots {
            let evicted = rollingManifestEntries.suffix(from: maxRecoverySlots)
            evictedURLs = evicted.map { recoveryDirectory.appendingPathComponent($0.filename) }
            rollingManifestEntries = Array(rollingManifestEntries.prefix(maxRecoverySlots))
        }

        if reason == .automatic {
            lastAutomaticCheckpointAt = createdAt
        }

        do {
            try writeManifest()
        } catch {
            try? fileManager.removeItem(at: targetURL)
            rollingManifestEntries = previousRolling
            nextRecoverySequence = previousNextSeq
            lastAutomaticCheckpointAt = previousLastAuto
            throw error
        }

        publishRecoveryPoints()

        if deleteEvictedFiles {
            for oldURL in evictedURLs {
                try? fileManager.removeItem(at: oldURL)
            }
            return []
        }
        return evictedURLs
    }

    private func writePreRestoreFallback(
        _ validated: ValidatedExportableState,
        reason: RecoveryReason
    ) throws {
        let targetURL = recoveryDirectory.appendingPathComponent(Self.preRestoreFallbackFilename)
        let previousFallbackData = try? Data(contentsOf: targetURL)
        let previousFallbackEntry = fallbackManifestEntry
        let previousNextSeq = nextRecoverySequence

        let createdAt = now()
        let sequence = nextRecoverySequence
        nextRecoverySequence &+= 1
        if nextRecoverySequence == 0 { nextRecoverySequence = 1 }

        let payload = makeBackupPayload(
            from: validated.entries,
            cityName: validated.cityName,
            at: createdAt
        )
        let data = try encodePayload(payload)

        try fileManager.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
        try data.write(to: targetURL, options: .atomic)

        fallbackManifestEntry = RecoveryManifestEntry(
            id: Self.preRestoreFallbackID,
            filename: Self.preRestoreFallbackFilename,
            createdAt: createdAt,
            cityName: validated.cityName,
            population: validated.population,
            month: validated.month,
            byteCount: data.count,
            reason: reason,
            meaningfulDigest: validated.meaningfulDigest,
            sequence: sequence
        )

        do {
            try writeManifest()
        } catch {
            if let previousFallbackData {
                try? previousFallbackData.write(to: targetURL, options: .atomic)
            } else {
                try? fileManager.removeItem(at: targetURL)
            }
            fallbackManifestEntry = previousFallbackEntry
            nextRecoverySequence = previousNextSeq
            throw error
        }

        publishRecoveryPoints()
    }

    private func loadRecoveryFromDisk() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970

        let manifest: RecoveryManifest?
        if let manifestData = try? Data(contentsOf: manifestURL) {
            manifest = try? decoder.decode(RecoveryManifest.self, from: manifestData)
        } else {
            manifest = nil
        }

        var manifestByFilename: [String: RecoveryManifestEntry] = [:]
        if let manifest {
            for entry in manifest.rolling {
                manifestByFilename[entry.filename] = entry
            }
            nextRecoverySequence = max(1, manifest.nextSequence)
            lastAutomaticCheckpointAt = manifest.lastAutomaticCheckpointAt
        }

        let files = (try? fileManager.contentsOfDirectory(
            at: recoveryDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        // Load and validate dedicated Pre-Restore Fallback.
        let fallbackURL = recoveryDirectory.appendingPathComponent(Self.preRestoreFallbackFilename)
        if let data = try? Data(contentsOf: fallbackURL),
           let validated = try? validateBackupData(data) {
            let meta = manifest?.preRestoreFallback
            let modDate = (try? fileManager.attributesOfItem(atPath: fallbackURL.path)[.modificationDate] as? Date)
            fallbackManifestEntry = RecoveryManifestEntry(
                id: Self.preRestoreFallbackID,
                filename: Self.preRestoreFallbackFilename,
                createdAt: meta?.createdAt ?? modDate ?? now(),
                cityName: validated.cityName,
                population: validated.population,
                month: validated.month,
                byteCount: data.count,
                reason: meta?.reason ?? .beforeRestore,
                meaningfulDigest: validated.meaningfulDigest,
                sequence: meta?.sequence ?? 0
            )
        } else {
            fallbackManifestEntry = nil
        }

        // Load and validate rolling snapshots on disk.
        var validRolling: [RecoveryManifestEntry] = []
        for fileURL in files {
            let name = fileURL.lastPathComponent
            guard name.hasPrefix(Self.rollingPrefix), name.hasSuffix(Self.rollingSuffix) else {
                continue
            }
            guard let data = try? Data(contentsOf: fileURL),
                  let validated = try? validateBackupData(data) else {
                continue
            }
            let meta = manifestByFilename[name]
            let modDate = (try? fileManager.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date)
            let parsedSequence = Self.parseSequence(from: name)
            let entry = RecoveryManifestEntry(
                id: name,
                filename: name,
                createdAt: meta?.createdAt ?? modDate ?? Self.parseTimestamp(from: name) ?? now(),
                cityName: validated.cityName,
                population: validated.population,
                month: validated.month,
                byteCount: data.count,
                reason: meta?.reason ?? .automatic,
                meaningfulDigest: validated.meaningfulDigest,
                sequence: meta?.sequence ?? parsedSequence
            )
            validRolling.append(entry)
            nextRecoverySequence = max(nextRecoverySequence, entry.sequence &+ 1)
        }

        validRolling.sort {
            if $0.createdAt != $1.createdAt {
                return $0.createdAt > $1.createdAt
            }
            return $0.sequence > $1.sequence
        }

        if validRolling.count > maxRecoverySlots {
            let overflow = validRolling.suffix(from: maxRecoverySlots)
            for stale in overflow {
                try? fileManager.removeItem(at: recoveryDirectory.appendingPathComponent(stale.filename))
            }
            validRolling = Array(validRolling.prefix(maxRecoverySlots))
        }

        rollingManifestEntries = validRolling
        if lastAutomaticCheckpointAt == nil {
            lastAutomaticCheckpointAt = validRolling.first(where: { $0.reason == .automatic })?.createdAt
        }
        publishRecoveryPoints()
    }

    private func writeManifest() throws {
        let manifest = RecoveryManifest(
            version: 1,
            lastAutomaticCheckpointAt: lastAutomaticCheckpointAt,
            nextSequence: nextRecoverySequence,
            rolling: rollingManifestEntries,
            preRestoreFallback: fallbackManifestEntry
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(manifest)
        try fileManager.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
        try data.write(to: manifestURL, options: .atomic)
    }

    private func publishRecoveryPoints() {
        if let fb = fallbackManifestEntry {
            preRestoreFallback = RecoveryPoint(
                id: fb.id,
                createdAt: fb.createdAt,
                cityName: fb.cityName,
                population: fb.population,
                month: fb.month,
                byteCount: fb.byteCount,
                reason: fb.reason,
                isPreRestoreFallback: true
            )
        } else {
            preRestoreFallback = nil
        }

        recoveryPoints = rollingManifestEntries.map { entry in
            RecoveryPoint(
                id: entry.id,
                createdAt: entry.createdAt,
                cityName: entry.cityName,
                population: entry.population,
                month: entry.month,
                byteCount: entry.byteCount,
                reason: entry.reason,
                isPreRestoreFallback: false
            )
        }
    }

    // MARK: Validation & Normalization

    private func validateBackupData(_ data: Data) throws -> ValidatedExportableState {
        let decoder = JSONDecoder()
        guard let payload = try? decoder.decode(CityBackupPayload.self, from: data) else {
            throw SaveError.invalidBackup
        }
        guard payload.format == CityBackupPayload.currentFormat else {
            throw SaveError.unsupportedFormat
        }
        return try validateAndNormalize(payload.entries, strictPrefs: true)
    }

    private func validateAndNormalize(
        _ rawEntries: [String: String],
        strictPrefs: Bool
    ) throws -> ValidatedExportableState {
        var filtered = rawEntries.filter { Self.exportableKeys.contains($0.key) }

        if let rawPrefs = filtered["cityscape.prefs.v1"] {
            if let prefsData = rawPrefs.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: prefsData)) != nil {
                // Keep valid preferences JSON.
            } else if strictPrefs {
                throw SaveError.invalidBackup
            } else {
                filtered.removeValue(forKey: "cityscape.prefs.v1")
            }
        }

        if let rawRegions = filtered["cityscape.regions.v1"] {
            guard !rawRegions.isEmpty,
                  let regionsData = rawRegions.data(using: .utf8),
                  let atlas = try? JSONDecoder().decode(AtlasData.self, from: regionsData),
                  atlas.current >= 0,
                  atlas.current < atlas.regions.count else {
                throw SaveError.invalidBackup
            }
            let currentRegion = atlas.regions[atlas.current]
            if filtered["cityscape.city.v1"]?.isEmpty ?? true {
                guard let activeSlot = currentRegion.slots[atlas.active],
                      let activeCity = activeSlot,
                      !activeCity.isEmpty else {
                    throw SaveError.invalidBackup
                }
                filtered["cityscape.city.v1"] = activeCity
            }
        }

        guard let rawCity = filtered["cityscape.city.v1"], !rawCity.isEmpty else {
            throw SaveError.invalidBackup
        }
        guard let city = try? City.load(rawCity) else {
            throw SaveError.invalidBackup
        }

        let trimmedName = city.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = trimmedName.isEmpty ? "Port Azure" : trimmedName
        let digest = Self.computeMeaningfulDigest(
            city: city,
            regionsJSON: filtered["cityscape.regions.v1"] ?? ""
        )

        return ValidatedExportableState(
            entries: filtered,
            cityName: displayName,
            population: city.stats.pop,
            month: city.month,
            meaningfulDigest: digest
        )
    }

    private func makeBackupPayload(
        from exportable: [String: String],
        cityName: String,
        at date: Date
    ) -> CityBackupPayload {
        let formatter = ISO8601DateFormatter()
        let filtered = exportable.filter { Self.exportableKeys.contains($0.key) }
        return CityBackupPayload(
            format: CityBackupPayload.currentFormat,
            exportedAt: formatter.string(from: date),
            cityName: cityName,
            entries: filtered
        )
    }

    private func encodePayload(_ payload: CityBackupPayload) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(payload)
    }

    private static func computeMeaningfulDigest(city: City, regionsJSON: String) -> String {
        let gridSig = gridSignature(city, false)
        let funding = city.funding
        let neighborsPart = city.neighbors
            .map { "\($0.name)|\($0.mode.rawValue)|\($0.pop)|\($0.jobs)|\($0.roads)|\($0.rail)" }
            .joined(separator: ";")
        let canonical = [
            city.name,
            city.terrainId,
            city.center.map { "\($0.x),\($0.z)" } ?? "",
            String(city.month),
            String(city.money),
            String(city.tax),
            String(city.peak),
            String(city.revision),
            String(city.bondMonths),
            String(city.stats.pop),
            String(funding.education),
            String(funding.health),
            String(funding.safety),
            String(funding.parks),
            String(funding.cleanAir),
            String(gridSig),
            neighborsPart,
            regionsJSON,
        ].joined(separator: "\u{1F}")

        // Dual 64-bit FNV-1a digest for fast deterministic change detection.
        var h1: UInt64 = 14_695_981_039_346_656_037
        var h2: UInt64 = 14_695_981_039_346_656_037 ^ 0x9e37_79b9_7f4a_7c15
        for byte in canonical.utf8 {
            h1 ^= UInt64(byte)
            h1 &*= 1_099_511_628_211
            h2 = (h2 &+ UInt64(byte)) &* 1_099_511_628_211
            h2 ^= h2 >> 17
        }
        return String(format: "%016llx%016llx", h1, h2)
    }

    private static func parseTimestamp(from filename: String) -> Date? {
        guard filename.hasPrefix(rollingPrefix), filename.hasSuffix(rollingSuffix) else { return nil }
        let stem = filename
            .dropFirst(rollingPrefix.count)
            .dropLast(rollingSuffix.count)
        let parts = stem.split(separator: "-")
        guard let millisPart = parts.first, let millis = Double(millisPart) else { return nil }
        return Date(timeIntervalSince1970: millis / 1000.0)
    }

    private static func parseSequence(from filename: String) -> UInt64 {
        guard filename.hasPrefix(rollingPrefix), filename.hasSuffix(rollingSuffix) else { return 0 }
        let stem = filename
            .dropFirst(rollingPrefix.count)
            .dropLast(rollingSuffix.count)
        let parts = stem.split(separator: "-")
        guard parts.count >= 2, let seq = UInt64(parts[1]) else { return 0 }
        return seq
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
