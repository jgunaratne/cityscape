import Foundation

// MARK: Types

protocol LotCoord {
  var x: Int { get }
  var z: Int { get }
}

final class CommuteModel {
  var lotCount: Int = 0
  var lotCap: Int = 0
  var compCount: Int = 0
  var compCap: Int = 0
  var stopCap: Int = 0
  var covCount: Int = 0
  var covCap: Int = 0
  var totalPop: Int = 0
  var totalJobs: Int = 0
  var evaluated: Bool = false

  var lotSlot: [Int32]
  var tileStamp: [Int32]
  var lotCompPos: [Int32]

  var lotPop: [Double] = []
  var lotJobs: [Double] = []
  var lotRailShare: [Double] = []
  var lotBusShare: [Double] = []
  var lotRailFit: [Double] = []
  var lotRailJobShare: [Double] = []
  var lotBusJobShare: [Double] = []
  var lotEffBus: [Double] = []
  var lotEffTrain: [Double] = []
  var lotEffSub: [Double] = []
  var lotEffCom: [Double] = []
  var lotEffInd: [Double] = []

  var compStopHead: [Int32] = []
  var compActiveStops: [Int32] = []
  var compPop: [Double] = []
  var compJobs: [Double] = []
  var compResScale: [Double] = []
  var compJobScale: [Double] = []

  var stopNext: [Int32] = []

  var covComp: [Int32] = []
  var covLot: [Int32] = []
  var covMode: [UInt8] = []

  init() {
    self.lotSlot = [Int32](repeating: -1, count: kGridLen)
    self.tileStamp = [Int32](repeating: 0, count: kGridLen)
    self.lotCompPos = [Int32](repeating: 0, count: kGridLen)
  }
}

struct CommuteSummary: Equatable {
  var riders: Int
  var totalPop: Int
  var totalJobs: Int
  var effResBusSum: Double
  var effResTrainSum: Double
  var effResSubSum: Double
  var effResRoutable: Int
  var effComTransitSum: Double
  var effIndTransitSum: Double
}

// MARK: Commute Simulation

enum CommuteSim {
  private static let busStop: Int = 16
  private static let trainStation: Int = 18
  private static let subwayStation: Int = 20

  private static let busRadius: Int = 5
  private static let trainRadius: Int = 9
  private static let subwayRadius: Int = 8
  private static let hubRadius: Int = 10

  private static let busShare: Double = 0.18
  private static let trainShare: Double = 0.3
  private static let subwayShare: Double = 0.37
  private static let maxBusShare: Double = 0.22
  private static let maxRailShare: Double = 0.68

  @inline(__always)
  private static func boxCovered(_ sat: [Int32], _ x: Int, _ z: Int, _ radius: Int) -> Bool {
    let left = x > radius ? x - radius : 0
    let right = x + radius + 1 < kGridN ? x + radius + 1 : kGridN
    let a = (z > radius ? z - radius : 0) * kSatStride
    let b = (z + radius + 1 < kGridN ? z + radius + 1 : kGridN) * kSatStride
    return Int(sat[b + right]) - Int(sat[b + left]) - Int(sat[a + right]) + Int(sat[a + left]) > 0
  }

  @inline(__always)
  private static func lotValueAt(_ sat: [Int32], _ x: Int, _ z: Int) -> Int {
    let p = z * kSatStride + x
    return Int(sat[p + kSatStride + 1]) - Int(sat[p + 1]) - Int(sat[p + kSatStride]) + Int(sat[p])
  }

  @inline(__always)
  static func stopRadius(_ kind: Int) -> Int {
    if kind == busStop { return busRadius }
    if kind == trainStation { return trainRadius }
    return subwayRadius
  }

  static func createCommuteModel() -> CommuteModel {
    CommuteModel()
  }

  private static func ensureLotCap(_ model: CommuteModel, _ needed: Int) {
    if needed <= model.lotCap { return }
    let cap = max(max(needed, model.lotCap * 2), 256)
    model.lotCap = cap
    model.lotPop = [Double](repeating: 0, count: cap)
    model.lotJobs = [Double](repeating: 0, count: cap)
    model.lotRailShare = [Double](repeating: 0, count: cap)
    model.lotBusShare = [Double](repeating: 0, count: cap)
    model.lotRailFit = [Double](repeating: 0, count: cap)
    model.lotRailJobShare = [Double](repeating: 0, count: cap)
    model.lotBusJobShare = [Double](repeating: 0, count: cap)
    model.lotEffBus = [Double](repeating: 0, count: cap)
    model.lotEffTrain = [Double](repeating: 0, count: cap)
    model.lotEffSub = [Double](repeating: 0, count: cap)
    model.lotEffCom = [Double](repeating: 0, count: cap)
    model.lotEffInd = [Double](repeating: 0, count: cap)
  }

  private static func ensureCompCap(_ model: CommuteModel, _ needed: Int) {
    if needed <= model.compCap { return }
    let cap = max(max(needed, model.compCap * 2), 64)
    model.compCap = cap
    model.compStopHead = [Int32](repeating: 0, count: cap)
    model.compActiveStops = [Int32](repeating: 0, count: cap)
    model.compPop = [Double](repeating: 0, count: cap)
    model.compJobs = [Double](repeating: 0, count: cap)
    model.compResScale = [Double](repeating: 0, count: cap)
    model.compJobScale = [Double](repeating: 0, count: cap)
  }

  private static func ensureStopCap(_ model: CommuteModel, _ needed: Int) {
    if needed <= model.stopCap { return }
    let cap = max(max(needed, model.stopCap * 2), 128)
    model.stopCap = cap
    model.stopNext = [Int32](repeating: 0, count: cap)
  }

  private static func growCovCap(_ model: CommuteModel) {
    let cap = max(model.covCap * 2, 512)
    var nextComp = [Int32](repeating: 0, count: cap)
    var nextLot = [Int32](repeating: 0, count: cap)
    var nextMode = [UInt8](repeating: 0, count: cap)
    let count = model.covCount
    if count > 0 {
      for i in 0..<count {
        nextComp[i] = model.covComp[i]
        nextLot[i] = model.covLot[i]
        nextMode[i] = model.covMode[i]
      }
    }
    model.covCap = cap
    model.covComp = nextComp
    model.covLot = nextLot
    model.covMode = nextMode
  }

  /// Indexes which occupied lots fall within each connected transit component's
  /// stop catchment without double counting overlapping stops on the same network.
  static func buildCommuteIndex<C: LotCoord>(
    _ model: CommuteModel,
    _ addresses: [C],
    _ activeStops: [ActiveStop],
    _ compMeta: [CompMeta]
  ) {
    let lotCount = addresses.count
    let compCount = compMeta.count
    let stopCount = activeStops.count

    model.lotCount = lotCount
    model.compCount = compCount
    model.covCount = 0
    model.evaluated = false

    ensureLotCap(model, lotCount)
    ensureCompCap(model, compCount)
    ensureStopCap(model, stopCount)

    for i in 0..<kGridLen {
      model.lotSlot[i] = -1
    }
    for s in 0..<lotCount {
      let addr = addresses[s]
      model.lotSlot[addr.z * kGridN + addr.x] = Int32(s)
    }

    if compCount == 0 || stopCount == 0 || lotCount == 0 {
      for c in 0..<compCount {
        model.compActiveStops[c] = 0
      }
      return
    }

    for c in 0..<compCount {
      model.compStopHead[c] = -1
      model.compActiveStops[c] = 0
    }
    for s in stride(from: stopCount - 1, through: 0, by: -1) {
      let c = activeStops[s].compIdx
      model.stopNext[s] = model.compStopHead[c]
      model.compStopHead[c] = Int32(s)
    }

    for i in 0..<kGridLen {
      model.tileStamp[i] = 0
    }
    var covCount = 0

    for c in 0..<compCount {
      let stamp = Int32(c + 1)
      let c32 = Int32(c)
      var activeCount: Int32 = 0
      var s = Int(model.compStopHead[c])
      while s != -1 {
        let st = activeStops[s]
        let sx = st.idx % kGridN
        let sz = st.idx / kGridN
        let r = stopRadius(st.kind)
        let x0 = sx > r ? sx - r : 0
        let x1 = sx + r < kGridN ? sx + r : kGridN - 1
        let z0 = sz > r ? sz - r : 0
        let z1 = sz + r < kGridN ? sz + r : kGridN - 1

        var touchedLot = false
        for z in z0...z1 {
          let row = z * kGridN
          for x in x0...x1 {
            let tile = row + x
            let slot = model.lotSlot[tile]
            if slot < 0 { continue }
            touchedLot = true
            if model.tileStamp[tile] != stamp {
              model.tileStamp[tile] = stamp
              if covCount >= model.covCap {
                model.covCount = covCount
                growCovCap(model)
              }
              model.lotCompPos[tile] = Int32(covCount)
              model.covComp[covCount] = c32
              model.covLot[covCount] = slot
              model.covMode[covCount] = UInt8(st.kind)
              covCount += 1
            } else if st.kind == subwayStation {
              model.covMode[Int(model.lotCompPos[tile])] = UInt8(subwayStation)
            }
          }
        }
        if touchedLot { activeCount += 1 }
        s = Int(model.stopNext[s])
      }
      model.compActiveStops[c] = activeCount
    }
    model.covCount = covCount
  }

  /// Evaluates per-component ridership and service-to-jobs adequacy, then populates
  /// per-lot effective transit shares and coverage metrics for traffic, happiness,
  /// RCI demand, and building growth.
  @discardableResult
  static func evaluateCommuteService<C: LotCoord>(
    _ model: CommuteModel,
    _ city: City,
    _ addresses: [C],
    _ compMeta: [CompMeta],
    _ routableRes: [UInt8]? = nil
  ) -> CommuteSummary {
    let nLots = addresses.count
    let nComp = compMeta.count

    var totalPop = 0
    var totalJobs = 0
    let satPop = city.satPop
    let satJobs = city.satJobs

    for s in 0..<nLots {
      let addr = addresses[s]
      let p = lotValueAt(satPop, addr.x, addr.z)
      let j = lotValueAt(satJobs, addr.x, addr.z)
      model.lotPop[s] = Double(p)
      model.lotJobs[s] = Double(j)
      totalPop += p
      totalJobs += j
    }

    if nLots > 0 {
      for s in 0..<nLots {
        model.lotRailShare[s] = 0
        model.lotBusShare[s] = 0
        model.lotRailFit[s] = 0
        model.lotRailJobShare[s] = 0
        model.lotBusJobShare[s] = 0
        model.lotEffBus[s] = 0
        model.lotEffTrain[s] = 0
        model.lotEffSub[s] = 0
        model.lotEffCom[s] = 0
        model.lotEffInd[s] = 0
      }
    }

    var riders = 0.0
    if nComp > 0 && model.covCount > 0 && totalPop > 0 && totalJobs > 0 {
      for c in 0..<nComp {
        model.compPop[c] = 0
        model.compJobs[c] = 0
        model.compResScale[c] = 0
        model.compJobScale[c] = 0
      }

      for k in 0..<model.covCount {
        let c = Int(model.covComp[k])
        let slot = Int(model.covLot[k])
        model.compPop[c] += model.lotPop[slot]
        model.compJobs[c] += model.lotJobs[slot]
      }

      for c in 0..<nComp {
        if model.compActiveStops[c] < 2 { continue }
        let cPop = model.compPop[c]
        let cJob = model.compJobs[c]
        if cPop <= 0 || cJob <= 0 { continue }

        let meta = compMeta[c]
        var capPerStop = 1800.0
        var flowFactor = 0.35
        var localFactor = 0.04
        if meta.kind == trainStation {
          capPerStop = 9000.0
          flowFactor = 0.55
          localFactor = 0.06
        } else if meta.kind == subwayStation {
          capPerStop = 16000.0
          flowFactor = 0.65
          localFactor = 0.07
        }
        if let express = meta.express, express != 0 {
          capPerStop *= 1.0 + express
          flowFactor *= 1.0 + 0.36 * express
          localFactor *= 1.0 + 0.22 * express
        }

        let matchedPop = min(cPop, cJob * 1.65)
        let matchedJob = min(cJob, cPop * 1.35)
        let rawRiders =
          min(cPop, cJob * 1.35) * flowFactor + (matchedPop + matchedJob) * localFactor
        let compCap = capPerStop * Double(meta.stopCount)
        riders += min(compCap, rawRiders)

        let capFit = rawRiders > compCap ? compCap / rawRiders : 1.0
        let jobFit = min(1.0, cJob / max(1.0, cPop * 0.5))
        let popFit = min(1.0, cPop / max(1.0, cJob * 1.2))
        model.compResScale[c] = jobFit * capFit
        model.compJobScale[c] = popFit * capFit
      }

      for k in 0..<model.covCount {
        let c = Int(model.covComp[k])
        let resScale = model.compResScale[c]
        let jobScale = model.compJobScale[c]
        if resScale <= 0 && jobScale <= 0 { continue }

        let slot = Int(model.covLot[k])
        let mode = Int(model.covMode[k])
        let express = compMeta[c].express ?? 0.0
        let modeShare: Double
        if mode == busStop {
          modeShare = busShare
        } else if mode == trainStation {
          modeShare = trainShare * (1.0 + 0.25 * express)
        } else {
          modeShare = subwayShare * (1.0 + 0.2 * express)
        }

        if resScale > 0 && model.lotPop[slot] > 0 {
          if mode == busStop {
            model.lotBusShare[slot] = min(
              maxBusShare,
              model.lotBusShare[slot] + modeShare * resScale
            )
            model.lotEffBus[slot] = min(1.0, model.lotEffBus[slot] + resScale)
          } else {
            model.lotRailShare[slot] = min(
              maxRailShare,
              model.lotRailShare[slot] + modeShare * resScale
            )
            model.lotRailFit[slot] = min(1.0, model.lotRailFit[slot] + resScale)
            if mode == trainStation {
              model.lotEffTrain[slot] = min(1.0, model.lotEffTrain[slot] + resScale)
            } else {
              model.lotEffSub[slot] = min(1.0, model.lotEffSub[slot] + resScale)
            }
          }
        }

        if jobScale > 0 && model.lotJobs[slot] > 0 {
          if mode == busStop {
            model.lotBusJobShare[slot] = min(
              maxBusShare,
              model.lotBusJobShare[slot] + modeShare * jobScale
            )
          } else {
            model.lotRailJobShare[slot] = min(
              maxRailShare,
              model.lotRailJobShare[slot] + modeShare * jobScale
            )
          }
          let weight: Double
          if mode == busStop {
            weight = 0.65
          } else if mode == trainStation {
            weight = 0.85 * (1.0 + 0.15 * express)
          } else {
            weight = 1.0 * (1.0 + 0.1 * express)
          }
          let contrib = weight * jobScale
          model.lotEffCom[slot] = min(1.0, model.lotEffCom[slot] + contrib)
          model.lotEffInd[slot] = min(1.0, model.lotEffInd[slot] + contrib)
        }
      }
    }

    var effResBusSum = 0.0
    var effResTrainSum = 0.0
    var effResSubSum = 0.0
    var effResRoutable = 0
    var effComTransitSum = 0.0
    var effIndTransitSum = 0.0
    let satTransit = city.satTransit

    for s in 0..<nLots {
      let addr = addresses[s]
      let x = addr.x
      let z = addr.z
      let idx = z * kGridN + x
      let t = Int(city.type[idx])
      if isHome(t) {
        effResBusSum += model.lotEffBus[s]
        effResTrainSum += model.lotEffTrain[s]
        effResSubSum += model.lotEffSub[s]
        if let rr = routableRes, rr[idx] != 0 {
          effResRoutable += 1
        } else if model.lotRailFit[s] > 0 {
          effResRoutable += 1
        }
      }
      if isShop(t) {
        let hub = totalPop > 0 && boxCovered(satTransit, x, z, hubRadius) ? 0.85 : 0.0
        effComTransitSum += min(1.0, model.lotEffCom[s] + hub)
      } else if isFactory(t) {
        effIndTransitSum += model.lotEffInd[s]
      }
    }

    model.totalPop = totalPop
    model.totalJobs = totalJobs
    model.evaluated = true

    return CommuteSummary(
      riders: Int(floor(riders + 0.5)),
      totalPop: totalPop,
      totalJobs: totalJobs,
      effResBusSum: effResBusSum,
      effResTrainSum: effResTrainSum,
      effResSubSum: effResSubSum,
      effResRoutable: effResRoutable,
      effComTransitSum: effComTransitSum,
      effIndTransitSum: effIndTransitSum
    )
  }
}
