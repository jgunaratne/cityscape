import Foundation

// MARK: Types

struct SpanInfo: Equatable {
  var style: Int
  var ew: Bool
  var start: Int
  var length: Int
  var edge: Float
  var deck: Float
}

// MARK: BridgeRuns

/// Span markers are renderer-only. A crossing is divided at turns, junctions,
/// changes of deck width or height, and at the ends of the chosen finish.
enum BridgeRuns {
  static let AZURE_SPAN: UInt16 = 6
  static let STRAIT_SPAN: UInt16 = 7

  private static let edges: [Float] = [0, 0.349, 0.45, 0.42, 0.45, 0.393]
  private static let decks: [Float] = [0, 0.055, 0.07, 0.108, 0.93, 0.928]

  @inline(__always)
  private static func connects(mode: Int, _ t: Int) -> Bool {
    switch mode {
    case 1, 2:
      return RoadTopology.isStreet(t)
    case 3:
      return RoadTopology.isRail(t)
    case 4:
      return t == 15
    case 5:
      return t == 46 || t == 18 || t == 62
    default:
      return false
    }
  }

  private static func original(
    _ city: City,
    _ x: Int,
    _ start: Int,
    _ end: Int,
    _ requireRoad: (Int) -> Bool
  ) -> Bool {
    for z in stride(from: start, through: end, by: 1) {
      let i = z * kGridN + x
      if !requireRoad(city.type.safe(i))
        || city.over.safe(i) != 0
        || city.viaduct.safe(i) != 0
        || city.crossing.safe(i) != 0
        || city.bridgeStyle.safe(i) != 0
      {
        return false
      }
    }
    return true
  }

  static func bridgeRuns(_ city: City) -> [UInt16] {
    var runs = [UInt16](repeating: 0, count: kGridLen)
    let surface = city.bridgeStyle
    let upper = city.upperBridgeStyle

    for i in 0..<runs.count {
      let surfStyle = Int(surface[i])
      let upStyle = Int(upper[i])
      if surfStyle == 0 && upStyle == 0 { continue }
      let overVal = Int(city.over[i])
      let viaVal = Int(city.viaduct[i])
      let high = overVal != 0 ? overVal : viaVal
      let style = high != 0 ? upStyle : surfStyle
      if style == 0 || (high == 0 && city.crossing[i] != 0) || city.railRamps[i] != 0 {
        continue
      }
      let type = high != 0 ? high : Int(city.type[i])
      let mode: Int
      let layer: [UInt8]
      if overVal != 0 {
        mode = 4
        layer = city.over
      } else if viaVal != 0 {
        mode = 5
        layer = city.viaduct
      } else {
        mode = RoadTopology.isRail(type) ? 3 : (type == 1 ? 1 : 2)
        layer = city.type
      }
      let x = i % kGridN
      let z = i / kGridN
      let east =
        (x > 0 && connects(mode: mode, Int(layer[i - 1])))
        || (x < kGridN - 1 && connects(mode: mode, Int(layer[i + 1])))
      let south =
        (z > 0 && connects(mode: mode, Int(layer[i - kGridN])))
        || (z < kGridN - 1 && connects(mode: mode, Int(layer[i + kGridN])))
      if east && south { continue }
      let ew = mode == 5 ? (east || !south) : RoadTopology.axis(city, x, z, i, type)
      runs[i] = UInt16(truncatingIfNeeded: (mode << 12) | (ew ? 8 : 0) | style)
    }

    // Split long sea crossings into evenly sized spans. Storing position and
    // length on every tile makes a remote edit invalidate both ends of a cable.
    for i in 0..<runs.count {
      let key = runs[i]
      if key == 0 || (key & 0xf00) != 0 { continue }
      let ew = (key & 8) != 0
      let step = ew ? 1 : kGridN
      let available = ew ? (kGridN - (i % kGridN)) : (kGridN - (i / kGridN))
      var count = 1
      while count < available && runs[i + count * step] == key {
        count += 1
      }
      let spans = (count + 11) / 12
      var first = 0
      for n in 1...spans {
        let end = Int(floor(Double(n * count) / Double(spans) + 0.5))
        for j in stride(from: first, to: end, by: 1) {
          runs[i + j * step] |= UInt16(((j - first) << 4) | ((end - first) << 8))
        }
        first = end
      }
    }

    if city.terrainId == "sf" && original(city, 47, 47, 55, RoadTopology.isStreet) {
      for z in 47...55 { runs[z * kGridN + 47] = STRAIT_SPAN }
    }
    if city.terrainId == "azure" && original(city, 78, 84, 90, { $0 == 1 }) {
      for z in 84...90 { runs[z * kGridN + 78] = AZURE_SPAN }
    }
    return runs
  }

  static func spanInfo(_ code: UInt16) -> SpanInfo? {
    let c = Int(code)
    let mode = c >> 12
    if mode == 0 || mode >= edges.count { return nil }
    return SpanInfo(
      style: c & 7,
      ew: (c & 8) != 0,
      start: (c >> 4) & 15,
      length: (c >> 8) & 15,
      edge: edges[mode],
      deck: decks[mode]
    )
  }
}
