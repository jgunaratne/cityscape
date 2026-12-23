import Foundation

// MARK: Codec Errors

enum CityCodecError: LocalizedError, Equatable {
  case invalid(String)

  var errorDescription: String? {
    switch self {
    case .invalid(let message): return message
    }
  }
}

// MARK: File-Local JSON Helpers

private let kDefaultRng: UInt32 = 0x51a7_c0de
private let kMaxSafeIntDouble: Double = 9_007_199_254_740_991.0

@inline(__always)
private func strictFiniteDouble(_ value: Any?) -> Double? {
  guard let num = value as? NSNumber else { return nil }
  if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
  let d = num.doubleValue
  return d.isFinite ? d : nil
}

@inline(__always)
private func strictInt(_ value: Any?) -> Int? {
  guard let d = strictFiniteDouble(value), d == floor(d) else { return nil }
  guard d >= -kMaxSafeIntDouble && d <= kMaxSafeIntDouble else { return nil }
  return Int(d)
}

@inline(__always)
private func clampToInt(_ d: Double) -> Int {
  let clamped = clamp(d, -kMaxSafeIntDouble, kMaxSafeIntDouble)
  return Int(floor(clamped + 0.5))
}

@inline(__always)
private func clampFloorNonNegativeInt(_ d: Double) -> Int {
  if d < 0 { return 0 }
  return Int(min(floor(d), kMaxSafeIntDouble))
}

@inline(__always)
private func toUInt32(_ d: Double) -> UInt32 {
  let two32 = 4_294_967_296.0
  let rem = d.truncatingRemainder(dividingBy: two32)
  let wrapped = rem < 0 ? rem + two32 : rem
  return UInt32(wrapped)
}

// MARK: CityCodec Namespace

enum CityCodec {
  static func encodeRle(_ arr: [UInt8]) -> [Int] {
    var out: [Int] = []
    var cur = arr[0]
    var count = 1
    for i in 1..<kGridLen {
      let v = arr[i]
      if v == cur {
        count += 1
      } else {
        out.append(Int(cur))
        out.append(count)
        cur = v
        count = 1
      }
    }
    out.append(Int(cur))
    out.append(count)
    return out
  }

  static func encodeRle(_ arr: [UInt16]) -> [Int] {
    var out: [Int] = []
    var cur = arr[0]
    var count = 1
    for i in 1..<kGridLen {
      let v = arr[i]
      if v == cur {
        count += 1
      } else {
        out.append(Int(cur))
        out.append(count)
        cur = v
        count = 1
      }
    }
    out.append(Int(cur))
    out.append(count)
    return out
  }

  static func decodeLayerRle(
    _ rle: Any?,
    _ target: inout [UInt8],
    _ validator: (Int) -> Bool,
    _ label: String
  ) throws {
    guard
      let items = rle as? [Any],
      !items.isEmpty,
      (items.count & 1) == 0,
      items.count <= kGridLen * 2
    else {
      throw CityCodecError.invalid("Invalid RLE array for \(label)")
    }
    var offset = 0
    var i = 0
    while i < items.count {
      guard let val = strictInt(items[i]), val >= 0, val <= 255, validator(val) else {
        throw CityCodecError.invalid("Invalid value in \(label)")
      }
      guard let count = strictInt(items[i + 1]), count > 0, offset + count <= kGridLen else {
        throw CityCodecError.invalid("Invalid run length in \(label)")
      }
      let byte = UInt8(val)
      let end = offset + count
      for j in offset..<end {
        target[j] = byte
      }
      offset = end
      i += 2
    }
    if offset != kGridLen {
      throw CityCodecError.invalid("Incomplete RLE data for \(label)")
    }
  }

  static func encodeCity(_ city: City, _ rng: UInt32) -> String {
    var packed = [UInt16](repeating: 0, count: kGridLen)
    for i in 0..<kGridLen {
      packed[i] = UInt16(city.type[i] & 0x3f) | (UInt16(city.level[i] & 0x07) << 6)
    }

    let centerValue: Any = city.center.map { [$0.x, $0.z] as Any } ?? NSNull()
    let payload: [String: Any] = [
      "v": 3,
      "neighbors": city.neighbors.map { $0.toDictionary() },
      "terrainId": city.terrainId,
      "center": centerValue,
      "site": encodeRle(city.site),
      "fast": encodeRle(city.fast),
      "viaduct": encodeRle(city.viaduct),
      "name": city.name,
      "month": city.month,
      "money": city.money,
      "tax": city.tax,
      "history": city.history,
      "funding": city.funding.toDictionary(),
      "bondMonths": city.bondMonths,
      "peak": city.peak,
      "milestones": city.claimedMilestones.sorted(),
      "revision": city.revision,
      "rng": Int(rng),
      "rle": encodeRle(packed),
      "buildMonths": encodeRle(city.buildMonths),
      "crossing": encodeRle(city.crossing),
      "over": encodeRle(city.over),
      "bus": encodeRle(city.bus),
      "under": encodeRle(city.under),
      "pipe": encodeRle(city.pipe),
      "dir": encodeRle(city.dir),
      "bridgeStyle": encodeRle(city.bridgeStyle),
      "upperBridgeStyle": encodeRle(city.upperBridgeStyle),
    ]

    guard
      let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
      let json = String(data: data, encoding: .utf8)
    else {
      return "{}"
    }
    return json
  }

  static func decodeCity(_ jsonString: String) throws -> (city: City, rng: UInt32) {
    if jsonString.isEmpty {
      throw CityCodecError.invalid("Save data must be a non-empty string")
    }
    if jsonString.utf16.count > MAX_SAVE_CHARS {
      throw CityCodecError.invalid("Save data exceeds maximum allowed size")
    }
    guard let rawData = jsonString.data(using: .utf8) else {
      throw CityCodecError.invalid("Malformed JSON save data")
    }
    let parsed: Any
    do {
      parsed = try JSONSerialization.jsonObject(with: rawData, options: [])
    } catch {
      throw CityCodecError.invalid("Malformed JSON save data")
    }
    guard let data = parsed as? [String: Any] else {
      throw CityCodecError.invalid("Invalid save payload")
    }
    return try decodeCity(dictionary: data)
  }

  static func decodeCity(dictionary data: [String: Any]) throws -> (city: City, rng: UInt32) {
    guard let version = strictInt(data["v"]), version == 1 || version == 2 || version == 3 else {
      let rawV = data["v"].map { String(describing: $0) } ?? "undefined"
      throw CityCodecError.invalid("Unsupported save version: \(rawV)")
    }

    let terrainId: String
    if let rawTerrain = data["terrainId"], !(rawTerrain is NSNull) {
      guard let id = rawTerrain as? String, isValidTerrainId(id) else {
        throw CityCodecError.invalid("Unknown terrain")
      }
      terrainId = id
    } else {
      terrainId = "azure"
    }

    let city = City(starter: false, terrainId: terrainId)
    if let rawCenter = data["center"], !(rawCenter is NSNull) {
      guard
        let arr = rawCenter as? [Any],
        arr.count == 2,
        let cx = strictFiniteDouble(arr[0]),
        let cz = strictFiniteDouble(arr[1]),
        cx >= 0, cx < Double(kGridN),
        cz >= 0, cz < Double(kGridN)
      else {
        throw CityCodecError.invalid("Invalid city center")
      }
      city.center = GridPoint(Int(floor(cx)), Int(floor(cz)))
    }

    // Decode surface type + level (v1: 4-bit type, v2: 5-bit type, v3: 6-bit type).
    guard
      let rle = data["rle"] as? [Any],
      !rle.isEmpty,
      (rle.count & 1) == 0,
      rle.count <= kGridLen * 2
    else {
      throw CityCodecError.invalid("Invalid RLE grid data")
    }

    var offset = 0
    let bits = version + 3
    let typeMask = (1 << bits) - 1
    let maxPacked = version == 3 ? 511 : 255
    var i = 0
    while i < rle.count {
      guard let val = strictInt(rle[i]), val >= 0, val <= maxPacked else {
        throw CityCodecError.invalid("Invalid packed tile value")
      }
      guard let count = strictInt(rle[i + 1]), count > 0, offset + count <= kGridLen else {
        throw CityCodecError.invalid("Corrupted RLE grid data")
      }
      let t = val & typeMask
      let lv = val >> bits
      if !VALID_SURFACE_TYPES.contains(t) || lv > 5 {
        throw CityCodecError.invalid("Invalid tile type or level in save data")
      }
      let tByte = UInt8(t)
      let lvByte = UInt8(lv)
      let end = offset + count
      for j in offset..<end {
        city.type[j] = tByte
        city.level[j] = lvByte
      }
      offset = end
      i += 2
    }

    if offset != kGridLen {
      throw CityCodecError.invalid("Incomplete grid data: expected \(kGridLen), got \(offset)")
    }

    let styleCount = BridgeStyles.names.count
    if version == 3, let rawViaduct = data["viaduct"] {
      try decodeLayerRle(
        rawViaduct,
        &city.viaduct,
        { $0 == 0 || $0 == 18 || $0 == 46 || $0 == 62 },
        "viaduct"
      )
    }
    if version == 3, let rawFast = data["fast"] {
      try decodeLayerRle(rawFast, &city.fast, { $0 >= 0 && $0 <= 2 }, "fast")
    }
    if version == 3, let rawPipe = data["pipe"] {
      try decodeLayerRle(rawPipe, &city.pipe, { $0 == 0 || $0 == 1 }, "pipe")
    }
    if version == 3, let rawBridgeStyle = data["bridgeStyle"] {
      try decodeLayerRle(
        rawBridgeStyle,
        &city.bridgeStyle,
        { $0 >= 0 && $0 < styleCount },
        "bridgeStyle"
      )
    }
    if version == 3, let rawUpperBridgeStyle = data["upperBridgeStyle"] {
      try decodeLayerRle(
        rawUpperBridgeStyle,
        &city.upperBridgeStyle,
        { $0 >= 0 && $0 < styleCount },
        "upperBridgeStyle"
      )
    }
    if version == 3 {
      try decodeLayerRle(data["site"], &city.site, { $0 >= 0 && $0 <= 254 }, "site")
      try Sites.validateSites(city)
    }
    if version >= 2 {
      if let rawBuildMonths = data["buildMonths"] {
        try decodeLayerRle(
          rawBuildMonths,
          &city.buildMonths,
          { $0 >= 0 && $0 <= 4 },
          "buildMonths"
        )
      }
      if let rawCrossing = data["crossing"] {
        try decodeLayerRle(rawCrossing, &city.crossing, { $0 >= 0 && $0 <= 2 }, "crossing")
        for idx in 0..<kGridLen {
          if city.crossing[idx] != 0 && !isRoadType(Int(city.type[idx])) {
            throw CityCodecError.invalid("Invalid road overpass")
          }
        }
      }
      try decodeLayerRle(
        data["over"],
        &city.over,
        { $0 == 0 || $0 == TILE.ELEVATED_FREEWAY },
        "over"
      )
      try decodeLayerRle(
        data["bus"],
        &city.bus,
        { $0 == 0 || $0 == TILE.BUS_STOP },
        "bus"
      )
      try decodeLayerRle(
        data["under"],
        &city.under,
        {
          $0 == 0 || $0 == TILE.SUBWAY_TUNNEL || $0 == TILE.SUBWAY_STATION || $0 == TILE.PORTAL
        },
        "under"
      )
      try decodeLayerRle(data["dir"], &city.dir, { $0 >= 0 && $0 <= 3 }, "dir")
    }

    let terrain = city.terrain
    for idx in 0..<kGridLen {
      let t = Int(city.type[idx])
      let bs = city.bridgeStyle[idx]
      let ubs = city.upperBridgeStyle[idx]
      if (bs != 0 || ubs != 0)
        && (!terrain.water(idx % kGridN, idx / kGridN)
          || (bs != 0 && !isRoadType(t) && t != TILE.RAIL)
          || (ubs != 0 && city.over[idx] == 0 && city.viaduct[idx] == 0))
      {
        throw CityCodecError.invalid("Invalid bridge style location")
      }
      if city.fast[idx] != 0 && t != 17 && t != 18 && city.crossing[idx] == 0 {
        throw CityCodecError.invalid("Invalid express track")
      }
      if Int(city.under[idx]) == 37 && t != 17 {
        throw CityCodecError.invalid("Invalid rail portal")
      }
      if city.viaduct[idx] != 0
        && (city.over[idx] != 0
          || city.site[idx] != 0
          || city.crossing[idx] != 0
          || (t != 0 && !isRoadType(t) && t != TILE.RAIL))
      {
        throw CityCodecError.invalid("Invalid elevated rail")
      }
    }

    if let rawName = data["name"] {
      guard let name = rawName as? String else {
        throw CityCodecError.invalid("Invalid city name in save data")
      }
      city.name = name.isEmpty ? "Port Azure" : String(name.prefix(64))
    } else {
      city.name = "Port Azure"
    }

    for key in ["month", "money", "tax", "peak", "revision"] {
      if let raw = data[key], strictFiniteDouble(raw) == nil {
        throw CityCodecError.invalid("Invalid numeric field: \(key)")
      }
    }

    if let month = strictFiniteDouble(data["month"]), month >= 0 {
      city.month = clampFloorNonNegativeInt(month)
    } else {
      city.month = 0
    }
    if let money = strictFiniteDouble(data["money"]) {
      city.money = clampToInt(money)
    } else {
      city.money = 4500
    }
    if let tax = strictFiniteDouble(data["tax"]) {
      city.tax = clampToInt(tax)
    } else {
      city.tax = 9
    }
    if let peak = strictFiniteDouble(data["peak"]), peak >= 0 {
      city.peak = clampFloorNonNegativeInt(peak)
    } else {
      city.peak = 0
    }
    if let revision = strictFiniteDouble(data["revision"]), revision >= 0 {
      city.revision = clampFloorNonNegativeInt(revision)
    } else {
      city.revision = 0
    }

    let rng: UInt32
    if let rawRng = strictFiniteDouble(data["rng"]), rawRng == floor(rawRng) {
      rng = toUInt32(rawRng)
    } else {
      rng = kDefaultRng
    }

    city.neighbors = try Intercity.readNeighbors(data["neighbors"])
    if let rawMilestones = data["milestones"], !(rawMilestones is NSNull) {
      guard let items = rawMilestones as? [Any], items.count <= 64 else {
        throw CityCodecError.invalid("Invalid milestones data")
      }
      var parsed: Set<Int> = []
      for item in items {
        guard let val = strictInt(item), val > 0 else {
          throw CityCodecError.invalid("Invalid milestone value")
        }
        parsed.insert(val)
      }
      city.restoreClaimedMilestones(parsed)
    }
    try Municipal.restoreCivicData(city, data)
    return (city: city, rng: rng)
  }
}
