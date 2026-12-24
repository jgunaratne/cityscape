import Foundation
import SwiftUI

// Keep the parent layout's value small in unoptimized builds. SwiftUI evaluates each
// section in its own body instead of materializing every nested menu on one stack.
private struct HUDSection<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View { content() }
}

private struct DayProgressBar: View {
  @ObservedObject var progress: DayProgress

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.white.opacity(0.14))
        Capsule()
          .fill(CityTheme.gold)
          .frame(width: max(0, geo.size.width * CGFloat(progress.value)))
      }
    }
    .frame(height: 3)
  }
}

// MARK: HUD View

/// Keep the game view mounted while controls reflow around its safe area.
struct HUDView<Guide: View>: View {
  @ObservedObject var controller: GameController
  @ObservedObject var settings: AppSettings
  @ObservedObject var room: MultiplayerClient
  @ObservedObject var away: AwayModeClient
  @ObservedObject var music: Soundtrack
  let guiding: Bool
  @ViewBuilder let guide: () -> Guide
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @AccessibilityFocusState private var focusToolMenu: Bool
  @State private var previewSize: CGSize = .zero

  private var isAccessibilityText: Bool { dynamicTypeSize.isAccessibilitySize }

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let layout = CityViewport(size: size)
      let isCompact = layout.hasTwoRowHeader
      let pad = layout.dockInset
      let _ = controller.cityVersion

      ZStack {
        if controller.isMinimapExpanded {
          expandedMinimapOverlay(side: layout.mapSide)
        } else if layout.showsFullHUD && !guiding && !isAccessibilityText {
          HUDSection {
            VStack(spacing: 8) {
              topHeader(layout: layout)
              HStack(alignment: .top, spacing: 10) {
                leftColumn(isCompact: isCompact)
                Spacer(minLength: 0)
                rightColumn(isCompact: isCompact)
              }
              Spacer(minLength: 0)
              if controller.cutaway {
                undergroundLegend(compact: false, maxWidth: size.width - pad * 2)
              }
              if let tool = controller.tool, !controller.handActive {
                if size.height < 880 {
                  toolStrip(tool, short: false, maxWidth: size.width - pad * 2)
                } else {
                  brushBar(activeTool: tool, maxWidth: size.width - pad * 2)
                }
              }
              bottomRow(size: size, isCompact: isCompact, isNarrow: layout.isNarrow)
            }
            .padding(.horizontal, pad)
            .padding(.vertical, 8)
          }
        } else {
          HUDSection { adaptiveHUD(layout) }
        }

        #if DEBUG && ZONEBOROUGH_DEV
        // Nova's live cursor converted from full-screen Metal view coordinates.
        if let cursor = controller.novaCursorPoint {
          NovaCursorView()
            .position(
              x: cursor.x - proxy.safeAreaInsets.leading + 11,
              y: cursor.y - proxy.safeAreaInsets.top + 12
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        #endif

        // Floating build-preview tooltip converted from full-screen Metal view coordinates.
        if let preview = controller.previewState {
          previewTooltip(
            preview,
            layout: layout,
            containerSize: size,
            safeInsets: proxy.safeAreaInsets
          )
          .allowsHitTesting(false)
        }

        // Toast notification pill.
        if let message = controller.toast {
          VStack {
            Text(message)
              .font(CityTheme.label)
              .foregroundStyle(.white)
              .multilineTextAlignment(.center)
              .lineLimit(3)
              .minimumScaleFactor(0.85)
              .padding(.horizontal, 18)
              .padding(.vertical, 10)
              .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                  .fill(CityTheme.navy.opacity(0.96))
              )
              .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                  .strokeBorder(CityTheme.stroke, lineWidth: 1)
              )
              .shadow(color: CityTheme.shadow, radius: 12, x: 0, y: 6)
              .padding(
                .top,
                layout.showsFullHUD && isCompact
                  ? 132
                  : (layout.isShort ? 64 : (isAccessibilityText ? 112 : 76))
              )
              .padding(.horizontal, 24)
            Spacer()
          }
          .allowsHitTesting(false)
          .transition(.move(edge: .top).combined(with: .opacity))
        }
      }
      .frame(width: size.width, height: size.height)
      .onChange(of: layout.isShort) { _, short in
        if short, controller.tool != nil, !controller.handActive, controller.panel == nil {
          focusToolMenu = true
        }
      }
      .onChange(of: controller.previewState == nil) { _, cleared in
        if cleared { previewSize = .zero }
      }
      .animation(controller.reducedMotion ? nil : .easeOut(duration: 0.16), value: controller.tool)
      .animation(controller.reducedMotion ? nil : .easeOut(duration: 0.16), value: controller.handActive)
      .animation(controller.reducedMotion ? nil : .easeOut(duration: 0.18), value: controller.toast)
    }
  }

  // MARK: Tool Filtering & Safe Lookups

  private func visibleToolIds(_ ids: [Int]) -> [Int] {
    ids.filter(ToolPalette.isAvailable)
  }

  private func filteredOptions(for activeTool: Int) -> [Int]? {
    guard let options = ToolPalette.options(for: activeTool) else { return nil }
    let visible = visibleToolIds(options)
    return visible.isEmpty ? nil : visible
  }

  private func safeBridgeStyleName(_ style: Int) -> String {
    guard style >= 0, style < BridgeStyles.names.count else {
      return BridgeStyles.names[0]
    }
    return BridgeStyles.names[style]
  }

  private func hasToolOptions(for tool: Int, sizes: [Int]) -> Bool {
    controller.canBend
      || BridgeStyles.isBridgeTool(tool)
      || (ZoneboroughFeatures.companion && sizes.count > 1)
  }

  // MARK: Compact and Expanded Windows

  private func adaptiveHUD(_ layout: CityViewport) -> some View {
    let building = controller.tool != nil && !controller.handActive
    let contentWidth = max(0, layout.size.width - layout.dockInset * 2)
    // Short viewports (e.g. 568x260) and tight accessibility layouts keep the middle canvas open
    // by moving layers, pan, and camera controls into the single top bar.
    let collapseRails = guiding || layout.isShort || isAccessibilityText

    return VStack(spacing: 8) {
      HUDSection { statusBar(layout, collapseRails: collapseRails) }

      if !collapseRails {
        HUDSection { adaptiveRails(layout) }
      }

      // The guide gets the actual remaining safe area between header and dock.
      // Measuring this space in layout also handles rotation and large text.
      Spacer(minLength: guiding ? 48 : 0)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { if guiding { guide() } }

      if controller.cutaway && !collapseRails {
        HUDSection { undergroundLegend(compact: layout.size.width < 460, maxWidth: contentWidth) }
      }

      if building, let tool = controller.tool {
        HUDSection { toolStrip(tool, short: collapseRails, maxWidth: contentWidth) }
      } else {
        if !collapseRails && layout.showsMinimapInAdaptive {
          HStack(alignment: .bottom, spacing: 8) {
            if !controller.isMinimapExpanded {
              MinimapView(
                city: controller.city,
                camera: controller.minimapCamera,
                isExpanded: $controller.isMinimapExpanded,
                showRegionsButton: ZoneboroughFeatures.companion,
                onMove: { x, z in controller.moveCamera(x: x, z: z) },
                onOpenRegions: { controller.togglePanel(.regions) }
              )
              .frame(width: 164, height: 112)
            }
            Spacer(minLength: 0)
            HUDSection { demandPill(compact: true) }
          }
        }
        HUDSection { constructionDock(compact: true, maxWidth: contentWidth) }
      }
    }
    .padding(layout.dockInset)
  }

  private func adaptiveRails(_ layout: CityViewport) -> some View {
    HStack(alignment: .top, spacing: 8) {
      VStack(spacing: 6) {
        railButton(
          symbol: "square.3.layers.3d",
          label: "Map layers",
          isSelected: controller.panel == .layers || !controller.layer.isEmpty || controller.cutaway
        ) {
          controller.togglePanel(.layers)
        }
        if ZoneboroughFeatures.companion {
          railButton(symbol: "map", label: "Expand map") {
            controller.isMinimapExpanded = true
          }
          #if DEBUG && ZONEBOROUGH_DEV
          railButton(
            symbol: "sparkles",
            label: controller.hasUtilityShortage ? "Resolve growth" : "Grow city"
          ) {
            controller.togglePanel(.growth)
          }
          #endif
        }
      }
      .padding(4)
      .citySurface(cornerRadius: 16)

      #if DEBUG && ZONEBOROUGH_DEV
      if !controller.cutaway && away.status != nil {
        novaBadge.frame(maxWidth: 140)
      }
      #endif

      Spacer(minLength: 0)

      if ZoneboroughFeatures.companion && layout.showsExpandedControls {
        musicButton
        modeSwitcher(compact: true)
      }

      VStack(spacing: 6) {
        cameraMenu
        railButton(
          symbol: "hand.raised.fill",
          label: "Move map",
          isSelected: controller.handActive
        ) {
          controller.toggleHand()
        }
        if layout.size.height >= 540 && controller.viewMode == .threeD && settings.showOrbitButton {
          railButton(
            symbol: "rotate.3d",
            label: "Turn with one finger",
            isSelected: controller.orbitMode
          ) {
            controller.toggleOrbit()
          }
        }
        if layout.showsExpandedControls {
          railButton(symbol: "plus", label: "Zoom in") { controller.zoomIn() }
          railButton(symbol: "minus", label: "Zoom out") { controller.zoomOut() }
        }
      }
      .padding(4)
      .citySurface(cornerRadius: 16)
    }
  }

  private func statusBar(_ layout: CityViewport, collapseRails: Bool) -> some View {
    Group {
      if collapseRails {
        HUDSection { compactHeader }
      } else {
        HUDSection { regularHeader(layout) }
      }
    }
    .foregroundStyle(.white)
    .buttonStyle(.plain)
  }

  private var compactHeader: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        compactBudgetPill(showPopulation: false)
        HUDSection { compactRailMenuPill(inlineControls: true) }
        HUDSection { compactTimeActionPill(showDate: false, includeNavInMenu: true) }
      }
      HStack(spacing: 6) {
        compactBudgetPill(showPopulation: false)
        HUDSection { compactRailMenuPill(inlineControls: false) }
        HUDSection { compactTimeActionPill(showDate: false, includeNavInMenu: true) }
      }
      VStack(alignment: .trailing, spacing: 6) {
        compactBudgetPill(showPopulation: false)
        HStack(spacing: 6) {
          HUDSection { compactRailMenuPill(inlineControls: false) }
          HUDSection { compactTimeActionPill(showDate: false, includeNavInMenu: true) }
        }
      }
    }
  }

  private func regularHeader(_ layout: CityViewport) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) {
        if layout.showsCityName {
          HUDSection { identityPill(compact: true) }
        }
        if layout.showsStats {
          HUDSection { statsPill(compact: true) }
        } else {
          compactBudgetPill(showPopulation: !layout.showsCityName)
        }
        HUDSection { compactTimeActionPill(showDate: layout.showsCityName, includeNavInMenu: false) }
      }
      HStack(spacing: 8) {
        if layout.showsCityName {
          HUDSection { identityPill(compact: true) }
        }
        compactBudgetPill(showPopulation: true)
        HUDSection { compactTimeActionPill(showDate: false, includeNavInMenu: false) }
      }
      HStack(spacing: 8) {
        compactBudgetPill(showPopulation: true)
        HUDSection { compactTimeActionPill(showDate: false, includeNavInMenu: false) }
      }
      VStack(alignment: .trailing, spacing: 6) {
        compactBudgetPill(showPopulation: true)
        HUDSection { compactTimeActionPill(showDate: false, includeNavInMenu: false) }
      }
    }
  }

  private func compactRailMenuPill(inlineControls: Bool) -> some View {
    HStack(spacing: 4) {
      if controller.cutaway {
        Button {
          controller.setCutaway(false)
        } label: {
          Text("Surface")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.navy)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minHeight: 48)
            .background(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(CityTheme.gold)
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint("Returns to the city above ground")
      }

      if inlineControls {
        railButton(
          symbol: "square.3.layers.3d",
          label: "Map layers",
          isSelected: controller.panel == .layers || !controller.layer.isEmpty || controller.cutaway
        ) {
          controller.togglePanel(.layers)
        }
        railButton(
          symbol: "hand.raised.fill",
          label: "Move map",
          isSelected: controller.handActive
        ) {
          controller.toggleHand()
        }
        cameraMenu
      } else {
        compactNavMenu
      }
    }
    .fixedSize(horizontal: true, vertical: false)
    .padding(4)
    .citySurface(cornerRadius: 16)
  }

  private var compactNavMenu: some View {
    Menu {
      Button(
        controller.handActive ? "Stop moving" : "Move map",
        systemImage: "hand.raised.fill"
      ) {
        controller.toggleHand()
      }
      Button("Map layers", systemImage: "square.3.layers.3d") {
        controller.togglePanel(.layers)
      }
      if controller.cutaway {
        Button("Return to surface", systemImage: "arrow.up.to.line") {
          controller.setCutaway(false)
        }
      }
      Section("Camera") {
        cameraMenuItems
      }
    } label: {
      menuIcon("map")
    }
    .accessibilityLabel("Map layers, movement and camera controls")
  }

  private func compactBudgetPill(showPopulation: Bool) -> some View {
    let stats = controller.city.stats
    let netText = netCash(stats.net)
    let subtitle = showPopulation ? "\(fmt(stats.pop)) people" : "\(netText) a month"

    return Button {
      controller.togglePanel(.budget)
    } label: {
      VStack(alignment: .leading, spacing: 1) {
        Text(cash(controller.city.money))
          .font(CityTheme.label)
          .foregroundStyle(CityTheme.gold)
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        Text(subtitle)
          .font(CityTheme.micro)
          .foregroundStyle(!showPopulation && stats.net < 0 ? CityTheme.loss : CityTheme.pale)
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .frame(minWidth: 72, maxWidth: .infinity, minHeight: 48, alignment: .leading)
      .citySurface(cornerRadius: 16)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      "Budget \(cash(controller.city.money)), \(netText) per month, \(fmt(stats.pop)) residents. Open city overview."
    )
  }

  private func compactTimeActionPill(showDate: Bool, includeNavInMenu: Bool) -> some View {
    let clampedSpeed = clamp(controller.speed, 0, 3)
    return HStack(spacing: 4) {
      railButton(
        symbol: controller.speed == 0 ? "play.fill" : "pause.fill",
        label: controller.speed == 0 ? "Resume time" : "Pause time",
        disabled: !room.leader
      ) {
        controller.setSpeed(controller.speed == 0 ? controller.priorSpeed : 0)
      }
      Menu {
        ForEach(0..<4, id: \.self) { rate in
          Button(["Pause", "Normal speed", "Fast (4×)", "Fastest (12×)"][rate]) {
            controller.setSpeed(rate)
          }
          .disabled(!room.leader)
        }
        Button("Change time of day") { controller.cycleLighting() }
      } label: {
        VStack(spacing: 1) {
          // While paused, show the speed that play will return to.
          Text(["1×", "1×", "4×", "12×"][clampedSpeed == 0 ? clamp(controller.priorSpeed, 1, 3) : clampedSpeed])
            .font(CityTheme.value)
            .foregroundStyle(clampedSpeed == 0 ? CityTheme.pale : CityTheme.gold)
            .lineLimit(1)
          if showDate {
            Text(controller.formattedDate)
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
              .lineLimit(1)
          }
        }
        .monospacedDigit()
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(minWidth: 48, minHeight: 48)
        .contentShape(Rectangle())
      }
      .accessibilityLabel("Speed and lighting, \(controller.formattedDate)")
      .accessibilityValue(["Paused", "Normal", "4 times", "12 times"][clampedSpeed])
      HUDSection { cityMenu(includeNav: includeNavInMenu) }
    }
    .fixedSize(horizontal: true, vertical: false)
    .padding(4)
    .citySurface(cornerRadius: 16)
  }

  private func cityMenu(includeNav: Bool) -> some View {
    Menu {
      Button("Your city", systemImage: "building.2") { controller.togglePanel(.cityMenu) }
      Button("City overview", systemImage: "chart.bar") { controller.togglePanel(.budget) }
      Button("What your city needs", systemImage: "chart.line.uptrend.xyaxis") {
        controller.togglePanel(.demandInfo)
      }
      Button("Map", systemImage: "map") { controller.isMinimapExpanded = true }
      if includeNav {
        Button("Map layers", systemImage: "square.3.layers.3d") { controller.togglePanel(.layers) }
        Button(
          controller.handActive ? "Stop moving" : "Move map",
          systemImage: "hand.raised.fill"
        ) {
          controller.toggleHand()
        }
        Button("Center camera", systemImage: "scope") { controller.centerCamera() }
      }
      if ZoneboroughFeatures.companion {
        Button("Regions", systemImage: "globe") { controller.togglePanel(.regions) }
      }
      Button("Milestones", systemImage: "trophy") { controller.togglePanel(.milestones) }
      #if DEBUG && ZONEBOROUGH_DEV
      Section {
        Button(
          controller.hasUtilityShortage ? "Resolve growth" : "Grow city",
          systemImage: "sparkles"
        ) {
          controller.togglePanel(.growth)
        }
        Button("Autopilot", systemImage: "clock") { controller.togglePanel(.away) }
        Button("Multiplayer", systemImage: "person.2") { controller.togglePanel(.multiplayer) }
      }
      #endif
      Section {
        Button(music.enabled ? "Pause music" : "Play music", systemImage: "music.note") {
          controller.toggleMusic()
        }
        Button("Settings", systemImage: "gearshape") { controller.togglePanel(.settings) }
        Button("How to play", systemImage: "questionmark.circle") { controller.togglePanel(.help) }
      }
    } label: {
      menuIcon("ellipsis.circle")
    }
    .accessibilityLabel("City tools and settings")
  }

  private var cameraMenu: some View {
    Menu {
      cameraMenuItems
    } label: {
      if ZoneboroughFeatures.companion {
        Text(controller.viewMode.rawValue)
          .font(CityTheme.label)
          .foregroundStyle(.white)
          .lineLimit(1)
          .padding(.horizontal, 6)
          .frame(minWidth: 48, minHeight: 48)
          .contentShape(Rectangle())
      } else {
        menuIcon("viewfinder")
      }
    }
    .accessibilityLabel(
      ZoneboroughFeatures.companion
        ? "Camera controls, \(controller.viewMode.rawValue)"
        : "Camera controls"
    )
  }

  @ViewBuilder
  private var cameraMenuItems: some View {
    if ZoneboroughFeatures.companion {
      Picker(
        "Camera",
        selection: Binding(get: { controller.viewMode }, set: { controller.setMode($0) })
      ) {
        Text("3D").tag(ViewMode.threeD)
        Text("Isometric").tag(ViewMode.iso)
        Text("2D").tag(ViewMode.twoD)
      }
    }
    Button("Zoom in", systemImage: "plus") { controller.zoomIn() }
    Button("Zoom out", systemImage: "minus") { controller.zoomOut() }
    if controller.cutaway {
      Button("Return to surface", systemImage: "arrow.up.to.line") {
        controller.setCutaway(false)
      }
    } else {
      if controller.viewMode != .twoD {
        Button("Rotate left", systemImage: "arrow.counterclockwise") {
          controller.rotateCamera(-1)
        }
        Button("Rotate right", systemImage: "arrow.clockwise") {
          controller.rotateCamera(1)
        }
      }
      if controller.viewMode == .threeD {
        Button(controller.orbitMode ? "Stop turning" : "Turn with one finger") {
          controller.toggleOrbit()
        }
        Button("Tilt up") { controller.tiltCamera(-0.12) }
        Button("Tilt down") { controller.tiltCamera(0.12) }
      }
    }
    Button("Center camera", systemImage: "scope") { controller.centerCamera() }
  }

  private func menuIcon(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(.system(size: 19, weight: .semibold))
      .foregroundStyle(.white)
      .frame(minWidth: 48, minHeight: 48)
      .contentShape(Rectangle())
  }

  // MARK: Active Tool Strip (Compact & Narrow-Safe)

  private func toolStrip(_ tool: Int, short: Bool, maxWidth: CGFloat) -> some View {
    let sizes = Sites.sizesFor(tool)
    let showOptions = hasToolOptions(for: tool, sizes: sizes)

    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 6) {
        if short {
          categoriesMenuButton
        }
        toolSelectorMenu(tool, allowWrap: false)
          .frame(minWidth: 168, maxWidth: .infinity)
        if showOptions {
          toolOptionsMenu(tool: tool, sizes: sizes)
        }
        railButton(symbol: "arrow.uturn.backward", label: "Undo last build") { controller.undo() }
        railButton(symbol: "xmark", label: "Finish building") { controller.select(nil) }
      }

      // Narrow phones (e.g. 320px) & large Dynamic Type give the tool selector the full row
      // so long tool names and costs wrap cleanly without shrinking.
      VStack(spacing: 6) {
        toolSelectorMenu(tool, allowWrap: true)
          .frame(maxWidth: .infinity)
        HStack(spacing: 6) {
          if short {
            categoriesMenuButton
          }
          Spacer(minLength: 0)
          if showOptions {
            toolOptionsMenu(tool: tool, sizes: sizes)
          }
          railButton(symbol: "arrow.uturn.backward", label: "Undo last build") { controller.undo() }
          railButton(symbol: "xmark", label: "Finish building") { controller.select(nil) }
        }
      }
    }
    .padding(5)
    .frame(maxWidth: min(maxWidth, 740))
    .citySurface(cornerRadius: 16)
  }

  private var categoriesMenuButton: some View {
    Menu {
      ForEach(CityTheme.dockGroups, id: \.self) { id in
        Button(CityTheme.dockLabels[id] ?? "") { controller.selectGroup(id) }
      }
    } label: {
      menuIcon("square.grid.2x2")
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.rowFill)
        )
    }
    .accessibilityLabel("Building tools")
  }

  private func toolSelectorMenu(_ tool: Int, allowWrap: Bool) -> some View {
    let group = ToolPalette.group(for: tool)
    let def = (tool >= 0 && tool < TOOLS.count) ? TOOLS[tool] : TOOLS[0]
    let cost = Sites.siteCost(def, controller.siteSize)
    let showSizeSuffix = ZoneboroughFeatures.companion && controller.siteSize > 1
    let costText =
      "\(cash(cost))" + (showSizeSuffix ? " · \(controller.siteSize)×\(controller.siteSize)" : "")

    return Menu {
      if group == 8 {
        ForEach(ToolPalette.shelves, id: \.name) { shelf in
          let tools = visibleToolIds(shelf.tools)
          if !tools.isEmpty {
            Section(shelf.name) { toolChoices(tools) }
          }
        }
      } else {
        toolChoices(filteredOptions(for: tool) ?? [tool])
      }
    } label: {
      HStack(spacing: 8) {
        Image(systemName: ToolPalette.symbolName(for: tool))
          .font(.system(size: 16, weight: .semibold))
        VStack(alignment: .leading, spacing: 2) {
          Text(def.name)
            .font(CityTheme.label)
            .lineLimit(allowWrap ? 2 : 1)
            .fixedSize(horizontal: false, vertical: allowWrap)
          Text(costText)
            .font(CityTheme.caption)
            .monospacedDigit()
            .lineLimit(allowWrap ? 2 : 1)
            .fixedSize(horizontal: false, vertical: allowWrap)
        }
        Spacer(minLength: 4)
        Image(systemName: "chevron.up.chevron.down")
          .font(.system(size: 12, weight: .semibold))
      }
      .foregroundStyle(CityTheme.navy)
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
      .background(CityTheme.gold, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      .contentShape(Rectangle())
    }
    .accessibilityLabel("Choose tool: \(def.name), \(cash(cost))")
    .accessibilityHint(controller.activeToolHint)
    .accessibilityFocused($focusToolMenu)
  }

  private func toolOptionsMenu(tool: Int, sizes: [Int]) -> some View {
    let def = (tool >= 0 && tool < TOOLS.count) ? TOOLS[tool] : TOOLS[0]
    let symbol =
      controller.canBend && controller.bend != 0
      ? "point.topleft.down.curvedto.point.bottomright.up"
      : "slider.horizontal.3"

    return Menu {
      if controller.canBend {
        Section("Shape") {
          Button("Straight", systemImage: controller.bend == 0 ? "checkmark" : "grid") {
            controller.setBend(0)
          }
          Button(
            "Curve",
            systemImage: controller.bend != 0 ? "checkmark" : "arrow.turn.down.right"
          ) {
            controller.setBend(controller.bend == 0 ? 1 : controller.bend)
          }
          Button("Flip curve", systemImage: "arrow.left.and.right") {
            controller.setBend(-controller.bend)
          }
          .disabled(controller.bend == 0)
        }
      }
      if BridgeStyles.isBridgeTool(tool) {
        Button("Bridge style: \(safeBridgeStyleName(controller.bridgeStyle))", systemImage: "road.lanes") {
          controller.hidePreview()
          controller.togglePanel(.bridgeStyles)
        }
      }
      if ZoneboroughFeatures.companion && sizes.count > 1 {
        Section("Site size") {
          ForEach(sizes, id: \.self) { size in
            Button {
              controller.setSiteSize(size)
            } label: {
              Label(
                "\(size)×\(size) · \(cash(Sites.siteCost(def, size)))",
                systemImage: controller.siteSize == size ? "checkmark" : "square"
              )
            }
          }
        }
      }
    } label: {
      menuIcon(symbol)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.rowFill)
        )
    }
    .accessibilityLabel("Shape and style")
    .accessibilityValue(
      controller.canBend
        ? (controller.bend == 0 ? "Straight" : "Curve")
        : (BridgeStyles.isBridgeTool(tool) ? safeBridgeStyleName(controller.bridgeStyle) : "")
    )
  }

  private func toolChoices(_ ids: [Int]) -> some View {
    ForEach(ids, id: \.self) { id in
      let def = (id >= 0 && id < TOOLS.count) ? TOOLS[id] : TOOLS[0]
      let locked = controller.city.peak < def.unlock
      let info = locked ? "opens at \(fmt(def.unlock)) residents" : cash(def.cost)
      let symbol =
        controller.tool == id ? "checkmark" : ToolPalette.symbolName(for: id, locked: locked)
      Button {
        controller.select(id)
      } label: {
        Label("\(def.name), \(info)", systemImage: symbol)
      }
      .accessibilityAddTraits(controller.tool == id ? .isSelected : [])
    }
  }

  // MARK: Top Header (Full HUD)

  @ViewBuilder
  private func topHeader(layout: CityViewport) -> some View {
    if layout.hasTwoRowHeader {
      twoRowHeader(compact: true)
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) {
          identityPill(compact: false)
          Spacer(minLength: 6)
          statsPill(compact: false)
          Spacer(minLength: 6)
          HStack(spacing: 8) {
            timePill(compact: false)
            settingsButton
          }
        }
        twoRowHeader(compact: false)
      }
    }
  }

  private func twoRowHeader(compact: Bool) -> some View {
    VStack(spacing: 8) {
      HStack(spacing: 8) {
        identityPill(compact: compact)
        Spacer(minLength: 4)
        timePill(compact: compact)
        settingsButton
      }
      HStack(spacing: 8) {
        statsPill(compact: compact)
        Spacer(minLength: 4)
        if ZoneboroughFeatures.companion {
          modeSwitcher(compact: true)
        }
      }
    }
  }

  private func identityPill(compact: Bool) -> some View {
    Button {
      controller.togglePanel(.cityMenu)
    } label: {
      HStack(spacing: compact ? 8 : 10) {
        CityArtView.logo
          .frame(width: compact ? 30 : 36, height: compact ? 30 : 36)

        VStack(alignment: .leading, spacing: 1) {
          Text(controller.city.name)
            .font(CityTheme.label)
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: compact ? 148 : 200, alignment: .leading)
          HStack(spacing: 5) {
            Circle()
              .fill(CityTheme.green)
              .frame(width: 6, height: 6)
            Text(cityRank(controller.city.peak))
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
              .lineLimit(1)
              .truncationMode(.tail)
          }
        }
        .layoutPriority(-1)

        Image(systemName: "chevron.down")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(CityTheme.pale)
      }
      .padding(.horizontal, compact ? 10 : 14)
      .padding(.vertical, 6)
      .frame(minHeight: 48)
      .citySurface(cornerRadius: 16)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Your city: \(controller.city.name), \(cityRank(controller.city.peak))")
  }

  private func statsPill(compact: Bool) -> some View {
    let s = controller.city.stats
    let content = HStack(spacing: compact ? 8 : 14) {
      statButton(
        kind: .funds,
        value: cash(controller.city.money),
        subtitle: "\(netCash(s.net)) a month",
        subtitleColor: s.net < 0 ? Color(hex: 0xff937e) : CityTheme.pale,
        compact: compact
      )
      statDivider
      statButton(
        kind: .population,
        value: fmt(s.pop),
        subtitle: "Residents",
        subtitleColor: CityTheme.pale,
        compact: compact
      )
      statDivider
      statButton(
        kind: .happiness,
        value: "\(s.happy)%",
        subtitle: "Happiness",
        subtitleColor: CityTheme.pale,
        compact: compact
      )
    }

    return ViewThatFits(in: .horizontal) {
      content
        .padding(.horizontal, compact ? 10 : 16)
        .padding(.vertical, 4)
        .frame(minHeight: 48)
        .citySurface(cornerRadius: 16)

      ScrollView(.horizontal, showsIndicators: false) {
        content
          .padding(.horizontal, compact ? 10 : 16)
          .padding(.vertical, 4)
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(minHeight: 48)
      .citySurface(cornerRadius: 16)
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("City statistics")
  }

  private var statDivider: some View {
    Rectangle()
      .fill(CityTheme.stroke)
      .frame(width: 1, height: 26)
  }

  private func statButton(
    kind: StatBadgeKind,
    value: String,
    subtitle: String,
    subtitleColor: Color,
    compact: Bool
  ) -> some View {
    Button {
      controller.togglePanel(.budget)
    } label: {
      HStack(spacing: compact ? 6 : 8) {
        StatBadgeView(kind: kind)
          .frame(width: compact ? 24 : 28, height: compact ? 24 : 28)
        VStack(alignment: .leading, spacing: 0) {
          Text(value)
            .font(CityTheme.label)
            .foregroundStyle(.white)
            .monospacedDigit()
            .lineLimit(1)
          Text(subtitle)
            .font(CityTheme.micro)
            .foregroundStyle(subtitleColor)
            .monospacedDigit()
            .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
      }
      .frame(minHeight: 48)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(subtitle): \(value). Open city overview.")
  }

  private func timePill(compact: Bool) -> some View {
    let lightInfo = lightingDisplay(controller.lighting)
    return HStack(spacing: compact ? 4 : 8) {
      Button {
        controller.cycleLighting()
      } label: {
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Image(systemName: lightInfo.symbol)
              .font(.system(size: compact ? 14 : 16, weight: .semibold))
              .foregroundStyle(lightInfo.color)
            Text(controller.formattedDate)
              .font(CityTheme.caption)
              .foregroundStyle(.white)
              .monospacedDigit()
              .lineLimit(1)
          }
          DayProgressBar(progress: controller.dayProgress)
        }
        .frame(minWidth: compact ? 78 : 96, minHeight: 48)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(
        "\(lightInfo.name), \(controller.formattedDate). Switch to \(lightInfo.next)."
      )

      HStack(spacing: 6) {
        ForEach(0..<4, id: \.self) { idx in
          speedButton(idx)
        }
      }
    }
    .padding(.horizontal, 6)
    .frame(minHeight: 48)
    .citySurface(cornerRadius: 16)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Simulation controls")
  }

  private func speedButton(_ idx: Int) -> some View {
    let isSelected = controller.speed == idx
    let labels = ["Pause", "Normal speed", "Fast", "Fastest"]
    return Button {
      controller.setSpeed(idx)
    } label: {
      Group {
        switch idx {
        case 0:
          Image(systemName: "pause.fill")
            .font(.system(size: 14, weight: .semibold))
        case 1:
          Image(systemName: "play.fill")
            .font(.system(size: 14, weight: .semibold))
        case 2:
          SpeedChevronGlyph(count: 2)
            .frame(width: 18, height: 13)
        default:
          SpeedChevronGlyph(count: 3)
            .frame(width: 22, height: 13)
        }
      }
      .foregroundStyle(isSelected ? CityTheme.navy : .white)
      .frame(minWidth: 48, minHeight: 48)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(isSelected ? CityTheme.gold : Color.clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!room.leader)
    .opacity(room.leader ? 1.0 : 0.45)
    .accessibilityLabel(labels[idx])
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private var settingsButton: some View {
    Button {
      controller.togglePanel(.settings)
    } label: {
      Image(systemName: "gearshape.fill")
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(controller.panel == .settings ? CityTheme.gold : .white)
        .frame(minWidth: 48, minHeight: 48)
        .citySurface(cornerRadius: 16)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Game settings")
  }

  private func lightingDisplay(_ mode: LightMode) -> (
    symbol: String, name: String, next: String, color: Color
  ) {
    switch mode {
    case .day:
      return ("sun.max.fill", "Daylight", "golden hour", CityTheme.gold)
    case .sunset:
      return ("sunset.fill", "Golden hour", "night", Color(hex: 0xff9f68))
    case .night:
      return ("moon.stars.fill", "Night", "daylight", Color(hex: 0x9ec5ff))
    }
  }

  // MARK: Left Tool Rail & Nova Controls

  private func leftColumn(isCompact: Bool) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      VStack(spacing: 4) {
        railButton(
          symbol: "chart.line.uptrend.xyaxis",
          label: "City overview and budget",
          isSelected: controller.panel == .budget
            || controller.panel == .trends
            || (ZoneboroughFeatures.companion && controller.panel == .funding)
        ) {
          controller.togglePanel(.budget)
        }
        railButton(
          symbol: "square.3.layers.3d",
          label: "Map layers",
          isSelected: controller.panel == .layers || !controller.layer.isEmpty || controller.cutaway
        ) {
          controller.togglePanel(.layers)
        }
        railButton(
          symbol: "trophy",
          label: "Milestones",
          isSelected: controller.panel == .milestones
        ) {
          controller.togglePanel(.milestones)
        }
        #if DEBUG && ZONEBOROUGH_DEV
        ZStack(alignment: .topTrailing) {
          railButton(
            symbol: "person.2.fill",
            label: "Multiplayer and AI builder",
            isSelected: controller.panel == .multiplayer || room.state != nil
          ) {
            controller.togglePanel(.multiplayer)
          }
          if room.onlineCount > 0 {
            Text(fmt(room.onlineCount))
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.navy)
              .padding(.horizontal, 5)
              .frame(minWidth: 18, minHeight: 18)
              .background(Capsule().fill(CityTheme.green))
              .offset(x: -2, y: 2)
              .allowsHitTesting(false)
          }
        }
        #endif
        railButton(
          symbol: "questionmark.circle",
          label: "How to play",
          isSelected: controller.panel == .help
        ) {
          controller.togglePanel(.help)
        }
      }
      .padding(4)
      .citySurface(cornerRadius: 16)
      .accessibilityElement(children: .contain)
      .accessibilityLabel("City tools")

      #if DEBUG && ZONEBOROUGH_DEV
      growButton(compact: isCompact)

      if away.status != nil {
        novaBadge
      }
      #endif
    }
  }

  #if DEBUG && ZONEBOROUGH_DEV
  private func growButton(compact: Bool) -> some View {
    let shortage = controller.hasUtilityShortage
    let title = shortage ? "Resolve growth" : "Grow city"
    let accent: Color =
      shortage
      ? CityTheme.coral
      : (away.active ? CityTheme.cyan : CityTheme.gold)

    return Button {
      controller.togglePanel(.growth)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "sparkles")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(accent)
        if !compact || shortage {
          Text(title)
            .font(CityTheme.label)
            .foregroundStyle(.white)
            .lineLimit(1)
        }
      }
      .padding(.horizontal, compact && !shortage ? 0 : 12)
      .padding(.vertical, 6)
      .frame(minWidth: 48, minHeight: 48)
      .citySurface(cornerRadius: 16)
      .overlay(
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .strokeBorder(
            shortage
              ? CityTheme.coral.opacity(0.85)
              : (away.active ? CityTheme.cyan.opacity(0.6) : Color.clear),
            lineWidth: 1.5
          )
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      shortage
        ? "Resolve growth. Preview a capacity fix."
        : (away.active ? "Grow city. AI Autopilot: \(away.label)" : "Grow city with Nova")
    )
  }

  private var novaBadge: some View {
    let isPaused = !(away.status?.paused.isEmpty ?? true)
    let activity = controller.novaActivityText
    let timerText = away.novaTimerText

    return Button {
      controller.togglePanel(.away)
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          Image(systemName: "sparkles")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isPaused ? CityTheme.warning : CityTheme.cyan)
          Text("Nova")
            .font(CityTheme.caption)
            .foregroundStyle(.white)
        }
        if !activity.isEmpty {
          Text(activity)
            .font(CityTheme.micro)
            .foregroundStyle(isPaused ? CityTheme.warning : CityTheme.pale)
            .lineLimit(1)
        } else if let timerText = timerText {
          Text(timerText)
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.cyan)
            .monospacedDigit()
            .lineLimit(1)
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(minHeight: 48, alignment: .leading)
      .citySurface(cornerRadius: 16)
      .overlay(
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .strokeBorder(
            isPaused ? CityTheme.warning.opacity(0.65) : CityTheme.cyan.opacity(0.45),
            lineWidth: 1
          )
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Nova, AI Autopilot. \(activity.isEmpty ? (timerText ?? "") : activity)")
  }
  #endif

  // MARK: Right Camera Rail & Mode Switcher

  private func rightColumn(isCompact: Bool) -> some View {
    VStack(alignment: .trailing, spacing: 8) {
      if ZoneboroughFeatures.companion {
        HStack(spacing: 8) {
          musicButton
          if !isCompact {
            modeSwitcher(compact: false)
          }
        }
      }

      VStack(spacing: 4) {
        railButton(
          symbol: "hand.raised.fill",
          label: "Move map",
          isSelected: controller.handActive
        ) {
          controller.toggleHand()
        }
        railButton(symbol: "plus", label: "Zoom in") {
          controller.zoomIn()
        }
        railButton(symbol: "minus", label: "Zoom out") {
          controller.zoomOut()
        }
      }
      .padding(4)
      .citySurface(cornerRadius: 16)

      VStack(spacing: 4) {
        if !controller.cutaway {
          if controller.viewMode == .threeD && settings.showOrbitButton {
            railButton(
              symbol: "rotate.3d",
              label: "Turn with one finger",
              isSelected: controller.orbitMode
            ) {
              controller.toggleOrbit()
            }
          }
          if ZoneboroughFeatures.companion || controller.viewMode != .twoD {
            railButton(
              symbol: "arrow.counterclockwise",
              label: "Rotate left",
              disabled: controller.viewMode == .twoD
            ) {
              controller.rotateCamera(-1)
            }
            railButton(
              symbol: "arrow.clockwise",
              label: "Rotate right",
              disabled: controller.viewMode == .twoD
            ) {
              controller.rotateCamera(1)
            }
          }
        }
        railButton(symbol: "scope", label: "Center camera") {
          controller.centerCamera()
        }
      }
      .padding(4)
      .citySurface(cornerRadius: 16)
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Camera controls")
    }
  }

  private var musicButton: some View {
    let playing = music.enabled
    let title = music.currentTrack.title
    return Button {
      controller.toggleMusic()
    } label: {
      Image(systemName: playing ? "waveform" : "music.note")
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(playing ? CityTheme.gold : .white)
        .frame(minWidth: 48, minHeight: 48)
        .citySurface(cornerRadius: 16)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(playing ? "Pause" : "Play") music. \(title)")
  }

  private func modeSwitcher(compact: Bool) -> some View {
    let modes: [(ViewMode, String, String)] = [
      (.twoD, "map", "2D"),
      (.iso, "square.3.layers.3d", "Iso"),
      (.threeD, "cube", "3D"),
    ]
    return HStack(spacing: 6) {
      ForEach(modes, id: \.0) { mode, symbol, label in
        let isSelected = controller.viewMode == mode
        Button {
          controller.setMode(mode)
        } label: {
          HStack(spacing: 4) {
            Image(systemName: symbol)
              .font(.system(size: 12, weight: .semibold))
            Text(label)
              .font(CityTheme.caption)
              .lineLimit(1)
          }
          .foregroundStyle(isSelected ? CityTheme.navy : .white)
          .padding(.horizontal, compact ? 8 : 10)
          .frame(minWidth: 48, minHeight: 48)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(isSelected ? CityTheme.gold : Color.clear)
          )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mode == .iso ? "Isometric" : label) view")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(4)
    .citySurface(cornerRadius: 16)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Camera mode")
  }

  private func railButton(
    symbol: String,
    label: String,
    isSelected: Bool = false,
    disabled: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(isSelected ? CityTheme.navy : .white)
        .frame(minWidth: 48, minHeight: 48)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(isSelected ? CityTheme.gold : Color.clear)
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .opacity(disabled ? 0.35 : 1.0)
    .accessibilityLabel(label)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  // MARK: Underground Legend

  private func undergroundLegend(compact: Bool, maxWidth: CGFloat) -> some View {
    let surfaceButton = Button {
      controller.setCutaway(false)
    } label: {
      Text("Surface")
        .font(CityTheme.label)
        .foregroundStyle(CityTheme.navy)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(minHeight: 48)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.gold)
        )
    }
    .buttonStyle(.plain)
    .accessibilityHint("Returns to the city above ground")

    return Group {
      if compact {
        surfaceButton
          .padding(4)
          .citySurface(cornerRadius: 16)
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 12) {
            Text("Underground")
              .font(CityTheme.label)
              .foregroundStyle(.white)
            undergroundKey
            surfaceButton
          }

          HStack(spacing: 10) {
            Text("Underground")
              .font(CityTheme.label)
              .foregroundStyle(.white)
            Spacer(minLength: 4)
            surfaceButton
          }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: min(maxWidth, 720))
        .citySurface(cornerRadius: 16)
      }
    }
  }

  // These match the line colors in `UndergroundView`.
  private var undergroundKey: some View {
    let lines: [(name: String, color: UInt32)] = [
      ("Subway", 0xaa55ff), ("Rail", 0x42c4ff), ("Elevated", 0xff9674), ("Portal", 0xffbd2e),
    ]
    return HStack(spacing: 12) {
      ForEach(lines, id: \.name) { line in
        HStack(spacing: 5) {
          Circle().fill(Color(hex: line.color)).frame(width: 9, height: 9)
          Text(line.name)
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
            .fixedSize()
        }
      }
    }
  }

  // MARK: Active Tool Brush Bar (Large Tablets)

  private func brushBar(activeTool: Int, maxWidth: CGFloat) -> some View {
    let group = ToolPalette.group(for: activeTool)
    let options = filteredOptions(for: activeTool)
    let def = (activeTool >= 0 && activeTool < TOOLS.count) ? TOOLS[activeTool] : TOOLS[0]
    let sizes = Sites.sizesFor(activeTool)
    let showSizes = ZoneboroughFeatures.companion && sizes.count > 1
    let showBridge = BridgeStyles.isBridgeTool(activeTool)
    let showAccessoryRow = controller.canBend || showBridge || showSizes || options != nil

    return VStack(alignment: .leading, spacing: 8) {
      if group == 8 {
        let shelfRow = HStack(spacing: 6) {
          ForEach(ToolPalette.shelves, id: \.name) { shelf in
            let tools = visibleToolIds(shelf.tools)
            if !tools.isEmpty {
              let isSelected = tools.contains(activeTool)
              Button {
                if let first = tools.first {
                  controller.select(first)
                }
              } label: {
                Text(shelf.name)
                  .font(CityTheme.caption)
                  .foregroundStyle(isSelected ? CityTheme.navy : CityTheme.pale)
                  .padding(.horizontal, 14)
                  .padding(.vertical, 6)
                  .frame(minHeight: 44)
                  .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                      .fill(isSelected ? CityTheme.gold : CityTheme.navyCard)
                  )
              }
              .buttonStyle(.plain)
              .id(shelf.name)
              .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
          }
        }

        ViewThatFits(in: .horizontal) {
          shelfRow
          ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
              shelfRow
                .padding(.trailing, 22)
            }
            .scrollBounceBehavior(.basedOnSize)
            .overlay(alignment: .trailing) { horizontalOverflowCue }
            .onChange(of: activeTool, initial: true) { _, next in
              if let activeShelf = ToolPalette.shelves.first(where: { $0.tools.contains(next) }) {
                reader.scrollTo(activeShelf.name, anchor: .center)
              }
            }
          }
        }
      }

      HStack(spacing: 8) {
        if let options = options {
          let optionsRow = HStack(spacing: 6) {
            ForEach(options, id: \.self) { k in
              ToolOptionButton(
                city: controller.city,
                toolId: k,
                isActive: activeTool == k
              ) {
                controller.select(k)
              }
              .id(k)
            }
          }

          ViewThatFits(in: .horizontal) {
            optionsRow
              .frame(maxWidth: .infinity, alignment: .leading)
            ScrollViewReader { reader in
              ScrollView(.horizontal, showsIndicators: false) {
                optionsRow
                  .padding(.trailing, 22)
              }
              .scrollBounceBehavior(.basedOnSize)
              .overlay(alignment: .trailing) { horizontalOverflowCue }
              .onChange(of: activeTool, initial: true) { _, next in
                reader.scrollTo(next, anchor: .center)
              }
            }
          }
        } else {
          VStack(alignment: .leading, spacing: 2) {
            Text("\(def.name), \(cash(def.cost)) per lot")
              .font(CityTheme.label)
              .foregroundStyle(.white)
            Text(def.description)
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
          }
          .padding(.horizontal, 6)
          Spacer(minLength: 0)
        }

        railButton(symbol: "arrow.uturn.backward", label: "Undo last build") {
          controller.undo()
        }
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.rowFill)
        )

        railButton(symbol: "xmark", label: "Finish building") {
          controller.select(nil)
        }
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.rowFill)
        )
      }

      if showAccessoryRow {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 10) {
            if controller.canBend {
              curveControls
            }
            if showSizes {
              sizePicker(sizes: sizes)
            }
            if showBridge {
              BridgePickerButton(style: controller.bridgeStyle) {
                controller.hidePreview()
                controller.togglePanel(.bridgeStyles)
              }
              .frame(minHeight: 48)
            }
            Text(controller.activeToolHint)
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
              .lineLimit(2)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .scrollBounceBehavior(.basedOnSize)
      }
    }
    .padding(10)
    .frame(maxWidth: min(maxWidth, 1080))
    .citySurface(cornerRadius: 16)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Active tool")
  }

  private var horizontalOverflowCue: some View {
    HStack(spacing: 0) {
      LinearGradient(
        colors: [CityTheme.navy.opacity(0), CityTheme.navy.opacity(0.92)],
        startPoint: .leading,
        endPoint: .trailing
      )
      .frame(width: 18)
      Image(systemName: "chevron.right")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(CityTheme.gold)
        .padding(.trailing, 4)
        .frame(maxHeight: .infinity)
        .background(CityTheme.navy.opacity(0.92))
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func sizePicker(sizes: [Int]) -> some View {
    HStack(spacing: 4) {
      ForEach(sizes, id: \.self) { sz in
        let isSelected = controller.siteSize == sz
        Button {
          controller.setSiteSize(sz)
        } label: {
          Text("\(sz)×\(sz)")
            .font(CityTheme.caption)
            .foregroundStyle(isSelected ? CityTheme.navy : .white)
            .padding(.horizontal, 10)
            .frame(minWidth: 48, minHeight: 48)
            .background(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? CityTheme.gold : CityTheme.navyCard)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Site size \(sz) by \(sz)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
  }

  private var curveControls: some View {
    HStack(spacing: 4) {
      Button {
        controller.setBend(0)
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "arrow.turn.down.right")
            .font(.system(size: 13, weight: .semibold))
          Text("Straight")
            .font(CityTheme.caption)
            .lineLimit(1)
        }
        .foregroundStyle(controller.bend == 0 ? CityTheme.navy : .white)
        .padding(.horizontal, 10)
        .frame(minWidth: 48, minHeight: 48)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(controller.bend == 0 ? CityTheme.gold : CityTheme.navyCard)
        )
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Straight grid runs")

      Button {
        controller.setBend(controller.bend == 0 ? 1 : controller.bend)
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
            .font(.system(size: 13, weight: .semibold))
          Text("Curve")
            .font(CityTheme.caption)
            .lineLimit(1)
        }
        .foregroundStyle(controller.bend != 0 ? CityTheme.navy : .white)
        .padding(.horizontal, 10)
        .frame(minWidth: 48, minHeight: 48)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(controller.bend != 0 ? CityTheme.gold : CityTheme.navyCard)
        )
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Curved route")

      Button {
        controller.setBend(-controller.bend)
      } label: {
        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(.white)
          .frame(minWidth: 48, minHeight: 48)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(CityTheme.navyCard)
          )
      }
      .buttonStyle(.plain)
      .disabled(controller.bend == 0)
      .opacity(controller.bend == 0 ? 0.35 : 1.0)
      .accessibilityLabel("Flip curve")
    }
  }

  // MARK: Bottom Row (Minimap, Dock, Demand)

  @ViewBuilder
  private func bottomRow(size: CGSize, isCompact: Bool, isNarrow: Bool) -> some View {
    let availableWidth = max(0, size.width - (CityViewport(size: size).dockInset * 2))
    if isCompact {
      VStack(spacing: 8) {
        HStack(alignment: .bottom, spacing: 8) {
          if !controller.isMinimapExpanded {
            MinimapView(
              city: controller.city,
              revision: controller.city.revision,
              camera: controller.minimapCamera,
              isExpanded: $controller.isMinimapExpanded,
              showRegionsButton: ZoneboroughFeatures.companion && !isNarrow,
              onMove: { x, z in controller.moveCamera(x: x, z: z) },
              onOpenRegions: { controller.togglePanel(.regions) }
            )
            .frame(width: isNarrow ? 112 : 148, height: isNarrow ? 82 : 104)
          }
          Spacer(minLength: 4)
          demandPill(compact: true)
        }
        constructionDock(compact: true, maxWidth: availableWidth)
      }
    } else {
      HStack(alignment: .bottom, spacing: 12) {
        if !controller.isMinimapExpanded {
          MinimapView(
            city: controller.city,
            revision: controller.city.revision,
            camera: controller.minimapCamera,
            isExpanded: $controller.isMinimapExpanded,
            showRegionsButton: ZoneboroughFeatures.companion,
            onMove: { x, z in controller.moveCamera(x: x, z: z) },
            onOpenRegions: { controller.togglePanel(.regions) }
          )
          .frame(width: size.width >= 1100 ? 186 : 156, height: size.width >= 1100 ? 132 : 112)
        } else {
          Spacer().frame(width: 156)
        }

        Spacer(minLength: 4)
        constructionDock(
          compact: !CityViewport(size: size).hasRoomForLargeDock,
          maxWidth: max(0, availableWidth - (size.width >= 1100 ? 360 : 330))
        )
        Spacer(minLength: 4)
        demandPill(compact: false)
          .fixedSize(horizontal: true, vertical: false)
      }
    }
  }

  private func expandedMinimapOverlay(side: CGFloat) -> some View {
    ZStack {
      Color.black.opacity(0.4).ignoresSafeArea()
        .onTapGesture { controller.isMinimapExpanded = false }
        .accessibilityHidden(true)
      MinimapView(
        city: controller.city,
        camera: controller.minimapCamera,
        isExpanded: $controller.isMinimapExpanded,
        showRegionsButton: ZoneboroughFeatures.companion,
        onMove: { x, z in controller.moveCamera(x: x, z: z) },
        onOpenRegions: { controller.togglePanel(.regions) }
      )
      .frame(width: side, height: side)
      .accessibilityElement(children: .contain)
      .accessibilityAddTraits(.isModal)
      .accessibilityAction(.escape) { controller.isMinimapExpanded = false }
    }
  }

  private func constructionDock(compact: Bool, maxWidth: CGFloat) -> some View {
    let items = HStack(spacing: 8) {
      ForEach(CityTheme.dockGroups, id: \.self) { groupId in
        let isSelected = controller.activeGroup == groupId
        let label = CityTheme.dockLabels[groupId] ?? ""
        Button {
          controller.selectGroup(groupId)
        } label: {
          VStack(spacing: 4) {
            CityArtView(group: groupId)
              .frame(width: compact ? 36 : 42, height: compact ? 36 : 42)
            Text(label)
              .font(CityTheme.micro)
              .foregroundStyle(isSelected ? CityTheme.navy : .white)
              .lineLimit(1)
          }
          .fixedSize(horizontal: true, vertical: false)
          .padding(.horizontal, compact ? 8 : 10)
          .padding(.vertical, 6)
          .frame(minWidth: compact ? 64 : 72, minHeight: compact ? 62 : 68)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(isSelected ? CityTheme.gold : Color.clear)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(groupId)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(6)

    return ViewThatFits(in: .horizontal) {
      items
      ScrollViewReader { reader in
        ScrollView(.horizontal, showsIndicators: false) {
          items
        }
        .scrollBounceBehavior(.basedOnSize)
        .onChange(of: controller.activeGroup, initial: true) { _, next in
          if let next { reader.scrollTo(next, anchor: .center) }
        }
        .onChange(of: maxWidth) { _, _ in
          if let group = controller.activeGroup { reader.scrollTo(group, anchor: .center) }
        }
      }
    }
    .frame(maxWidth: maxWidth)
    .citySurface(cornerRadius: CityTheme.radius)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Building tools")
  }

  private func demandPill(compact: Bool) -> some View {
    let demand = controller.city.stats.demand
    let r = Int((demand.count > 0 ? demand[0] : 0).rounded())
    let c = Int((demand.count > 1 ? demand[1] : 0).rounded())
    let i = Int((demand.count > 2 ? demand[2] : 0).rounded())
    let rows: [(String, Int, Color)] = [
      ("Homes", r, Color(hex: 0x4ee88e)),
      ("Shops", c, Color(hex: 0x4cb2ff)),
      ("Industry", i, Color(hex: 0xffc64a)),
    ]

    return Button {
      controller.togglePanel(.demandInfo)
    } label: {
      VStack(alignment: .leading, spacing: 5) {
        Text("City needs")
          .font(CityTheme.micro)
          .foregroundStyle(.white)
          .lineLimit(1)
        ForEach(rows, id: \.0) { letter, value, color in
          HStack(spacing: 6) {
            Text(letter)
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
              .fixedSize()
              .frame(maxWidth: .infinity, alignment: .leading)
            GeometryReader { geo in
              ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                  .fill(color)
                  .frame(width: geo.size.width * CGFloat(clamp(value, 0, 100)) / 100.0)
              }
            }
            .frame(width: compact ? 48 : 64, height: 6)
          }
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .frame(minHeight: 48)
      .fixedSize(horizontal: true, vertical: false)
      .citySurface(cornerRadius: 16)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("City needs: homes \(r)%, shops \(c)%, industry \(i)%")
  }

  // MARK: Floating Build Preview Tooltip

  private func previewTooltip(
    _ preview: BuildPreviewState,
    layout: CityViewport,
    containerSize: CGSize,
    safeInsets: EdgeInsets
  ) -> some View {
    let lift = preview.isTouch && settings.liftTouchPreview
    let localX = preview.screenPoint.x - safeInsets.leading
    let localY = preview.screenPoint.y - safeInsets.top
    let edgePad: CGFloat = 8
    let maxTooltipW = max(80, min(320, containerSize.width - edgePad * 2))

    let measuredW = previewSize.width > 0 ? min(previewSize.width, maxTooltipW) : min(240, maxTooltipW)
    let measuredH = previewSize.height > 0 ? previewSize.height : 44
    let halfW = measuredW * 0.5
    let halfH = measuredH * 0.5

    let minX = min(containerSize.width * 0.5, edgePad + halfW)
    let maxX = max(minX, containerSize.width - edgePad - halfW)
    let preferredX: CGFloat
    if lift {
      preferredX = localX
    } else {
      let rightX = localX + 18 + halfW
      preferredX = rightX <= maxX ? rightX : (localX - 18 - halfW)
    }
    let clampedX = clamp(preferredX, minX, maxX)

    let topHUD: CGFloat =
      layout.showsFullHUD && layout.hasTwoRowHeader
      ? 124
      : (layout.isShort ? 66 : (isAccessibilityText ? 114 : 72))
    let bottomHUD: CGFloat =
      layout.isShort
      ? 68
      : (controller.tool != nil && !controller.handActive ? 148 : 88)

    let floorY = edgePad + halfH
    let ceilingY = max(floorY, containerSize.height - edgePad - halfH)
    let safeMinY = min(ceilingY, max(floorY, topHUD + halfH))
    let safeMaxY = max(safeMinY, min(ceilingY, containerSize.height - bottomHUD - halfH))

    let rawY: CGFloat
    if lift {
      let aboveY = localY - 38 - halfH
      let belowY = localY + 38 + halfH
      if aboveY >= safeMinY {
        rawY = aboveY
      } else if belowY <= safeMaxY {
        rawY = belowY
      } else {
        rawY = (localY - safeMinY) >= (safeMaxY - localY) ? aboveY : belowY
      }
    } else {
      let belowY = localY + 20 + halfH
      let aboveY = localY - 18 - halfH
      if belowY <= safeMaxY {
        rawY = belowY
      } else if aboveY >= safeMinY {
        rawY = aboveY
      } else {
        rawY = (safeMaxY - localY) >= (localY - safeMinY) ? belowY : aboveY
      }
    }
    let clampedY = clamp(rawY, safeMinY, safeMaxY)

    return Text(preview.text)
      .font(CityTheme.label)
      .foregroundStyle(preview.isError ? Color(hex: 0xffb3a7) : .white)
      .lineLimit(3)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .frame(maxWidth: maxTooltipW)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(
            preview.isError
              ? Color(hex: 0x3b1518, opacity: 0.96)
              : CityTheme.navy.opacity(0.95)
          )
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(
            preview.isError ? CityTheme.coral : CityTheme.stroke,
            lineWidth: 1
          )
      )
      .background(
        GeometryReader { geo in
          Color.clear.preference(key: PreviewTooltipSizeKey.self, value: geo.size)
        }
      )
      .onPreferenceChange(PreviewTooltipSizeKey.self) { next in
        if abs(next.width - previewSize.width) > 0.5 || abs(next.height - previewSize.height) > 0.5 {
          previewSize = next
        }
      }
      .shadow(color: CityTheme.shadow, radius: 8, x: 0, y: 4)
      .position(x: clampedX, y: clampedY)
  }
}

private struct PreviewTooltipSizeKey: PreferenceKey {
  static var defaultValue: CGSize = .zero
  static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
    let next = nextValue()
    if next != .zero { value = next }
  }
}

// MARK: Shared Tool Option Button

struct ToolOptionButton: View {
  let city: City
  let toolId: Int
  let isActive: Bool
  let action: () -> Void

  var body: some View {
    let def = (toolId >= 0 && toolId < TOOLS.count) ? TOOLS[toolId] : TOOLS[0]
    let locked = city.peak < def.unlock
    let title = ToolPalette.displayTitle(for: toolId)
    let symbol = ToolPalette.symbolName(for: toolId, locked: locked)

    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: symbol)
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(
            isActive ? CityTheme.navy : (locked ? CityTheme.pale : CityTheme.gold)
          )
        VStack(alignment: .leading, spacing: 1) {
          Text(title)
            .font(CityTheme.caption)
            .foregroundStyle(isActive ? CityTheme.navy : (locked ? CityTheme.pale : .white))
            .lineLimit(1)
          Text(locked ? "At \(fmt(def.unlock)) people" : cash(def.cost))
            .font(CityTheme.micro)
            .foregroundStyle(isActive ? CityTheme.navy.opacity(0.8) : CityTheme.pale)
            .monospacedDigit()
            .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
      }
      .padding(.horizontal, 11)
      .padding(.vertical, 6)
      .frame(minHeight: 48)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(isActive ? CityTheme.gold : CityTheme.navyCard)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(isActive ? CityTheme.gold : CityTheme.stroke, lineWidth: 1)
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      "\(title), \(locked ? "locked until \(fmt(def.unlock)) residents" : cash(def.cost))"
    )
    .accessibilityHint(def.description)
    .accessibilityAddTraits(isActive ? .isSelected : [])
  }
}

// MARK: File-Local Vector Glyphs

private enum StatBadgeKind {
  case funds
  case population
  case happiness
}

private struct StatBadgeView: View {
  let kind: StatBadgeKind

  var body: some View {
    Canvas { context, size in
      let s = min(size.width, size.height) / 40.0
      var ctx = context
      ctx.scaleBy(x: s, y: s)

      switch kind {
      case .funds:
        ctx.fill(
          Path(ellipseIn: CGRect(x: 4, y: 5, width: 32, height: 32)),
          with: .color(Color(hex: 0xd48123))
        )
        ctx.fill(
          Path(ellipseIn: CGRect(x: 4, y: 3, width: 32, height: 32)),
          with: .color(Color(hex: 0xffce4a))
        )
        let inner = Path(ellipseIn: CGRect(x: 7.6, y: 6.6, width: 24.8, height: 24.8))
        ctx.fill(inner, with: .color(Color(hex: 0xffb833)))
        ctx.stroke(inner, with: .color(Color(hex: 0xffeb8d)), lineWidth: 2.2)
        var dollar = Path()
        dollar.move(to: CGPoint(x: 24.4, y: 14.2))
        dollar.addCurve(
          to: CGPoint(x: 15, y: 16),
          control1: CGPoint(x: 22, y: 11),
          control2: CGPoint(x: 15, y: 12)
        )
        dollar.addCurve(
          to: CGPoint(x: 25, y: 22.5),
          control1: CGPoint(x: 15, y: 20),
          control2: CGPoint(x: 25, y: 18)
        )
        dollar.addCurve(
          to: CGPoint(x: 15, y: 24),
          control1: CGPoint(x: 25, y: 26.4),
          control2: CGPoint(x: 18, y: 27.5)
        )
        dollar.move(to: CGPoint(x: 20, y: 10.5))
        dollar.addLine(to: CGPoint(x: 20, y: 27.5))
        ctx.stroke(
          dollar,
          with: .color(Color(hex: 0xa66119)),
          style: StrokeStyle(lineWidth: 2.9, lineCap: .round)
        )

      case .population:
        let back = Color(hex: 0x438cd4)
        ctx.fill(Path(ellipseIn: CGRect(x: 3, y: 11, width: 10, height: 10)), with: .color(back))
        ctx.fill(Path(ellipseIn: CGRect(x: 27, y: 11, width: 10, height: 10)), with: .color(back))
        ctx.fill(
          Path(roundedRect: CGRect(x: 0, y: 22, width: 40, height: 10), cornerRadius: 5),
          with: .color(back)
        )
        ctx.fill(
          Path(ellipseIn: CGRect(x: 12.5, y: 5, width: 15, height: 15)),
          with: .color(Color(hex: 0x8ad7ff))
        )
        var body = Path()
        body.move(to: CGPoint(x: 7, y: 32))
        body.addCurve(
          to: CGPoint(x: 33, y: 32),
          control1: CGPoint(x: 7, y: 17),
          control2: CGPoint(x: 33, y: 17)
        )
        body.addQuadCurve(to: CGPoint(x: 29, y: 35), control: CGPoint(x: 33, y: 35))
        body.addLine(to: CGPoint(x: 11, y: 35))
        body.addQuadCurve(to: CGPoint(x: 7, y: 32), control: CGPoint(x: 7, y: 35))
        ctx.fill(body, with: .color(Color(hex: 0x66c6fd)))
        ctx.stroke(body, with: .color(Color(hex: 0x203049)), lineWidth: 1.8)

      case .happiness:
        ctx.fill(
          Path(ellipseIn: CGRect(x: 4, y: 5, width: 32, height: 32)),
          with: .color(Color(hex: 0x31986a))
        )
        ctx.fill(
          Path(ellipseIn: CGRect(x: 4, y: 3, width: 32, height: 32)),
          with: .color(Color(hex: 0x63e6a9))
        )
        var face = Path()
        face.move(to: CGPoint(x: 14, y: 14))
        face.addLine(to: CGPoint(x: 14, y: 17))
        face.move(to: CGPoint(x: 26, y: 14))
        face.addLine(to: CGPoint(x: 26, y: 17))
        face.move(to: CGPoint(x: 13.5, y: 23))
        face.addQuadCurve(to: CGPoint(x: 26.5, y: 23), control: CGPoint(x: 20, y: 31.5))
        ctx.stroke(
          face,
          with: .color(Color(hex: 0x16543b)),
          style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
        )
      }
    }
    .accessibilityHidden(true)
  }
}

private struct SpeedChevronGlyph: View {
  let count: Int

  var body: some View {
    GeometryReader { geo in
      let totalW = CGFloat(count * 10 + 1)
      let sx = geo.size.width / totalW
      let sy = geo.size.height / 16.0
      Path { p in
        for k in 0..<count {
          let ox = CGFloat(k * 10)
          p.move(to: CGPoint(x: ox * sx, y: 1.5 * sy))
          p.addLine(to: CGPoint(x: (ox + 9.5) * sx, y: 8 * sy))
          p.addLine(to: CGPoint(x: ox * sx, y: 14.5 * sy))
          p.closeSubpath()
        }
      }
      .fill(.foreground)
    }
    .accessibilityHidden(true)
  }
}

#if DEBUG && ZONEBOROUGH_DEV
private struct NovaCursorView: View {
  var body: some View {
    HStack(alignment: .bottom, spacing: 2) {
      Canvas { context, size in
        let sx = size.width / 22.0
        let sy = size.height / 25.0
        var ctx = context
        ctx.scaleBy(x: sx, y: sy)
        var p = Path()
        p.move(to: CGPoint(x: 2, y: 2))
        p.addLine(to: CGPoint(x: 20, y: 14))
        p.addLine(to: CGPoint(x: 12, y: 15))
        p.addLine(to: CGPoint(x: 8, y: 23))
        p.closeSubpath()
        ctx.fill(p, with: .color(Color(hex: 0x62e4ff)))
        ctx.stroke(
          p,
          with: .color(Color(hex: 0x122642)),
          style: StrokeStyle(lineWidth: 2, lineJoin: .round)
        )
      }
      .frame(width: 22, height: 25)

      Text("Nova")
        .font(CityTheme.micro)
        .foregroundStyle(Color(hex: 0x122642))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color(hex: 0x62e4ff)))
    }
  }
}
#endif
