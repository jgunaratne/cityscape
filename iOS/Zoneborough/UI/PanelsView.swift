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

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  @State private var renameDraft: String = ""
  @State private var showingMapPreview = false
  @State private var pendingNewCityStarter: Bool? = nil
  @State private var headerHeight: CGFloat = 0
  @State private var contentHeight: CGFloat = 0

  var body: some View {
    if let active = controller.panel {
      let _ = controller.cityVersion
      GeometryReader { proxy in
        let size = proxy.size
        let isAtlas = (active == .regions && ZoneboroughFeatures.advanced)
        let viewport = CityViewport(size: size)
        let isModal = isAtlas || !viewport.showsExpandedControls
        let panelSize = viewport.panelSize(atlas: isAtlas)
        let contentPadding: CGFloat = panelSize.width < 350 ? 12 : 16
        let canPreview =
          (active == .centerPlan && ZoneboroughFeatures.advanced)
          || (ZoneboroughFeatures.advanced && active == .growth && growth.plan != nil)
        let preview = canPreview && showingMapPreview
        let alignment: Alignment = preview ? .bottom : (isModal ? .center : .topLeading)
        let maxBodyHeight = max(0, panelSize.height - (headerHeight > 0 ? headerHeight : 56) - 1)
        let scrollHeight: CGFloat? = contentHeight > 0 ? min(contentHeight, maxBodyHeight) : nil

        ZStack(alignment: alignment) {
          if isModal || preview {
            Color.black.opacity(preview ? 0.001 : 0.45)
              .ignoresSafeArea()
              .contentShape(Rectangle())
              .onTapGesture {
                if preview { showingMapPreview = false } else { controller.closePanel() }
              }
              .accessibilityHidden(true)
          }

          VStack(alignment: .leading, spacing: 0) {
            panelHeader(title: panelTitle(for: active), canPreview: canPreview)
              .padding(.horizontal, contentPadding)
              .padding(.vertical, viewport.isShort ? 4 : 8)
              .background(
                GeometryReader { headerProxy in
                  Color.clear.preference(
                    key: PanelHeaderHeightKey.self,
                    value: headerProxy.size.height
                  )
                }
              )

            if !preview {
              Rectangle().fill(CityTheme.stroke).frame(height: 1)
              ScrollViewReader { reader in
                ScrollView {
                  VStack(alignment: .leading, spacing: 12) {
                    panelBody(
                      for: active,
                      compactForms: panelSize.width < 580,
                      panelWidth: panelSize.width - contentPadding * 2,
                      reader: reader
                    )
                  }
                  .padding(contentPadding)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .background(
                    GeometryReader { contentProxy in
                      Color.clear.preference(
                        key: PanelContentHeightKey.self,
                        value: contentProxy.size.height
                      )
                    }
                  )
                }
                .frame(height: scrollHeight)
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
              }
              .id(active)
            }
          }
          .frame(width: panelSize.width)
          .fittedHeight(upTo: preview ? .infinity : panelSize.height)
          .citySurface(cornerRadius: 20)
          .accessibilityAddTraits(isModal || preview ? .isModal : [])
          .padding(.leading, isModal || preview ? 0 : 76)
          .padding(.top, isModal || preview ? 0 : viewport.panelTop)
          .padding(.bottom, preview ? 8 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
      }
      .onPreferenceChange(PanelHeaderHeightKey.self) { next in
        if abs(headerHeight - next) > 0.5 {
          headerHeight = next
        }
      }
      .onPreferenceChange(PanelContentHeightKey.self) { next in
        if abs(contentHeight - next) > 0.5 {
          contentHeight = next
        }
      }
      // Don't reset the measured heights here. This runs after the first measurement, which
      // isn't sent again, so a reset leaves every short panel stretched to full height.
      .onAppear {
        showingMapPreview = false
        pendingNewCityStarter = nil
        if active == .cityMenu {
          renameDraft = controller.city.name
        }
      }
      .onChange(of: controller.panel) { _, next in
        showingMapPreview = false
        pendingNewCityStarter = nil
        if next == .cityMenu {
          renameDraft = controller.city.name
        }
      }
      .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }
  }

  // MARK: Header & Title

  private func panelHeader(title: String, canPreview: Bool) -> some View {
    HStack(spacing: 10) {
      Text(title)
        .font(CityTheme.title)
        .foregroundStyle(.white)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
        .minimumScaleFactor(0.75)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      if canPreview {
        Button {
          showingMapPreview.toggle()
        } label: {
          Label(
            showingMapPreview ? "Details" : "Map",
            systemImage: showingMapPreview ? "list.bullet" : "map"
          )
          .font(CityTheme.label).foregroundStyle(CityTheme.gold).frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showingMapPreview ? "Review plan details" : "Preview plan on map")
      }
      Button {
        controller.closePanel()
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 44, height: 44)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(CityTheme.rowFill)
          )
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Close")
    }
  }

  private func panelTitle(for panel: CityPanel) -> String {
    switch panel {
    case .cityMenu: return "Your city"
    case .newCity: return "New city"
    #if DEBUG && ZONEBOROUGH_DEV
    case .sharedMenu: return ZoneboroughFeatures.advanced ? "Shared city" : ""
    #else
    case .sharedMenu: return ""
    #endif
    case .settings: return "Settings"
    case .budget: return "City overview"
    case .funding: return ZoneboroughFeatures.advanced ? "Service funding" : "City overview"
    case .trends: return "City overview"
    case .demandInfo: return "Zone demand"
    case .layers: return "Map layers"
    case .centerPlan: return ZoneboroughFeatures.advanced ? "Downtown density" : ""
    case .milestones: return "Milestones"
    case .help: return "How to play"
    case .inspect: return inspectTitle(tile: controller.inspectedTile)
    case .services: return "Services"
    #if DEBUG && ZONEBOROUGH_DEV
    case .multiplayer:
      guard ZoneboroughFeatures.advanced else { return "" }
      if room.state != nil { return "Shared city" }
      return room.isConnecting ? "Connecting…" : "Play together"
    case .away: return ZoneboroughFeatures.advanced ? "AI Autopilot" : ""
    case .growth: return ZoneboroughFeatures.advanced ? "Grow city" : ""
    #else
    case .multiplayer, .away, .growth: return ""
    #endif
    case .regions, .regionGate, .preparing: return ZoneboroughFeatures.advanced ? "Regions" : ""
    case .bridgeStyles: return "Bridge style"
    }
  }

  // MARK: Panel Router

  @ViewBuilder
  private func panelBody(
    for panel: CityPanel,
    compactForms: Bool,
    panelWidth: CGFloat,
    reader: ScrollViewProxy
  ) -> some View {
    switch panel {
    case .cityMenu:
      cityMenuPanel
    case .newCity:
      newCityPanel
    #if DEBUG && ZONEBOROUGH_DEV
    case .sharedMenu:
      if ZoneboroughFeatures.advanced {
        sharedMenuPanel
      } else {
        EmptyView()
      }
    #else
    case .sharedMenu: EmptyView()
    #endif
    case .settings:
      settingsPanel
    case .budget:
      budgetPanel
    case .funding:
      if ZoneboroughFeatures.advanced {
        FundingPanelView(
          city: controller.city,
          allowed: room.leader,
          onSelectTab: { selectReportTab($0) },
          onSetFunding: { dept, level in controller.setPolicy(dept.rawValue, value: level) },
          onSetCleanAir: { enabled in controller.setPolicy("cleanAir", value: enabled) },
          onIssueBond: { controller.setPolicy("bond", value: true) }
        )
      } else {
        budgetPanel
      }
    case .trends:
      TrendsPanelView(
        city: controller.city,
        onSelectTab: { selectReportTab($0) },
        onSelectAdvice: { layer, idx in controller.focusAdvice(layer: layer, index: idx) }
      )
    case .demandInfo:
      demandInfoPanel
    case .layers:
      layersPanel(panelWidth: panelWidth)
    case .centerPlan:
      if ZoneboroughFeatures.advanced {
        centerPlanPanel
      } else {
        EmptyView()
      }
    case .milestones:
      milestonesPanel
    case .help:
      helpPanel
    case .inspect:
      inspectPanel(tile: controller.inspectedTile)
    case .services:
      servicesPanel
    #if DEBUG && ZONEBOROUGH_DEV
    case .multiplayer:
      if ZoneboroughFeatures.advanced {
        multiplayerPanel
      } else {
        EmptyView()
      }
    case .away:
      if ZoneboroughFeatures.advanced {
        awayPanel
      } else {
        EmptyView()
      }
    case .growth:
      if ZoneboroughFeatures.advanced {
        GrowthPanelView(
          growth: growth,
          room: room,
          city: controller.city,
          pilot: away,
          onOpenAutopilot: { controller.openPanel(.away) }
        )
      } else {
        EmptyView()
      }
    #else
    case .multiplayer, .away, .growth: EmptyView()
    #endif
    case .regions:
      if ZoneboroughFeatures.advanced {
        if let atlas = controller.atlas {
          AtlasView(
            atlas: atlas,
            initialSelection: controller.selectedSlot,
            compactForms: compactForms,
            onShowSelection: { reader.scrollTo(AtlasView.selectionAnchor, anchor: .top) },
            onCityChanged: { controller.handleAtlasCityChanged($0) },
            onPlayCity: { controller.switchCity($0) },
            onClose: { controller.closePanel() }
          )
        } else {
          preparingPanel
        }
      } else {
        EmptyView()
      }
    #if DEBUG && ZONEBOROUGH_DEV
    case .regionGate:
      if ZoneboroughFeatures.advanced {
        regionGatePanel
      } else {
        EmptyView()
      }
    #else
    case .regionGate: EmptyView()
    #endif
    case .preparing:
      if ZoneboroughFeatures.advanced {
        preparingPanel
      } else {
        EmptyView()
      }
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
    VStack(alignment: .leading, spacing: CityTheme.sectionSpacing) {
      if ZoneboroughFeatures.advanced {
        chooseRow("Regions", subtitle: "Visit four cities · Connect road and rail") {
          controller.openPanel(.regions)
        }
      }

      CityCard(title: "Name") {
        TextField("City name", text: $renameDraft)
          .font(CityTheme.heading)
          .foregroundStyle(.white)
          .textFieldStyle(.plain)
          .submitLabel(.done)
          .frame(minHeight: 44)
          .onChange(of: renameDraft) { _, value in
            if value.count > 22 { renameDraft = String(value.prefix(22)) }
          }
          .onSubmit {
            controller.saveNamedCity(renameDraft)
          }
          .accessibilityLabel("City name")
        CityDivider()
        infoLine("Size", cityRank(controller.city.peak))
        infoLine("Residents", fmt(controller.city.stats.pop))
      }

      VStack(spacing: 10) {
        Button("Save") {
          controller.saveNamedCity(renameDraft)
        }
        .buttonStyle(CityPrimaryButtonStyle())

        Group {
          if let savedAt = controller.saveStore.lastSavedAt {
            Text("Your city saves as you play. Last saved \(savedAt, style: .relative) ago.")
          } else {
            Text("Your city saves as you play.")
          }
        }
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
      }

      CityMenuCard(title: "Share and back up") {
        menuRow("Share a photo", symbol: "photo", opensPanel: false) {
          controller.capturePostcard()
        }
        CityDivider(inset: 50)
        menuRow("Export a backup", symbol: "square.and.arrow.up", opensPanel: false) {
          controller.requestExport()
        }
        CityDivider(inset: 50)
        menuRow("Import a backup", symbol: "square.and.arrow.down", opensPanel: false) {
          controller.isShowingImporter = true
        }
      }

      CityMenuCard {
        menuRow("Start a new city", symbol: "plus") {
          controller.openPanel(.newCity)
        }
      }
    }
  }

  @ViewBuilder
  private var newCityPanel: some View {
    if ZoneboroughFeatures.advanced {
      VStack(alignment: .leading, spacing: 10) {
        Text("Start a new region. Your current city will stay in its own region.")
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)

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
    } else if let starter = pendingNewCityStarter {
      VStack(alignment: .leading, spacing: CityTheme.sectionSpacing) {
        VStack(alignment: .leading, spacing: 8) {
          Text("Replace \(controller.city.name)?")
            .font(CityTheme.title)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
          Text(
            "\(starter ? "Port Azure" : "An empty coast") will replace your current city. We’ll keep a backup you can restore in Settings."
          )
          .font(CityTheme.body)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)
        }

        VStack(spacing: 10) {
          Button("Replace city") {
            pendingNewCityStarter = nil
            controller.newCity(starter: starter)
          }
          .buttonStyle(CityPrimaryButtonStyle())
          Button("Cancel") {
            pendingNewCityStarter = nil
          }
          .buttonStyle(CitySecondaryButtonStyle())
        }
      }
    } else {
      VStack(alignment: .leading, spacing: 12) {
        Text("Where do you want to start?")
          .font(CityTheme.body)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)

        CityMenuCard {
          menuRow("Port Azure", symbol: "building.2", subtitle: "A small town, ready to grow") {
            pendingNewCityStarter = true
          }
          CityDivider(inset: 50)
          menuRow("Empty coast", symbol: "water.waves", subtitle: "Build everything yourself") {
            pendingNewCityStarter = false
          }
        }
      }
    }
  }

  #if DEBUG && ZONEBOROUGH_DEV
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
  #endif

  // MARK: Settings

  private var settingsPanel: some View {
    VStack(alignment: .leading, spacing: CityTheme.sectionSpacing) {
      #if DEBUG && ZONEBOROUGH_DEV
      if ZoneboroughFeatures.advanced {
        Button {
          controller.openPanel(.away)
        } label: {
          HStack(spacing: 10) {
            Image(systemName: "sparkles")
              .font(.system(size: 16, weight: .semibold))
              .foregroundStyle(CityTheme.cyan)
            VStack(alignment: .leading, spacing: 2) {
              Text("AI Autopilot")
                .font(CityTheme.label)
                .foregroundStyle(.white)
              Text(away.subtitle)
                .font(CityTheme.micro)
                .foregroundStyle(CityTheme.pale)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Text(away.badgeLabel)
              .font(CityTheme.micro.weight(.heavy))
              .foregroundStyle(CityTheme.gold)
          }
        }
        .buttonStyle(CityRowButtonStyle())
      }
      #endif

      CityCard(title: "Sound") {
        HStack(spacing: 12) {
          smallIconButton(
            symbol: music.enabled ? "pause.fill" : "play.fill",
            label: music.enabled ? "Pause music" : "Play music"
          ) {
            music.toggle()
          }
          VStack(alignment: .leading, spacing: 2) {
            Text(music.currentTrack.title)
              .font(CityTheme.label)
              .foregroundStyle(.white)
              .fixedSize(horizontal: false, vertical: true)
            Text(music.enabled ? "Now playing" : "Paused")
              .font(CityTheme.caption)
              .foregroundStyle(CityTheme.pale)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          smallIconButton(symbol: "forward.end.fill", label: "Next song") {
            controller.nextMusicTrack()
          }
        }
        CityDivider()
        volumeRow(
          "Music",
          value: music.muted ? 0 : music.volume,
          onChange: { controller.setMusicVolume($0) }
        )
        volumeRow(
          "Sound effects",
          value: controller.effectsVolume,
          onChange: { controller.setEffectsVolume($0) }
        )
        CityDivider()
        Toggle(
          "Harbor sounds",
          isOn: Binding(
            get: { controller.harborAmbient },
            set: { controller.setHarborAmbient($0) }
          )
        )
        .font(CityTheme.label)
        .foregroundStyle(.white)
        .tint(CityTheme.green)
      }

      CityCard(title: "Display") {
        adaptiveSettingRow("Time of day") {
          Picker(
            "Time of day",
            selection: Binding(
              get: { controller.lighting },
              set: { controller.setLighting($0) }
            )
          ) {
            Text("Day").tag(LightMode.day)
            Text("Sunset").tag(LightMode.sunset)
            Text("Night").tag(LightMode.night)
          }
          .pickerStyle(.menu)
          .tint(CityTheme.gold)
        }

        if ZoneboroughFeatures.advanced {
          CityDivider()
          adaptiveSettingRow("Graphics quality") {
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
          .tint(CityTheme.green)
          .disabled(controller.detail == .low)
        }

        CityDivider()
        Toggle(
          isOn: Binding(
            get: { controller.reducedMotion },
            set: { controller.setReducedMotion($0) }
          )
        ) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Reduce motion")
              .font(CityTheme.label)
              .foregroundStyle(.white)
            Text("Stops moving water, traffic and sky")
              .font(CityTheme.caption)
              .foregroundStyle(CityTheme.pale)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .tint(CityTheme.green)
      }

      #if DEBUG && ZONEBOROUGH_DEV
      if ZoneboroughFeatures.advanced {
        chooseRow("Grow city with Nova") { controller.openPanel(.growth) }
        chooseRow("Multiplayer and AI") { controller.openPanel(.multiplayer) }
        chooseRow("Regions") { controller.openPanel(.regions) }
      }
      #endif

      CityMenuCard {
        menuRow("Controls, backups and privacy", symbol: "slider.horizontal.3") {
          controller.isShowingIPadSettings = true
        }
        CityDivider(inset: 50)
        menuRow("How to play", symbol: "questionmark.circle") {
          controller.openPanel(.help)
        }
      }
    }
  }

  // MARK: Budget / Overview & Demand

  private var budgetPanel: some View {
    let city = controller.city
    let s = city.stats
    return VStack(alignment: .leading, spacing: CityTheme.sectionSpacing) {
      ReportNavView(current: .budget, onSelect: selectReportTab)

      CityCard(title: "Money") {
        infoLine("Funds", cash(city.money))
        infoLine("Income", "\(cash(s.income - s.regional.revenue)) a month")
        if ZoneboroughFeatures.advanced && !s.regional.links.isEmpty {
          infoLine("Regional income", cash(s.regional.revenue))
        }
        infoLine("Running costs", "\(cash(s.expenses - s.debtPayment)) a month")
        if ZoneboroughFeatures.advanced && s.debtPayment != 0 {
          infoLine("Bond payment", cash(s.debtPayment))
        }
        CityDivider()
        infoLine(
          s.net < 0 ? "Losing" : "Saving",
          "\(cash(abs(s.net))) a month",
          valueColor: s.net < 0 ? CityTheme.loss : CityTheme.green
        )
        if city.money <= 0 {
          note("You’re out of money. Raise taxes to start building again.")
        } else if let left = GameController.monthsOfMoneyLeft(money: city.money, net: s.net), left <= 12 {
          note(
            left == 0
              ? "Your money runs out next month. Raise taxes or add more homes and shops."
              : "At this rate, your money lasts \(left) more month\(left == 1 ? "" : "s"). Raise taxes or add more homes and shops."
          )
        }
      }

      CityCard(title: "Taxes") {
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
        .accessibilityLabel("Tax rate")
        .accessibilityValue("\(city.tax)%")
        note("Higher taxes bring in more money but slow growth.")
      }

      CityCard(title: "Power and water") {
        usageRow("Power", used: s.pop, capacity: s.power, fix: "Add a wind turbine to keep growing.")
        CityDivider()
        usageRow("Water", used: s.pop, capacity: s.water, fix: "Add a water tower to keep growing.")
        #if DEBUG && ZONEBOROUGH_DEV
        if ZoneboroughFeatures.advanced && min(s.power, s.water) < s.pop {
          chooseRow("Resolve growth") {
            controller.openPanel(.growth)
          }
        }
        #endif
      }

      CityCard(title: "People") {
        infoLine("Residents", fmt(s.pop))
        infoLine("Jobs", fmt(s.jobs))
        infoLine("Happiness", "\(s.happy)%")
        infoLine("Land value", "\(s.conditions.landValue) of 100")
        infoLine("Air quality", "\(100 - s.conditions.pollution) of 100")
      }

      CityCard(title: "Getting around") {
        infoLine("Road traffic", "\(s.traffic)% full")
        infoLine("Transit riders", "\(fmt(s.riders)) a day")
        infoLine("Working stops", fmt(s.activeStops))
        if ZoneboroughFeatures.advanced && !s.regional.links.isEmpty {
          CityDivider()
          infoLine("Arriving · departing", "\(fmt(s.regional.inbound)) · \(fmt(s.regional.outbound))")
          infoLine("Rail passengers", fmt(s.regional.rail))
          infoLine("Freight units", fmt(s.regional.freight))
          infoLine("Route upkeep", cash(s.regional.upkeep))
        }
      }

      CityMenuCard {
        menuRow("What your city needs", symbol: "chart.bar", subtitle: "Demand for homes, shops and industry") {
          controller.openPanel(.demandInfo)
        }
      }
    }
  }

  private var demandInfoPanel: some View {
    let demand = controller.city.stats.demand
    let entries: [(name: String, detail: String, value: Int, color: Color)] = [
      ("Homes", "Places for workers to live", demandValue(demand, 0), Color(hex: 0x4ee88e)),
      ("Shops", "Services and jobs", demandValue(demand, 1), Color(hex: 0x4cb2ff)),
      ("Industry", "Jobs, but some smog", demandValue(demand, 2), Color(hex: 0xffc64a)),
    ]
    return VStack(alignment: .leading, spacing: 12) {
      Text("Zone more of whatever is highest. It will fill in fastest.")
        .font(CityTheme.body)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)

      CityCard {
        ForEach(entries, id: \.name) { entry in
          VStack(alignment: .leading, spacing: 6) {
            infoLine(entry.name, "\(entry.value)%")
            meter(ratio: Double(entry.value) / 100.0, color: entry.color)
            note(entry.detail)
          }
          if entry.name != "Industry" { CityDivider() }
        }
      }

      note("Keep industry away from homes. Parks help clear smog.")
    }
  }

  private func demandValue(_ demand: [Double], _ index: Int) -> Int {
    guard index < demand.count else { return 0 }
    return clamp(Int(demand[index].rounded()), 0, 100)
  }

  // MARK: Layers & Downtown Density

  private func layersPanel(panelWidth: CGFloat) -> some View {
    let activeLayer = controller.cutaway ? "underground" : controller.layer
    let mapLayers: [(key: String, title: String)] = [
      ("", "None"),
      ("zones", "Zones"),
      ("access", "Road access"),
      ("traffic", "Traffic"),
      ("transit", "Transit"),
      ("underground", "Underground"),
      ("water", ZoneboroughFeatures.advanced ? "Water and pipes" : "Water"),
    ]
    let civicLayers: [(key: String, title: String)] =
      CivicReports.civicLayers.map { ($0.key.rawValue, $0.title) }
    let singleColumn = dynamicTypeSize.isAccessibilitySize || panelWidth < 280
    let columns = singleColumn
      ? [GridItem(.flexible())]
      : [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
    let legend = layerLegend(activeLayer)

    return VStack(alignment: .leading, spacing: CityTheme.sectionSpacing) {
      if !legend.isEmpty {
        CityCard(title: "What the colors mean") {
          CityLegend(entries: legend)
        }
      } else if CivicReports.civicLayerTitles[activeLayer] != nil {
        LayerKeyView(layer: activeLayer)
      } else {
        Text("Color the map to see how your city is doing.")
          .font(CityTheme.body)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)
      }

      layerGrid("Map", mapLayers, activeLayer: activeLayer, columns: columns)
      layerGrid("Neighborhoods", civicLayers, activeLayer: activeLayer, columns: columns)

      if ZoneboroughFeatures.advanced {
        chooseRow("Plan downtown density", subtitle: "Preview high, medium and low bands") {
          controller.openPanel(.centerPlan)
        }
      }

      CityMenuCard(title: "Go to") {
        ForEach(controller.placeShortcuts) { place in
          if place.index > 0 { CityDivider(inset: 50) }
          menuRow(place.title, symbol: "mappin.and.ellipse", opensPanel: false) {
            controller.jumpToPlace(place)
          }
        }
      }
    }
  }

  private func layerGrid(
    _ title: String,
    _ layers: [(key: String, title: String)],
    activeLayer: String,
    columns: [GridItem]
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(CityTheme.value)
        .foregroundStyle(CityTheme.pale)
        .padding(.leading, 4)
        .accessibilityAddTraits(.isHeader)
      LazyVGrid(columns: columns, spacing: 8) {
        ForEach(layers, id: \.key) { layer in
          let isSelected = (activeLayer == layer.key)
          Button {
            controller.setLayer(layer.key)
          } label: {
            HStack(spacing: 6) {
              Text(layer.title)
                .font(CityTheme.label)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 0)
              if isSelected {
                Image(systemName: "checkmark")
                  .font(.system(size: 12, weight: .semibold))
                  .foregroundStyle(CityTheme.gold)
                  .accessibilityHidden(true)
              }
            }
          }
          .buttonStyle(CityRowButtonStyle(isSelected: isSelected))
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
    }
  }

  // These match the overlay colors in `CityRenderer.layers`.
  private func layerLegend(_ layer: String) -> [CityLegend.Entry] {
    let entries: [(UInt32, String)]
    switch layer {
    case "traffic":
      entries = [
        (0x39ec9a, "Clear"), (0xffde46, "Busy"), (0xff8e26, "Heavy"), (0xf0333f, "Jammed"),
      ]
    case "transit":
      entries = [
        (kZoneColors[TILE.BUS_STOP], "Bus stop"),
        (kZoneColors[TILE.RAIL], "Rail"),
        (kZoneColors[TILE.TRAIN_STATION], "Train station"),
        (kZoneColors[TILE.SUBWAY_TUNNEL], "Subway"),
        (kZoneColors[TILE.SUBWAY_STATION], "Subway station"),
      ]
    case "zones":
      entries = [
        (kZoneColors[TILE.RES], "Homes"),
        (kZoneColors[TILE.COM], "Shops"),
        (kZoneColors[TILE.IND], "Industry"),
        (kZoneColors[33], "Mixed use"),
      ]
    case "water":
      entries = ZoneboroughFeatures.advanced
        ? [
          (0x00f5ff, "Towers and pumps"), (0x0066ff, "Working pipes"), (0xffa62b, "Dry pipes"),
          (0x4dd6ff, "Has water"), (0xff5a45, "No water"),
        ]
        : [(0x00f5ff, "Towers and pumps"), (0x4dd6ff, "Has water")]
    case "access":
      entries = [(0x5ce584, "Near a road"), (0xff4932, "Too far away")]
    default:
      entries = []
    }
    return entries.map { CityLegend.Entry(color: $0.0, label: $0.1) }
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

  @ViewBuilder
  private var milestonesPanel: some View {
    let peak = controller.city.peak
    if ZoneboroughFeatures.advanced {
      let ranks = Array(CityTheme.ranks.dropFirst())
      let nextRank = ranks.first(where: { peak < $0.limit })
      VStack(alignment: .leading, spacing: 10) {
        milestoneSummaryCard(
          peak: peak,
          nextTitle: nextRank?.name,
          nextLimit: nextRank?.limit
        )
        ForEach(Array(ranks.enumerated()), id: \.offset) { _, entry in
          let ready = peak >= entry.limit
          let isNext = (nextRank?.limit == entry.limit)
          let unlockedTools = TOOLS
            .filter { ToolPalette.isAvailable($0.id) && $0.unlock == entry.limit }
            .map(\.name)
          let subtitle = unlockedTools.isEmpty
            ? "City rank"
            : "Unlocks " + unlockedTools.joined(separator: ", ")
          milestoneRowCard(
            title: entry.name,
            subtitle: subtitle,
            grantText: nil,
            target: entry.limit,
            peak: peak,
            ready: ready,
            isNext: isNext
          )
        }
      }
    } else {
      let claimed = controller.city.claimedMilestones
      let nextMilestone = POPULATION_MILESTONES.first {
        !(peak >= $0.pop || claimed.contains($0.pop))
      }
      VStack(alignment: .leading, spacing: 10) {
        milestoneSummaryCard(
          peak: peak,
          nextTitle: nextMilestone?.title,
          nextLimit: nextMilestone?.pop
        )
        ForEach(POPULATION_MILESTONES) { milestone in
          let ready = peak >= milestone.pop || claimed.contains(milestone.pop)
          let isNext = (nextMilestone?.pop == milestone.pop)
          let unlockedTool: String? = {
            guard let toolId = milestone.unlockToolId,
              ToolPalette.isAvailable(toolId),
              toolId >= 0,
              toolId < TOOLS.count
            else {
              return nil
            }
            return TOOLS[toolId].name
          }()
          let subtitle = unlockedTool.map { "the \($0.lowercased())" } ?? milestone.summary
          milestoneRowCard(
            title: milestone.title,
            subtitle: subtitle,
            grantText: cash(milestone.grant),
            target: milestone.pop,
            peak: peak,
            ready: ready,
            isNext: isNext
          )
        }
      }
    }
  }

  private func milestoneSummaryCard(
    peak: Int,
    nextTitle: String?,
    nextLimit: Int?
  ) -> some View {
    Text(
      nextLimit == nil
        ? "You’ve reached every milestone."
        : "Grow your population to earn money and unlock landmarks."
    )
    .font(CityTheme.body)
    .foregroundStyle(CityTheme.pale)
    .fixedSize(horizontal: false, vertical: true)
  }

  private func milestoneRowCard(
    title: String,
    subtitle: String,
    grantText: String?,
    target: Int,
    peak: Int,
    ready: Bool,
    isNext: Bool
  ) -> some View {
    let ratio = target > 0 ? Double(max(0, peak)) / Double(target) : 1.0
    let accent = ready ? CityTheme.green : (isNext ? CityTheme.gold : CityTheme.pale)

    return CityCard {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: ready ? "checkmark.circle.fill" : (isNext ? "flag.fill" : "lock.fill"))
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(accent)
          .frame(width: 24)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text("\(fmt(target)) residents")
            .font(CityTheme.heading)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
          Text(grantText.map { "\($0) and \(subtitle)" } ?? subtitle)
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
            .fixedSize(horizontal: false, vertical: true)
          if isNext {
            meter(ratio: ratio, color: CityTheme.gold)
              .padding(.top, 6)
            note("\(fmt(max(0, target - peak))) to go")
          }
        }
      }
    }
    .opacity(ready || isNext ? 1.0 : 0.7)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      "\(title), \(fmt(target)) residents. \(ready ? "Reached" : "\(fmt(max(0, target - peak))) to go")."
    )
  }

  private var servicesPanel: some View {
    let featuredTools = [8, 9].filter(ToolPalette.isAvailable)
    return VStack(alignment: .leading, spacing: 10) {
      Text("Grow your city to unlock more services.")
        .font(CityTheme.body)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) {
          ForEach(featuredTools, id: \.self) { k in
            ToolOptionButton(city: controller.city, toolId: k, isActive: controller.tool == k) {
              controller.select(k)
            }
          }
        }
        VStack(alignment: .leading, spacing: 8) {
          ForEach(featuredTools, id: \.self) { k in
            ToolOptionButton(city: controller.city, toolId: k, isActive: controller.tool == k) {
              controller.select(k)
            }
          }
        }
      }
      chooseRow("See milestones") {
        controller.openPanel(.milestones)
      }
    }
  }

  private var helpPanel: some View {
    VStack(alignment: .leading, spacing: CityTheme.sectionSpacing) {
      Button {
        controller.closePanel()
        controller.tutorialRequested = true
      } label: {
        Label("Take the tour", systemImage: "play.fill")
      }
      .buttonStyle(CityPrimaryButtonStyle())

      if ZoneboroughFeatures.advanced {
        helpSection(
          "Explore the region",
          [
            "Open Regions to visit other cities or start your own.",
            "Connect cities by road or rail to share jobs and freight.",
          ]
        )
      }

      helpSection(
        "Build a neighborhood",
        [
          "Choose Roads, then drag to lay a street.",
          "Drag homes, shops or industry beside it. Zones must be within two tiles of a road.",
          "Add power and water. Buildings open in 2–4 months.",
          "Tap any lot to see how it’s doing.",
        ]
      )
      helpSection(
        "Keep it growing",
        [
          "Keep power and water above your population.",
          "Balance homes with jobs.",
          "Parks, schools and safety services make people happier.",
          "Reach milestones to earn money and unlock landmarks.",
        ]
      )
      helpSection(
        "Roads and bridges",
        [
          "Draw a bigger road over an old one to upgrade it.",
          "Drag straight across water to build a bridge.",
          "Use the road options to add a curve or change the bridge style.",
          "Roads clear any buildings in their way.",
        ]
      )
      helpSection(
        "Transit",
        [
          "Put one stop near homes and another near jobs.",
          "Link bus stops by road and train stations by track.",
          "Choose Subway to build underground.",
          "Use a portal to join a subway to a surface line.",
        ]
      )
      helpSection(
        "Move around",
        [
          "Drag to move and pinch to zoom.",
          "Twist two fingers to turn, or use the camera menu to turn and tilt.",
          "While building, drag with two fingers to move, or use the hand button.",
        ]
      )

      if HardwareKeyboard.isConnected {
        CityCard {
          DisclosureGroup {
            VStack(spacing: 8) {
              infoLine("Build tools", "1–9, 0")
              infoLine("Cancel", "Esc")
              infoLine("Undo", "⌘Z")
              infoLine("Move", "W A S D")
              infoLine("Turn", "Q, E")
              infoLine("Choose a tile", "Arrow keys")
              infoLine("Build", "Return")
              infoLine("Zoom", "+, −")
              infoLine("Center", "H")
              infoLine("Pause or play", "Space")
              if ZoneboroughFeatures.advanced {
                infoLine("Regions", "R")
              }
              infoLine("Underground", "U")
              infoLine("Music", "M")
            }
            .padding(.top, 12)
          } label: {
            Text("Keyboard shortcuts")
              .font(CityTheme.label)
              .foregroundStyle(.white)
          }
          .tint(CityTheme.pale)
        }
      }
    }
  }

  private func helpSection(_ title: String, _ tips: [String]) -> some View {
    CityCard(title: title) {
      ForEach(tips, id: \.self) { tip in
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Circle()
            .fill(CityTheme.gold)
            .frame(width: 5, height: 5)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
            .accessibilityHidden(true)
          Text(tip)
            .font(CityTheme.body)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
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
    if ZoneboroughFeatures.advanced && city.viaduct.safe(tile) == TILE.MAGLEV { return "Maglev rail" }
    if city.viaduct.safe(tile) != 0 {
      return city.railRamps.safe(tile) != 0 ? "Rail ramp" : "Elevated rail"
    }
    if city.portals.safe(tile) != 0 { return "Rail portal" }
    if ZoneboroughFeatures.advanced && city.fast.safe(tile) == 2 { return "Maglev rail" }
    if city.fast.safe(tile) != 0 { return "High-speed rail" }
    if city.crossing.safe(tile) != 0 { return "Road over rail" }
    if id == TILE.RAIL && terrainOf(city).water(x, z) { return "Rail bridge" }
    if GradedRoad.isHillTunnel(city, x, z, id) {
      return (id == TILE.FREEWAY || id == TILE.MEGA_HIGHWAY) ? "Highway tunnel" : "Road tunnel"
    }
    if id == TILE.RES && terrainOf(city).water(x, z) { return "Houseboat" }
    if id != 0 && id < TOOLS.count { return TOOLS[id].name }
    if ZoneboroughFeatures.advanced && city.pipe.safe(tile) != 0 { return "Water pipe" }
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

      let isRoad = isRoadType(id)
      let canClear = id != 0 || !extras.isEmpty
        || (ZoneboroughFeatures.advanced && city.pipe.safe(tile) != 0)

      VStack(alignment: .leading, spacing: CityTheme.sectionSpacing) {
        if isZone(id) {
          let waiting = city.level.safe(tile) == 0 && !city.constructionBlocker(tile).isEmpty
          Label(
            city.zoneStatus(tile),
            systemImage: waiting ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
          )
          .font(CityTheme.label)
          .foregroundStyle(waiting ? CityTheme.warning : CityTheme.green)
          .fixedSize(horizontal: false, vertical: true)
          #if DEBUG && ZONEBOROUGH_DEV
          if ZoneboroughFeatures.advanced && waiting {
            chooseRow("Resolve growth") {
              controller.openPanel(.growth)
            }
          }
          #endif
        } else if id != 0 && id < TOOLS.count {
          Text(Sites.siteDescription(TOOLS[id], size))
            .font(CityTheme.body)
            .foregroundStyle(CityTheme.pale)
            .fixedSize(horizontal: false, vertical: true)
        }

        if canClear {
          CityCard {
            if cap > 0 { infoLine("Residents", fmt(cap)) }
            if jobs > 0 { infoLine("Jobs", fmt(jobs)) }
            if let tower = tower {
              infoLine("Tower size", "\(tower.width) × \(tower.depth) lots")
            } else if bridgeIdx > 0 && bridgeIdx < BridgeStyles.names.count {
              infoLine("Bridge style", BridgeStyles.names[bridgeIdx])
            }
            if isRoad {
              infoLine("Traffic", "\(city.traffic.safe(tile))% full")
            }
            if city.over.safe(tile) != 0 {
              infoLine("Elevated traffic", "\(city.elevatedTraffic.safe(tile))% full")
            }
            if isRoad || city.over.safe(tile) != 0 {
              infoLine("Trips at rush hour", fmt(Int(city.trips[tile].rounded())))
            }
            if cap > 0 || jobs > 0 {
              infoLine("Nearby traffic", "\(city.localTraffic.safe(tile))% full")
            }
            if id > 1 && id != TILE.RAIL && !isRoad {
              infoLine("Road access", city.access.safe(tile) != 0 ? "Yes" : "Too far from a road")
            }
            if ZoneboroughFeatures.advanced {
              if size > 1 { infoLine("Footprint", "\(size) × \(size)") }
              if city.pipe.safe(tile) != 0 {
                infoLine("Water pipe", city.pipeWet.safe(tile) != 0 ? "Pressurized" : "Dry")
              } else if isZone(id) && city.stats.pipes > 0 {
                infoLine("Water supply", city.watered.safe(tile) != 0 ? "Connected" : "Needs a pipe nearby")
              }
            }
            ForEach(Array(extras.enumerated()), id: \.offset) { _, t in
              infoLine("Also here", TOOLS[t].name)
            }
            if id == TILE.RAIL && extras.isEmpty {
              infoLine("Type", "Surface track")
            }
            if city.crossing.safe(tile) != 0 {
              note("Bulldoze once to remove the road and keep the track.")
            }
          }
        }

        ZoneScoresView(city: city, index: tile)

        if canClear {
          Button {
            controller.clearInspectedTile()
          } label: {
            Label(
              "Bulldoze \(size > 1 ? "site" : "lot") for \(cash(5 * size * size))",
              systemImage: "trash"
            )
            .foregroundStyle(CityTheme.loss)
          }
          .buttonStyle(CitySecondaryButtonStyle())
        } else {
          Text("Nothing here yet. Choose a tool below to build.")
            .font(CityTheme.body)
            .foregroundStyle(CityTheme.pale)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  #if DEBUG && ZONEBOROUGH_DEV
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
                  RoundedRectangle(cornerRadius: 12, style: .continuous)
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
                RoundedRectangle(cornerRadius: 12, style: .continuous)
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
                RoundedRectangle(cornerRadius: 12, style: .continuous)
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
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(CityTheme.navyCard)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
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
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(CityTheme.navyCard)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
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
        "Leave or close the app and Nova keeps playing on the server. A turn while you’re away runs up to four game months. Return on this device to see the results."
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
  #endif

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

  private func note(_ text: String) -> some View {
    Text(text)
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func meter(ratio: Double, color: Color) -> some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.white.opacity(0.12))
        Capsule()
          .fill(color)
          .frame(width: geo.size.width * CGFloat(min(1.0, max(0.0, ratio))))
      }
    }
    .frame(height: 6)
    .accessibilityHidden(true)
  }

  private func usageRow(_ name: String, used: Int, capacity: Int, fix: String) -> some View {
    let short = used > capacity
    return VStack(alignment: .leading, spacing: 8) {
      infoLine(
        name,
        "\(fmt(used)) of \(fmt(capacity)) used",
        valueColor: short ? CityTheme.loss : .white
      )
      meter(
        ratio: Double(max(0, used)) / Double(max(1, capacity)),
        color: short ? CityTheme.coral : CityTheme.sky
      )
      if short {
        Text(fix)
          .font(CityTheme.caption)
          .foregroundStyle(CityTheme.warning)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func volumeRow(
    _ name: String,
    value: Double,
    onChange: @escaping (Double) -> Void
  ) -> some View {
    let percent = Int((value * 100).rounded())
    return VStack(alignment: .leading, spacing: 4) {
      infoLine(name, percent == 0 ? "Off" : "\(percent)%")
      Slider(value: Binding(get: { value }, set: { onChange($0) }), in: 0...1)
        .tint(CityTheme.gold)
        .accessibilityLabel("\(name) volume")
        .accessibilityValue(percent == 0 ? "Off" : "\(percent)%")
    }
  }

  private func menuRow(
    _ title: String,
    symbol: String,
    subtitle: String? = nil,
    opensPanel: Bool = true,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: symbol)
          .font(.system(size: 16, weight: .medium))
          .foregroundStyle(CityTheme.gold)
          .frame(width: 24)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .font(CityTheme.label)
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
          if let subtitle = subtitle {
            Text(subtitle)
              .font(CityTheme.caption)
              .foregroundStyle(CityTheme.pale)
              .multilineTextAlignment(.leading)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        Spacer(minLength: 4)
        if opensPanel {
          Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(CityTheme.pale.opacity(0.7))
            .accessibilityHidden(true)
        }
      }
    }
    .buttonStyle(CityListRowStyle())
  }

  private func sectionHeading(_ title: String) -> some View {
    Text(title)
      .font(CityTheme.heading)
      .foregroundStyle(.white)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.top, 4)
  }

  private func adaptiveSettingRow<Content: View>(
    _ label: String,
    @ViewBuilder control: () -> Content
  ) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        Text(label)
          .font(CityTheme.label)
          .foregroundStyle(.white)
          .fixedSize(horizontal: true, vertical: false)
        Spacer(minLength: 8)
        control()
      }
      VStack(alignment: .leading, spacing: 6) {
        Text(label)
          .font(CityTheme.label)
          .foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)
        control()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func infoLine(
    _ label: String,
    _ value: String,
    valueColor: Color = .white
  ) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(label)
          .font(CityTheme.label)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: true, vertical: false)
        Spacer(minLength: 8)
        Text(value)
          .font(CityTheme.value)
          .foregroundStyle(valueColor)
          .monospacedDigit()
          .fixedSize(horizontal: true, vertical: false)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(label)
          .font(CityTheme.label)
          .foregroundStyle(CityTheme.pale)
          .fixedSize(horizontal: false, vertical: true)
        Text(value)
          .font(CityTheme.value)
          .foregroundStyle(valueColor)
          .monospacedDigit()
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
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
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
          if let subtitle = subtitle, !subtitle.isEmpty {
            Text(subtitle)
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
              .multilineTextAlignment(.leading)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        Spacer(minLength: 6)
        Image(systemName: "chevron.right")
          .font(.system(size: 12, weight: .semibold))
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
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(CityTheme.gold)
          .frame(width: 20)
        Text(title)
          .font(CityTheme.label)
          .foregroundStyle(.white)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 4)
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
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 44, height: 44)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.rowFill)
        )
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

#if DEBUG && ZONEBOROUGH_DEV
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
              .font(.system(size: 18, weight: .semibold))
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

            Button("Device Settings") {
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
#endif

private struct PanelHeaderHeightKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    let next = nextValue()
    if next > 0 { value = next }
  }
}

private struct PanelContentHeightKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    let next = nextValue()
    if next > 0 { value = next }
  }
}
