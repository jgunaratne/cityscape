import Foundation
import SwiftUI

// MARK: Panels View

/// Native SwiftUI port of all `panelMarkup` panels from `src/ui/hud.ts`,
/// plus `network.ts` (multiplayer) and `away.ts` (AI Autopilot).
struct PanelsView: View {
  @ObservedObject var controller: GameController
  @ObservedObject var settings: AppSettings
  @ObservedObject var room: MultiplayerClient
  @ObservedObject var away: AwayModeClient
  @ObservedObject var growth: GrowthClient
  @ObservedObject var music: Soundtrack

  @State private var renameDraft: String = ""

  var body: some View {
    if let active = controller.panel {
      let _ = controller.cityVersion
      GeometryReader { proxy in
        let size = proxy.size
        let isAtlas = (active == .regions)
        let isCompact = size.width < 740
        let panelWidth: CGFloat =
          isAtlas
          ? min(size.width - 28, 920)
          : min(size.width - 24, isCompact ? 380 : 372)
        let maxHeight: CGFloat =
          isAtlas
          ? max(320, size.height - 40)
          : max(260, size.height - (isCompact ? 150 : 176))

        ZStack(alignment: isAtlas ? .center : (isCompact ? .center : .topLeading)) {
          if isAtlas {
            Color.black.opacity(0.45)
              .ignoresSafeArea()
              .onTapGesture { controller.closePanel() }
          }

          VStack(alignment: .leading, spacing: 0) {
            panelHeader(title: panelTitle(for: active))
              .padding(.horizontal, 18)
              .padding(.top, 14)
              .padding(.bottom, 10)

            Rectangle()
              .fill(CityTheme.stroke)
              .frame(height: 1)

            ScrollView {
              VStack(alignment: .leading, spacing: 12) {
                panelBody(for: active)
              }
              .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
          }
          .frame(width: panelWidth)
          .frame(maxHeight: maxHeight)
          .citySurface(cornerRadius: 20)
          .padding(.leading, (!isAtlas && !isCompact) ? 78 : 0)
          .padding(.top, (!isAtlas && !isCompact) ? 74 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .onAppear {
        if active == .cityMenu {
          renameDraft = controller.city.name
        }
      }
      .onChange(of: controller.panel) { _, next in
        if next == .cityMenu {
          renameDraft = controller.city.name
        }
      }
      .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }
  }

  // MARK: Header & Title

  private func panelHeader(title: String) -> some View {
    HStack(spacing: 10) {
      Text(title)
        .font(CityTheme.title)
        .foregroundStyle(.white)
        .lineLimit(1)
      Spacer()
      Button {
        controller.closePanel()
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(.white)
          .frame(width: 38, height: 38)
          .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
              .fill(CityTheme.rowFill)
          )
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Close")
    }
  }

  private func panelTitle(for panel: CityPanel) -> String {
    switch panel {
    case .cityMenu: return "Manage city"
    case .newCity: return "New city"
    case .sharedMenu: return "Shared city"
    case .settings: return "Settings"
    case .budget: return "City overview"
    case .funding: return "Service funding"
    case .trends: return "City trends"
    case .demandInfo: return "Zone demand"
    case .layers: return "Map layers"
    case .centerPlan: return "Downtown density"
    case .milestones: return "City milestones"
    case .help: return "How to play"
    case .inspect: return inspectTitle(tile: controller.inspectedTile)
    case .services: return "Services"
    case .multiplayer:
      if room.state != nil { return "Shared city" }
      return room.isConnecting ? "Connecting…" : "Play together"
    case .away: return "AI Autopilot"
    case .growth: return "Grow city"
    case .regions, .regionGate, .preparing: return "Regions"
    case .bridgeStyles: return "Bridge style"
    }
  }

  // MARK: Panel Router

  @ViewBuilder
  private func panelBody(for panel: CityPanel) -> some View {
    switch panel {
    case .cityMenu:
      cityMenuPanel
    case .newCity:
      newCityPanel
    case .sharedMenu:
      sharedMenuPanel
    case .settings:
      settingsPanel
    case .budget:
      budgetPanel
    case .funding:
      FundingPanelView(
        city: controller.city,
        allowed: room.leader,
        onSelectTab: { selectReportTab($0) },
        onSetFunding: { dept, level in controller.setPolicy(dept.rawValue, value: level) },
        onSetCleanAir: { enabled in controller.setPolicy("cleanAir", value: enabled) },
        onIssueBond: { controller.setPolicy("bond", value: true) }
      )
    case .trends:
      TrendsPanelView(
        city: controller.city,
        onSelectTab: { selectReportTab($0) },
        onSelectAdvice: { layer, idx in controller.focusAdvice(layer: layer, index: idx) }
      )
    case .demandInfo:
      demandInfoPanel
    case .layers:
      layersPanel
    case .centerPlan:
      centerPlanPanel
    case .milestones:
      milestonesPanel
    case .help:
      helpPanel
    case .inspect:
      inspectPanel(tile: controller.inspectedTile)
    case .services:
      servicesPanel
    case .multiplayer:
      multiplayerPanel
    case .away:
      awayPanel
    case .growth:
      GrowthPanelView(
        growth: growth,
        room: room,
        city: controller.city,
        pilot: away,
        onOpenAutopilot: { controller.openPanel(.away) }
      )
    case .regions:
      if let atlas = controller.atlas {
        AtlasView(
          atlas: atlas,
          initialSelection: controller.selectedSlot,
          onCityChanged: { controller.handleAtlasCityChanged($0) },
          onPlayCity: { controller.switchCity($0) },
          onClose: { controller.closePanel() }
        )
      } else {
        preparingPanel
      }
    case .regionGate:
      regionGatePanel
    case .preparing:
      preparingPanel
    case .bridgeStyles:
      BridgePickerPanelView(selected: controller.bridgeStyle) { style in
        controller.setBridgeStyle(style)
      }
    }
  }

  private func selectReportTab(_ tab: ReportTab) {
    switch tab {
    case .budget: controller.openPanel(.budget)
    case .funding: controller.openPanel(.funding)
    case .trends: controller.openPanel(.trends)
    }
  }

  // MARK: City Menu, New City, Shared Menu

  private var cityMenuPanel: some View {
    VStack(alignment: .leading, spacing: 12) {
      chooseRow("Regions", subtitle: "Visit four cities · Connect road and rail") {
        controller.openPanel(.regions)
      }

      VStack(alignment: .leading, spacing: 6) {
        Text("City name")
          .font(CityTheme.label)
          .foregroundStyle(CityTheme.pale)
        HStack(spacing: 8) {
          TextField("City name", text: $renameDraft)
            .font(CityTheme.body)
            .foregroundStyle(.white)
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .frame(minHeight: 42)
            .background(
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(CityTheme.navyCard)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(CityTheme.stroke, lineWidth: 1)
            )
            .onChange(of: renameDraft) { _, value in
              if value.count > 22 { renameDraft = String(value.prefix(22)) }
            }
            .onSubmit {
              controller.renameCity(renameDraft)
            }

          Button {
            controller.renameCity(renameDraft)
          } label: {
            Image(systemName: "checkmark")
              .font(.system(size: 16, weight: .bold))
              .foregroundStyle(CityTheme.navy)
              .frame(width: 44, height: 42)
              .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                  .fill(CityTheme.gold)
              )
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Rename city")
        }
      }

      infoLine("Current rank", cityRank(controller.city.peak))

      Button {
        controller.save(silent: false)
      } label: {
        Label("Save city", systemImage: "square.and.arrow.down")
      }
      .buttonStyle(CityPrimaryButtonStyle())

      Text(
        controller.saved
          ? "Autosave is on. Your last city loads when you return."
          : "Saves are stored on this iPad."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)

      iconRow("Export backup…", symbol: "square.and.arrow.up") {
        controller.requestExport()
      }
      iconRow("Import backup…", symbol: "folder") {
        controller.isShowingImporter = true
      }
      iconRow("Share postcard…", symbol: "camera.viewfinder") {
        controller.capturePostcard()
      }

      chooseRow("City milestones") {
        controller.openPanel(.milestones)
      }
      chooseRow("Start a new city") {
        controller.openPanel(.newCity)
      }
    }
  }

  private var newCityPanel: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Start a new region. Your current city will stay in its own region.")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)

      chooseRow(
        "Play an example city",
        subtitle: "New York, San Francisco, Seattle or Los Angeles"
      ) {
        controller.openPanel(.regions)
      }
      iconRow("Port Azure · Starter city", symbol: "building.2.fill") {
        controller.newCity(starter: true)
      }
      iconRow("Empty river valley", symbol: "tree.fill") {
        controller.newCity(starter: false)
      }
      chooseRow("Cancel") {
        controller.openPanel(.cityMenu)
      }
    }
  }

  private var sharedMenuPanel: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(
        "Shared cities live on the server. To rename or reset this city, first save it as your solo city."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)

      chooseRow("Players and room controls") {
        controller.openPanel(.multiplayer)
      }
    }
  }

  // MARK: Settings

  private var settingsPanel: some View {
    VStack(alignment: .leading, spacing: 12) {
      Button {
        controller.openPanel(.away)
      } label: {
        HStack(spacing: 10) {
          Image(systemName: "sparkles")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(CityTheme.cyan)
          VStack(alignment: .leading, spacing: 2) {
            Text("AI Autopilot")
              .font(CityTheme.label)
              .foregroundStyle(.white)
            Text(away.subtitle)
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
          }
          Spacer()
          Text(away.badgeLabel)
            .font(CityTheme.font(12, weight: .heavy))
            .foregroundStyle(CityTheme.gold)
        }
      }
      .buttonStyle(CityRowButtonStyle())

      // Soundtrack controls.
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Soundtrack")
            .font(CityTheme.label)
            .foregroundStyle(.white)
          Spacer()
          Text("Lyria · \(Soundtrack.score.count) tracks")
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
        }

        HStack(spacing: 8) {
          smallIconButton(
            symbol: music.enabled ? "pause.fill" : "play.fill",
            label: music.enabled ? "Pause music" : "Play music"
          ) {
            music.toggle()
          }
          Text(music.currentTrack.title)
            .font(CityTheme.caption)
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
          smallIconButton(symbol: "forward.end.fill", label: "Next track") {
            controller.nextMusicTrack()
          }
        }

        HStack(spacing: 8) {
          smallIconButton(
            symbol: music.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
            label: music.muted ? "Unmute music" : "Mute music"
          ) {
            controller.toggleMusicMute()
          }
          Slider(
            value: Binding(
              get: { music.volume },
              set: { controller.setMusicVolume($0) }
            ),
            in: 0...1
          )
          .tint(CityTheme.gold)
          Text(music.muted ? "Off" : "\(Int((music.volume * 100).rounded()))%")
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
            .monospacedDigit()
            .frame(width: 36, alignment: .trailing)
        }
      }
      .padding(12)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.navyCard)
      )

      VStack(alignment: .leading, spacing: 4) {
        infoLine("Sound effects", "\(Int((controller.effectsVolume * 100).rounded()))%")
        Slider(
          value: Binding(
            get: { controller.effectsVolume },
            set: { controller.setEffectsVolume($0) }
          ),
          in: 0...1
        )
        .tint(CityTheme.gold)
      }

      Toggle(
        "Harbor ambience",
        isOn: Binding(
          get: { controller.harborAmbient },
          set: { controller.setHarborAmbient($0) }
        )
      )
      .font(CityTheme.label)
      .foregroundStyle(.white)
      .tint(CityTheme.gold)

      HStack {
        Text("Lighting")
          .font(CityTheme.label)
          .foregroundStyle(.white)
        Spacer()
        Picker(
          "Lighting",
          selection: Binding(
            get: { controller.lighting },
            set: { controller.setLighting($0) }
          )
        ) {
          Text("Daylight").tag(LightMode.day)
          Text("Golden hour").tag(LightMode.sunset)
          Text("Night").tag(LightMode.night)
        }
        .pickerStyle(.menu)
        .tint(CityTheme.gold)
      }

      HStack {
        Text("Graphics quality")
          .font(CityTheme.label)
          .foregroundStyle(.white)
        Spacer()
        Picker(
          "Graphics quality",
          selection: Binding(
            get: { controller.detail },
            set: { controller.setDetail($0) }
          )
        ) {
          Text("Balanced").tag(DetailLevel.auto)
          Text("High detail").tag(DetailLevel.high)
          Text("Performance").tag(DetailLevel.low)
        }
        .pickerStyle(.menu)
        .tint(CityTheme.gold)
      }

      Toggle(
        "Tilt-shift blur",
        isOn: Binding(
          get: { controller.doBlur },
          set: { controller.setBlur($0) }
        )
      )
      .font(CityTheme.label)
      .foregroundStyle(.white)
      .tint(CityTheme.gold)
      .disabled(controller.detail == .low)

      Toggle(
        "Reduce motion",
        isOn: Binding(
          get: { controller.reducedMotion },
          set: { controller.setReducedMotion($0) }
        )
      )
      .font(CityTheme.label)
      .foregroundStyle(.white)
      .tint(CityTheme.gold)

      Text(
        "Performance mode lowers resolution and turns off textures and blur. Reduced motion stops decorative animations."
      )
      .font(CityTheme.micro)
      .foregroundStyle(CityTheme.pale)

      if controller.viewMode == .threeD {
        HStack {
          Text("Camera tilt")
            .font(CityTheme.label)
            .foregroundStyle(.white)
          Spacer()
          HStack(spacing: 6) {
            smallIconButton(symbol: "chevron.up", label: "Tilt up") {
              controller.tiltCamera(-0.12)
            }
            smallIconButton(symbol: "chevron.down", label: "Tilt down") {
              controller.tiltCamera(0.12)
            }
          }
        }
      }

      Toggle(
        "Keyboard shortcuts",
        isOn: Binding(
          get: { controller.shortcutsEnabled },
          set: { controller.setShortcutsEnabled($0) }
        )
      )
      .font(CityTheme.label)
      .foregroundStyle(.white)
      .tint(CityTheme.gold)

      iconRow("iPad & Backups…", symbol: "ipad") {
        controller.isShowingIPadSettings = true
      }
      iconRow("Share postcard…", symbol: "camera.viewfinder") {
        controller.capturePostcard()
      }
      chooseRow("Grow city with Nova") { controller.openPanel(.growth) }
      chooseRow("Multiplayer and AI") { controller.openPanel(.multiplayer) }
      chooseRow("Map layers") { controller.openPanel(.layers) }
      chooseRow("Regions") { controller.openPanel(.regions) }
      chooseRow("Manage city", subtitle: "Rename, save or start over") {
        controller.openPanel(.cityMenu)
      }
      chooseRow("How to play") { controller.openPanel(.help) }
    }
  }

  // MARK: Budget / Overview & Demand

  private var budgetPanel: some View {
    let city = controller.city
    let s = city.stats
    return VStack(alignment: .leading, spacing: 12) {
      ReportNavView(current: .budget, onSelect: selectReportTab)

      VStack(spacing: 6) {
        infoLine("Treasury", cash(city.money))
        infoLine("Tax income", cash(s.income - s.regional.revenue))
        if !s.regional.links.isEmpty {
          infoLine("Regional income", cash(s.regional.revenue))
        }
        infoLine("Upkeep", cash(s.expenses - s.debtPayment))
        if s.debtPayment != 0 {
          infoLine("Bond payment", cash(s.debtPayment))
        }
        infoLine(
          "Monthly balance",
          netCash(s.net),
          valueColor: s.net < 0 ? CityTheme.loss : CityTheme.green
        )
      }
      .padding(12)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.navyCard)
      )

      VStack(alignment: .leading, spacing: 4) {
        infoLine("Tax rate", "\(city.tax)%")
        Slider(
          value: Binding(
            get: { Double(city.tax) },
            set: { controller.setTax(Int($0.rounded())) }
          ),
          in: 0...20,
          step: 1
        )
        .tint(CityTheme.gold)
        .disabled(!room.leader)
        Text("Higher taxes raise income but lower happiness and demand.")
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale)
      }

      VStack(alignment: .leading, spacing: 6) {
        infoLine(
          "Schools · High · Universities",
          "\(s.schools) · \(s.highSchools) · \(s.universities)"
        )
        infoLine(
          "Seaports · Airports · Yards",
          "\(s.seaports) · \(s.airports) · \(s.shippingYards)"
        )

        if !s.regional.links.isEmpty {
          sectionHeading("Intercity travel")
          infoLine("Arriving · departing", "\(fmt(s.regional.inbound)) · \(fmt(s.regional.outbound))")
          infoLine("Rail passengers", fmt(s.regional.rail))
          infoLine("Freight units", fmt(s.regional.freight))
          infoLine("Route upkeep", cash(s.regional.upkeep))
        }

        infoLine("Public beaches", fmt(s.beaches))
        infoLine("Home land value", "\(s.conditions.landValue)/100")
        infoLine("Air pollution at homes", "\(s.conditions.pollution)/100")
        infoLine("Overpasses", fmt(s.overpasses))
        infoLine("Road congestion", "\(s.traffic)%")
        infoLine("Peak-hour trips", fmt(s.peakTrips))
        infoLine("Congested segments", fmt(s.hotspots))
        infoLine("Daily riders", fmt(s.riders))
        infoLine("Peak car trips avoided by rail", fmt(s.railCommuters))
        infoLine("Express · elevated rails", "\(fmt(s.fastTrack)) · \(fmt(s.elevatedRails))")
        infoLine("Civic buildings", fmt(s.civicCount))
        infoLine("Connected stops", fmt(s.activeStops))
        infoLine("Residents · Jobs", "\(fmt(s.pop)) · \(fmt(s.jobs))")
        infoLine(
          "Wind · Coal · Nuclear",
          "\(fmt(s.turbines)) · \(fmt(s.coalPlants)) · \(fmt(s.nuclearPlants))"
        )

        infoLine("Electricity", "\(fmt(s.pop)) / \(fmt(s.power))")
        capacityBar(value: s.pop, maxValue: s.power)

        infoLine("Water", "\(fmt(s.pop)) / \(fmt(s.water))")
        capacityBar(value: s.pop, maxValue: s.water)

        if min(s.power, s.water) < s.pop {
          Text("Growth paused. Power or water capacity is too low.")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.warning)
            .padding(.top, 4)
          chooseRow("Resolve growth") {
            controller.openPanel(.growth)
          }
        }
      }

      chooseRow("Zone demand") {
        controller.openPanel(.demandInfo)
      }
    }
  }

  private var demandInfoPanel: some View {
    let demand = controller.city.stats.demand
    let entries: [(String, Int, Color)] = [
      ("Residential", Int((demand.count > 0 ? demand[0] : 0).rounded()), Color(hex: 0x4ee88e)),
      ("Commercial", Int((demand.count > 1 ? demand[1] : 0).rounded()), Color(hex: 0x4cb2ff)),
      ("Industrial", Int((demand.count > 2 ? demand[2] : 0).rounded()), Color(hex: 0xffc64a)),
    ]
    return VStack(alignment: .leading, spacing: 12) {
      Text("High demand means new lots of that type will grow faster.")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)

      ForEach(entries, id: \.0) { name, value, color in
        VStack(alignment: .leading, spacing: 5) {
          infoLine(name, "\(value)%")
          GeometryReader { geo in
            ZStack(alignment: .leading) {
              Capsule().fill(Color.white.opacity(0.12))
              Capsule()
                .fill(color)
                .frame(width: geo.size.width * CGFloat(clamp(value, 0, 100)) / 100.0)
            }
          }
          .frame(height: 8)
        }
      }

      Text(
        "Build homes for workers, shops for customers and industry for jobs. Keep factories away from homes, or add parks to reduce smog."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)

      chooseRow("City overview") {
        controller.openPanel(.budget)
      }
    }
  }

  // MARK: Layers & Downtown Density

  private var layersPanel: some View {
    let activeLayer = controller.cutaway ? "underground" : controller.layer
    let baseLayers: [(String, String)] = [
      ("", "Natural"),
      ("traffic", "Traffic"),
      ("zones", "Zones"),
      ("access", "Road access"),
      ("water", "Water and pipes"),
      ("transit", "Transit and subways"),
      ("underground", "Underground"),
    ]
    let allLayers = baseLayers + CivicReports.civicLayers.map { ($0.key.rawValue, $0.title) }
    let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    return VStack(alignment: .leading, spacing: 12) {
      Text("Use the 2D view to see each lot clearly.")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)

      LayerKeyView(layer: activeLayer)

      LazyVGrid(columns: columns, spacing: 8) {
        ForEach(allLayers, id: \.0) { key, title in
          let isSelected = (activeLayer == key)
          Button {
            controller.setLayer(key)
          } label: {
            HStack(spacing: 6) {
              Text(title)
                .font(CityTheme.font(12, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
              Spacer(minLength: 0)
              if isSelected {
                Image(systemName: "checkmark")
                  .font(.system(size: 12, weight: .bold))
                  .foregroundStyle(CityTheme.gold)
              }
            }
          }
          .buttonStyle(CityRowButtonStyle(isSelected: isSelected))
        }
      }

      if CivicReports.civicLayerTitles[activeLayer] == nil {
        Text(layerLegendText(activeLayer))
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)
      }

      chooseRow("Plan downtown density", subtitle: "Preview high, medium and low bands") {
        controller.openPanel(.centerPlan)
      }

      sectionHeading("Explore this city")
      ForEach(controller.placeShortcuts) { place in
        chooseRow(place.title) {
          controller.jumpToPlace(place)
        }
      }
    }
  }

  private func layerLegendText(_ layer: String) -> String {
    switch layer {
    case "traffic":
      return
        "Green: under 25% · Yellow: 25–44% · Orange: 45–69% · Red: 70%+. Tap a road to inspect peak-hour trips."
    case "transit":
      return "Cyan: bus stops · Orange: rail · Violet: subway · White: stations"
    case "zones":
      return "Green: homes · Blue: commerce · Yellow: industry · Purple: mixed use"
    case "water":
      return
        "Cyan: towers & pumps · Blue: pressurized pipes · Amber: dry pipes · Aqua: hydrated (6-tile reach) · Red: unpiped zones"
    case "access":
      return "Green: within two lots of a road. Red: too far away."
    default:
      return "See the landscape without overlays."
    }
  }

  @ViewBuilder
  private var centerPlanPanel: some View {
    if let draft = controller.densityDraft {
      let totalChanged = draft.up + draft.down
      let canAfford = draft.cost <= controller.city.money && draft.cost > 0
      VStack(alignment: .leading, spacing: 12) {
        Text(
          "Preview a dense center, a mid-rise belt and low-density outskirts. Uses stay the same: homes remain homes, shops remain shops."
        )
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)

        HStack(spacing: 0) {
          Color(hex: 0xa8ee80)
          Color(hex: 0x3da9ff)
          Color(hex: 0xc35bff)
        }
        .frame(height: 10)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

        Text("Green: low · Blue: medium · Purple: high")
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale)

        Toggle(
          "Only raise density",
          isOn: Binding(
            get: { draft.infill },
            set: { controller.planDowntownDensity(infill: $0) }
          )
        )
        .font(CityTheme.label)
        .foregroundStyle(.white)
        .tint(CityTheme.gold)

        infoLine("Upzone", "\(fmt(draft.up)) lots")
        infoLine("Downzone", "\(fmt(draft.down)) lots")

        Text(
          totalChanged > 0
            ? "Rebuilding vacates \(fmt(totalChanged)) lots, displacing \(fmt(draft.residents)) residents. New buildings need road access, utilities and 2–4 game months."
            : "No changes needed."
        )
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.warning)

        Button("Rezone · \(cash(draft.cost))") {
          controller.applyDowntownDensity()
        }
        .buttonStyle(CityPrimaryButtonStyle())
        .disabled(!canAfford)

        if draft.cost > controller.city.money {
          Text("Not enough funds.")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.loss)
        }

        chooseRow("Cancel preview") {
          controller.closePanel()
        }
      }
    }
  }

  // MARK: Milestones, Services, Help

  private var milestonesPanel: some View {
    let peak = controller.city.peak
    return VStack(alignment: .leading, spacing: 10) {
      infoLine("Peak population", fmt(peak))
      ForEach(Array(CityTheme.ranks.dropFirst().enumerated()), id: \.offset) { _, entry in
        let ready = peak >= entry.limit
        let unlockName = TOOLS.first(where: { $0.unlock == entry.limit })?.name ?? "City rank"
        HStack(spacing: 10) {
          Image(systemName: ready ? "checkmark.circle.fill" : "lock.fill")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(ready ? CityTheme.green : CityTheme.pale.opacity(0.6))
          VStack(alignment: .leading, spacing: 2) {
            Text(entry.name)
              .font(CityTheme.label)
              .foregroundStyle(.white)
            Text(unlockName)
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
          }
          Spacer()
          Text(fmt(entry.limit))
            .font(CityTheme.font(13, weight: .heavy))
            .foregroundStyle(ready ? CityTheme.green : CityTheme.pale)
            .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(ready ? CityTheme.green.opacity(0.1) : CityTheme.navyCard)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(ready ? CityTheme.green.opacity(0.35) : CityTheme.stroke, lineWidth: 1)
        )
      }
    }
  }

  private var servicesPanel: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Grow your city to unlock more services.")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
      HStack(spacing: 8) {
        ForEach([8, 9], id: \.self) { k in
          ToolOptionButton(city: controller.city, toolId: k, isActive: controller.tool == k) {
            controller.select(k)
          }
        }
      }
      chooseRow("See all milestones") {
        controller.openPanel(.milestones)
      }
    }
  }

  private var helpPanel: some View {
    VStack(alignment: .leading, spacing: 10) {
      helpSection(
        "Explore the region",
        "Tap Regions (or press R) to visit neighboring cities or start your own. Connect them by road or rail to share jobs and freight. Only your current city advances."
      )
      helpSection(
        "Build a neighborhood",
        "Choose Roads and drag a street, then drag out green homes, blue shops or yellow factories. Select Low, Medium or High density. Purple mixed-use lots combine homes and shops. New zones start empty. With a road within two tiles, power and water, buildings open in 2–4 game months. Tap a lot to check progress. Choose Bridge in Roads or Transit to pick a style. Drag straight across water to build a span, or trace an existing bridge with the same tool to change its style for free. Adjacent high-density lots of the same type can share a taller skyscraper once they mature. Draw over roads to upgrade them. Roads clear buildings in their path, including the entire site of a large building. Cross rail with a road in either order to add a $60 overpass. Choose Curve (C) to bend a drag and Flip (F) to reverse it."
      )
      helpSection(
        "Manage city services",
        "Open City overview. Funding changes how far schools, hospitals, fire and police stations and parks reach. Trends shows the past two years. Tap an advisor tip to find the affected neighborhood."
      )
      helpSection(
        "Keep your city growing",
        "Use Utilities to keep power and water above your population. Add parks, balance jobs with homes and unlock services and high-rises at population milestones."
      )
      helpSection(
        "Transit",
        "Connect two bus stops by road or two stations by rail. Put one stop near homes and the other near jobs to reduce car trips. Draw High speed over existing tracks to upgrade them. End Elevated in line with a surface track to add a ramp. Select Subway for the underground map (U). Start a tunnel on the last surface track, or use Portal where a tunnel crosses a track."
      )
      helpSection(
        "Services",
        "Choose Education, Civic, Attractions or Transport. Pick a size before placing a campus. For beaches, open Parks."
      )
      helpSection(
        "Explore",
        "Use two fingers to pan and pinch-zoom, or three fingers (or the 1-finger Orbit button) to orbit and tilt in 3D. Choose the hand tool (P) to pan faster without placing anything. Tap any lot with no tool selected to inspect it."
      )

      VStack(spacing: 6) {
        infoLine("Build tools", "1 – 9, 0")
        infoLine("Cancel / undo", "Esc / ⌘Z")
        infoLine("Pan / rotate", "WASD / Q E")
        infoLine("Select / build", "Arrows / Return")
        infoLine("Zoom / center", "+ − / H")
        infoLine("Pause or play", "Space")
        infoLine("Regions", "R")
        infoLine("Underground map", "U")
        infoLine("Play or pause music", "M")
      }
      .padding(12)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.navyCard)
      )
    }
  }

  private func helpSection(_ title: String, _ body: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      sectionHeading(title)
      Text(body)
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  // MARK: Tile Inspector

  private func inspectTitle(tile: Int) -> String {
    guard tile >= 0 && tile < kGridLen else { return "Inspect" }
    let city = controller.city
    let x = tile % kGridN
    let z = tile / kGridN
    let id = city.type.safe(tile)
    if city.viaduct.safe(tile) == TILE.TRAIN_STATION { return "Elevated train station" }
    if city.viaduct.safe(tile) == TILE.MAGLEV { return "Maglev rail" }
    if city.viaduct.safe(tile) != 0 {
      return city.railRamps.safe(tile) != 0 ? "Rail ramp" : "Elevated rail"
    }
    if city.portals.safe(tile) != 0 { return "Rail portal" }
    if city.fast.safe(tile) == 2 { return "Maglev rail" }
    if city.fast.safe(tile) != 0 { return "High-speed rail" }
    if city.crossing.safe(tile) != 0 { return "Road over rail" }
    if id == TILE.RAIL && terrainOf(city).water(x, z) { return "Rail bridge" }
    if GradedRoad.isHillTunnel(city, x, z, id) {
      return (id == TILE.FREEWAY || id == TILE.MEGA_HIGHWAY) ? "Highway tunnel" : "Road tunnel"
    }
    if id == TILE.RES && terrainOf(city).water(x, z) { return "Houseboat" }
    if id != 0 && id < TOOLS.count { return TOOLS[id].name }
    return terrainOf(city).terrainName(x, z)
  }

  @ViewBuilder
  private func inspectPanel(tile: Int) -> some View {
    if tile >= 0 && tile < kGridLen {
      let city = controller.city
      let id = city.type.safe(tile)
      let x = tile % kGridN
      let z = tile / kGridN
      let size = Sites.siteSize(city.site.safe(tile))
      let tower = isZone(id) ? TowerParcels.towerSite(TowerParcels.towerParcels(city), tile) : nil
      let lots = tower?.tiles ?? [tile]
      let cap = lots.reduce(0) { sum, i in
        let lvl = city.level.safe(i)
        if let table = housing[id], lvl >= 0, lvl < table.count {
          return sum + table[lvl]
        }
        return sum
      }
      let jobs = lots.reduce(0) { sum, i in
        let lvl = city.level.safe(i)
        if let table = employment[id], lvl >= 0, lvl < table.count {
          return sum + table[lvl]
        }
        return sum
      }
      let bridgeIdx =
        (city.over.safe(tile) != 0 || city.viaduct.safe(tile) != 0)
        ? city.upperBridgeStyle.safe(tile)
        : city.bridgeStyle.safe(tile)
      let extras = [
        city.viaduct.safe(tile),
        city.over.safe(tile),
        city.bus.safe(tile),
        city.under.safe(tile),
      ].filter { $0 != 0 && $0 < TOOLS.count }

      VStack(alignment: .leading, spacing: 8) {
        infoLine("Location", "\(x + 1), \(z + 1)")

        if let tower = tower {
          infoLine("Tower footprint", "\(tower.width) × \(tower.depth) · \(lots.count) tiles")
          Text("Totals include the entire tower. Clearing one lot leaves the others zoned.")
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
        } else if bridgeIdx > 0 && bridgeIdx < BridgeStyles.names.count {
          infoLine("Bridge style", BridgeStyles.names[bridgeIdx])
        }

        if isRoadType(id) || city.over.safe(tile) != 0 {
          infoLine("Estimated peak trips", fmt(Int(city.trips[tile].rounded())))
        }
        if isRoadType(id) {
          infoLine("Road congestion", "\(city.traffic.safe(tile))%")
        }
        if city.over.safe(tile) != 0 {
          infoLine("Elevated congestion", "\(city.elevatedTraffic.safe(tile))%")
        }
        if cap > 0 || jobs > 0 {
          infoLine("Local congestion", "\(city.localTraffic.safe(tile))%")
        }
        if size > 1 {
          infoLine("Footprint", "\(size) × \(size)")
        }
        if cap > 0 {
          infoLine("Residents", fmt(cap))
        }
        if jobs > 0 {
          infoLine("Jobs", fmt(jobs))
        }

        if city.crossing.safe(tile) != 0 {
          Text(
            "Road overpass with rail below. Bulldoze once to remove the road deck and leave the track."
          )
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)
        }
        if id != 0 && id < TOOLS.count {
          Text(Sites.siteDescription(TOOLS[id], size))
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
        }
        if id > 1 && id != TILE.RAIL {
          infoLine("Road access", city.access.safe(tile) != 0 ? "Connected" : "Out of reach")
        }

        if isZone(id) {
          Text(city.zoneStatus(tile))
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.mint)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(CityTheme.navyCard)
            )
          if city.level.safe(tile) == 0 && !city.constructionBlocker(tile).isEmpty {
            chooseRow("Resolve growth") {
              controller.openPanel(.growth)
            }
          }
        }

        ZoneScoresView(city: city, index: tile)

        ForEach(Array(extras.enumerated()), id: \.offset) { _, t in
          infoLine("Network", TOOLS[t].name)
        }

        if id != 0 || !extras.isEmpty {
          iconRow(
            "Bulldoze \(size > 1 ? "entire site" : "this lot") · \(cash(5 * size * size))",
            symbol: "trash"
          ) {
            controller.clearInspectedTile()
          }
          .padding(.top, 4)
        } else {
          Text("Choose a tool below to build here.")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
        }
      }
    }
  }

  // MARK: Multiplayer Panel

  @ViewBuilder
  private var multiplayerPanel: some View {
    if let state = room.state {
      VStack(alignment: .leading, spacing: 12) {
        if !room.inviteURLString.isEmpty {
          VStack(alignment: .leading, spacing: 6) {
            Text("Invite link")
              .font(CityTheme.label)
              .foregroundStyle(CityTheme.pale)
            HStack(spacing: 8) {
              Text(room.inviteURLString)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .background(
                  RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(CityTheme.navyCard)
                )
              smallIconButton(symbol: "doc.on.doc", label: "Copy invite link") {
                room.copyInviteLink()
              }
            }
          }
        }

        HStack {
          Text("Room code:")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
          Text(state.code)
            .font(.system(size: 13, weight: .bold, design: .monospaced))
            .foregroundStyle(.white)
          Spacer()
          Button("Copy") { room.copyRoomCode() }
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.gold)
        }

        sectionHeading("Players")
        VStack(alignment: .leading, spacing: 6) {
          ForEach(state.players) { player in
            let suffix =
              (player.id == state.you ? " (you)" : "")
              + (player.id == state.leader ? " · Host" : "")
            Text(player.name + suffix)
              .font(CityTheme.label)
              .foregroundStyle(.white)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 10)
              .padding(.vertical, 7)
              .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                  .fill(CityTheme.navyCard)
              )
          }
          if state.bot {
            Text("Nova · AI builder")
              .font(CityTheme.label)
              .foregroundStyle(CityTheme.cyan)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 10)
              .padding(.vertical, 7)
              .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                  .fill(CityTheme.navyCard)
              )
          }
        }

        VStack(alignment: .leading, spacing: 8) {
          Text(state.gemini ? "Gemini planner enabled" : "Local AI planner")
            .font(CityTheme.label)
            .foregroundStyle(.white)
          Text(
            state.gemini
              ? "Nova sends city statistics and build options to Gemini. There is no default turn cap."
              : "Nova uses local rules. Gemini planning requires an approved host device."
          )
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale)

          Button {
            room.send("bot", ["value": !state.bot])
          } label: {
            Text(
              room.leader
                ? (state.bot ? "Remove AI builder" : "Add AI builder")
                : "Only the host can manage Nova"
            )
          }
          .buttonStyle(CityRowButtonStyle())
          .disabled(!room.leader)
        }
        .padding(12)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.navyCard)
        )

        Text(state.activity.isEmpty ? "Waiting for the next build." : state.activity)
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)

        iconRow("Keep as solo city", symbol: "square.and.arrow.down") {
          controller.keepSharedAsSolo()
        }
        iconRow("Leave and restore solo city", symbol: "rectangle.portrait.and.arrow.right") {
          room.disconnect(clear: true)
        }
      }
    } else if room.isConnecting {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 10) {
          ProgressView().tint(CityTheme.gold)
          Text("Connecting to server…")
            .font(CityTheme.body)
            .foregroundStyle(CityTheme.pale)
        }
        chooseRow("Cancel") {
          room.disconnect(clear: true)
        }
      }
    } else {
      VStack(alignment: .leading, spacing: 12) {
        if settings.roomWebSocketURL == nil {
          VStack(alignment: .leading, spacing: 8) {
            Text(
              "Add a Cityscape companion server URL to create or join shared rooms and use Nova online."
            )
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.warning)
            iconRow("Companion server…", symbol: "server.rack") {
              controller.isShowingIPadSettings = true
            }
          }
          .padding(12)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(CityTheme.navyCard)
          )
        }

        VStack(alignment: .leading, spacing: 6) {
          Text("Display name")
            .font(CityTheme.label)
            .foregroundStyle(CityTheme.pale)
          TextField("Mayor", text: $room.name)
            .font(CityTheme.body)
            .foregroundStyle(.white)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .frame(minHeight: 42)
            .background(
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(CityTheme.navyCard)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(CityTheme.stroke, lineWidth: 1)
            )
            .onChange(of: room.name) { _, value in
              if value.count > 20 { room.name = String(value.prefix(20)) }
            }
        }

        Text("Share a copy of your city. Anyone with the invite can build and spend the city budget.")
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)

        Toggle("Enable Gemini planning", isOn: $room.useGemini)
          .font(CityTheme.label)
          .foregroundStyle(.white)
          .tint(CityTheme.gold)

        if let notice = room.approvalNotice {
          DeviceApprovalNoticeView(notice: notice)
        }

        Button {
          room.create(city: controller.city, speed: controller.speed)
        } label: {
          Label("Create room", systemImage: "person.badge.plus")
        }
        .buttonStyle(CityPrimaryButtonStyle())

        HStack {
          Rectangle().fill(CityTheme.stroke).frame(height: 1)
          Text("or join a city")
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
          Rectangle().fill(CityTheme.stroke).frame(height: 1)
        }

        VStack(alignment: .leading, spacing: 6) {
          Text("Room code")
            .font(CityTheme.label)
            .foregroundStyle(CityTheme.pale)
          TextField("Paste room code", text: $room.code)
            .font(CityTheme.body)
            .foregroundStyle(.white)
            .textFieldStyle(.plain)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .frame(minHeight: 42)
            .background(
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(CityTheme.navyCard)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(CityTheme.stroke, lineWidth: 1)
            )
        }

        chooseRow("Join room") {
          room.join(city: controller.city, speed: controller.speed)
        }

        Text("You can also create a room just for you and an AI builder.")
          .font(CityTheme.micro)
          .foregroundStyle(CityTheme.pale)

        if settings.roomWebSocketURL != nil {
          iconRow("Companion server settings…", symbol: "server.rack") {
            controller.isShowingIPadSettings = true
          }
        }
      }
    }
  }

  // MARK: AI Autopilot (Away) Panel

  private var awayPanel: some View {
    let status = away.status
    let planner = AwayModeClient.plannerName(status?.mode ?? away.selectedMode)
    let isPaused = !(status?.paused.isEmpty ?? true)

    return VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Nova · \(planner)")
            .font(CityTheme.font(14, weight: .heavy))
            .foregroundStyle(.white)
          Spacer()
          Button {
            controller.toggleAutopilot()
          } label: {
            Text(isPaused ? "Turn off" : away.label)
              .font(CityTheme.font(12, weight: .heavy))
              .foregroundStyle(away.active && !isPaused ? CityTheme.navy : .white)
              .padding(.horizontal, 14)
              .frame(minHeight: 34)
              .background(
                Capsule()
                  .fill(
                    away.active && !isPaused
                      ? CityTheme.cyan
                      : (isPaused ? CityTheme.coral.opacity(0.85) : CityTheme.rowFillPressed)
                  )
              )
          }
          .buttonStyle(.plain)
          .disabled(!away.canToggle)
          .opacity(away.canToggle ? 1.0 : 0.45)
          .accessibilityLabel(isPaused ? "Turn off Autopilot" : "AI Autopilot: \(away.label)")
        }

        if let clock = away.clock {
          VStack(alignment: .leading, spacing: 5) {
            infoLine("Next turn in", clock.text, valueColor: CityTheme.cyan)
            GeometryReader { geo in
              ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                  .fill(CityTheme.cyan)
                  .frame(width: geo.size.width * CGFloat(clamp(clock.progress, 0.0, 1.0)))
              }
            }
            .frame(height: 6)
          }
        }

        Text(away.statusInfoText)
          .font(CityTheme.caption)
          .foregroundStyle(isPaused ? CityTheme.warning : CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(12)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(CityTheme.navyCard)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(
            isPaused ? CityTheme.warning.opacity(0.5) : CityTheme.stroke,
            lineWidth: 1
          )
      )

      if let status = status {
        Text(away.usageText)
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)

        if status.canResume {
          VStack(alignment: .leading, spacing: 8) {
            if let hint = away.resumeHintText {
              Text(hint)
                .font(CityTheme.caption)
                .foregroundStyle(CityTheme.pale)
            }
            if let notice = away.restartApprovalNotice {
              DeviceApprovalNoticeView(notice: notice)
            }
            if !away.resumeError.isEmpty {
              Text(away.resumeError)
                .font(CityTheme.micro)
                .foregroundStyle(CityTheme.warning)
            }
            Button("Resume Autopilot") {
              away.continueAfterRestart()
            }
            .buttonStyle(CityPrimaryButtonStyle())
          }
        }

        if status.paused.isEmpty {
          let busy = status.planning || status.stroke != nil
          Button(busy ? "Nova is working…" : "Expand now") {
            away.expand()
          }
          .buttonStyle(CityPrimaryButtonStyle())
          .disabled(!away.canExpand)

          Text(away.expandHintText)
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
        }

        if away.canWatchNova {
          chooseRow("Show Nova’s work on the map") {
            controller.watchNova()
          }
        }

        if let report = status.report, report.turns > 0 {
          VStack(alignment: .leading, spacing: 8) {
            sectionHeading("City progress · Recent moves")
            HStack(spacing: 10) {
              Text("\(report.months) months")
                .font(CityTheme.font(12, weight: .heavy))
                .foregroundStyle(.white)
              Text("\(report.growth > 0 ? "+" : "")\(fmt(report.growth)) residents")
                .font(CityTheme.micro)
                .foregroundStyle(CityTheme.green)
              Text("\(netCash(report.balance)) net")
                .font(CityTheme.micro)
                .foregroundStyle(report.balance < 0 ? CityTheme.loss : CityTheme.pale)
            }
            ForEach(Array(report.actions.enumerated()), id: \.offset) { idx, entry in
              Text("\(idx + 1). \(entry)")
                .font(CityTheme.caption)
                .foregroundStyle(CityTheme.pale)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          .padding(12)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(CityTheme.navyCard)
          )
        }
      } else {
        HStack {
          Text("City manager")
            .font(CityTheme.label)
            .foregroundStyle(.white)
          Spacer()
          Picker("City manager", selection: $away.selectedMode) {
            Text("Gemini 4 Neon").tag(PilotMode.gemini)
            Text("Local planner · no API calls").tag(PilotMode.local)
          }
          .pickerStyle(.menu)
          .tint(CityTheme.gold)
        }

        if let notice = away.approvalNotice {
          DeviceApprovalNoticeView(notice: notice)
        }

        Text(away.priceText)
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)

        if settings.roomWebSocketURL == nil {
          iconRow("Companion server…", symbol: "server.rack") {
            controller.isShowingIPadSettings = true
          }
        }
      }

      sectionHeading("Play alongside Nova")
      Text(
        "Nova alternates new neighborhoods with services and transit. The next turn starts about a minute after construction finishes. New lots open in 2–4 game months."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)
      Text(
        "You can keep building. Nova skips conflicting sites and never bulldozes buildings. Pausing time doesn’t turn Nova off."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)
      Text(
        "Leave or close the app and Nova keeps playing on the server. A turn while you’re away runs up to four game months. Return on this iPad to see the results."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)
    }
  }

  // MARK: Region Gate & Preparing

  private var regionGatePanel: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(
        "Turn off Autopilot to switch cities safely. Your current city and all completed work will be saved. You can turn Nova back on in any city."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)

      Button("Turn off Autopilot & open Regions") {
        away.toggle()
      }
      .buttonStyle(CityPrimaryButtonStyle())
    }
  }

  private var preparingPanel: some View {
    HStack(spacing: 10) {
      ProgressView().tint(CityTheme.gold)
      Text("Preparing city maps…")
        .font(CityTheme.body)
        .foregroundStyle(CityTheme.pale)
    }
    .padding(.vertical, 12)
  }

  // MARK: Reusable Row Helpers

  private func sectionHeading(_ title: String) -> some View {
    Text(title)
      .font(CityTheme.heading)
      .foregroundStyle(.white)
      .padding(.top, 4)
  }

  private func infoLine(
    _ label: String,
    _ value: String,
    valueColor: Color = .white
  ) -> some View {
    HStack(spacing: 8) {
      Text(label)
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
      Spacer(minLength: 8)
      Text(value)
        .font(CityTheme.font(13, weight: .heavy))
        .foregroundStyle(valueColor)
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
    }
  }

  private func capacityBar(value: Int, maxValue: Int) -> some View {
    let ratio = min(1.0, Double(max(0, value)) / Double(max(1, maxValue)))
    let color = value > maxValue ? Color(hex: 0xff745e) : CityTheme.sky
    return GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.white.opacity(0.12))
        Capsule()
          .fill(color)
          .frame(width: geo.size.width * CGFloat(ratio))
      }
    }
    .frame(height: 7)
  }

  private func chooseRow(
    _ title: String,
    subtitle: String? = nil,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .font(CityTheme.label)
            .foregroundStyle(.white)
          if let subtitle = subtitle, !subtitle.isEmpty {
            Text(subtitle)
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
          }
        }
        Spacer()
        Image(systemName: "chevron.right")
          .font(.system(size: 12, weight: .bold))
          .foregroundStyle(CityTheme.pale)
      }
    }
    .buttonStyle(CityRowButtonStyle())
  }

  private func iconRow(
    _ title: String,
    symbol: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: symbol)
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(CityTheme.gold)
          .frame(width: 20)
        Text(title)
          .font(CityTheme.label)
          .foregroundStyle(.white)
        Spacer()
      }
    }
    .buttonStyle(CityRowButtonStyle())
  }

  private func smallIconButton(
    symbol: String,
    label: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: 38, height: 38)
        .background(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(CityTheme.rowFill)
        )
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

// MARK: Blocking Autopilot Handoff Modal

struct AutopilotHandoffModal: View {
  @ObservedObject var away: AwayModeClient
  var onOpenSettings: () -> Void

  var body: some View {
    if away.locked {
      ZStack {
        Color.black.opacity(0.6)
          .ignoresSafeArea()

        VStack(alignment: .leading, spacing: 14) {
          HStack(spacing: 8) {
            Image(systemName: "sparkles")
              .font(.system(size: 18, weight: .bold))
              .foregroundStyle(CityTheme.cyan)
            Text("AI Autopilot")
              .font(CityTheme.title)
              .foregroundStyle(.white)
          }

          HStack(spacing: 10) {
            if !away.canRetryHandoff {
              ProgressView().tint(CityTheme.gold)
            }
            Text(away.handoffText.isEmpty ? "Recovering your city…" : away.handoffText)
              .font(CityTheme.body)
              .foregroundStyle(CityTheme.pale)
              .fixedSize(horizontal: false, vertical: true)
          }

          if away.canRetryHandoff {
            Button("Reconnect") {
              away.resume()
            }
            .buttonStyle(CityPrimaryButtonStyle())

            Button("iPad Settings") {
              onOpenSettings()
            }
            .buttonStyle(CityRowButtonStyle())
          }
        }
        .padding(22)
        .frame(maxWidth: 380)
        .citySurface(cornerRadius: 20)
        .padding(24)
      }
      .accessibilityElement(children: .contain)
      .accessibilityAddTraits(.isModal)
    }
  }
}
