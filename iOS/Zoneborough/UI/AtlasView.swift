import CoreGraphics
import Foundation
import SwiftUI

// MARK: Atlas Constants

private let kAtlasPoints: [String: CGPoint] = [
  "north": CGPoint(x: 50, y: 17),
  "south": CGPoint(x: 50, y: 83),
  "home": CGPoint(x: 50, y: 50),
  "sea": CGPoint(x: 18, y: 21),
  "nyc": CGPoint(x: 82, y: 21),
  "sf": CGPoint(x: 18, y: 79),
  "la": CGPoint(x: 82, y: 79),
]

private let kAtlasTypeNames: [String: String] = [
  "north": "Local city",
  "south": "Local city",
  "nyc": "Harbor islands",
  "sf": "Hilly peninsula",
  "la": "Coastal basin",
  "sea": "Lake corridor",
  "home": "Home city",
]

private let kAtlasShortLabels: [String: String] = [
  "nyc": "New York",
  "sf": "San Francisco",
  "sea": "Seattle",
  "la": "Los Angeles",
]

private let kAtlasZoneInk: [Int: UInt32] = [
  2: 0xbebca6,
  3: 0x71859c,
  4: 0xdb9f54,
  33: 0x948ab2,
]

private func compactPopulation(_ n: Int) -> String {
  if n >= 1_000_000 {
    return String(format: "%.2fM", Double(n) / 1_000_000.0)
  }
  if n >= 10_000 {
    return "\(Int(round(Double(n) / 1_000.0)))k"
  }
  return fmt(n)
}

// MARK: Atlas Loader and Thumbnail Renderer

enum AtlasLoader {
  private static let cacheLock = NSLock()
  private static var cachedTemplates: [String: [String: Any]]?

  static func loadTemplates(bundle: Bundle = .main) throws -> [String: [String: Any]] {
    cacheLock.lock()
    if let cached = cachedTemplates {
      cacheLock.unlock()
      return cached
    }
    cacheLock.unlock()

    let url =
      bundle.url(forResource: "GameAssets", withExtension: nil)?
      .appendingPathComponent("atlas.json")
      ?? bundle.url(forResource: "atlas", withExtension: "json")

    guard let fileURL = url else {
      throw RegionsError.message("Bundled atlas.json could not be found.")
    }
    let data = try Data(contentsOf: fileURL)
    guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw RegionsError.message("Bundled atlas.json has an invalid format.")
    }
    var templates: [String: [String: Any]] = [:]
    for (key, value) in raw {
      if let dict = value as? [String: Any] {
        templates[key] = dict
      }
    }

    cacheLock.lock()
    cachedTemplates = templates
    cacheLock.unlock()
    return templates
  }

  static func loadAtlas(
    city: City,
    storage: KeyValueStorage,
    bundle: Bundle = .main
  ) throws -> Regions {
    let templates = try loadTemplates(bundle: bundle)
    return Regions(storage: storage, home: city) { slot in
      guard let dict = templates[slot] else {
        throw RegionsError.message("Missing template city for \(slot).")
      }
      return try City.load(dictionary: dict)
    }
  }

  // Province thumbnails are drawn from the actual selected save, including its
  // landforms and local development, not stock imagery or decorative maps.
  static func thumbnail(for city: City) -> CGImage? {
    let n = kGridN
    var pixels = [UInt8](repeating: 255, count: n * n * 4)
    let terrain = city.terrain

    for i in 0..<(n * n) {
      let x = i % n
      let z = i / n
      let t = Int(city.type[i])
      let h = terrain.elevation(x, z)
      let d = terrain.bank(x, z)

      let ink: UInt32
      if city.viaduct[i] != 0 {
        ink = 0x994235
      } else if t == 1 {
        ink = 0xeff1de
      } else if t >= 12 && t <= 18 {
        ink = 0xffeb9e
      } else if t == 5 {
        ink = 0x368553
      } else if t != 0 {
        ink = kAtlasZoneInk[zoneGroup(t)] ?? 0xfffee5
      } else if d < 0.39 {
        ink = d < -2.0 ? 0x1878a4 : 0x40aebe
      } else if h > 5.5 {
        ink = 0xe2e7d9
      } else if h > 2.5 {
        ink = 0x6a8676
      } else if h > 0.25 {
        ink = 0x3b826a
      } else if d < 1.0 {
        ink = 0xe6d595
      } else {
        ink = 0x8fc384
      }

      let shade = (t != 0) ? 1.0 : (0.94 + cityHash(x, z, 6) * 0.11)
      let r = min(255.0, max(0.0, Double((ink >> 16) & 0xff) * shade))
      let g = min(255.0, max(0.0, Double((ink >> 8) & 0xff) * shade))
      let b = min(255.0, max(0.0, Double(ink & 0xff) * shade))
      let base = i * 4
      pixels[base] = UInt8(r)
      pixels[base + 1] = UInt8(g)
      pixels[base + 2] = UInt8(b)
      pixels[base + 3] = 255
    }

    guard let provider = CGDataProvider(data: Data(pixels) as CFData) else {
      return nil
    }
    return CGImage(
      width: n,
      height: n,
      bitsPerComponent: 8,
      bitsPerPixel: 32,
      bytesPerRow: n * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider,
      decode: nil,
      shouldInterpolate: true,
      intent: .defaultIntent
    )
  }
}

// MARK: Atlas View

struct AtlasView: View {
  let atlas: Regions
  var onCityChanged: (City) -> Void
  var onPlayCity: (City) -> Void
  var onClose: () -> Void

  static let selectionAnchor = "selected-city"
  let compactForms: Bool
  let onShowSelection: () -> Void
  @State private var selectedSlot: String
  @State private var version: Int = 0
  @State private var errorMessage: String = ""
  @State private var showNewRegionForm: Bool = false
  @State private var newRegionName: String = ""
  @State private var showLocalCityForm: Bool = false
  @State private var newCityName: String = ""
  @State private var newCityTerrain: String = "azure"
  @State private var thumbnails: [String: CGImage] = [:]

  init(
    atlas: Regions,
    initialSelection: String? = nil,
    compactForms: Bool,
    onShowSelection: @escaping () -> Void,
    onCityChanged: @escaping (City) -> Void,
    onPlayCity: @escaping (City) -> Void,
    onClose: @escaping () -> Void
  ) {
    self.atlas = atlas
    self.compactForms = compactForms
    self.onShowSelection = onShowSelection
    self._selectedSlot = State(initialValue: initialSelection ?? atlas.active)
    self.onCityChanged = onCityChanged
    self.onPlayCity = onPlayCity
    self.onClose = onClose
  }

  private var resolvedSelection: String {
    atlas.slots.contains(selectedSlot) ? selectedSlot : atlas.active
  }

  private var totalResidents: Int {
    var sum = 0
    for slot in atlas.slots {
      if let city = try? atlas.city(slot) {
        sum += city.stats.pop
      }
    }
    return sum
  }

  var body: some View {
    let _ = version
    let slots = atlas.slots
    let links = atlas.region.links
    let currentSelection = resolvedSelection

    VStack(alignment: .leading, spacing: 14) {
      toolbar(linksCount: links.count)
      localActions(slotsCount: slots.count)

      if showLocalCityForm {
        localCityForm
      }

      if showNewRegionForm {
        newRegionForm
      }

      ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: 20) {
          diagramColumn(slots: slots, links: links, selected: currentSelection, compact: false)
            .frame(minWidth: 420, maxWidth: .infinity)
          selectedCityCard(selected: currentSelection)
            .frame(width: 280)
            .id(Self.selectionAnchor)
        }
        VStack(alignment: .leading, spacing: 14) {
          diagramColumn(slots: slots, links: links, selected: currentSelection, compact: true)
          selectedCityCard(selected: currentSelection)
            .id(Self.selectionAnchor)
        }
      }
    }
    .alert("Region update failed", isPresented: Binding(
      get: { !errorMessage.isEmpty }, set: { if !$0 { errorMessage = "" } }
    )) {
      Button("OK", role: .cancel) { errorMessage = "" }
    } message: {
      Text(errorMessage)
    }
    .onAppear {
      refreshThumbnails()
    }
    .onChange(of: version) { _, _ in
      refreshThumbnails()
    }
  }

  // MARK: Toolbar and Forms

  private var formLayout: AnyLayout {
    compactForms
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 8))
  }

  private func toolbar(linksCount: Int) -> some View {
    formLayout {
      Picker(
        "Current region",
        selection: Binding(
          get: { atlas.data.current },
          set: { switchRegion($0) }
        )
      ) {
        ForEach(Array(atlas.data.regions.enumerated()), id: \.offset) { index, region in
          Text(region.name).tag(index)
        }
      }
      .pickerStyle(.menu)
      .tint(.white)
      .padding(.horizontal, 10)
      .frame(minHeight: 44)
      .background(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .fill(CityTheme.navyCard)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .strokeBorder(CityTheme.stroke, lineWidth: 1)
      )

      Button {
        errorMessage = ""
        showNewRegionForm.toggle()
        if showNewRegionForm { showLocalCityForm = false }
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "plus")
            .font(.system(size: 13, weight: .bold))
          Text("New region")
            .font(CityTheme.label)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(
          RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(CityTheme.rowFill)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(CityTheme.stroke, lineWidth: 1)
        )
      }
      .buttonStyle(.plain)

      if !compactForms { Spacer(minLength: 8) }

      Text("\(fmt(totalResidents)) residents · \(linksCount) links")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .lineLimit(1)
    }
  }

  private func localActions(slotsCount: Int) -> some View {
    HStack(spacing: 8) {
      Button {
        errorMessage = ""
        showLocalCityForm.toggle()
        if showLocalCityForm { showNewRegionForm = false }
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "plus")
            .font(.system(size: 12, weight: .bold))
          Text("Build a city here")
            .font(CityTheme.label)
        }
        .foregroundStyle(slotsCount >= 7 ? CityTheme.pale.opacity(0.5) : Color(hex: 0x8eeaff))
        .frame(minHeight: 44)
        .padding(.horizontal, 8)
      }
      .buttonStyle(.plain)
      .disabled(slotsCount >= 7)

      Text("Use an empty landscape in this region.")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
    }
  }

  private var localCityForm: some View {
    formLayout {
      TextField("City name", text: $newCityName)
        .font(CityTheme.body)
        .foregroundStyle(.white)
        .textFieldStyle(.plain)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(CityTheme.navyCard)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(CityTheme.stroke, lineWidth: 1)
        )
        .onChange(of: newCityName) { _, value in
          if value.count > 22 {
            newCityName = String(value.prefix(22))
          }
        }

      Picker("Landscape", selection: $newCityTerrain) {
        Text("River valley").tag("azure")
        ForEach(Geography.orderedIds, id: \.self) { id in
          if let geo = geographies[id] {
            Text(geo.name).tag(id)
          }
        }
      }
      .pickerStyle(.menu)
      .tint(.white)
      .padding(.horizontal, 8)
      .frame(minHeight: 44)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(CityTheme.navyCard)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .strokeBorder(CityTheme.stroke, lineWidth: 1)
      )

      Button("Start city") {
        createLocalCity()
      }
      .buttonStyle(CityPrimaryButtonStyle())
      .frame(width: 120)
    }
  }

  private var newRegionForm: some View {
    formLayout {
      TextField("Name this region", text: $newRegionName)
        .font(CityTheme.body)
        .foregroundStyle(.white)
        .textFieldStyle(.plain)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(CityTheme.navyCard)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(CityTheme.stroke, lineWidth: 1)
        )
        .onChange(of: newRegionName) { _, value in
          if value.count > 30 {
            newRegionName = String(value.prefix(30))
          }
        }

      Button("Create region") {
        createRegion()
      }
      .buttonStyle(CityPrimaryButtonStyle())
      .frame(width: 145)
    }
  }

  // MARK: Regional Diagram

  private func diagramColumn(
    slots: [String],
    links: [RegionLink],
    selected: String,
    compact: Bool
  ) -> some View {
    let hasExtra = slots.count > 5
    let chartHeight: CGFloat = compact ? (hasExtra ? 320 : 290) : (hasExtra ? 470 : 415)

    return VStack(alignment: .leading, spacing: 10) {
      GeometryReader { proxy in
        let size = proxy.size
        ZStack {
          // Subtle dot-grid backdrop and route curves.
          Canvas { context, canvasSize in
            let dotColor = Color(hex: 0x9ad6ff, opacity: Double(0x35) / 255.0)
            let spacing: CGFloat = 16
            var y: CGFloat = 8
            while y < canvasSize.height {
              var x: CGFloat = 8
              while x < canvasSize.width {
                let rect = CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)
                context.fill(Path(ellipseIn: rect), with: .color(dotColor))
                x += spacing
              }
              y += spacing
            }

            for link in links {
              guard let pa = kAtlasPoints[link.a], let pb = kAtlasPoints[link.b] else { continue }
              let curved =
                link.a != "home" && link.b != "home" && pa.x != pb.x && pa.y != pb.y
              let offset: CGFloat = (link.mode == .rail) ? 1.5 : -1.5
              let midY: CGFloat
              if curved {
                midY = ((pa.x < 50 && pa.y < 50) || (pb.x < 50 && pb.y < 50)) ? 10 : 90
              } else {
                midY = (pa.y + pb.y) * 0.5
              }
              let start = CGPoint(
                x: pa.x * canvasSize.width / 100.0,
                y: pa.y * canvasSize.height / 100.0
              )
              let end = CGPoint(
                x: pb.x * canvasSize.width / 100.0,
                y: pb.y * canvasSize.height / 100.0
              )
              let ctrl = CGPoint(
                x: ((pa.x + pb.x) * 0.5 + offset) * canvasSize.width / 100.0,
                y: (midY + offset) * canvasSize.height / 100.0
              )

              var path = Path()
              path.move(to: start)
              path.addQuadCurve(to: end, control: ctrl)

              let strokeColor = (link.mode == .road) ? Color(hex: 0xffce5f) : CityTheme.cyan
              let style =
                (link.mode == .rail)
                ? StrokeStyle(lineWidth: 4, lineCap: .round, dash: [6, 4])
                : StrokeStyle(lineWidth: 4, lineCap: .round)
              context.stroke(path, with: .color(strokeColor), style: style)
            }
          }
          .allowsHitTesting(false)

          ForEach(slots, id: \.self) { slot in
            if let pt = kAtlasPoints[slot], let city = try? atlas.city(slot) {
              cityNode(
                slot: slot,
                city: city,
                isSelected: slot == selected,
                nodeWidth: min(150, size.width * 0.29),
                thumbHeight: compact ? (hasExtra ? 46 : 58) : (hasExtra ? 78 : 92)
              )
              .position(x: size.width * pt.x / 100.0, y: size.height * pt.y / 100.0)
            }
          }
        }
      }
      .frame(height: chartHeight)
      .background(
        RoundedRectangle(cornerRadius: 17, style: .continuous)
          .fill(Color(hex: 0x0b1c34))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 17, style: .continuous)
          .strokeBorder(CityTheme.stroke, lineWidth: 1)
      )
      .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))

      // Route key.
      HStack(spacing: 14) {
        HStack(spacing: 6) {
          Rectangle()
            .fill(CityTheme.gold)
            .frame(width: 22, height: 3)
          Text("Road")
        }
        HStack(spacing: 6) {
          Canvas { ctx, s in
            var p = Path()
            p.move(to: CGPoint(x: 0, y: s.height * 0.5))
            p.addLine(to: CGPoint(x: s.width, y: s.height * 0.5))
            ctx.stroke(
              p,
              with: .color(CityTheme.cyan),
              style: StrokeStyle(lineWidth: 3, dash: [5, 3])
            )
          }
          .frame(width: 22, height: 6)
          Text("Rail")
        }
        Spacer()
        Text("Regional routes · not to scale")
      }
      .font(CityTheme.micro)
      .foregroundStyle(CityTheme.pale)

      if !links.isEmpty {
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(links.enumerated()), id: \.offset) { _, link in
              let nameA = (try? atlas.city(link.a).name) ?? link.a
              let nameB = (try? atlas.city(link.b).name) ?? link.b
              let modeName = Intercity.spec(for: link.mode).name
              Text("\(nameA) ↔ \(nameB) · \(modeName)")
                .font(CityTheme.caption)
                .foregroundStyle(Color(hex: 0xc9dff9))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 5)
                .overlay(alignment: .top) {
                  Rectangle().fill(CityTheme.stroke).frame(height: 1)
                }
            }
          }
        }
        .frame(maxHeight: 84)
      }
    }
  }

  private func cityNode(
    slot: String,
    city: City,
    isSelected: Bool,
    nodeWidth: CGFloat,
    thumbHeight: CGFloat
  ) -> some View {
    let displayName: String
    if city.name == geographies[slot]?.name, let short = kAtlasShortLabels[slot] {
      displayName = short
    } else {
      displayName = city.name
    }
    let subtitle = (slot == atlas.active ? "Playing · " : "") + compactPopulation(city.stats.pop)
    let thumbKey = thumbnailKey(slot: slot, city: city)

    return Button {
      selectedSlot = slot
      errorMessage = ""
      onShowSelection()
    } label: {
      VStack(spacing: 3) {
        Group {
          if let img = thumbnails[thumbKey] {
            Image(decorative: img, scale: 1.0)
              .resizable()
              .scaledToFill()
          } else {
            Color(hex: 0x0d7496)
          }
        }
        .frame(height: thumbHeight)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

        Text(displayName)
          .font(CityTheme.font(12, weight: .heavy))
          .foregroundStyle(isSelected ? CityTheme.navy : .white)
          .lineLimit(1)

        Text(subtitle)
          .font(CityTheme.font(11, weight: .bold))
          .foregroundStyle(isSelected ? Color(hex: 0x253550) : Color(hex: 0xcceaff))
          .lineLimit(1)
      }
      .padding(6)
      .frame(width: nodeWidth)
      .background(
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .fill(isSelected ? CityTheme.gold : Color(hex: 0x1c3452))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .strokeBorder(
            isSelected ? CityTheme.gold : Color(hex: 0x8cb4d3, opacity: 0.45),
            lineWidth: isSelected ? 2 : 1
          )
      )
      .shadow(color: Color(hex: 0x091524, opacity: 0.47), radius: 8, x: 0, y: 4)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(city.name) · \(fmt(city.stats.pop)) residents")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  // MARK: Selected City Card

  @ViewBuilder
  private func selectedCityCard(selected: String) -> some View {
    if let active = try? atlas.city(atlas.active),
      let target = try? atlas.city(selected)
    {
      let s = target.stats
      let info = geographies[target.terrainId]
      let matchingLinks = active.stats.regional.links.filter { $0.name == target.name }

      VStack(alignment: .leading, spacing: 10) {
        Text((kAtlasTypeNames[selected] ?? "City").uppercased())
          .font(CityTheme.font(11, weight: .black))
          .tracking(1.1)
          .foregroundStyle(CityTheme.gold)

        Text(target.name)
          .font(CityTheme.font(22, weight: .heavy))
          .foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)

        Text(
          info?.description
            ?? "Your original city and its local save. Visit a neighbor and come back here at any time."
        )
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)

        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
          spacing: 6
        ) {
          statCell("Population", fmt(s.pop))
          statCell("Jobs", fmt(s.jobs))
          statCell("Budget", cash(target.money))
          statCell("Active stops", fmt(s.activeStops))
        }

        if selected == atlas.active {
          Button("Return to city", action: onClose)
            .buttonStyle(CityPrimaryButtonStyle())

          Text("Select a neighboring city on the map to play it or add a connection.")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
            .fixedSize(horizontal: false, vertical: true)
        } else {
          Button {
            visitCity(selected)
          } label: {
            HStack(spacing: 6) {
              Text("Play \(target.name)")
                .lineLimit(1)
              Image(systemName: "arrow.right")
                .font(.system(size: 14, weight: .bold))
            }
          }
          .buttonStyle(CityPrimaryButtonStyle())

          VStack(alignment: .leading, spacing: 3) {
            Text("Connect from \(active.name)")
              .font(CityTheme.font(14, weight: .heavy))
              .foregroundStyle(.white)
            Text("\(cash(active.money)) available · shared commuter and freight routes")
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
          }
          .padding(.top, 4)

          connectionButton(slot: selected, mode: .road, active: active, other: target)
          connectionButton(slot: selected, mode: .rail, active: active, other: target)
        }

        ForEach(Array(matchingLinks.enumerated()), id: \.offset) { _, link in
          let modeName = Intercity.spec(for: link.mode).name
          let text =
            link.ready
            ? "\(modeName): \(fmt(link.inbound + link.outbound)) commuters · \(fmt(link.freight)) freight · \(cash(link.net))/mo"
            : "\(modeName): Waiting for transport access"
          Text(text)
            .font(CityTheme.caption)
            .foregroundStyle(Color(hex: 0xa0ebd0))
            .fixedSize(horizontal: false, vertical: true)
        }

        Text("Your city saves before switching. Only the city you’re playing advances.")
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale)
          .padding(.top, 4)
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Selected city")
    }
  }

  private func statCell(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label)
        .font(CityTheme.micro)
        .foregroundStyle(CityTheme.pale)
      Text(value)
        .font(CityTheme.font(15, weight: .heavy))
        .foregroundStyle(CityTheme.mint)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 10)
    .padding(.vertical, 8)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(CityTheme.navyDeep.opacity(0.67))
    )
  }

  private func connectionButton(
    slot: String,
    mode: LinkMode,
    active: City,
    other: City
  ) -> some View {
    let route = Intercity.spec(for: mode)
    let linked = atlas.connections(slot).contains { $0.mode == mode }
    let needsRail =
      mode == .rail && (Intercity.census(active).rail < 2 || Intercity.census(other).rail < 2)
    let needsRoad = mode == .road && (active.stats.roads == 0 || other.stats.roads == 0)
    let cannotAfford = active.money < route.cost
    let blocked = !linked && (needsRail || needsRoad || cannotAfford)

    let detail: String
    if linked {
      detail = "Remove link"
    } else if needsRail {
      detail = "Needs 2 linked stations per city"
    } else if needsRoad {
      detail = "Both cities need roads"
    } else if cannotAfford {
      detail = "Not enough funds"
    } else {
      detail = "\(cash(route.cost)) · \(cash(route.upkeep))/mo per city"
    }

    return Button {
      toggleLink(slot: slot, mode: mode)
    } label: {
      HStack(spacing: 10) {
        Image(systemName: mode == .road ? "point.topleft.down.curvedto.point.bottomright.up" : "tram.fill")
          .font(.system(size: 16, weight: .bold))
          .foregroundStyle(mode == .road ? CityTheme.gold : CityTheme.cyan)
          .frame(width: 22)

        VStack(alignment: .leading, spacing: 2) {
          Text("\(route.name) \(linked ? "connected" : "link")")
            .font(CityTheme.label)
          Text(detail)
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
        }
        Spacer(minLength: 4)
        Image(systemName: linked ? "checkmark" : "plus")
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(linked ? CityTheme.green : CityTheme.pale)
      }
    }
    .buttonStyle(CityRowButtonStyle(isSelected: linked, isMuted: blocked))
    .accessibilityAddTraits(linked ? .isSelected : [])
  }

  // MARK: Actions

  private func thumbnailKey(slot: String, city: City) -> String {
    "\(atlas.data.current):\(slot):\(city.terrainId):\(city.revision)"
  }

  private func refreshThumbnails() {
    var next = thumbnails
    for slot in atlas.slots {
      guard let city = try? atlas.city(slot) else { continue }
      let key = thumbnailKey(slot: slot, city: city)
      if next[key] == nil, let img = AtlasLoader.thumbnail(for: city) {
        next[key] = img
      }
    }
    thumbnails = next
  }

  private func switchRegion(_ index: Int) {
    guard index != atlas.data.current else { return }
    do {
      let next = try atlas.changeRegion(index)
      errorMessage = ""
      selectedSlot = atlas.active
      version += 1
      onCityChanged(next)
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private func createRegion() {
    do {
      let next = try atlas.addRegion(newRegionName)
      errorMessage = ""
      newRegionName = ""
      showNewRegionForm = false
      selectedSlot = atlas.active
      version += 1
      onCityChanged(next)
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private func createLocalCity() {
    do {
      let next = try atlas.addCity(newCityName, newCityTerrain)
      errorMessage = ""
      newCityName = ""
      showLocalCityForm = false
      selectedSlot = atlas.active
      version += 1
      onPlayCity(next)
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private func visitCity(_ slot: String) {
    do {
      let next = try atlas.visit(slot)
      errorMessage = ""
      selectedSlot = atlas.active
      version += 1
      onPlayCity(next)
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private func toggleLink(slot: String, mode: LinkMode) {
    do {
      let next = try atlas.link(slot, mode)
      errorMessage = ""
      version += 1
      onCityChanged(next)
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}
