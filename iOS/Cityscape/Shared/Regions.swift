import Foundation

// MARK: Storage Keys and Protocol

let atlasKey: String = "cityscape.regions.v1"
private let kCityKey: String = "cityscape.city.v1"
private let kTemplates: [String] = ["nyc", "sf", "sea", "la"]
private let kSlotOrder: [String] = ["home", "nyc", "sf", "sea", "la", "north", "south"]

protocol KeyValueStorage {
  func getItem(_ key: String) -> String?
  func setItem(_ key: String, _ value: String)
  func removeItem(_ key: String)
}

typealias StorageLike = KeyValueStorage

// MARK: Region Types

struct RegionLink: Codable, Equatable, Hashable {
  var a: String
  var b: String
  var mode: LinkMode
}

private struct DynamicCodingKey: CodingKey {
  var stringValue: String
  var intValue: Int?

  init?(stringValue: String) {
    self.stringValue = stringValue
    self.intValue = nil
  }

  init?(intValue: Int) {
    self.stringValue = String(intValue)
    self.intValue = intValue
  }

  init(_ string: String) {
    self.stringValue = string
    self.intValue = nil
  }
}

struct RegionRecord: Codable, Equatable {
  var name: String
  var slots: [String: String?]
  var links: [RegionLink]

  private enum CodingKeys: String, CodingKey {
    case name
    case slots
    case links
  }

  init(name: String, slots: [String: String?], links: [RegionLink]) {
    self.name = name
    self.slots = slots
    self.links = links
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.name = try container.decode(String.self, forKey: .name)
    self.links = try container.decode([RegionLink].self, forKey: .links)
    let slotsContainer = try container.nestedContainer(keyedBy: DynamicCodingKey.self, forKey: .slots)
    var decodedSlots: [String: String?] = [:]
    for key in slotsContainer.allKeys {
      if try slotsContainer.decodeNil(forKey: key) {
        decodedSlots.updateValue(nil, forKey: key.stringValue)
      } else {
        let value = try slotsContainer.decode(String.self, forKey: key)
        decodedSlots.updateValue(value, forKey: key.stringValue)
      }
    }
    self.slots = decodedSlots
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(name, forKey: .name)
    try container.encode(links, forKey: .links)
    var slotsContainer = container.nestedContainer(keyedBy: DynamicCodingKey.self, forKey: .slots)
    for (key, value) in slots {
      let codingKey = DynamicCodingKey(key)
      if let value = value {
        try slotsContainer.encode(value, forKey: codingKey)
      } else {
        try slotsContainer.encodeNil(forKey: codingKey)
      }
    }
  }
}

struct AtlasData: Codable, Equatable {
  var current: Int
  var active: String
  var regions: [RegionRecord]
}

typealias RegionGroup = RegionRecord
typealias RegionData = AtlasData
typealias CityGenerator = (_ slot: String) throws -> City

enum RegionsError: LocalizedError, Equatable {
  case message(String)

  var errorDescription: String? {
    switch self {
    case .message(let text): return text
    }
  }
}

private func makeDistrict(_ name: String, _ home: City) -> RegionRecord {
  var slots: [String: String?] = [:]
  slots.updateValue(home.save(), forKey: "home")
  slots.updateValue(nil, forKey: "nyc")
  slots.updateValue(nil, forKey: "sf")
  slots.updateValue(nil, forKey: "sea")
  slots.updateValue(nil, forKey: "la")
  return RegionRecord(name: name, slots: slots, links: [])
}

// MARK: Regions Atlas

// The ordinary solo save remains authoritative while a city is open. An
// atlas transaction stores the outgoing city and the new selection together.
final class Regions {
  static let atlasKey: String = "cityscape.regions.v1"
  static let cityKey: String = kCityKey

  let storage: KeyValueStorage
  let generate: CityGenerator
  var data: AtlasData
  var cache: [String: City]

  init(storage: KeyValueStorage, home: City, generate: @escaping CityGenerator) {
    self.storage = storage
    self.generate = generate
    if let raw = storage.getItem(Regions.atlasKey),
      !raw.isEmpty,
      let rawData = raw.data(using: .utf8),
      let decoded = try? JSONDecoder().decode(AtlasData.self, from: rawData),
      decoded.current >= 0,
      decoded.current < decoded.regions.count
    {
      self.data = decoded
    } else {
      self.data = AtlasData(
        current: 0,
        active: "home",
        regions: [makeDistrict("Coastal Union", home)]
      )
    }
    self.cache = [:]
    self.capture(home)
  }

  convenience init(_ storage: KeyValueStorage, _ home: City, _ generate: @escaping CityGenerator) {
    self.init(storage: storage, home: home, generate: generate)
  }

  var region: RegionRecord {
    get { data.regions[data.current] }
    set { data.regions[data.current] = newValue }
  }

  var active: String {
    data.active
  }

  var slots: [String] {
    let keys = region.slots.keys
    var ordered: [String] = []
    ordered.reserveCapacity(keys.count)
    for id in kSlotOrder where keys.contains(id) {
      ordered.append(id)
    }
    if ordered.count < keys.count {
      for id in keys.sorted() where !kSlotOrder.contains(id) {
        ordered.append(id)
      }
    }
    return ordered
  }

  func capture(_ city: City) {
    data.regions[data.current].slots.updateValue(city.save(), forKey: active)
    cache[active] = city
  }

  func city(_ slot: String) throws -> City {
    guard let entry = region.slots[slot] else {
      throw RegionsError.message("Choose a city on this map.")
    }
    if let cached = cache[slot] {
      return cached
    }
    let loaded: City
    if let saved = entry, !saved.isEmpty {
      loaded = try City.load(saved)
    } else {
      loaded = try generate(slot)
    }
    cache[slot] = loaded
    return loaded
  }

  @discardableResult
  func refreshLinks(_ slot: String) throws -> City {
    let city = try self.city(slot)
    var neighbors: [NeighborLink] = []
    for link in region.links where link.a == slot || link.b == slot {
      let partnerSlot = link.a == slot ? link.b : link.a
      let partner = try self.city(partnerSlot)
      let c = Intercity.census(partner)
      neighbors.append(
        NeighborLink(
          name: partner.name,
          mode: link.mode,
          pop: c.pop,
          jobs: c.jobs,
          iJobs: c.iJobs,
          cJobs: c.cJobs,
          roads: c.roads,
          traffic: c.traffic,
          rail: c.rail
        )
      )
    }
    city.neighbors = neighbors
    city.refresh()
    data.regions[data.current].slots.updateValue(city.save(), forKey: slot)
    return city
  }

  func connections(_ slot: String) -> [RegionLink] {
    region.links.filter { link in
      (link.a == active && link.b == slot) || (link.b == active && link.a == slot)
    }
  }

  // Stage updates using copies. If persistence fails, the currently played
  // city, including its funds, must not change.
  @discardableResult
  func commit(_ change: () throws -> Void) throws -> City {
    let previous = self.data
    let previousCache = self.cache
    let priorAtlas = storage.getItem(Regions.atlasKey)
    self.cache = [:]
    var written = false
    do {
      try change()
      let next = try refreshLinks(active)
      let encoded = try JSONEncoder().encode(self.data)
      guard let encodedString = String(data: encoded, encoding: .utf8) else {
        throw RegionsError.message("Could not save region data.")
      }
      storage.setItem(Regions.atlasKey, encodedString)
      written = true
      storage.setItem(kCityKey, next.save())
      return next
    } catch {
      self.data = previous
      self.cache = previousCache
      if written {
        if let priorAtlas = priorAtlas {
          storage.setItem(Regions.atlasKey, priorAtlas)
        } else {
          storage.removeItem(Regions.atlasKey)
        }
      }
      throw error
    }
  }

  @discardableResult
  func visit(_ slot: String) throws -> City {
    let next = try city(slot)
    data.regions[data.current].slots.updateValue(next.save(), forKey: slot)
    return try commit {
      self.data.active = slot
    }
  }

  @discardableResult
  func changeRegion(_ index: Int) throws -> City {
    guard index >= 0 && index < data.regions.count else {
      throw RegionsError.message("Unknown region.")
    }
    return try commit {
      self.data.current = index
      self.data.active = "home"
    }
  }

  @discardableResult
  func addRegion(_ name: String, _ starter: Bool = false) throws -> City {
    if data.regions.count >= 8 {
      throw RegionsError.message("You can save up to eight regions here.")
    }
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let title = String(trimmed.prefix(30))
    if title.isEmpty
      || data.regions.contains(where: { $0.name.lowercased() == title.lowercased() })
    {
      throw RegionsError.message("Give your region a unique name.")
    }
    return try commit {
      let home = City(starter: starter)
      if !starter { home.name = "River Valley" }
      self.data.regions.append(makeDistrict(title, home))
      self.data.current = self.data.regions.count - 1
      self.data.active = "home"
    }
  }

  @discardableResult
  func link(_ slot: String, _ mode: LinkMode) throws -> City {
    guard let spec = Intercity.linkKinds[mode], slot != active else {
      throw RegionsError.message("Select a neighboring city.")
    }
    let target = try city(slot)
    let source = try city(active)
    let current = connections(slot).first(where: { $0.mode == mode })
    let index = current.flatMap { region.links.firstIndex(of: $0) }
    if current == nil {
      let both = [Intercity.census(source), Intercity.census(target)]
      if mode == .road && both.contains(where: { $0.roads == 0 }) {
        throw RegionsError.message("Build a road in both cities first.")
      }
      if mode == .rail && both.contains(where: { $0.rail < 2 }) {
        throw RegionsError.message("Both cities need two connected train or subway stations.")
      }
      if source.money < spec.cost {
        throw RegionsError.message("Not enough city funds for this link.")
      }
    }
    data.regions[data.current].slots.updateValue(target.save(), forKey: slot)
    return try commit {
      if let index = index {
        self.data.regions[self.data.current].links.remove(at: index)
      } else {
        let activeCity = try self.city(self.active)
        activeCity.money -= spec.cost
        self.data.regions[self.data.current].links.append(
          RegionLink(a: self.active, b: slot, mode: mode)
        )
      }
      try self.refreshLinks(slot)
    }
  }

  @discardableResult
  func addCity(_ name: String, _ terrainId: String) throws -> City {
    guard let slot = ["north", "south"].first(where: { !region.slots.keys.contains($0) }) else {
      throw RegionsError.message("This region is full. Start a new region.")
    }
    guard terrainId == "azure" || kTemplates.contains(terrainId) else {
      throw RegionsError.message("Choose a landscape.")
    }
    let newCity = City(starter: false, terrainId: terrainId)
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    newCity.name = String(trimmed.prefix(22))
    if newCity.name.isEmpty {
      throw RegionsError.message("Give your new city a unique name.")
    }
    let lower = newCity.name.lowercased()
    for id in slots {
      if try city(id).name.lowercased() == lower {
        throw RegionsError.message("Give your new city a unique name.")
      }
    }
    return try commit {
      self.data.regions[self.data.current].slots.updateValue(newCity.save(), forKey: slot)
      self.data.active = slot
    }
  }
}
