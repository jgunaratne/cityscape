import Foundation
import SwiftUI

// MARK: Report and Layer Types

enum CivicLayerKey: String, CaseIterable, Identifiable, Equatable, Hashable {
  case density
  case landValue
  case pollution
  case education
  case health
  case safety
  case parks
  case rail

  var id: String { rawValue }

  var title: String {
    switch self {
    case .density: return "Density"
    case .landValue: return "Land value"
    case .pollution: return "Air quality"
    case .education: return "Education"
    case .health: return "Health"
    case .safety: return "Safety"
    case .parks: return "Parks"
    case .rail: return "Transit access"
    }
  }
}

enum ReportTab: String, CaseIterable, Identifiable, Equatable, Hashable {
  case budget
  case funding
  case trends

  var id: String { rawValue }

  var title: String {
    switch self {
    case .budget: return "Now"
    case .funding: return "Funding"
    case .trends: return "Over time"
    }
  }
}

struct LayerKeyInfo: Equatable {
  let key: CivicLayerKey
  let title: String
  let isDensity: Bool
}

struct ZoneScoreItem: Equatable, Identifiable {
  let key: CivicLayerKey
  let label: String
  let score: Int

  var id: String { key.rawValue }
}

struct ZoneScoresInfo: Equatable {
  let densityLabel: String
  let title: String
  let items: [ZoneScoreItem]
}

struct AdvisorTip: Equatable, Identifiable {
  let id: String
  let text: String
  let layer: String
  let index: Int
}

// MARK: CivicReports Namespace

enum CivicReports {
  static let departmentNames: [DepartmentKey: String] = [
    .education: "Education",
    .health: "Hospitals",
    .safety: "Fire & police",
    .parks: "Parks & recreation",
  ]

  static let civicLayers: [(key: CivicLayerKey, title: String)] =
    CivicLayerKey.allCases.map { ($0, $0.title) }

  static let civicLayerTitles: [String: String] = Dictionary(
    uniqueKeysWithValues: CivicLayerKey.allCases.map { ($0.rawValue, $0.title) }
  )

  static let densityColors: [UInt32] = [0xa8ee80, 0x3da9ff, 0xc35bff]
  static let rampColors: [UInt32] = [0xf64b4a, 0xff9038, 0xffdc50, 0x58dd92, 0x11d5dc]

  static let metrics: [String] = [
    "",
    "Population",
    "Money each month",
    "Happiness",
    "Road traffic",
    "Transit riders",
  ]

  private static let zoneScoreKeys: [CivicLayerKey] = [
    .landValue, .pollution, .health, .education, .safety, .rail,
  ]

  private static let densityLabels: [String] = ["Low", "Medium", "High"]

  static func bandValue(_ bands: CivicBands, key: CivicLayerKey, index: Int) -> Int? {
    guard index >= 0, index < kGridLen else { return nil }
    switch key {
    case .density: return nil
    case .landValue: return Int(bands.landValue[index])
    case .pollution: return Int(bands.pollution[index])
    case .education: return Int(bands.education[index])
    case .health: return Int(bands.health[index])
    case .safety: return Int(bands.safety[index])
    case .parks: return Int(bands.parks[index])
    case .rail: return Int(bands.rail[index])
    }
  }

  static func civicTint(
    city: City,
    layer: String,
    index: Int,
    preview: [UInt8]? = nil
  ) -> UInt32? {
    guard index >= 0, index < city.type.count, let key = CivicLayerKey(rawValue: layer) else {
      return nil
    }
    if key == .density {
      let t: Int
      if let preview = preview, index < preview.count, preview[index] != 0 {
        t = Int(preview[index])
      } else {
        t = Int(city.type[index])
      }
      let group = zoneGroup(t)
      guard let family = densities[group],
        let tier = family.firstIndex(of: t),
        tier >= 0,
        tier < densityColors.count
      else {
        return nil
      }
      return densityColors[tier]
    }
    guard let bands = city.civic?.bands,
      let value = bandValue(bands, key: key, index: index)
    else {
      return nil
    }
    let score = (key == .pollution) ? (100 - value) : value
    if score < 25 { return 0xf64b4a }
    if score < 45 { return 0xff9038 }
    if score < 65 { return 0xffdc50 }
    if score < 85 { return 0x58dd92 }
    return 0x11d5dc
  }

  static func layerKey(_ layer: String) -> LayerKeyInfo? {
    guard let key = CivicLayerKey(rawValue: layer) else { return nil }
    return LayerKeyInfo(key: key, title: key.title, isDensity: key == .density)
  }

  static func zoneScores(city: City, index: Int) -> ZoneScoresInfo? {
    guard index >= 0, index < city.type.count else { return nil }
    let t = Int(city.type[index])
    let group = zoneGroup(t)
    guard group != 0,
      let family = densities[group],
      let tier = family.firstIndex(of: t),
      tier >= 0,
      tier < densityLabels.count,
      let bands = city.civic?.bands
    else {
      return nil
    }
    let label = densityLabels[tier]
    let items = zoneScoreKeys.map { key in
      ZoneScoreItem(
        key: key,
        label: key.title,
        score: {
          let value = bandValue(bands, key: key, index: index) ?? 0
          return key == .pollution ? 100 - value : value
        }()
      )
    }
    return ZoneScoresInfo(
      densityLabel: label,
      title: "Neighborhood",
      items: items
    )
  }

  static func advisorTips(for city: City) -> [AdvisorTip] {
    let s = city.stats
    let c = s.conditions
    var tips: [AdvisorTip] = []

    if s.pop > min(s.power, s.water) {
      let need = s.water < s.power ? "Add a water tower to keep growing." : "Add power to keep growing."
      tips.append(
        AdvisorTip(
          id: "utilities",
          text: need,
          layer: "access",
          index: -1
        )
      )
    }
    if c.isolated >= 0 {
      tips.append(
        AdvisorTip(
          id: "isolated",
          text: "Some zones are too far from a road.",
          layer: "access",
          index: c.isolated
        )
      )
    }
    if s.traffic >= 45 {
      let worstIdx: Int
      if s.worst >= 0, s.worst <= 255 {
        worstIdx = city.traffic.firstIndex(of: UInt8(s.worst)) ?? -1
      } else {
        worstIdx = -1
      }
      tips.append(
        AdvisorTip(
          id: "traffic",
          text: "Roads are busy. Link homes to jobs with transit.",
          layer: "traffic",
          index: worstIdx
        )
      )
    }
    if c.worstAir >= 0,
      let bands = city.civic?.bands,
      c.worstAir < bands.pollution.count,
      Int(bands.pollution[c.worstAir]) >= 25
    {
      let airText = ZoneboroughFeatures.advanced
        ? "Air quality is poor near these homes. Plant parks or fund clean air."
        : "The air is smoggy near some homes. Add parks."
      tips.append(
        AdvisorTip(
          id: "pollution",
          text: airText,
          layer: "pollution",
          index: c.worstAir
        )
      )
    }
    if c.leastSafe >= 0, c.safety < 70 {
      tips.append(
        AdvisorTip(
          id: "safety",
          text: "Some homes need a fire or police station nearby.",
          layer: "safety",
          index: c.leastSafe
        )
      )
    }
    if tips.isEmpty {
      tips.append(
        AdvisorTip(
          id: "landValue",
          text: "All good. See where land is worth the most.",
          layer: "landValue",
          index: -1
        )
      )
    }
    return Array(tips.prefix(3))
  }

  static func formatMetric(_ value: Int, metricIndex: Int) -> String {
    if metricIndex == 2 {
      return cash(value)
    }
    let suffix = (metricIndex == 3 || metricIndex == 4) ? "%" : ""
    return fmt(value) + suffix
  }
}

// MARK: Report Navigation Tabs

struct ReportNavView: View {
  let current: ReportTab
  let onSelect: (ReportTab) -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var visibleTabs: [ReportTab] {
    ZoneboroughFeatures.advanced ? ReportTab.allCases : [.budget, .trends]
  }

  var body: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(spacing: 4) {
          tabButtons
        }
      } else {
        HStack(spacing: 4) {
          tabButtons
        }
      }
    }
    .padding(4)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(CityTheme.navyCard)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(CityTheme.stroke, lineWidth: 1)
    )
    .accessibilityElement(children: .contain)
    .accessibilityLabel("City reports")
  }

  @ViewBuilder
  private var tabButtons: some View {
    ForEach(visibleTabs) { tab in
      let isCurrent = (tab == current)
      Button {
        onSelect(tab)
      } label: {
        Text(tab.title)
          .font(CityTheme.label)
          .foregroundStyle(isCurrent ? Color.white : CityTheme.pale)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
          .minimumScaleFactor(0.8)
          .multilineTextAlignment(.center)
          .padding(.horizontal, 6)
          .frame(maxWidth: .infinity, minHeight: 44)
          .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
              .fill(isCurrent ? Color.white.opacity(0.18) : Color.clear)
          )
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
  }
}

// MARK: Layer Key and Zone Scores Views

struct LayerKeyView: View {
  let layer: String

  var body: some View {
    if let info = CivicReports.layerKey(layer) {
      CityCard(title: info.title) {
        if info.isDensity {
          CityLegend(entries: [
            CityLegend.Entry(color: CivicReports.densityColors[0], label: "Low"),
            CityLegend.Entry(color: CivicReports.densityColors[1], label: "Medium"),
            CityLegend.Entry(color: CivicReports.densityColors[2], label: "High"),
          ])
        } else {
          VStack(spacing: 6) {
            LinearGradient(
              colors: CivicReports.rampColors.map { Color(hex: $0) },
              startPoint: .leading,
              endPoint: .trailing
            )
            .frame(height: 10)
            .clipShape(Capsule())
            .accessibilityHidden(true)
            HStack {
              Text("Poor")
              Spacer(minLength: 8)
              Text("Great")
            }
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("Red is poor. Cyan is great.")
        }
        Text("Tap a zone to see its score.")
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

struct ZoneScoresView: View {
  let city: City
  let index: Int

  var body: some View {
    if let info = CivicReports.zoneScores(city: city, index: index) {
      CityCard(title: info.title) {
        ForEach(info.items) { item in
          VStack(spacing: 6) {
            HStack(spacing: 8) {
              Text(item.label)
                .font(CityTheme.label)
                .foregroundStyle(CityTheme.pale)
                .fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 8)
              Text("\(item.score)")
                .font(CityTheme.value)
                .foregroundStyle(.white)
                .monospacedDigit()
            }
            GeometryReader { geo in
              ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                  .fill(Color(hex: scoreColor(item.score)))
                  .frame(width: geo.size.width * CGFloat(clamp(item.score, 0, 100)) / 100.0)
              }
            }
            .frame(height: 5)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(item.label), \(item.score) out of 100")
        }
      }
    }
  }

  /// The same five steps used by the map overlay.
  private func scoreColor(_ score: Int) -> UInt32 {
    let ramp = CivicReports.rampColors
    if score < 25 { return ramp[0] }
    if score < 45 { return ramp[1] }
    if score < 65 { return ramp[2] }
    if score < 85 { return ramp[3] }
    return ramp[4]
  }
}

// MARK: Funding Panel

struct FundingPanelView: View {
  let city: City
  let allowed: Bool
  var onSelectTab: ((ReportTab) -> Void)? = nil
  var onSetFunding: (DepartmentKey, Int) -> Void
  var onSetCleanAir: (Bool) -> Void
  var onIssueBond: () -> Void

  @State private var showLoanTerms: Bool = false

  var body: some View {
    let s = city.stats
    let bond = Municipal.bond

    VStack(alignment: .leading, spacing: 14) {
      if let onSelectTab = onSelectTab {
        ReportNavView(current: .funding, onSelect: onSelectTab)
      }

      ViewThatFits(in: .horizontal) {
        HStack {
          Text("Monthly balance")
            .font(CityTheme.label)
            .foregroundStyle(CityTheme.pale)
            .fixedSize(horizontal: true, vertical: false)
          Spacer(minLength: 8)
          Text(netCash(s.net))
            .font(CityTheme.heading)
            .foregroundStyle(s.net < 0 ? CityTheme.loss : CityTheme.green)
            .monospacedDigit()
            .fixedSize(horizontal: true, vertical: false)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text("Monthly balance")
            .font(CityTheme.label)
            .foregroundStyle(CityTheme.pale)
          Text(netCash(s.net))
            .font(CityTheme.heading)
            .foregroundStyle(s.net < 0 ? CityTheme.loss : CityTheme.green)
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.navyDark)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(CityTheme.stroke, lineWidth: 1)
      )

      if !allowed {
        Text("Only the host can change these settings.")
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.warning)
      }

      VStack(alignment: .leading, spacing: 6) {
        Text("Service budgets")
          .font(CityTheme.heading)
          .foregroundStyle(.white)
        Text(
          "More funding extends the reach of existing facilities. A department with no buildings costs nothing."
        )
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)
      }

      VStack(spacing: 8) {
        ForEach(Municipal.departments, id: \.self) { dept in
          let cost = s.conditions.costs[dept] ?? 0
          let currentLevel = city.funding[dept]
          let deptName = CivicReports.departmentNames[dept] ?? dept.rawValue.capitalized
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 2) {
                Text(deptName)
                  .font(CityTheme.label)
                  .foregroundStyle(.white)
                  .fixedSize(horizontal: true, vertical: false)
                Text("\(cash(cost)) / mo")
                  .font(CityTheme.micro)
                  .foregroundStyle(CityTheme.pale)
                  .monospacedDigit()
              }
              Spacer(minLength: 8)
              Picker(
                deptName,
                selection: Binding(
                  get: { currentLevel },
                  set: { onSetFunding(dept, $0) }
                )
              ) {
                ForEach(Municipal.fundingLevels, id: \.self) { level in
                  Text("\(level)%").tag(level)
                }
              }
              .pickerStyle(.menu)
              .tint(CityTheme.gold)
              .disabled(!allowed)
              .frame(minHeight: 44)
            }
            VStack(alignment: .leading, spacing: 6) {
              Text(deptName)
                .font(CityTheme.label)
                .foregroundStyle(.white)
              HStack {
                Text("\(cash(cost)) / mo")
                  .font(CityTheme.micro)
                  .foregroundStyle(CityTheme.pale)
                  .monospacedDigit()
                Spacer()
                Picker(
                  deptName,
                  selection: Binding(
                    get: { currentLevel },
                    set: { onSetFunding(dept, $0) }
                  )
                ) {
                  ForEach(Municipal.fundingLevels, id: \.self) { level in
                    Text("\(level)%").tag(level)
                  }
                }
                .pickerStyle(.menu)
                .tint(CityTheme.gold)
                .disabled(!allowed)
                .frame(minHeight: 44)
              }
            }
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 8)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(CityTheme.navyCard)
          )
        }
      }

      VStack(alignment: .leading, spacing: 8) {
        Text("Clean air ordinance")
          .font(CityTheme.heading)
          .foregroundStyle(.white)

        Toggle(
          isOn: Binding(
            get: { city.funding.cleanAir },
            set: { onSetCleanAir($0) }
          )
        ) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Control emissions")
              .font(CityTheme.label)
              .foregroundStyle(.white)
            Text("\(cash(s.conditions.cleanAirCost)) / mo when on")
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
          }
        }
        .tint(CityTheme.green)
        .disabled(!allowed)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.navyCard)
        )

        Text("Cut industrial and port air pollution by 45%. Traffic pollution stays the same.")
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)
      }

      VStack(alignment: .leading, spacing: 8) {
        Text("Municipal bond")
          .font(CityTheme.heading)
          .foregroundStyle(.white)

        if city.bondMonths > 0 {
          Text(
            "\(city.bondMonths) payments left · \(cash(bond.payment)) / mo · \(cash(city.bondMonths * bond.payment)) remaining"
          )
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)
        } else {
          Text("No outstanding bond.")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
        }

        if city.bondMonths == 0 && allowed {
          DisclosureGroup("Review loan terms", isExpanded: $showLoanTerms) {
            VStack(alignment: .leading, spacing: 10) {
              Text(
                "Borrow \(cash(bond.principal)) today. Repay \(cash(bond.payment)) a month for \(bond.months) months, \(cash(bond.months * bond.payment)) in total. You can have one outstanding bond."
              )
              .font(CityTheme.caption)
              .foregroundStyle(CityTheme.pale)
              .fixedSize(horizontal: false, vertical: true)

              Button("Issue \(cash(bond.principal)) bond") {
                onIssueBond()
              }
              .buttonStyle(CityPrimaryButtonStyle())
            }
            .padding(.top, 8)
          }
          .font(CityTheme.label)
          .foregroundStyle(CityTheme.gold)
          .tint(CityTheme.gold)
          .padding(12)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(CityTheme.navyCard)
          )
        }
      }
    }
  }
}

// MARK: Trends Panel

private struct TrendChartView: View {
  let rows: [MonthlyRecord]
  let metricIndex: Int

  var body: some View {
    if rows.count < 2 {
      Text("Come back in a couple of months to see how your city is changing.")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)
    } else {
      let values = rows.map { row in
        (metricIndex >= 0 && metricIndex < row.count) ? row[metricIndex] : 0
      }
      let lo = values.min() ?? 0
      let hi = values.max() ?? 0
      let first = values.first ?? 0
      let latest = values.last ?? 0
      let metricName =
        (metricIndex >= 0 && metricIndex < CivicReports.metrics.count)
        ? CivicReports.metrics[metricIndex] : "Metric"

      VStack(alignment: .leading, spacing: 6) {
        ViewThatFits(in: .horizontal) {
          HStack {
            Text("Last \(rows.count) months")
              .font(CityTheme.caption)
              .foregroundStyle(CityTheme.pale)
              .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            Text(CivicReports.formatMetric(latest, metricIndex: metricIndex))
              .font(CityTheme.heading)
              .foregroundStyle(.white)
              .monospacedDigit()
              .fixedSize(horizontal: true, vertical: false)
          }
          VStack(alignment: .leading, spacing: 2) {
            Text("Last \(rows.count) months")
              .font(CityTheme.caption)
              .foregroundStyle(CityTheme.pale)
            Text(CivicReports.formatMetric(latest, metricIndex: metricIndex))
              .font(CityTheme.heading)
              .foregroundStyle(.white)
              .monospacedDigit()
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }

        Canvas { context, size in
          guard size.width > 0, size.height > 0, values.count >= 2 else { return }
          let sx = size.width / 260.0
          let sy = size.height / 84.0
          var ctx = context
          ctx.scaleBy(x: sx, y: sy)

          var grid = Path()
          for y: CGFloat in [10, 42, 74] {
            grid.move(to: CGPoint(x: 4, y: y))
            grid.addLine(to: CGPoint(x: 256, y: y))
          }
          ctx.stroke(
            grid,
            with: .color(Color(hex: 0x354c66)),
            style: StrokeStyle(lineWidth: 1.0, dash: [3, 4])
          )

          let denom = CGFloat(values.count - 1)
          let span = CGFloat(hi - lo)
          let pts: [CGPoint] = values.enumerated().map { i, v in
            let x = 4.0 + (252.0 * CGFloat(i)) / denom
            let y: CGFloat = (hi == lo) ? 40.0 : 74.0 - (CGFloat(v - lo) * 65.0) / span
            return CGPoint(x: x, y: y)
          }

          var area = Path()
          area.move(to: CGPoint(x: 4, y: 82))
          for pt in pts {
            area.addLine(to: pt)
          }
          area.addLine(to: CGPoint(x: 256, y: 82))
          area.closeSubpath()
          ctx.fill(area, with: .color(Color(hex: 0x73e6e5, opacity: Double(0x1e) / 255.0)))

          var line = Path()
          if let start = pts.first {
            line.move(to: start)
            for pt in pts.dropFirst() {
              line.addLine(to: pt)
            }
          }
          ctx.stroke(
            line,
            with: .color(Color(hex: 0x8ae8f6)),
            style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round)
          )
        }
        .aspectRatio(260.0 / 84.0, contentMode: .fit)
        .accessibilityLabel(
          "\(metricName): \(CivicReports.formatMetric(first, metricIndex: metricIndex)) to \(CivicReports.formatMetric(latest, metricIndex: metricIndex)), low \(CivicReports.formatMetric(lo, metricIndex: metricIndex)), high \(CivicReports.formatMetric(hi, metricIndex: metricIndex))"
        )

        ViewThatFits(in: .horizontal) {
          HStack {
            Text("Low \(CivicReports.formatMetric(lo, metricIndex: metricIndex))")
              .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            Text("High \(CivicReports.formatMetric(hi, metricIndex: metricIndex))")
              .fixedSize(horizontal: true, vertical: false)
          }
          VStack(alignment: .leading, spacing: 2) {
            Text("Low \(CivicReports.formatMetric(lo, metricIndex: metricIndex))")
            Text("High \(CivicReports.formatMetric(hi, metricIndex: metricIndex))")
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(CityTheme.micro)
        .foregroundStyle(CityTheme.pale)
        .monospacedDigit()
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.navyDark)
      )
    }
  }
}

struct TrendsPanelView: View {
  let city: City
  var onSelectTab: ((ReportTab) -> Void)? = nil
  var onSelectAdvice: (_ layer: String, _ index: Int) -> Void

  @State private var metricIndex: Int = 1

  var body: some View {
    let c = city.stats.conditions
    let low = c.mix.count > 0 ? c.mix[0] : 0
    let med = c.mix.count > 1 ? c.mix[1] : 0
    let high = c.mix.count > 2 ? c.mix[2] : 0
    let total = max(1, low + med + high)
    let tips = CivicReports.advisorTips(for: city)

    VStack(alignment: .leading, spacing: CityTheme.sectionSpacing) {
      if let onSelectTab = onSelectTab {
        ReportNavView(current: .trends, onSelect: onSelectTab)
      }

      ViewThatFits(in: .horizontal) {
        HStack {
          Text("Show")
            .font(CityTheme.label)
            .foregroundStyle(CityTheme.pale)
            .fixedSize(horizontal: true, vertical: false)
          Spacer(minLength: 8)
          Picker("Show", selection: $metricIndex) {
            ForEach(1..<CivicReports.metrics.count, id: \.self) { idx in
              Text(CivicReports.metrics[idx]).tag(idx)
            }
          }
          .pickerStyle(.menu)
          .tint(CityTheme.gold)
        }
        VStack(alignment: .leading, spacing: 4) {
          Text("Show")
            .font(CityTheme.label)
            .foregroundStyle(CityTheme.pale)
          Picker("Show", selection: $metricIndex) {
            ForEach(1..<CivicReports.metrics.count, id: \.self) { idx in
              Text(CivicReports.metrics[idx]).tag(idx)
            }
          }
          .pickerStyle(.menu)
          .tint(CityTheme.gold)
        }
      }

      TrendChartView(rows: city.history, metricIndex: metricIndex)

      CityMenuCard(title: "Suggestions") {
        ForEach(Array(tips.enumerated()), id: \.element.id) { idx, tip in
          if idx > 0 { CityDivider(inset: 14) }
          Button {
            onSelectAdvice(tip.layer, tip.index)
          } label: {
            HStack(spacing: 10) {
              Text(tip.text)
                .font(CityTheme.label)
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 4)
              Text("Show")
                .font(CityTheme.value)
                .foregroundStyle(CityTheme.gold)
                .fixedSize()
            }
          }
          .buttonStyle(CityListRowStyle())
          .accessibilityHint("Shows this on the map")
        }
      }

      CityCard(title: "Homes covered by services") {
        coverageRow(label: "Education", value: c.education)
        coverageRow(label: "Health", value: c.health)
        coverageRow(label: "Safety", value: c.safety)
      }

      CityCard(title: "Zoned lots") {
        GeometryReader { proxy in
          let w = proxy.size.width
          HStack(spacing: 0) {
            Color(hex: CivicReports.densityColors[0])
              .frame(width: w * CGFloat(low) / CGFloat(total))
            Color(hex: CivicReports.densityColors[1])
              .frame(width: w * CGFloat(med) / CGFloat(total))
            Color(hex: CivicReports.densityColors[2])
              .frame(width: w * CGFloat(high) / CGFloat(total))
          }
        }
        .frame(height: 10)
        .background(Color.white.opacity(0.12))
        .clipShape(Capsule())
        .accessibilityHidden(true)

        CityLegend(entries: [
          CityLegend.Entry(color: CivicReports.densityColors[0], label: "Low density: \(fmt(low))"),
          CityLegend.Entry(color: CivicReports.densityColors[1], label: "Medium: \(fmt(med))"),
          CityLegend.Entry(color: CivicReports.densityColors[2], label: "High: \(fmt(high))"),
        ])

        if c.construction > 0 || c.unserved > 0 {
          Text("\(fmt(c.construction)) still empty. \(fmt(c.unserved)) too far from a road.")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  private func coverageRow(label: String, value: Int) -> some View {
    HStack(spacing: 8) {
      Text(label)
        .font(CityTheme.label)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 8)
      Text("\(value)%")
        .font(CityTheme.value)
        .foregroundStyle(.white)
        .monospacedDigit()
        .fixedSize()
    }
  }
}
