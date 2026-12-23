import Foundation

// MARK: Shared Enums

// Defined here (matching src/shared/capacity.ts) so Protocol.swift compiles standalone.
enum GrowthIssue: String, Codable, Equatable, Hashable {
  case utilities
  case access
  case happiness
}

enum PlanSource: String, Codable, Equatable, Hashable {
  case gemini
  case local
  case fallback
  case template
}

enum PilotMode: String, Codable, Equatable, Hashable {
  case local
  case gemini
}

// MARK: Planning Payloads

struct PlanAction: Codable, Equatable, Hashable {
  var tool: Int
  var indices: [Int]
}

struct DistrictBuildPlan: Codable, Equatable, Hashable {
  var actions: [PlanAction]
  var anchors: [Int]
  var cost: Int
  var reserve: Int
  var recovery: GrowthIssue? = nil
  var priorPower: Int? = nil
  var priorWater: Int? = nil
}

struct DistrictPlan: Codable, Equatable, Hashable {
  var actions: [PlanAction]
  var anchors: [Int]
  var cost: Int
  var reserve: Int
  var recovery: GrowthIssue? = nil
  var priorPower: Int? = nil
  var priorWater: Int? = nil
  var id: String? = nil
  var name: String
  var center: [Double]
  var blocks: Int
  var source: PlanSource? = nil
  var reason: String? = nil
  var residents: Int? = nil
  var jobs: Int? = nil
  var summary: String? = nil
  var score: Double? = nil
  var addedPower: Int? = nil
  var addedWater: Int? = nil
  var error: String? = nil
}

struct PlanStroke: Codable, Equatable, Hashable {
  var tool: Int
  var indices: [Int]
  var label: String? = nil
  var index: Int? = nil
  var total: Int? = nil
  var expectedCost: Int? = nil
  var connectAnchors: [Int]? = nil
  var anchorLayer: String? = nil
  var requireConnected: Bool? = nil
  var onViaduct: Bool? = nil
  var onRail: Bool? = nil
  var upgradeRail: Bool? = nil
  var allowCrossing: Bool? = nil
}

// MARK: Away Pilot Payloads

struct PilotReport: Codable, Equatable, Hashable {
  var month: Int
  var pop: Int
  var funds: Int
  var actions: [String]
  var turns: Int
  var months: Int
  var growth: Int
  var balance: Int
}

struct PilotStatus: Codable, Equatable, Hashable {
  var mode: PilotMode
  var limit: Int? = nil
  var turns: Int
  var paused: String
  var report: PilotReport? = nil
  var geminiCalls: Int
  var serverNow: Double
  var nextAt: Double? = nil
  var scheduledAt: Double? = nil
  var canResume: Bool
  var planning: Bool
  var stroke: PlanStroke? = nil
  var site: Int? = nil
  var save: String? = nil
  var speed: Int? = nil
}

// MARK: Multiplayer Room Payloads

struct RoomPlayer: Codable, Equatable, Hashable, Identifiable {
  var id: String
  var name: String
}

struct RoomState: Codable, Equatable, Hashable {
  var op: String? = nil
  var save: String
  var code: String
  var you: String
  var leader: String
  var players: [RoomPlayer]
  var speed: Int
  var progress: Double
  var bot: Bool
  var gemini: Bool
  var activity: String
  var soundTool: Int? = nil
}
