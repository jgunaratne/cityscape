import Foundation

/// Standalone checks for `SaveStore` rolling save recovery, normalization,
/// throttling, private token isolation, and pre-restore fallback.
/// Run from `iOS/` on macOS without a simulator or Metal device:
/// `xcrun swiftc -swift-version 5 -parse-as-library Zoneborough/Shared/*.swift Zoneborough/Models/CityBackupDocument.swift Zoneborough/Services/SaveStore.swift Tests/SaveRecoveryChecks.swift -o "$TMPDIR/save-recovery-checks" && "$TMPDIR/save-recovery-checks"`
@main
struct SaveRecoveryChecks {
  @MainActor
  static func main() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("save-recovery-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    try checkRollingRotationThrottlingAndPrivateTokens(root: root, fm: fm)
    try checkForcedCheckpointAndCorruptBlocking(root: root, fm: fm)
    try await checkRegionOnlyNormalizationAndImportFallback(root: root, fm: fm)
    try checkRestoreAndFallbackRoundTripAcrossRestart(root: root, fm: fm)
    try checkRestoreRollbackOnDiskWriteFailure(root: root, fm: fm)

    print("SaveStore rolling recovery, normalization, throttling, and fallback checks passed.")
  }

  @MainActor
  private static func checkRollingRotationThrottlingAndPrivateTokens(root: URL, fm: FileManager) throws {
    let dir = root.appendingPathComponent("rolling", isDirectory: true)
    var clock = Date(timeIntervalSince1970: 1_700_000_000)

    let store = SaveStore(
      directory: dir,
      fileManager: fm,
      rollingInterval: 120,
      maxRecoverySlots: 3,
      now: { clock }
    )

    // No-op checkpoint when empty.
    try store.checkpointNow(reason: .beforeReplacement)
    precondition(store.recoveryPoints.isEmpty)

    // Seed private tokens (must never leak into recovery or exports).
    store.set(key: "cityscape.browser.v1", value: #"{"token":"secret-browser"}"#)
    store.set(key: "cityscape.away.v1", value: #"{"token":"secret-away"}"#)

    let city0 = City(starter: true)
    city0.name = "Alpha Bay"
    store.set(key: "cityscape.city.v1", value: city0.save())
    store.flushNow()
    precondition(store.recoveryPoints.isEmpty, "Initial save has no prior state to rotate")

    // First meaningful change rotates S0 immediately (no prior automatic checkpoint).
    clock = clock.addingTimeInterval(10)
    let city1 = try City.load(city0.save())
    city1.name = "Alpha Bay 1"
    _ = city1.build(TILE.ROAD, kGridMid * kGridN + kGridMid)
    store.set(key: "cityscape.city.v1", value: city1.save())
    store.flushNow()
    precondition(store.recoveryPoints.count == 1)
    precondition(store.recoveryPoints[0].cityName == "Alpha Bay")
    precondition(store.recoveryPoints[0].reason == .automatic)

    // Throttled meaningful change within 120s must NOT rotate S1 yet.
    clock = clock.addingTimeInterval(30)
    let city2 = try City.load(city1.save())
    city2.name = "Alpha Bay 2"
    city2.tick()
    store.set(key: "cityscape.city.v1", value: city2.save())
    store.flushNow()
    precondition(store.recoveryPoints.count == 1)

    // Prefs-only change after throttle expires must NOT rotate (not meaningful).
    clock = clock.addingTimeInterval(130)
    store.set(key: "cityscape.prefs.v1", value: #"{"detail":"high"}"#)
    store.set(key: "cityscape.away.v1", value: #"{"token":"updated-secret"}"#)
    store.flushNow()
    precondition(store.recoveryPoints.count == 1)

    // Meaningful change after throttle rotates S2 (Alpha Bay 2).
    let city3 = try City.load(city2.save())
    city3.name = "Alpha Bay 3"
    city3.tick()
    store.set(key: "cityscape.city.v1", value: city3.save())
    store.flushNow()
    precondition(store.recoveryPoints.count == 2)
    precondition(store.recoveryPoints[0].cityName == "Alpha Bay 2")

    // Two more rotations beyond maxRecoverySlots (3) should evict oldest file.
    for i in 4...5 {
      clock = clock.addingTimeInterval(130)
      let next = try City.load(store.getItem("cityscape.city.v1")!)
      next.name = "Alpha Bay \(i)"
      next.tick()
      store.set(key: "cityscape.city.v1", value: next.save())
      store.flushNow()
    }
    precondition(store.recoveryPoints.count == 3)
    precondition(store.recoveryPoints.map(\.cityName) == ["Alpha Bay 4", "Alpha Bay 3", "Alpha Bay 2"])

    // Verify no private tokens exist in any recovery file on disk.
    let recoveryDir = dir.appendingPathComponent("Recovery", isDirectory: true)
    let files = try fm.contentsOfDirectory(at: recoveryDir, includingPropertiesForKeys: nil)
      .filter { $0.lastPathComponent.hasSuffix(".zoneborough.json") }
    precondition(files.count == 3)
    for file in files {
      let raw = try Data(contentsOf: file)
      let text = String(data: raw, encoding: .utf8) ?? ""
      precondition(!text.contains("cityscape.browser.v1"))
      precondition(!text.contains("cityscape.away.v1"))
      precondition(!text.contains("secret-browser"))
      precondition(!text.contains("secret-away"))
      let payload = try JSONDecoder().decode(CityBackupPayload.self, from: raw)
      precondition(Set(payload.entries.keys).isSubset(of: SaveStore.exportableKeys))
    }
  }

  @MainActor
  private static func checkForcedCheckpointAndCorruptBlocking(root: URL, fm: FileManager) throws {
    let dir = root.appendingPathComponent("forced", isDirectory: true)
    var clock = Date(timeIntervalSince1970: 1_700_010_000)
    let store = SaveStore(
      directory: dir,
      fileManager: fm,
      rollingInterval: 600,
      maxRecoverySlots: 4,
      now: { clock }
    )

    let city = City(starter: true)
    city.name = "Harbor City"
    store.set(key: "cityscape.city.v1", value: city.save())
    store.flushNow()

    // Forced checkpoint bypasses 600s throttle.
    clock = clock.addingTimeInterval(5)
    try store.checkpointNow(reason: .beforeReplacement)
    precondition(store.recoveryPoints.count == 1)
    precondition(store.recoveryPoints[0].reason == .beforeReplacement)

    // Duplicate forced checkpoint of unchanged state does not duplicate slot.
    try store.checkpointNow(reason: .beforeReplacement)
    precondition(store.recoveryPoints.count == 1)

    // Corrupt current state must cause checkpointNow to throw (allowing caller to block).
    store.set(key: "cityscape.city.v1", value: #"{"v":3,"rle":[99999,1]}"#)
    var threw = false
    do {
      try store.checkpointNow(reason: .beforeReplacement)
    } catch {
      threw = true
    }
    precondition(threw, "checkpointNow must throw when active save is invalid")
    precondition(store.recoveryPoints.count == 1, "Existing valid recovery slot must remain intact")
  }

  @MainActor
  private static func checkRegionOnlyNormalizationAndImportFallback(root: URL, fm: FileManager) async throws {
    let dir = root.appendingPathComponent("regions-import", isDirectory: true)
    let clock = Date(timeIntervalSince1970: 1_700_020_000)
    let store = SaveStore(directory: dir, fileManager: fm, rollingInterval: 120, maxRecoverySlots: 4, now: { clock })

    let liveCity = City(starter: true)
    liveCity.name = "Live Harbor"
    store.set(key: "cityscape.city.v1", value: liveCity.save())
    store.set(key: "cityscape.away.v1", value: #"{"token":"stale-autopilot"}"#)
    precondition(store.flushNow())

    // Schedule a debounced prefs write; invalid import must NOT cancel it.
    store.set(key: "cityscape.prefs.v1", value: #"{"detail":"high"}"#)

    // Invalid region-only import (active slot is nil) must be rejected without mutating live city or fallback.
    let badAtlas = AtlasData(
      current: 0,
      active: "nyc",
      regions: [RegionRecord(name: "Test", slots: ["nyc": nil], links: [])]
    )
    let badAtlasJSON = String(data: try JSONEncoder().encode(badAtlas), encoding: .utf8)!
    let badPayload = CityBackupPayload(
      format: CityBackupPayload.currentFormat,
      exportedAt: "2026-12-23T00:00:00Z",
      cityName: "Broken",
      entries: ["cityscape.regions.v1": badAtlasJSON]
    )
    let badData = try JSONEncoder().encode(badPayload)
    var rejected = false
    do {
      _ = try store.importBackup(data: badData)
    } catch {
      rejected = true
    }
    precondition(rejected, "Invalid region-only backup must throw")
    precondition(store.preRestoreFallback == nil)
    precondition(store.activeCityName == "Live Harbor")

    // Debounced write scheduled before the invalid import must still flush to disk.
    try await Task.sleep(nanoseconds: 500_000_000)
    let storageData = try Data(contentsOf: dir.appendingPathComponent("storage.json"))
    let onDiskDict = try JSONDecoder().decode([String: String].self, from: storageData)
    precondition(onDiskDict["cityscape.prefs.v1"] == #"{"detail":"high"}"#)

    // Valid region-only backup (no cityscape.city.v1, valid non-empty active slot) must normalize into cityscape.city.v1.
    let importedCity = City(starter: false)
    importedCity.name = "Extracted Valley"
    let goodAtlas = AtlasData(
      current: 0,
      active: "home",
      regions: [RegionRecord(name: "Valley Union", slots: ["home": importedCity.save()], links: [])]
    )
    let goodAtlasJSON = String(data: try JSONEncoder().encode(goodAtlas), encoding: .utf8)!
    let goodPayload = CityBackupPayload(
      format: CityBackupPayload.currentFormat,
      exportedAt: "2026-12-23T00:00:00Z",
      cityName: "Extracted Valley",
      entries: [
        "cityscape.regions.v1": goodAtlasJSON,
        "cityscape.browser.v1": #"{"should":"be-stripped"}"#,
      ]
    )
    let imported = try store.importBackup(data: try JSONEncoder().encode(goodPayload))
    precondition(imported["cityscape.city.v1"] != nil && !imported["cityscape.city.v1"]!.isEmpty)
    precondition(imported["cityscape.browser.v1"] == nil)
    let loadedImportedCity = try City.load(imported["cityscape.city.v1"]!)
    precondition(loadedImportedCity.name == "Extracted Valley")
    precondition(store.getItem("cityscape.away.v1") == nil)
    precondition(store.preRestoreFallback?.cityName == "Live Harbor")
    precondition(store.recoveryPoints.first?.cityName == "Live Harbor")
  }

  @MainActor
  private static func checkRestoreAndFallbackRoundTripAcrossRestart(root: URL, fm: FileManager) throws {
    let dir = root.appendingPathComponent("restart", isDirectory: true)
    var clock = Date(timeIntervalSince1970: 1_700_030_000)

    do {
      let store = SaveStore(directory: dir, fileManager: fm, rollingInterval: 60, maxRecoverySlots: 4, now: { clock })
      let c0 = City(starter: true)
      c0.name = "City Zero"
      store.set(key: "cityscape.city.v1", value: c0.save())
      store.flushNow()

      clock = clock.addingTimeInterval(70)
      let c1 = try City.load(c0.save())
      c1.name = "City One"
      c1.tick()
      store.set(key: "cityscape.city.v1", value: c1.save())
      store.flushNow()

      // Inject a corrupt rolling file to verify reload ignores corrupt files safely.
      let corruptURL = dir.appendingPathComponent("Recovery/rolling-9999999999999-99.zoneborough.json")
      try Data("not valid json".utf8).write(to: corruptURL, options: .atomic)
    }

    // Re-instantiate SaveStore from disk.
    let reloaded = SaveStore(directory: dir, fileManager: fm, rollingInterval: 60, maxRecoverySlots: 4, now: { clock })
    precondition(reloaded.activeCityName == "City One")
    precondition(reloaded.recoveryPoints.count == 1)
    let targetPoint = reloaded.recoveryPoints[0]
    precondition(targetPoint.cityName == "City Zero")

    // Restore City Zero -> City One moves to Pre-Restore Fallback.
    clock = clock.addingTimeInterval(10)
    let zeroData = try reloaded.recoveryData(for: targetPoint)
    let restoredZero = try reloaded.restoreRecoveryBackup(data: zeroData)
    let loadedZero = try City.load(restoredZero["cityscape.city.v1"]!)
    precondition(loadedZero.name == "City Zero")
    precondition(reloaded.activeCityName == "City Zero")
    precondition(reloaded.preRestoreFallback?.cityName == "City One")

    // Restore Pre-Restore Fallback -> returns to City One, and City Zero becomes the new fallback.
    clock = clock.addingTimeInterval(10)
    let fallbackData = try reloaded.recoveryData(for: reloaded.preRestoreFallback!)
    let restoredOne = try reloaded.restoreRecoveryBackup(data: fallbackData)
    let loadedOne = try City.load(restoredOne["cityscape.city.v1"]!)
    precondition(loadedOne.name == "City One")
    precondition(reloaded.activeCityName == "City One")
    precondition(reloaded.preRestoreFallback?.cityName == "City Zero")
  }

  @MainActor
  private static func checkRestoreRollbackOnDiskWriteFailure(root: URL, fm: FileManager) throws {
    let dir = root.appendingPathComponent("rollback", isDirectory: true)
    var clock = Date(timeIntervalSince1970: 1_700_040_000)
    let store = SaveStore(directory: dir, fileManager: fm, rollingInterval: 60, maxRecoverySlots: 4, now: { clock })

    let c0 = City(starter: true)
    c0.name = "Initial Town"
    store.set(key: "cityscape.city.v1", value: c0.save())
    precondition(store.flushNow())

    clock = clock.addingTimeInterval(70)
    let c1 = try City.load(c0.save())
    c1.name = "Second Town"
    c1.tick()
    store.set(key: "cityscape.city.v1", value: c1.save())
    precondition(store.flushNow())

    // Perform one successful restore so an intended pre-restore fallback exists.
    let initialData = try store.recoveryData(for: store.recoveryPoints[0])
    _ = try store.restoreRecoveryBackup(data: initialData)
    precondition(store.activeCityName == "Initial Town")
    precondition(store.preRestoreFallback?.cityName == "Second Town")

    // Force storage.json atomic write to fail by replacing storage.json with a directory.
    let storageURL = dir.appendingPathComponent("storage.json")
    try fm.removeItem(at: storageURL)
    try fm.createDirectory(at: storageURL, withIntermediateDirectories: true)

    precondition(!store.flushNow(), "flushNow must return false when storage.json write fails")

    let fallbackData = try store.recoveryData(for: store.preRestoreFallback!)
    var threw = false
    do {
      _ = try store.restoreRecoveryBackup(data: fallbackData)
    } catch {
      threw = true
    }
    precondition(threw, "restoreRecoveryBackup must throw when storage.json write fails")
    precondition(store.activeCityName == "Initial Town", "In-memory city must roll back on failed write")
    precondition(store.preRestoreFallback?.cityName == "Second Town", "Intended fallback must not be lost")

    let fallbackAfterFailure = try store.recoveryData(for: store.preRestoreFallback!)
    let payload = try JSONDecoder().decode(CityBackupPayload.self, from: fallbackAfterFailure)
    let fallbackCity = try City.load(payload.entries["cityscape.city.v1"]!)
    precondition(fallbackCity.name == "Second Town")
  }
}
