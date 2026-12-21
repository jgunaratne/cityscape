import Foundation

enum SessionMode: String, Equatable, Hashable {
  case room
  case away
  case solo
}

struct SessionBuildResult: Equatable {
  var remote: Bool
  var cost: Int
  var tiles: [Int]
  var error: String
}

struct SessionUndoResult: Equatable {
  var remote: Bool
  var ok: Bool
}

struct SessionTaxResult: Equatable {
  var remote: Bool
  var sent: Bool
}

struct SessionSpeedResult: Equatable {
  var remote: Bool
  var rememberPrior: Bool
  var error: String
}

struct SessionPolicyResult: Equatable {
  var remote: Bool
  var ok: Bool
}

// Routes player mutations across solo play, shared multiplayer rooms, and
// server-owned Autopilot sessions so UI handlers do not repeat 3-way branching.
@MainActor
final class GameSession {
  private let getCity: () -> City
  private let room: MultiplayerClient
  private let away: AwayModeClient

  init(
    getCity: @escaping () -> City,
    room: MultiplayerClient,
    away: AwayModeClient
  ) {
    self.getCity = getCity
    self.room = room
    self.away = away
  }

  var mode: SessionMode {
    if room.state != nil { return .room }
    if away.active { return .away }
    return .solo
  }

  func build(
    tool: Int,
    indices: [Int],
    size: Int,
    bridgeStyle: Int = 0
  ) -> SessionBuildResult {
    let city = getCity()
    if room.state != nil {
      let check = city.quote(tool, indices, size, bridgeStyle)
      if !check.error.isEmpty {
        return SessionBuildResult(remote: true, cost: 0, tiles: [], error: check.error)
      }
      room.send(
        "build",
        [
          "tool": tool,
          "indices": indices,
          "size": size,
          "bridgeStyle": bridgeStyle,
        ]
      )
      return SessionBuildResult(remote: true, cost: 0, tiles: [], error: "")
    }
    if away.active {
      let q = city.quote(tool, indices, size, bridgeStyle)
      if !q.error.isEmpty {
        return SessionBuildResult(remote: true, cost: 0, tiles: [], error: q.error)
      }
      away.edit(
        "build",
        [
          "tool": tool,
          "indices": indices,
          "size": size,
          "bridgeStyle": bridgeStyle,
          "cost": q.cost,
          "count": q.tiles.count,
          "cleared": q.cleared.count,
        ]
      )
      return SessionBuildResult(remote: true, cost: 0, tiles: [], error: "")
    }
    let result = city.build(tool, indices, size, bridgeStyle)
    return SessionBuildResult(
      remote: false,
      cost: result.cost,
      tiles: result.tiles,
      error: result.error
    )
  }

  func build(
    tool: Int,
    index: Int,
    size: Int,
    bridgeStyle: Int = 0
  ) -> SessionBuildResult {
    build(tool: tool, indices: [index], size: size, bridgeStyle: bridgeStyle)
  }

  func undo() -> SessionUndoResult {
    if away.active {
      away.edit("undo")
      return SessionUndoResult(remote: true, ok: true)
    }
    if room.state != nil {
      room.send("undo")
      return SessionUndoResult(remote: true, ok: true)
    }
    return SessionUndoResult(remote: false, ok: getCity().undo())
  }

  func setTax(_ value: Int) -> SessionTaxResult {
    if room.state != nil {
      if !room.leader { return SessionTaxResult(remote: true, sent: false) }
      room.send("tax", ["value": value])
      return SessionTaxResult(remote: true, sent: true)
    }
    if away.active {
      away.edit("tax", ["value": value])
      return SessionTaxResult(remote: true, sent: true)
    }
    let city = getCity()
    city.tax = value
    city.refresh()
    return SessionTaxResult(remote: false, sent: true)
  }

  func setSpeed(_ value: Int) -> SessionSpeedResult {
    if room.state != nil {
      if !room.leader {
        return SessionSpeedResult(
          remote: true,
          rememberPrior: false,
          error: "Only the host can change speed."
        )
      }
      room.send("speed", ["value": value])
      return SessionSpeedResult(remote: true, rememberPrior: false, error: "")
    }
    if away.active {
      away.edit("speed", ["value": value])
      return SessionSpeedResult(remote: true, rememberPrior: true, error: "")
    }
    return SessionSpeedResult(remote: false, rememberPrior: true, error: "")
  }

  func setPolicy(_ key: String, _ value: Any) -> SessionPolicyResult {
    if room.state != nil {
      if room.leader {
        room.send("policy", ["key": key, "value": value])
      }
      return SessionPolicyResult(remote: true, ok: true)
    }
    if away.active {
      away.edit("policy", ["key": key, "value": value])
      return SessionPolicyResult(remote: true, ok: true)
    }
    return SessionPolicyResult(remote: false, ok: getCity().setPolicy(key, value))
  }

  func setPolicy(_ key: CityPolicyKey, _ value: Any) -> SessionPolicyResult {
    setPolicy(key.rawValue, value)
  }
}
