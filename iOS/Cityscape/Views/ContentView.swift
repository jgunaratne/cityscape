import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
  @ObservedObject var settings: AppSettings
  @ObservedObject var saveStore: SaveStore
  @ObservedObject var controller: GameController
  @Environment(\.scenePhase) private var scenePhase
  @FocusState private var isRootFocused: Bool

  var body: some View {
    ZStack {
      CityTheme.navy.ignoresSafeArea()

      if let renderer = controller.renderer {
        MetalCityView(
          renderer: renderer,
          inputDelegate: controller,
          orbitMode: controller.orbitMode && controller.viewMode == .threeD,
          isPaused: !controller.isAppActive,
          preferredFramesPerSecond: 60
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
          music: controller.music
        )

        PanelsView(
          controller: controller,
          settings: settings,
          room: controller.room,
          away: controller.away,
          growth: controller.growth,
          music: controller.music
        )

        AutopilotHandoffModal(away: controller.away) {
          controller.isShowingIPadSettings = true
        }
      } else {
        errorOverlay(
          message: controller.rendererError
            ?? "Cityscape requires Metal graphics to run on this iPad."
        )
      }
    }
    .focusable()
    .focused($isRootFocused)
    .onKeyPress(phases: [.down, .repeat, .up]) { press in
      controller.handleKey(press)
    }
    .statusBarHidden(settings.hideStatusBar)
    .persistentSystemOverlays(.hidden)
    .onAppear {
      UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
      controller.startIfNeeded()
      isRootFocused = true
    }
    .onChange(of: controller.panel) { _, next in
      if next == nil {
        isRootFocused = true
      }
    }
    .onChange(of: scenePhase) { _, phase in
      switch phase {
      case .active:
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
        controller.showToast("Backup exported")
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
          controller.applyImportedBackup(data)
        } catch {
          controller.alertMessage = error.localizedDescription
        }
      case .failure(let error):
        controller.alertMessage = error.localizedDescription
      }
    }
    .alert(
      "Cityscape",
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

  private func errorOverlay(message: String) -> some View {
    ZStack {
      CityTheme.navy.ignoresSafeArea()
      VStack(spacing: 16) {
        Image(systemName: "exclamationmark.triangle.fill")
          .font(.system(size: 44))
          .foregroundStyle(CityTheme.gold)
        Text("Unable to Start Cityscape")
          .font(.title2.weight(.bold))
          .foregroundStyle(.white)
        Text(message)
          .font(.body)
          .multilineTextAlignment(.center)
          .foregroundStyle(CityTheme.pale)
          .frame(maxWidth: 480)
        Button("iPad Settings") {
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
