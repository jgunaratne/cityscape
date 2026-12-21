import Foundation
import SwiftUI

// MARK: HUD View

/// Native SwiftUI port of `src/ui/hud.ts`, tailored for iPadOS landscape,
/// portrait, and Split View with safe-area-aware insets and 44pt+ touch targets.
struct HUDView: View {
  @ObservedObject var controller: GameController
  @ObservedObject var settings: AppSettings
  @ObservedObject var room: MultiplayerClient
  @ObservedObject var away: AwayModeClient
  @ObservedObject var music: Soundtrack

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let isCompact = size.width < 820
      let isNarrow = size.width < 600
      let pad: CGFloat = isCompact ? 10 : 16
      let _ = controller.cityVersion

      ZStack {
        // Primary chrome anchored to safe-area edges.
        VStack(spacing: isCompact ? 8 : 10) {
          topHeader(isCompact: isCompact, isNarrow: isNarrow)

          HStack(alignment: .top, spacing: 10) {
            leftColumn(isCompact: isCompact)
            Spacer(minLength: 0)
            rightColumn(isCompact: isCompact, isNarrow: isNarrow)
          }

          Spacer(minLength: 0)

          if controller.cutaway {
            undergroundLegend
          }

          if let activeTool = controller.tool, !controller.handActive {
            brushBar(activeTool: activeTool, maxWidth: max(280, size.width - pad * 2))
              .transition(.move(edge: .bottom).combined(with: .opacity))
          }

          bottomRow(size: size, isCompact: isCompact, isNarrow: isNarrow)
        }
        .padding(.horizontal, pad)
        .padding(.vertical, isCompact ? 8 : 12)

        // Expanded minimap overlay so it never pushes the dock off-screen.
        if controller.isMinimapExpanded {
          expandedMinimapOverlay(size: size, pad: pad)
        }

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

        // Floating build-preview tooltip converted from full-screen Metal view coordinates.
        if let preview = controller.previewState {
          previewTooltip(preview, containerSize: size, safeInsets: proxy.safeAreaInsets)
            .allowsHitTesting(false)
        }

        // Toast notification pill.
        if let message = controller.toast {
          VStack {
            Text(message)
              .font(CityTheme.font(14, weight: .bold))
              .foregroundStyle(.white)
              .multilineTextAlignment(.center)
              .padding(.horizontal, 18)
              .padding(.vertical, 10)
              .background(
                Capsule(style: .continuous)
                  .fill(CityTheme.navy.opacity(0.96))
              )
              .overlay(
                Capsule(style: .continuous)
                  .strokeBorder(CityTheme.stroke, lineWidth: 1)
              )
              .shadow(color: CityTheme.shadow, radius: 12, x: 0, y: 6)
              .padding(.top, isCompact ? 116 : 78)
              .padding(.horizontal, 24)
            Spacer()
          }
          .allowsHitTesting(false)
          .transition(.move(edge: .top).combined(with: .opacity))
        }
      }
      .animation(.easeOut(duration: 0.16), value: controller.tool)
      .animation(.easeOut(duration: 0.16), value: controller.handActive)
      .animation(.easeOut(duration: 0.18), value: controller.toast)
    }
  }

  // MARK: Top Header

  @ViewBuilder
  private func topHeader(isCompact: Bool, isNarrow: Bool) -> some View {
    if isCompact {
      VStack(spacing: 8) {
        HStack(spacing: 8) {
          identityPill(compact: true)
          Spacer(minLength: 4)
          timePill(compact: true)
          settingsButton
        }
        HStack(spacing: 8) {
          statsPill(compact: isNarrow)
          Spacer(minLength: 4)
          if !isNarrow {
            modeSwitcher(compact: true)
          }
        }
      }
    } else {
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
            .font(CityTheme.font(compact ? 14 : 16, weight: .heavy))
            .foregroundStyle(.white)
            .lineLimit(1)
          HStack(spacing: 5) {
            Circle()
              .fill(CityTheme.green)
              .frame(width: 6, height: 6)
            Text(cityRank(controller.city.peak))
              .font(CityTheme.font(11, weight: .bold))
              .foregroundStyle(CityTheme.pale)
              .lineLimit(1)
          }
        }

        Image(systemName: "chevron.down")
          .font(.system(size: 12, weight: .bold))
          .foregroundStyle(CityTheme.pale)
      }
      .padding(.horizontal, compact ? 10 : 14)
      .frame(minHeight: 48)
      .citySurface(cornerRadius: 16)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Manage city: \(controller.city.name), \(cityRank(controller.city.peak))")
  }

  private func statsPill(compact: Bool) -> some View {
    let s = controller.city.stats
    return HStack(spacing: compact ? 8 : 16) {
      statButton(
        kind: .funds,
        value: cash(controller.city.money),
        subtitle: "\(netCash(s.net)) / mo",
        subtitleColor: s.net < 0 ? Color(hex: 0xff937e) : CityTheme.pale,
        compact: compact
      )
      statDivider
      statButton(
        kind: .population,
        value: fmt(s.pop),
        subtitle: "Population",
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
    .padding(.horizontal, compact ? 10 : 16)
    .frame(minHeight: 48)
    .citySurface(cornerRadius: 16)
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
            .font(CityTheme.font(compact ? 13 : 15, weight: .heavy))
            .foregroundStyle(.white)
            .monospacedDigit()
            .lineLimit(1)
          Text(subtitle)
            .font(CityTheme.font(10, weight: .bold))
            .foregroundStyle(subtitleColor)
            .monospacedDigit()
            .lineLimit(1)
        }
      }
      .frame(minHeight: 44)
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
              .font(.system(size: compact ? 14 : 16, weight: .bold))
              .foregroundStyle(lightInfo.color)
            Text(controller.formattedDate)
              .font(CityTheme.font(compact ? 12 : 13, weight: .heavy))
              .foregroundStyle(.white)
              .monospacedDigit()
              .lineLimit(1)
          }
          GeometryReader { geo in
            ZStack(alignment: .leading) {
              Capsule().fill(Color.white.opacity(0.14))
              Capsule()
                .fill(CityTheme.gold)
                .frame(width: max(0, geo.size.width * CGFloat(controller.progress)))
            }
          }
          .frame(height: 3)
        }
        .frame(minWidth: compact ? 78 : 96, minHeight: 44)
        .padding(.horizontal, compact ? 6 : 8)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(
        "\(lightInfo.name), \(controller.formattedDate). Switch to \(lightInfo.next)."
      )

      HStack(spacing: 2) {
        ForEach(0..<4, id: \.self) { idx in
          speedButton(idx, compact: compact)
        }
      }
    }
    .padding(.horizontal, 6)
    .frame(minHeight: 48)
    .citySurface(cornerRadius: 16)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Simulation controls")
  }

  private func speedButton(_ idx: Int, compact: Bool) -> some View {
    let isSelected = controller.speed == idx
    let labels = ["Pause", "Play", "Fast speed", "Very fast speed"]
    return Button {
      controller.setSpeed(idx)
    } label: {
      Group {
        switch idx {
        case 0:
          Image(systemName: "pause.fill")
            .font(.system(size: 13, weight: .bold))
        case 1:
          Image(systemName: "play.fill")
            .font(.system(size: 13, weight: .bold))
        case 2:
          SpeedChevronGlyph(count: 2)
            .frame(width: 18, height: 13)
        default:
          SpeedChevronGlyph(count: 3)
            .frame(width: 22, height: 13)
        }
      }
      .foregroundStyle(isSelected ? CityTheme.navy : .white)
      .frame(width: compact ? 36 : 40, height: 38)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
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
        .font(.system(size: 18, weight: .bold))
        .foregroundStyle(controller.panel == .settings ? CityTheme.gold : .white)
        .frame(width: 48, height: 48)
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
            || controller.panel == .funding
            || controller.panel == .trends
        ) {
          controller.togglePanel(.budget)
        }
        railButton(
          symbol: "square.3.layers.3d",
          label: "Map layers",
          isSelected: controller.panel == .layers || !controller.layer.isEmpty
        ) {
          controller.togglePanel(.layers)
        }
        railButton(
          symbol: "trophy",
          label: "City milestones",
          isSelected: controller.panel == .milestones
        ) {
          controller.togglePanel(.milestones)
        }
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
              .font(CityTheme.font(10, weight: .black))
              .foregroundStyle(CityTheme.navy)
              .padding(.horizontal, 5)
              .frame(minWidth: 18, minHeight: 18)
              .background(Capsule().fill(CityTheme.green))
              .offset(x: -2, y: 2)
              .allowsHitTesting(false)
          }
        }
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

      growButton(compact: isCompact)

      if away.status != nil {
        novaBadge
      }
    }
  }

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
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(accent)
        if !compact || shortage {
          Text(title)
            .font(CityTheme.font(13, weight: .heavy))
            .foregroundStyle(.white)
            .lineLimit(1)
        }
      }
      .padding(.horizontal, compact && !shortage ? 0 : 12)
      .frame(minWidth: 48, minHeight: 44)
      .citySurface(cornerRadius: 14)
      .overlay(
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .strokeBorder(
            shortage ? CityTheme.coral.opacity(0.85) : (away.active ? CityTheme.cyan.opacity(0.6) : Color.clear),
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
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(isPaused ? CityTheme.warning : CityTheme.cyan)
          Text("Nova")
            .font(CityTheme.font(12, weight: .heavy))
            .foregroundStyle(.white)
        }
        if !activity.isEmpty {
          Text(activity)
            .font(CityTheme.font(11, weight: .bold))
            .foregroundStyle(isPaused ? CityTheme.warning : CityTheme.pale)
            .lineLimit(1)
        } else if let timerText = timerText {
          Text(timerText)
            .font(CityTheme.font(11, weight: .bold))
            .foregroundStyle(CityTheme.cyan)
            .monospacedDigit()
            .lineLimit(1)
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(minHeight: 44, alignment: .leading)
      .citySurface(cornerRadius: 14)
      .overlay(
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .strokeBorder(
            isPaused ? CityTheme.warning.opacity(0.65) : CityTheme.cyan.opacity(0.45),
            lineWidth: 1
          )
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Nova, AI Autopilot. \(activity.isEmpty ? (timerText ?? "") : activity)")
  }

  // MARK: Right Camera Rail & Mode Switcher

  private func rightColumn(isCompact: Bool, isNarrow: Bool) -> some View {
    VStack(alignment: .trailing, spacing: 8) {
      HStack(spacing: 8) {
        musicButton
        if !isCompact {
          modeSwitcher(compact: false)
        }
      }

      if isNarrow {
        modeSwitcher(compact: true)
      }

      VStack(spacing: 4) {
        railButton(
          symbol: "hand.raised.fill",
          label: "Pan map",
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
        if controller.viewMode == .threeD && settings.showOrbitButton {
          railButton(
            symbol: "rotate.3d",
            label: "1-finger 3D orbit",
            isSelected: controller.orbitMode
          ) {
            controller.toggleOrbit()
          }
        }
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
        .font(.system(size: 16, weight: .bold))
        .foregroundStyle(playing ? CityTheme.gold : .white)
        .frame(width: 44, height: 44)
        .citySurface(cornerRadius: 14)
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
    return HStack(spacing: 2) {
      ForEach(modes, id: \.0) { mode, symbol, label in
        let isSelected = controller.viewMode == mode
        Button {
          controller.setMode(mode)
        } label: {
          HStack(spacing: 4) {
            Image(systemName: symbol)
              .font(.system(size: 12, weight: .bold))
            Text(label)
              .font(CityTheme.font(12, weight: .heavy))
          }
          .foregroundStyle(isSelected ? CityTheme.navy : .white)
          .padding(.horizontal, compact ? 8 : 10)
          .frame(minHeight: 36)
          .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
              .fill(isSelected ? CityTheme.gold : Color.clear)
          )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mode == .iso ? "Isometric" : label) view")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(4)
    .citySurface(cornerRadius: 14)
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
        .font(.system(size: 17, weight: .bold))
        .foregroundStyle(isSelected ? CityTheme.navy : .white)
        .frame(width: 44, height: 44)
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

  private var undergroundLegend: some View {
    HStack(spacing: 10) {
      Text("Underground")
        .font(CityTheme.font(13, weight: .heavy))
        .foregroundStyle(.white)
      Text("Violet: subway · Cyan: rail · Coral: elevated · Gold: portal")
        .font(CityTheme.caption)
        .foregroundStyle(CityTheme.pale)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
      Button {
        controller.setCutaway(false)
      } label: {
        Text("Surface ↑")
          .font(CityTheme.font(12, weight: .heavy))
          .foregroundStyle(CityTheme.navy)
          .padding(.horizontal, 12)
          .frame(minHeight: 34)
          .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
              .fill(CityTheme.gold)
          )
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .citySurface(cornerRadius: 14)
  }

  // MARK: Active Tool Brush Bar

  private func brushBar(activeTool: Int, maxWidth: CGFloat) -> some View {
    let group = ToolPalette.group(for: activeTool)
    let options = ToolPalette.options(for: activeTool)
    let def = (activeTool >= 0 && activeTool < TOOLS.count) ? TOOLS[activeTool] : TOOLS[0]
    let sizes = Sites.sizesFor(activeTool)
    let showSizes = sizes.count > 1 || controller.isSingleSite
    let showBridge = BridgeStyles.isBridgeTool(activeTool)

    return VStack(alignment: .leading, spacing: 8) {
      if group == 8 {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(ToolPalette.shelves, id: \.name) { shelf in
              let isSelected = shelf.tools.contains(activeTool)
              Button {
                if let first = shelf.tools.first {
                  controller.select(first)
                }
              } label: {
                Text(shelf.name)
                  .font(CityTheme.font(12, weight: .heavy))
                  .foregroundStyle(isSelected ? CityTheme.navy : CityTheme.pale)
                  .padding(.horizontal, 12)
                  .frame(minHeight: 32)
                  .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                      .fill(isSelected ? CityTheme.gold : CityTheme.navyCard)
                  )
              }
              .buttonStyle(.plain)
              .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
          }
        }
      }

      HStack(spacing: 8) {
        if let options = options {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
              ForEach(options, id: \.self) { k in
                ToolOptionButton(
                  city: controller.city,
                  toolId: k,
                  isActive: activeTool == k
                ) {
                  controller.select(k)
                }
              }
            }
          }
        } else {
          VStack(alignment: .leading, spacing: 1) {
            Text("\(def.name) · \(cash(def.cost)) / tile")
              .font(CityTheme.font(13, weight: .heavy))
              .foregroundStyle(.white)
            Text(
              activeTool == 1
                ? "Drag to draw · Bridges $25"
                : (activeTool == 0 ? "Drag to clear lots" : "Drag to plant parks")
            )
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
          }
          .padding(.horizontal, 6)
        }

        if showSizes {
          sizePicker(sizes: sizes)
        } else if controller.canBend {
          curveControls
        }

        Button {
          controller.undo()
        } label: {
          Image(systemName: "arrow.uturn.backward")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(CityTheme.rowFill)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Undo last build")

        Button {
          controller.select(nil)
        } label: {
          Image(systemName: "xmark")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(
              RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(CityTheme.rowFill)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Finish building")
      }

      if showBridge || options != nil {
        HStack(spacing: 10) {
          if showBridge {
            BridgePickerButton(style: controller.bridgeStyle) {
              controller.hidePreview()
              controller.togglePanel(.bridgeStyles)
            }
          }
          Text(controller.activeToolHint)
            .font(CityTheme.micro)
            .foregroundStyle(CityTheme.pale)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .padding(10)
    .frame(maxWidth: min(maxWidth, 1080))
    .citySurface(cornerRadius: 16)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Active tool")
  }

  private func sizePicker(sizes: [Int]) -> some View {
    HStack(spacing: 4) {
      ForEach(sizes, id: \.self) { sz in
        let isSelected = controller.siteSize == sz
        Button {
          controller.setSiteSize(sz)
        } label: {
          Text("\(sz)×\(sz)")
            .font(CityTheme.font(12, weight: .heavy))
            .foregroundStyle(isSelected ? CityTheme.navy : .white)
            .padding(.horizontal, 9)
            .frame(minHeight: 38)
            .background(
              RoundedRectangle(cornerRadius: 9, style: .continuous)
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
    HStack(spacing: 3) {
      Button {
        controller.setBend(0)
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "arrow.turn.down.right")
            .font(.system(size: 12, weight: .bold))
          Text("Grid")
            .font(CityTheme.font(11, weight: .heavy))
        }
        .foregroundStyle(controller.bend == 0 ? CityTheme.navy : .white)
        .padding(.horizontal, 8)
        .frame(minHeight: 38)
        .background(
          RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(controller.bend == 0 ? CityTheme.gold : CityTheme.navyCard)
        )
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Straight grid runs")

      Button {
        controller.setBend(controller.bend == 0 ? 1 : controller.bend)
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
            .font(.system(size: 12, weight: .bold))
          Text("Curve")
            .font(CityTheme.font(11, weight: .heavy))
        }
        .foregroundStyle(controller.bend != 0 ? CityTheme.navy : .white)
        .padding(.horizontal, 8)
        .frame(minHeight: 38)
        .background(
          RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(controller.bend != 0 ? CityTheme.gold : CityTheme.navyCard)
        )
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Curved route")

      Button {
        controller.setBend(-controller.bend)
      } label: {
        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(.white)
          .frame(width: 36, height: 38)
          .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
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
    if isCompact {
      VStack(spacing: 8) {
        HStack(alignment: .bottom, spacing: 8) {
          if !controller.isMinimapExpanded {
            MinimapView(
              city: controller.city,
              revision: controller.city.revision,
              camera: controller.minimapCamera,
              isExpanded: $controller.isMinimapExpanded,
              showRegionsButton: !isNarrow,
              onMove: { x, z in controller.moveCamera(x: x, z: z) },
              onOpenRegions: { controller.togglePanel(.regions) }
            )
            .frame(width: isNarrow ? 112 : 148, height: isNarrow ? 82 : 104)
          }
          Spacer(minLength: 4)
          demandPill(compact: true)
        }
        constructionDock(compact: true)
      }
    } else {
      HStack(alignment: .bottom, spacing: 12) {
        if !controller.isMinimapExpanded {
          MinimapView(
            city: controller.city,
            revision: controller.city.revision,
            camera: controller.minimapCamera,
            isExpanded: $controller.isMinimapExpanded,
            showRegionsButton: true,
            onMove: { x, z in controller.moveCamera(x: x, z: z) },
            onOpenRegions: { controller.togglePanel(.regions) }
          )
          .frame(width: size.width >= 1100 ? 186 : 156, height: size.width >= 1100 ? 132 : 112)
        } else {
          Spacer().frame(width: 156)
        }

        Spacer(minLength: 4)
        constructionDock(compact: false)
        Spacer(minLength: 4)
        demandPill(compact: false)
      }
    }
  }

  private func expandedMinimapOverlay(size: CGSize, pad: CGFloat) -> some View {
    let side = min(size.width - pad * 2, size.height - 160, 440)
    return VStack {
      Spacer()
      HStack {
        MinimapView(
          city: controller.city,
          revision: controller.city.revision,
          camera: controller.minimapCamera,
          isExpanded: $controller.isMinimapExpanded,
          showRegionsButton: true,
          onMove: { x, z in controller.moveCamera(x: x, z: z) },
          onOpenRegions: {
            controller.isMinimapExpanded = false
            controller.togglePanel(.regions)
          }
        )
        .frame(width: max(220, side), height: max(220, side))
        Spacer()
      }
    }
    .padding(.horizontal, pad)
    .padding(.bottom, pad)
  }

  private func constructionDock(compact: Bool) -> some View {
    let items = HStack(spacing: compact ? 4 : 6) {
      ForEach(Array(CityTheme.dockGroups.enumerated()), id: \.element) { idx, groupId in
        let isSelected = controller.activeGroup == groupId
        let label = CityTheme.dockLabels[groupId] ?? ""
        let shortcut = (idx + 1) % 10
        Button {
          controller.selectGroup(groupId)
        } label: {
          VStack(spacing: 3) {
            CityArtView(group: groupId)
              .frame(width: compact ? 34 : 42, height: compact ? 34 : 42)
            Text(label)
              .font(CityTheme.font(compact ? 10 : 11, weight: .bold))
              .foregroundStyle(isSelected ? CityTheme.navy : .white)
              .lineLimit(1)
          }
          .frame(minWidth: compact ? 58 : 66, minHeight: compact ? 58 : 66)
          .padding(.horizontal, 4)
          .padding(.vertical, 4)
          .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
              .fill(isSelected ? CityTheme.gold : Color.clear)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), shortcut \(shortcut)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(6)

    return ViewThatFits(in: .horizontal) {
      items
      ScrollView(.horizontal, showsIndicators: false) {
        items
      }
    }
    .citySurface(cornerRadius: CityTheme.radius)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Construction")
  }

  private func demandPill(compact: Bool) -> some View {
    let demand = controller.city.stats.demand
    let r = Int((demand.count > 0 ? demand[0] : 0).rounded())
    let c = Int((demand.count > 1 ? demand[1] : 0).rounded())
    let i = Int((demand.count > 2 ? demand[2] : 0).rounded())
    let rows: [(String, Int, Color)] = [
      ("R", r, Color(hex: 0x4ee88e)),
      ("C", c, Color(hex: 0x4cb2ff)),
      ("I", i, Color(hex: 0xffc64a)),
    ]

    return Button {
      controller.togglePanel(.demandInfo)
    } label: {
      VStack(alignment: .leading, spacing: 5) {
        Text("Zone demand")
          .font(CityTheme.font(11, weight: .heavy))
          .foregroundStyle(.white)
          .lineLimit(1)
        ForEach(rows, id: \.0) { letter, value, color in
          HStack(spacing: 6) {
            Text(letter)
              .font(CityTheme.font(11, weight: .black))
              .foregroundStyle(color)
              .frame(width: 12, alignment: .leading)
            GeometryReader { geo in
              ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                  .fill(color)
                  .frame(width: geo.size.width * CGFloat(clamp(value, 0, 100)) / 100.0)
              }
            }
            .frame(width: compact ? 54 : 74, height: 7)
          }
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .frame(minHeight: 48)
      .citySurface(cornerRadius: 16)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Zone demand: residential \(r)%, commercial \(c)%, industrial \(i)%")
  }

  // MARK: Floating Build Preview Tooltip

  private func previewTooltip(
    _ preview: BuildPreviewState,
    containerSize: CGSize,
    safeInsets: EdgeInsets
  ) -> some View {
    let lift = preview.isTouch && settings.liftTouchPreview
    let localX = preview.screenPoint.x - safeInsets.leading
    let localY = preview.screenPoint.y - safeInsets.top
    let rawX = localX + (lift ? 0 : 19)
    let rawY = localY + (lift ? -64 : 28)
    let clampedX = clamp(rawX, CGFloat(110), max(CGFloat(110), containerSize.width - 110))
    let clampedY = clamp(rawY, CGFloat(28), max(CGFloat(28), containerSize.height - 28))

    return Text(preview.text)
      .font(CityTheme.font(13, weight: .heavy))
      .foregroundStyle(preview.isError ? Color(hex: 0xffb3a7) : .white)
      .lineLimit(2)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .background(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .fill(
            preview.isError
              ? Color(hex: 0x3b1518, opacity: 0.96)
              : CityTheme.navy.opacity(0.95)
          )
      )
      .overlay(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .strokeBorder(
            preview.isError ? CityTheme.coral : CityTheme.stroke,
            lineWidth: 1
          )
      )
      .shadow(color: CityTheme.shadow, radius: 8, x: 0, y: 4)
      .position(x: clampedX, y: clampedY)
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
      HStack(spacing: 7) {
        Image(systemName: symbol)
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(
            isActive ? CityTheme.navy : (locked ? CityTheme.pale.opacity(0.6) : CityTheme.gold)
          )
        VStack(alignment: .leading, spacing: 0) {
          Text(title)
            .font(CityTheme.font(12, weight: .heavy))
            .foregroundStyle(isActive ? CityTheme.navy : .white)
            .lineLimit(1)
          Text(locked ? "\(fmt(def.unlock)) people" : cash(def.cost))
            .font(CityTheme.font(10, weight: .bold))
            .foregroundStyle(isActive ? CityTheme.navy.opacity(0.8) : CityTheme.pale)
            .lineLimit(1)
        }
      }
      .padding(.horizontal, 9)
      .frame(minHeight: 42)
      .background(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .fill(isActive ? CityTheme.gold : CityTheme.navyCard)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .strokeBorder(isActive ? CityTheme.gold : CityTheme.stroke, lineWidth: 1)
      )
      .opacity(locked ? 0.65 : 1.0)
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
        ctx.fill(Path(ellipseIn: CGRect(x: 4, y: 5, width: 32, height: 32)), with: .color(Color(hex: 0xd48123)))
        ctx.fill(Path(ellipseIn: CGRect(x: 4, y: 3, width: 32, height: 32)), with: .color(Color(hex: 0xffce4a)))
        let inner = Path(ellipseIn: CGRect(x: 7.6, y: 6.6, width: 24.8, height: 24.8))
        ctx.fill(inner, with: .color(Color(hex: 0xffb833)))
        ctx.stroke(inner, with: .color(Color(hex: 0xffeb8d)), lineWidth: 2.2)
        var dollar = Path()
        dollar.move(to: CGPoint(x: 24.4, y: 14.2))
        dollar.addCurve(to: CGPoint(x: 15, y: 16), control1: CGPoint(x: 22, y: 11), control2: CGPoint(x: 15, y: 12))
        dollar.addCurve(to: CGPoint(x: 25, y: 22.5), control1: CGPoint(x: 15, y: 20), control2: CGPoint(x: 25, y: 18))
        dollar.addCurve(to: CGPoint(x: 15, y: 24), control1: CGPoint(x: 25, y: 26.4), control2: CGPoint(x: 18, y: 27.5))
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
        ctx.fill(Path(roundedRect: CGRect(x: 0, y: 22, width: 40, height: 10), cornerRadius: 5), with: .color(back))
        ctx.fill(Path(ellipseIn: CGRect(x: 12.5, y: 5, width: 15, height: 15)), with: .color(Color(hex: 0x8ad7ff)))
        var body = Path()
        body.move(to: CGPoint(x: 7, y: 32))
        body.addCurve(to: CGPoint(x: 33, y: 32), control1: CGPoint(x: 7, y: 17), control2: CGPoint(x: 33, y: 17))
        body.addQuadCurve(to: CGPoint(x: 29, y: 35), control: CGPoint(x: 33, y: 35))
        body.addLine(to: CGPoint(x: 11, y: 35))
        body.addQuadCurve(to: CGPoint(x: 7, y: 32), control: CGPoint(x: 7, y: 35))
        ctx.fill(body, with: .color(Color(hex: 0x66c6fd)))
        ctx.stroke(body, with: .color(Color(hex: 0x203049)), lineWidth: 1.8)

      case .happiness:
        ctx.fill(Path(ellipseIn: CGRect(x: 4, y: 5, width: 32, height: 32)), with: .color(Color(hex: 0x31986a)))
        ctx.fill(Path(ellipseIn: CGRect(x: 4, y: 3, width: 32, height: 32)), with: .color(Color(hex: 0x63e6a9)))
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
        .font(CityTheme.font(11, weight: .black))
        .foregroundStyle(Color(hex: 0x122642))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color(hex: 0x62e4ff)))
    }
  }
}
