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
    case .density: return "Zoning density"
    case .landValue: return "Land value"
    case .pollution: return "Air pollution"
    case .education: return "Education"
    case .health: return "Health care"
    case .safety: return "Fire & police"
    case .parks: return "Parks"
    case .rail: return "Rail access"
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
    case .budget: return "Overview"
    case .funding: return "Funding"
    case .trends: return "Trends"
    }
  }
}

struct LayerKeyInfo: Equatable {
  let key: CivicLayerKey
  let title: String
  let isDensity: Bool
  let legend: String
  let hint: String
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
    "Monthly balance",
    "Happiness",
    "Road congestion",
    "Daily riders",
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
    let isDensity = (key == .density)
    let legend: String
    if isDensity {
      legend = "Green: low · Blue: medium · Purple: high"
    } else if key == .pollution {
      legend = "Red: polluted · Cyan: clean"
    } else {
      legend = "Red: low · Cyan: high"
    }
    return LayerKeyInfo(
      key: key,
      title: key.title,
      isDensity: isDensity,
      legend: legend,
      hint: "Tap a zone for exact scores."
    )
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
        score: bandValue(bands, key: key, index: index) ?? 0
      )
    }
    return ZoneScoresInfo(
      densityLabel: label,
      title: "Neighborhood · \(label) density",
      items: items
    )
  }

  static func advisorTips(for city: City) -> [AdvisorTip] {
    let s = city.stats
    let c = s.conditions
    var tips: [AdvisorTip] = []

    if s.pop > min(s.power, s.water) {
      let need = s.water < s.power ? "water towers." : "power generation."
      tips.append(
        AdvisorTip(
          id: "utilities",
          text: "Utilities are limiting growth. Add \(need)",
          layer: "access",
          index: -1
        )
      )
    }
    if c.isolated >= 0 {
      tips.append(
        AdvisorTip(
          id: "isolated",
          text: "Bring roads within two tiles of isolated zones.",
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
          text: "Link homes to jobs with rail to ease busy roads.",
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
      tips.append(
        AdvisorTip(
          id: "pollution",
          text: "Air quality is poor near these homes. Plant parks or fund clean air.",
          layer: "pollution",
          index: c.worstAir
        )
      )
    }
    if c.leastSafe >= 0, c.safety < 70 {
      tips.append(
        AdvisorTip(
          id: "safety",
          text: "Add fire and police stations near homes with low coverage.",
          layer: "safety",
          index: c.leastSafe
        )
      )
    }
    if tips.isEmpty {
      tips.append(
        AdvisorTip(
          id: "landValue",
          text: "See where land values favor new homes.",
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

  var body: some View {
    HStack(spacing: 4) {
      ForEach(ReportTab.allCases) { tab in
        let isCurrent = (tab == current)
        Button {
          onSelect(tab)
        } label: {
          Text(tab.title)
            .font(CityTheme.label)
            .foregroundStyle(isCurrent ? CityTheme.navy : CityTheme.pale)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(
              RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isCurrent ? CityTheme.gold : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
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
}

// MARK: Layer Key and Zone Scores Views

struct LayerKeyView: View {
  let layer: String

  var body: some View {
    if let info = CivicReports.layerKey(layer) {
      VStack(alignment: .leading, spacing: 6) {
        Text(info.title)
          .font(CityTheme.label)
          .foregroundStyle(.white)

        if info.isDensity {
          HStack(spacing: 0) {
            Color(hex: 0xa8ee80)
            Color(hex: 0x3da9ff)
            Color(hex: 0xc35bff)
          }
          .frame(height: 9)
          .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        } else {
          LinearGradient(
            colors: CivicReports.rampColors.map { Color(hex: $0) },
            startPoint: .leading,
            endPoint: .trailing
          )
          .frame(height: 9)
          .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }

        Text(info.legend)
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale)
        Text(info.hint)
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale.opacity(0.85))
      }
      .padding(10)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.navyCard)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(CityTheme.stroke, lineWidth: 1)
      )
    }
  }
}

struct ZoneScoresView: View {
  let city: City
  let index: Int

  private let columns = [
    GridItem(.flexible(), spacing: 8),
    GridItem(.flexible(), spacing: 8),
  ]

  var body: some View {
    if let info = CivicReports.zoneScores(city: city, index: index) {
      VStack(alignment: .leading, spacing: 8) {
        Text(info.title)
          .font(CityTheme.heading)
          .foregroundStyle(.white)

        LazyVGrid(columns: columns, spacing: 8) {
          ForEach(info.items) { item in
            VStack(alignment: .leading, spacing: 2) {
              Text(item.label)
                .font(CityTheme.micro)
                .foregroundStyle(CityTheme.pale)
              Text("\(item.score)/100")
                .font(CityTheme.font(14, weight: .heavy))
                .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(CityTheme.navyCard)
            )
          }
        }
      }
    }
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

      HStack {
        Text("Monthly balance")
          .font(CityTheme.label)
          .foregroundStyle(CityTheme.pale)
        Spacer()
        Text(netCash(s.net))
          .font(CityTheme.font(16, weight: .heavy))
          .foregroundStyle(s.net < 0 ? CityTheme.loss : CityTheme.green)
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
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
              Text(CivicReports.departmentNames[dept] ?? dept.rawValue.capitalized)
                .font(CityTheme.label)
                .foregroundStyle(.white)
              Text("\(cash(cost)) / mo")
                .font(CityTheme.micro)
                .foregroundStyle(CityTheme.pale)
            }
            Spacer()
            Picker(
              CivicReports.departmentNames[dept] ?? dept.rawValue,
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
      Text("Run the city for two months to see trends. The chart keeps up to 24 months.")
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
        HStack {
          Text("\(rows.count) months")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
          Spacer()
          Text(CivicReports.formatMetric(latest, metricIndex: metricIndex))
            .font(CityTheme.font(15, weight: .heavy))
            .foregroundStyle(.white)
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

        HStack {
          Text("Low \(CivicReports.formatMetric(lo, metricIndex: metricIndex))")
          Spacer()
          Text("High \(CivicReports.formatMetric(hi, metricIndex: metricIndex))")
        }
        .font(CityTheme.micro)
        .foregroundStyle(CityTheme.pale)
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

    VStack(alignment: .leading, spacing: 14) {
      if let onSelectTab = onSelectTab {
        ReportNavView(current: .trends, onSelect: onSelectTab)
      }

      HStack {
        Text("Monthly history")
          .font(CityTheme.label)
          .foregroundStyle(CityTheme.pale)
        Spacer()
        Picker("Monthly history", selection: $metricIndex) {
          ForEach(1..<CivicReports.metrics.count, id: \.self) { idx in
            Text(CivicReports.metrics[idx]).tag(idx)
          }
        }
        .pickerStyle(.menu)
        .tint(CityTheme.gold)
      }

      TrendChartView(rows: city.history, metricIndex: metricIndex)

      VStack(alignment: .leading, spacing: 8) {
        Text("Zoned lots by density")
          .font(CityTheme.heading)
          .foregroundStyle(.white)

        GeometryReader { proxy in
          let w = proxy.size.width
          HStack(spacing: 0) {
            Color(hex: 0xa8ee80)
              .frame(width: w * CGFloat(low) / CGFloat(total))
            Color(hex: 0x3da9ff)
              .frame(width: w * CGFloat(med) / CGFloat(total))
            Color(hex: 0xc35bff)
              .frame(width: w * CGFloat(high) / CGFloat(total))
          }
        }
        .frame(height: 13)
        .background(CityTheme.navyCard)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

        HStack {
          Text("Low \(fmt(low))")
          Spacer()
          Text("Med \(fmt(med))")
          Spacer()
          Text("High \(fmt(high))")
        }
        .font(CityTheme.caption)
        .foregroundStyle(.white)

        Text("\(fmt(c.construction)) vacant lots · \(fmt(c.unserved)) without roads")
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)
      }

      VStack(alignment: .leading, spacing: 6) {
        Text("Residents with coverage")
          .font(CityTheme.heading)
          .foregroundStyle(.white)

        coverageRow(label: "Education", value: c.education)
        coverageRow(label: "Hospitals", value: c.health)
        coverageRow(label: "Fire & police", value: c.safety)
      }

      VStack(alignment: .leading, spacing: 8) {
        Text("City advisor")
          .font(CityTheme.heading)
          .foregroundStyle(.white)

        ForEach(tips) { tip in
          Button {
            onSelectAdvice(tip.layer, tip.index)
          } label: {
            HStack(spacing: 10) {
              Text(tip.text)
                .font(CityTheme.caption)
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 4)
              Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(CityTheme.gold)
            }
          }
          .buttonStyle(CityRowButtonStyle())
        }
      }
    }
  }

  private func coverageRow(label: String, value: Int) -> some View {
    HStack {
      Text(label)
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
      Spacer()
      Text("\(value)%")
        .font(CityTheme.label)
        .foregroundStyle(.white)
    }
    .padding(.vertical, 2)
  }
}
