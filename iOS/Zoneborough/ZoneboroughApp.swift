import SwiftUI

@main
struct ZoneboroughApp: App {
  @StateObject private var settings: AppSettings
  @StateObject private var saveStore: SaveStore
  @StateObject private var controller: GameController

  init() {
    let settings = AppSettings()
    let saveStore = SaveStore()
    _settings = StateObject(wrappedValue: settings)
    _saveStore = StateObject(wrappedValue: saveStore)
    _controller = StateObject(
      wrappedValue: GameController(settings: settings, saveStore: saveStore)
    )
  }

  var body: some Scene {
    WindowGroup {
      ContentView(
        settings: settings,
        saveStore: saveStore,
        controller: controller
      )
      .preferredColorScheme(.dark)
      .onOpenURL { url in
        controller.handleDeepLink(url)
      }
    }
    .commands {
      CommandGroup(replacing: .appSettings) {
        Button("Settings…") {
          controller.isShowingIPadSettings = true
        }
        .keyboardShortcut(",", modifiers: .command)
      }
      CommandGroup(replacing: .undoRedo) {
        Button("Undo") {
          controller.undo()
        }
        .keyboardShortcut("z", modifiers: .command)
      }
      CommandGroup(after: .saveItem) {
        Button("Save City") {
          controller.save(silent: false)
        }
        .keyboardShortcut("s", modifiers: .command)

        Button("Export Backup…") {
          controller.requestExport()
        }
        .keyboardShortcut("e", modifiers: [.command, .shift])

        Button("Import Backup…") {
          controller.isShowingImporter = true
        }
        .keyboardShortcut("o", modifiers: .command)
      }
      CommandMenu("City") {
        Button("Share a Photo…") {
          controller.capturePostcard()
        }
        .keyboardShortcut("p", modifiers: [.command, .shift])

        Button("Turn with One Finger") {
          controller.toggleOrbit()
        }
        .keyboardShortcut("o", modifiers: .option)
      }
    }
  }
}
