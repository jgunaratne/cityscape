import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
  @ObservedObject var settings: AppSettings
  @ObservedObject var saveStore: SaveStore
  @ObservedObject var controller: GameController
  @Environment(\.scenePhase) private var scenePhase
  @FocusState private var isRootFocused: Bool
  @State private var conservingPower = ContentView.shouldConservePower
  @State private var welcomeHandled = false
  @State private var isTutorialActive = false
  @State private var isTutorialCollapsed = false
  @State private var tutorialState = ZoneboroughTutorialState()

  private var isShowingWelcome: Bool {
    get { controller.isShowingWelcome }
    nonmutating set { controller.isShowingWelcome = newValue }
  }

  private var isWelcomeVisible: Bool {
    isShowingWelcome && !controller.isShowingIPadSettings
      && !controller.isRoomActive && !controller.away.locked
  }

  private static var shouldConservePower: Bool {
    let system = ProcessInfo.processInfo
    let thermal = system.thermalState
    return system.isLowPowerModeEnabled || thermal == .serious || thermal == .critical
  }

  private var frameRate: Int {
    // The renderer skips frames when nothing changes, so a paused city can stay at 60
    // and still pan smoothly.
    let slow = conservingPower || controller.isSimulationModalOpen || controller.cutaway
    return slow ? 30 : 60
  }

  var body: some View {
    ZStack {
      CityTheme.navy.ignoresSafeArea()

      if let renderer = controller.renderer {
        Group {
          MetalCityView(
            renderer: renderer,
            inputDelegate: controller,
            orbitMode: controller.orbitMode && controller.viewMode == .threeD,
            isPaused: !controller.isAppActive,
            preferredFramesPerSecond: frameRate,
            conservingPower: conservingPower
          )
          .ignoresSafeArea()

          if controller.cutaway {
            UndergroundCanvasView(
              city: controller.city,
              camera: controller.undergroundCamera,
              time: controller.undergroundTime,
              selection: controller.undergroundSelection,
              tool: controller.handActive ? nil : controller.tool,
              trains: controller.undergroundTrains,
              routes: controller.undergroundRoutes,
              visible: true,
              renderer: controller.undergroundRenderer
            )
            .ignoresSafeArea()
          }

          HUDView(
            controller: controller,
            settings: settings,
            room: controller.room,
            away: controller.away,
            music: controller.music,
            guiding: isTutorialActive && !isWelcomeVisible && !controller.isMinimapExpanded
              && !controller.isShowingIPadSettings && !controller.isRoomActive && !controller.away.locked
              && controller.panel == nil
          ) {
            ZoneboroughTutorialOverlay(
              controller: controller,
              state: tutorialState,
              isCollapsed: $isTutorialCollapsed,
              onSkipStep: {
                withAnimation(controller.reducedMotion ? nil : .easeOut(duration: 0.18)) {
                  tutorialState.advanceStep(city: controller.city)
                }
              },
              onClose: {
                withAnimation(controller.reducedMotion ? nil : .easeOut(duration: 0.18)) {
                  isTutorialActive = false
                }
              }
            )
          }

          PanelsView(
            controller: controller,
            settings: settings,
            room: controller.room,
            away: controller.away,
            growth: controller.growth,
            music: controller.music
          )

        }
        .accessibilityHidden(isWelcomeVisible)

        if isWelcomeVisible {
          ZoneboroughWelcomeOverlay(
            reducedMotion: controller.reducedMotion,
            onGuidedStart: startGuidedTour,
            onBlankCity: startBlankCity,
            onSkip: skipWelcome
          )
        }

        #if DEBUG && ZONEBOROUGH_DEV
        AutopilotHandoffModal(away: controller.away) {
          controller.isShowingIPadSettings = true
        }
        #endif
      } else {
        errorOverlay(
          message: controller.rendererError
            ?? "This device can’t run the game’s 3D graphics."
        )
      }
    }
    .focusable()
    .focused($isRootFocused)
    .focusEffectDisabled()
    .onKeyPress(phases: [.down, .repeat, .up]) { press in
      if isWelcomeVisible {
        if press.key == .escape && press.phase == .down {
          skipWelcome()
        }
        return .handled
      }
      return controller.handleKey(press)
    }
    .statusBarHidden(settings.hideStatusBar)
    .persistentSystemOverlays(.hidden)
    .onAppear {
      UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
      controller.startIfNeeded()
      if !ZoneboroughFeatures.advanced && controller.isFirstLaunch && !welcomeHandled
        && !controller.isRoomActive && !controller.away.locked && controller.panel == nil
      {
        isShowingWelcome = true
        UIAccessibility.post(notification: .screenChanged, argument: nil)
      }
      if controller.tutorialRequested {
        launchTutorialFromHelp()
      }
      isRootFocused = true
      // The first query starts keyboard discovery, so Help is accurate later.
      _ = HardwareKeyboard.isConnected
    }
    .onChange(of: controller.tutorialRequested) { _, requested in
      if requested {
        launchTutorialFromHelp()
      }
    }
    .onChange(of: ObjectIdentifier(controller.city)) { _, _ in
      // Never carry progress or a construction target into a replacement city.
      isTutorialActive = false
      isShowingWelcome = false
    }
    .onChange(of: controller.tool) { _, tool in
      if isTutorialActive && tool != nil { isTutorialCollapsed = true }
    }
    .onChange(of: tutorialState.step) { _, step in
      guard isTutorialActive else { return }
      UIAccessibility.post(notification: .announcement, argument: step.title)
    }
    .onChange(of: tutorialState.isCompleted) { _, complete in
      if complete { isTutorialCollapsed = false }
    }
    .onChange(of: controller.cityVersion) { _, _ in
      if isTutorialActive {
        withAnimation(controller.reducedMotion ? nil : .easeOut(duration: 0.18)) {
          tutorialState.evaluate(controller: controller)
        }
      }
    }
    .onChange(of: controller.inspectedTile) { _, _ in
      if isTutorialActive {
        withAnimation(controller.reducedMotion ? nil : .easeOut(duration: 0.18)) {
          tutorialState.evaluate(controller: controller)
        }
      }
    }
    .onChange(of: controller.panel) { _, next in
      if next == nil {
        isRootFocused = true
      }
      if isTutorialActive {
        withAnimation(controller.reducedMotion ? nil : .easeOut(duration: 0.18)) {
          tutorialState.evaluate(controller: controller)
        }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
      conservingPower = Self.shouldConservePower
    }
    .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
      conservingPower = Self.shouldConservePower
    }
    .onChange(of: scenePhase) { _, phase in
      switch phase {
      case .active:
        conservingPower = Self.shouldConservePower
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
      case .background:
        UIApplication.shared.isIdleTimerDisabled = false
      case .inactive:
        break
      @unknown default:
        break
      }
      controller.handleScenePhase(phase)
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: UIApplication.didReceiveMemoryWarningNotification
      )
    ) { _ in
      controller.handleMemoryWarning()
    }
    .onChange(of: settings.keepScreenAwake) { _, keepAwake in
      UIApplication.shared.isIdleTimerDisabled = keepAwake && scenePhase == .active
    }
    .onChange(of: settings.ignoreSilentSwitch) { _, ignoreSilent in
      controller.audioSession.configure(ignoreSilentSwitch: ignoreSilent)
    }
    .sheet(isPresented: $controller.isShowingIPadSettings) {
      iPadSettingsView(
        settings: settings,
        saveStore: saveStore,
        controller: controller
      )
    }
    .sheet(
      isPresented: Binding(
        get: { controller.postcardImage != nil },
        set: { if !$0 { controller.postcardImage = nil } }
      )
    ) {
      if let image = controller.postcardImage {
        ShareSheet(items: [image])
          .presentationDetents([.medium, .large])
      }
    }
    .fileExporter(
      isPresented: $controller.isShowingExporter,
      document: controller.exportDocument,
      contentType: .json,
      defaultFilename: controller.exportFilename
    ) { result in
      switch result {
      case .success:
        controller.showToast("Backup saved")
      case .failure(let error):
        controller.alertMessage = error.localizedDescription
      }
    }
    .fileImporter(
      isPresented: $controller.isShowingImporter,
      allowedContentTypes: [.json],
      allowsMultipleSelection: false
    ) { result in
      switch result {
      case .success(let urls):
        guard let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
          if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
          let data = try Data(contentsOf: url)
          controller.previewImport(data)
        } catch {
          controller.alertMessage = error.localizedDescription
        }
      case .failure(let error):
        controller.alertMessage = error.localizedDescription
      }
    }
    .alert(item: $controller.pendingImport) { backup in
      Alert(
        title: Text("Replace \(controller.city.name)?"),
        message: Text("\(backup.name) will replace your current city. We’ll keep a backup you can restore in Settings."),
        primaryButton: .destructive(Text("Replace city")) { controller.applyImportedBackup(backup) },
        secondaryButton: .cancel()
      )
    }
    .alert(
      "Zoneborough",
      isPresented: Binding(
        get: { controller.alertMessage != nil },
        set: { if !$0 { controller.alertMessage = nil } }
      )
    ) {
      Button("OK", role: .cancel) { controller.alertMessage = nil }
    } message: {
      Text(controller.alertMessage ?? "")
    }
  }

  private func startGuidedTour() {
    guard !controller.isRoomActive, !controller.away.locked else { return }
    welcomeHandled = true
    isShowingWelcome = false
    isRootFocused = true
    if controller.panel != nil {
      controller.closePanel()
    }
    controller.centerCamera()
    if controller.speed == 0 {
      controller.setSpeed(1)
    }
    if controller.isFirstLaunch && !controller.saved {
      controller.save(silent: true)
      saveStore.flushNow()
    }
    tutorialState.start(city: controller.city)
    isTutorialCollapsed = false
    isTutorialActive = true
    UIAccessibility.post(notification: .screenChanged, argument: nil)
  }

  private func startBlankCity() {
    guard !controller.isRoomActive, !controller.away.locked else { return }
    welcomeHandled = true
    isShowingWelcome = false
    isTutorialActive = false
    isRootFocused = true
    controller.newCity(starter: false)
    UIAccessibility.post(notification: .screenChanged, argument: nil)
  }

  private func skipWelcome() {
    welcomeHandled = true
    isShowingWelcome = false
    isRootFocused = true
    if controller.isFirstLaunch && !controller.saved {
      controller.save(silent: true)
      saveStore.flushNow()
    }
    controller.showToast("Welcome to Port Azure. Find the tour in How to play.")
    UIAccessibility.post(notification: .screenChanged, argument: nil)
  }

  private func launchTutorialFromHelp() {
    controller.tutorialRequested = false
    welcomeHandled = true
    isShowingWelcome = false
    if controller.panel != nil {
      controller.closePanel()
    }
    if controller.isMinimapExpanded {
      controller.isMinimapExpanded = false
    }
    tutorialState.start(city: controller.city)
    isTutorialCollapsed = false
    isTutorialActive = true
    isRootFocused = true
    UIAccessibility.post(notification: .screenChanged, argument: nil)
  }

  private func errorOverlay(message: String) -> some View {
    ZStack {
      CityTheme.navy.ignoresSafeArea()
      VStack(spacing: 16) {
        Image(systemName: "exclamationmark.triangle.fill")
          .font(.system(size: 44))
          .foregroundStyle(CityTheme.gold)
        Text("Zoneborough can’t start")
          .font(.title2.weight(.bold))
          .foregroundStyle(.white)
        Text(message)
          .font(.body)
          .multilineTextAlignment(.center)
          .foregroundStyle(CityTheme.pale)
          .frame(maxWidth: 480)
        Button("Settings and backups") {
          controller.isShowingIPadSettings = true
        }
        .buttonStyle(.borderedProminent)
        .tint(CityTheme.gold)
        .foregroundStyle(CityTheme.navy)
        .padding(.top, 4)
      }
      .padding(32)
    }
  }
}

// Use natural card height when possible; keep every action reachable in short windows.
private struct FittingCardContent<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    ViewThatFits(in: .vertical) {
      content().fixedSize(horizontal: false, vertical: true)
      ScrollView { content() }.scrollBounceBehavior(.basedOnSize)
    }
  }
}

// MARK: First-Run Welcome Overlay

private struct ZoneboroughWelcomeOverlay: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  let reducedMotion: Bool
  let onGuidedStart: () -> Void
  let onBlankCity: () -> Void
  let onSkip: () -> Void

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let isLandscapeCompact = size.width >= 520 && size.height < 520 && !typeSize.isAccessibilitySize
      let isCompactPhone = size.width < 390 || size.height < 640
      let cardWidth = isLandscapeCompact
        ? min(max(0, size.width - 32), 640)
        : min(max(0, size.width - 32), 420)
      let cardMaxHeight = max(0, size.height - (isLandscapeCompact ? 16 : 32))
      let iconSize: CGFloat = isLandscapeCompact ? 72 : (isCompactPhone ? 76 : 92)
      let cardPadding: CGFloat = isCompactPhone ? 16 : 24

      ZStack {
        Color.black.opacity(0.58)
          .ignoresSafeArea()
          .contentShape(Rectangle())
          .accessibilityHidden(true)

        FittingCardContent {
          Group {
            if isLandscapeCompact {
              HStack(alignment: .center, spacing: 18) {
                welcomeHeader(
                  iconSize: iconSize,
                  isCompact: true,
                  alignment: .leading,
                  textAlignment: .leading
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                welcomeActions(isCompact: true)
                  .frame(maxWidth: .infinity)
              }
            } else {
              VStack(spacing: isCompactPhone ? 14 : 18) {
                welcomeHeader(
                  iconSize: iconSize,
                  isCompact: isCompactPhone,
                  alignment: .center,
                  textAlignment: .center
                )
                welcomeActions(isCompact: isCompactPhone)
              }
            }
          }
          .padding(cardPadding)
        }
        .frame(width: cardWidth)
        .fittedHeight(upTo: cardMaxHeight)
        .citySurface(cornerRadius: 24)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
      }
      .frame(width: size.width, height: size.height)
    }
    .transition(reducedMotion ? .identity : .opacity.combined(with: .scale(scale: 0.97)))
  }

  private func welcomeHeader(
    iconSize: CGFloat,
    isCompact: Bool,
    alignment: HorizontalAlignment,
    textAlignment: TextAlignment
  ) -> some View {
    let iconCorner = max(14, iconSize * 0.22)
    return VStack(alignment: alignment, spacing: isCompact ? 10 : 12) {
      Image("ZoneboroughHarbor")
        .resizable()
        .interpolation(.high)
        .aspectRatio(contentMode: .fit)
        .frame(width: iconSize, height: iconSize)
        .clipShape(RoundedRectangle(cornerRadius: iconCorner, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: iconCorner, style: .continuous)
            .strokeBorder(CityTheme.stroke, lineWidth: 1)
        )
        .shadow(color: CityTheme.shadow, radius: 10, x: 0, y: 5)
        .accessibilityHidden(true)

      VStack(alignment: alignment, spacing: 6) {
        Text("Welcome to Zoneborough")
          .font(CityTheme.title)
          .foregroundStyle(.white)
          .multilineTextAlignment(textAlignment)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)

        Text(
          "Plan a town by the sea and watch it grow."
        )
        .font(CityTheme.body)
        .foregroundStyle(CityTheme.pale)
        .multilineTextAlignment(textAlignment)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func welcomeActions(isCompact: Bool) -> some View {
    VStack(spacing: isCompact ? 8 : 10) {
      Button(action: onGuidedStart) {
        VStack(spacing: 2) {
          Text("Take the tour")
            .font(CityTheme.heading)
          Text("Learn the basics in 5 minutes")
            .font(CityTheme.caption)
            .opacity(0.85)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 8)
      }
      .buttonStyle(CityPrimaryButtonStyle())
      .accessibilityHint("Starts a short tour in Port Azure")

      Button(action: onBlankCity) {
        HStack(spacing: 10) {
          Image(systemName: "tree.fill")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(CityTheme.green)
            .frame(width: 22)
          VStack(alignment: .leading, spacing: 1) {
            Text("Start from scratch")
              .font(CityTheme.label)
              .foregroundStyle(.white)
              .fixedSize(horizontal: false, vertical: true)
            Text("An empty coast, all yours")
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 4)
          Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(CityTheme.pale)
        }
      }
      .buttonStyle(CityRowButtonStyle())
      .accessibilityHint("Starts a new city with no buildings")

      Button(action: onSkip) {
        HStack(spacing: 10) {
          Image(systemName: "play.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(CityTheme.gold)
            .frame(width: 22)
          VStack(alignment: .leading, spacing: 1) {
            Text("Jump in")
              .font(CityTheme.label)
              .foregroundStyle(.white)
              .fixedSize(horizontal: false, vertical: true)
            Text("Take over Port Azure, a small town")
              .font(CityTheme.micro)
              .foregroundStyle(CityTheme.pale)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 4)
          Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(CityTheme.pale)
        }
      }
      .buttonStyle(CityRowButtonStyle())
      .accessibilityHint("Opens Port Azure without the tour")
    }
  }
}

// MARK: Interactive Tutorial State & Metrics

private enum ZoneboroughTutorialStep: Int, CaseIterable, Identifiable {
  case roads = 0
  case homes = 1
  case jobs = 2
  case utilities = 3
  case growth = 4
  case inspect = 5

  var id: Int { rawValue }

  var shortTitle: String {
    switch self {
    case .roads: return "Roads"
    case .homes: return "Homes"
    case .jobs: return "Jobs"
    case .utilities: return "Power"
    case .growth: return "Growth"
    case .inspect: return "Check"
    }
  }

  var title: String {
    switch self {
    case .roads: return "Lay a street"
    case .homes: return "Add homes"
    case .jobs: return "Add jobs"
    case .utilities: return "Add power and water"
    case .growth: return "Watch it grow"
    case .inspect: return "Check on a lot"
    }
  }
}

private struct TutorialCityMetrics: Equatable {
  let roadTiles: Int
  let homeTiles: Int
  let jobTiles: Int
  let developedZones: Int
  let power: Int
  let water: Int
  let pipes: Int
  let pop: Int
  let jobs: Int
  let month: Int

  init(city: City) {
    var elevated = 0
    var homes = 0
    var jobLots = 0
    var developed = 0
    let count = city.type.count
    for i in 0..<count {
      if city.over[i] != 0 { elevated += 1 }
      let t = Int(city.type[i])
      if t == 0 { continue }
      let home = isHome(t)
      let job = isShop(t) || isFactory(t)
      if home { homes += 1 }
      if job { jobLots += 1 }
      if (home || job) && city.level[i] > 0 {
        developed += 1
      }
    }
    self.roadTiles = city.stats.roads + elevated
    self.homeTiles = homes
    self.jobTiles = jobLots
    self.developedZones = developed
    self.power = city.stats.power
    self.water = city.stats.water
    self.pipes = city.stats.pipes
    self.pop = city.stats.pop
    self.jobs = city.stats.jobs
    self.month = city.month
  }
}

private struct ZoneboroughTutorialState {
  var step: ZoneboroughTutorialStep = .roads
  var isCompleted: Bool = false
  var baseline: TutorialCityMetrics? = nil
  var sawInspect: Bool = false

  mutating func start(city: City) {
    step = .roads
    isCompleted = false
    sawInspect = false
    baseline = TutorialCityMetrics(city: city)
  }

  mutating func advanceStep(city: City) {
    let metrics = TutorialCityMetrics(city: city)
    if let next = ZoneboroughTutorialStep(rawValue: step.rawValue + 1) {
      step = next
      baseline = metrics
    } else {
      isCompleted = true
    }
  }

  @MainActor
  mutating func evaluate(controller: GameController) {
    guard !isCompleted else { return }
    let metrics = TutorialCityMetrics(city: controller.city)
    if baseline == nil {
      baseline = metrics
      return
    }
    guard let base = baseline else { return }

    let done: Bool
    switch step {
    case .roads:
      done = metrics.roadTiles > base.roadTiles
    case .homes:
      done = metrics.homeTiles > base.homeTiles
    case .jobs:
      done = metrics.jobTiles > base.jobTiles
    case .utilities:
      let needsCoverage = base.power == 0 || base.water == 0
        || base.power < base.pop || base.water < base.pop
      if needsCoverage {
        done = metrics.power > 0 && metrics.water > 0
          && metrics.power >= metrics.pop && metrics.water >= metrics.pop
      } else {
        done = metrics.power > base.power || metrics.water > base.water || metrics.pipes > base.pipes
      }
    case .growth:
      let monthsElapsed = metrics.month - base.month
      let grew = metrics.pop > base.pop || metrics.jobs > base.jobs
        || metrics.developedZones > base.developedZones
      done = monthsElapsed >= 1 && grew
    case .inspect:
      if controller.panel == .inspect || controller.inspectedTile >= 0 {
        sawInspect = true
      }
      done = sawInspect
    }

    if done {
      advanceStep(city: controller.city)
    }
  }
}

// MARK: Non-Blocking Collapsible Tutorial Overlay

private struct ZoneboroughTutorialOverlay: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  @ObservedObject var controller: GameController
  let state: ZoneboroughTutorialState
  @Binding var isCollapsed: Bool
  let onSkipStep: () -> Void
  let onClose: () -> Void

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let needsSheet = size.height < 132 || size.width < 264
      let width = min(size.width, isCollapsed || needsSheet ? 248 : 392)
      Group {
        if isCollapsed || needsSheet {
          collapsedPill(inSheet: needsSheet)
        } else {
          expandedCard(maxHeight: min(268, size.height), isShort: size.height < 280)
        }
      }
      .frame(maxWidth: width)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .sheet(isPresented: $showCompactGuide) {
        expandedCard(maxHeight: .infinity, isShort: true)
          .padding(12)
          .frame(maxHeight: .infinity, alignment: .top)
          .presentationDetents([.medium, .large])
          .presentationBackground(CityTheme.navyDeep)
          .preferredColorScheme(.dark)
      }
    }
  }

  @State private var showCompactGuide = false

  private func collapsedPill(inSheet: Bool) -> some View {
    Button {
      if inSheet { showCompactGuide = true; return }
      withAnimation(controller.reducedMotion ? nil : .easeOut(duration: 0.18)) {
        isCollapsed = false
      }
    } label: {
      HStack(spacing: 8) {
        Image(systemName: state.isCompleted ? "checkmark.seal.fill" : "lightbulb.fill")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(state.isCompleted ? CityTheme.green : CityTheme.gold)
          .accessibilityHidden(true)

        ViewThatFits(in: .horizontal) {
          Text(state.isCompleted ? "Tour complete" : "\(state.step.rawValue + 1)/\(ZoneboroughTutorialStep.allCases.count) · \(state.step.shortTitle)")
            .fixedSize()
          Text(state.isCompleted ? "Done" : "\(state.step.rawValue + 1)/\(ZoneboroughTutorialStep.allCases.count)").fixedSize()
          Image(systemName: "list.number")
        }
        .font(CityTheme.caption)
        .foregroundStyle(.white)

        Image(systemName: "chevron.down")
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(CityTheme.pale)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 14)
      .frame(minHeight: 44)
      .citySurface(cornerRadius: 22)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      state.isCompleted
        ? "Tour complete, expand"
        : "Guided tour step \(state.step.rawValue + 1) of \(ZoneboroughTutorialStep.allCases.count): \(state.step.title), expand"
    )
  }

  private func expandedCard(maxHeight: CGFloat, isShort: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      cardHeader
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 2)

      progressBar
        .padding(.horizontal, 14)
        .padding(.bottom, 6)

      Rectangle().fill(CityTheme.stroke).frame(height: 1)

      FittingCardContent {
        VStack(alignment: .leading, spacing: isShort ? 8 : 10) {
          if state.isCompleted {
            completedBody
          } else {
            stepBody
          }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isShort ? 8 : 12)
      }
      .id(state.isCompleted ? -1 : state.step.rawValue)
    }
    .fittedHeight(upTo: maxHeight)
    .citySurface(cornerRadius: 16)
  }

  private var cardHeader: some View {
    HStack(spacing: 6) {
      if state.isCompleted {
        Image(systemName: "checkmark.seal.fill")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(CityTheme.green)
          .accessibilityHidden(true)
        Text("Done")
          .font(CityTheme.label)
          .foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        Text("\(state.step.rawValue + 1)/\(ZoneboroughTutorialStep.allCases.count)")
          .font(CityTheme.font(11, weight: .semibold))
          .foregroundStyle(CityTheme.navy)
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(Capsule(style: .continuous).fill(CityTheme.gold))
          .monospacedDigit()

        if !typeSize.isAccessibilitySize {
          Text(state.step.title)
            .font(CityTheme.heading)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
        }
      }

      Spacer(minLength: 4)

      Button {
        withAnimation(controller.reducedMotion ? nil : .easeOut(duration: 0.18)) {
          isCollapsed = true
          showCompactGuide = false
        }
      } label: {
        Image(systemName: "chevron.up")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(CityTheme.pale)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Collapse tutorial")

      Button(action: onClose) {
        Image(systemName: "xmark")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(CityTheme.pale)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("End tutorial")
    }
  }

  private var progressBar: some View {
    HStack(spacing: 4) {
      ForEach(ZoneboroughTutorialStep.allCases) { item in
        let filled = state.isCompleted || item.rawValue < state.step.rawValue
        let current = !state.isCompleted && item == state.step
        Capsule(style: .continuous)
          .fill(filled ? CityTheme.green : (current ? CityTheme.gold : Color.white.opacity(0.14)))
          .frame(height: 3)
      }
    }
    .accessibilityHidden(true)
  }

  private var stepBody: some View {
    VStack(alignment: .leading, spacing: 8) {
      if typeSize.isAccessibilitySize {
        Text(state.step.title).font(CityTheme.heading).foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(instructionText)
        .font(CityTheme.body)
        .foregroundStyle(CityTheme.pale)
        .fixedSize(horizontal: false, vertical: true)

      if let statusLine = liveStatusText {
        HStack(spacing: 6) {
          Circle()
            .fill(liveStatusColor)
            .frame(width: 6, height: 6)
            .accessibilityHidden(true)
          Text(statusLine)
            .font(CityTheme.caption)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(CityTheme.navyCard)
        )
      }

      let layout = typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(spacing: 8))
      layout {
        if let action = contextualAction {
          Button {
            showCompactGuide = false
            action.handler()
          } label: {
            Text(action.title)
              .font(CityTheme.label)
              .foregroundStyle(CityTheme.navy)
              .fixedSize(horizontal: false, vertical: true)
              .padding(.horizontal, 12)
              .frame(minHeight: 44)
              .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                  .fill(CityTheme.gold)
              )
          }
          .buttonStyle(.plain)
        }

        Button(action: onSkipStep) {
          Text("Skip")
            .font(CityTheme.caption)
            .foregroundStyle(CityTheme.pale)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Skip this step")
      }
    }
  }

  private var completedBody: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(
        "That’s everything you need. The tour is in How to play if you want it again."
      )
      .font(CityTheme.caption)
      .foregroundStyle(CityTheme.pale)
      .fixedSize(horizontal: false, vertical: true)

      Button("Keep building", action: onClose)
        .buttonStyle(CityPrimaryButtonStyle())
    }
  }

  private var instructionText: String {
    switch state.step {
    case .roads:
      return
        "Choose Roads, then drag across the grass."
    case .homes:
      return
        "Choose Homes, then drag beside your street. Stay within two tiles of the road."
    case .jobs:
      return
        "People need work. Drag shops or industry near a road."
    case .utilities:
      let base = state.baseline
      let needsBoth =
        (base?.power ?? 0) == 0 || (base?.water ?? 0) == 0 || controller.hasUtilityShortage
      if needsBoth {
        return
          "Build a wind turbine and a water tower. Your city needs both to grow."
      }
      return
        "Build a wind turbine or water tower so there’s enough for new residents."
    case .growth:
      return
        "New buildings open in 2–4 months. Speed up time to see them sooner."
    case .inspect:
      return
        "Tap any building to see who lives or works there."
    }
  }

  private var liveStatusText: String? {
    let stats = controller.city.stats
    switch state.step {
    case .roads:
      return controller.activeGroup == 1 ? "Drag on the map to build" : nil
    case .homes:
      return (controller.activeGroup == 2 || controller.activeGroup == 33)
        ? "Drag beside a road"
        : nil
    case .jobs:
      return (controller.activeGroup == 3 || controller.activeGroup == 4 || controller.activeGroup == 33)
        ? "Drag beside a road"
        : nil
    case .utilities:
      let powerOK = stats.power > 0 && stats.power >= stats.pop
      let waterOK = stats.water > 0 && stats.water >= stats.pop
      return powerOK && waterOK ? "You have enough power and water" : (powerOK ? "You need more water" : (waterOK ? "You need more power" : "You need power and water"))
    case .growth:
      if controller.speed == 0 {
        return "Time is paused"
      }
      if controller.hasUtilityShortage {
        return "You need more power or water"
      }
      let months = max(0, controller.city.month - (state.baseline?.month ?? controller.city.month))
      if months >= 4 {
        return "Nothing yet. Tap a lot to see what it needs."
      }
      return "\(months) month\(months == 1 ? "" : "s") passed, \(fmt(stats.pop)) residents"
    case .inspect:
      if controller.tool != nil || controller.handActive {
        return "Put your tool away first"
      }
      return "Tap a building"
    }
  }

  private var liveStatusColor: Color {
    switch state.step {
    case .growth:
      if controller.speed == 0 || controller.hasUtilityShortage { return CityTheme.coral }
      return CityTheme.green
    case .inspect:
      return (controller.tool != nil || controller.handActive) ? CityTheme.warning : CityTheme.cyan
    default:
      return CityTheme.gold
    }
  }

  private var contextualAction: (title: String, handler: () -> Void)? {
    switch state.step {
    case .roads:
      return controller.activeGroup == 1 ? nil : ("Choose Roads", { controller.selectGroup(1) })
    case .homes:
      return controller.activeGroup == 2
        ? nil
        : ("Choose Homes", { controller.selectGroup(2) })
    case .jobs:
      return (controller.activeGroup == 3 || controller.activeGroup == 4)
        ? nil
        : ("Choose Shops", { controller.selectGroup(3) })
    case .utilities:
      return controller.activeGroup == 6
        ? nil
        : ("Choose Utilities", { controller.selectGroup(6) })
    case .growth:
      if controller.hasUtilityShortage {
        return ("Choose Utilities", { controller.selectGroup(6) })
      }
      if controller.city.month - (state.baseline?.month ?? controller.city.month) >= 4 {
        return ("Look at the map", { controller.select(nil); isCollapsed = true })
      }
      if controller.speed < 2 {
        return ("Speed up", { controller.setSpeed(2) })
      }
      return nil
    case .inspect:
      if controller.tool != nil || controller.handActive {
        return (
          "Put tool away",
          {
            controller.select(nil)
            controller.setHandMode(false)
          }
        )
      }
      return nil
    }
  }
}
