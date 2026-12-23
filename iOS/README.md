# Zoneborough for iPhone and iPad (Swift + Metal + SwiftUI)

A native iOS and iPadOS 17+ client (`TARGETED_DEVICE_FAMILY = 1,2`, bundle ID `com.gunaratne.zoneborough`, Swift 5 language mode). The game runs in SwiftUI and Metal. There is no web view or JavaScript runtime in the app.

Zoneborough 1.0 defaults to offline solo play, including Debug. Start in Port Azure or on an empty coast. The tutorial is available again under How to play. Water is citywide up to installed capacity. Milestones at 500, 1,000, 5,000 and 10,000 residents grant money and unlock landmarks. Existing cities do not receive past grants. Controls and backups offers six rotating recovery saves plus a previous-city copy after restore or import.

Only a developer build enables the regional atlas, intercity trade, alternative surface cameras, advanced funding, density planning, manual pipes, maglev, variable site sizes, server tools and AI. The Xcode project, scheme and target are named Zoneborough. Internal save keys remain unchanged. iOS treats Zoneborough as a separate app. To move an existing Cityscape city, export it from the old app and import it into Zoneborough before deleting the old app. Backup exports use `.zoneborough.json`; the JSON format is unchanged.

The shared scheme runs Release, because Debug builds are much slower. For development, set Run to Debug under Product → Scheme → Edit Scheme. To restore experimental features on a development build, append `ZONEBOROUGH_DEV` to **Debug only** under Build Settings → Swift Compiler - Custom Flags → Active Compilation Conditions. Keep `$(inherited)` and `DEBUG`. Use an HTTPS companion endpoint. The store configuration omits local-network permission and transport exceptions. Turn off any active server Autopilot and export your city before switching builds; offline mode does not stop a previously running server session or fetch its changes.

Everything lives inside `iOS/`; the parent web app is untouched.

## Quick start (macOS + Xcode 15.4+)

1. **Skip this step for a standalone copy with bundled assets.** In a full repository checkout, copy the raw game assets (12 WebP textures, 12 Lyria MP3 tracks, 5 SFX, and `atlas.json`) into `Zoneborough/Resources/GameAssets/`:

   ```bash
   ./scripts/sync-assets.sh
   ```

   `GameAssets/` is gitignored. The Xcode build phase runs the same script if the bundled atlas is missing or differs from `Generated/atlas.json`. Run the script manually after changing music or textures.

2. Open the Xcode project (or regenerate it with `xcodegen generate` from `project.yml`):

   ```bash
   open Zoneborough.xcodeproj
   ```

3. Select an iPhone or iPad simulator or physical device and press **Run** (`⌘R`). For hardware, select your signing team under **Signing & Capabilities**. For Duo testing, use an Xcode version and SDK that support the device.

## iPhone Duo and resizable windows

- Controls use the window's safe content size. The compact bar keeps funds, pause and speed visible. Use **…** for city tools and the camera mode button for zoom, rotation and centering.
- Swipe the bottom dock to choose a category. Tap the gold tool name to change tools. The options menu changes curves and bridge styles. The grid button switches categories during construction. In short landscape windows the camera and layers move into menus.
- Expanding the window reveals more controls without restarting the simulation or resetting the camera. Resizing cancels an unfinished drag; start a new stroke after unfolding. Existing city saves take precedence over new templates.
- Balanced graphics use a smaller pixel budget and single-sample targets on small displays. High detail requests 4× MSAA where supported. Low Power Mode and serious thermal pressure temporarily limit rendering to 30 FPS, single sampling and 850,000 pixels without changing the saved graphics preference. Simulation speed follows elapsed time.

## Regression checks

From `iOS/` on a Mac, exercise the Foundation-only viewport, save and simulation code without a simulator:

```bash
xcrun swiftc -swift-version 5 -parse-as-library Zoneborough/Shared/*.swift Zoneborough/UI/CityViewport.swift Tests/ZoneboroughChecks.swift -o "$TMPDIR/cityscape-checks" && "$TMPDIR/cityscape-checks"
```

Run `./scripts/check-zoneborough.sh` on macOS to check recovery, both rule sets and both simulator builds without signing. For the manual device matrix and release gates, see [RELEASE.md](RELEASE.md).

### Refresh example cities

The native template snapshot comes from the web generator, not from a player's saved city. No Node dependency is needed to run or build the app. From the **repository root**, with the web development dependencies installed, run:

```bash
node --import tsx iOS/scripts/refresh-atlas.mjs
iOS/scripts/sync-assets.sh
node --import tsx iOS/scripts/refresh-atlas.mjs --check
```

Keep `iOS/Generated/atlas.json` with the client. The check rebuilds the four examples in memory, validates their sites, round-trips them through the web codec and compares the result with the snapshot.

## Architecture

- **`Zoneborough/Shared/` (23 files):** Pure Swift port of `src/shared/` — 160×160 tile layers, deterministic `cityHash`, `Geography` & `World` terrain baking, `WorldSeed` (Port Azure starter city), `Catalog`, `Zoning`, `Sites`, `RoadTopology`, `Railway`, `Traffic`, `Commute`, `Municipal` (funding, pollution, land value, bonds, 24-month history), `Intercity`, `Capacity`, `UrbanCore`, `CenterPlan`, `City`, `Regions`, and `CityCodec` (JSON/RLE-compatible with `src/shared/atlas.json` and web saves). Note: `src/shared/examples.ts` is an offline build-script generator and is not needed at runtime because `atlas.json` is bundled directly.
- **`Zoneborough/Render/` (48 Swift files + `ZoneboroughShaders.metal`):**
  - `RenderMath.swift`, `Recipe.swift`, `Primitives.swift` — SIMD `Float` math, instanced `RecipeBuilder`, and procedural primitive + `TowerShapes` meshes.
  - `Buildings/` (18 files) — `Architecture`, `Homes`, `Houseboat`, `Pier`, `Monuments`, `Density`, `DistrictStyles`, `Skyscrapers`, `TowerParcels`, `CivicBuildings`, `PowerPlants`, `CampusBuildings`, `Landmarks`, `RegionalLandmarks`, `BuildingStyles`, `WindowDetails`, `TowerHeight`, `Palette`.
  - `Transport/` (13 files) & `Waterfront.swift` — `Routes`, `BridgeRuns`, `BridgeArt` (Beam, Golden Gate, Cable-stayed, Arch, Truss), `Express`, `Transitions`, `Curves`, `Transport`, `Freeway`, `Onramp`, `GradedRoad` (including hill tunnels), `Overpass`, `Junctions`, `Viaduct` (including maglev), and `Waterfront`.
  - `Shaders/ZoneboroughShaders.metal` (20 entry points, MSL 2.4, linear-sRGB pipeline) — shadow map, instanced Lambert/textured/house-facade/reflective-glass/emissive shaders, terrain + beach shore, animated reflective water, sky dome, streetlights, overlays/grid, contact AO, scenery cache copy, and tilt-shift post-process.
  - `Surfaces.swift`, `SkyAndLighting.swift`, `Environment.swift`, `Illumination.swift`, `SceneryCache.swift`, `Models.swift`, `Motion.swift`, `Orcas.swift`, `Ships.swift`, and `SkyLife.swift` (vehicles, buses, trains/maglev, wind turbines, sailboats, container ships, orca pods, sky life, seabirds, observation wheel, hot air balloon).
  - `CityRenderer.swift` & `MetalCityView.swift` — `MTKViewDelegate` supporting `3D` / `ISO` / `2D` cameras, raycasting, chunk LOD caching, HUD-free city photo capture, and native touch and pointer input (1-finger pan/build/inspect/orbit, 2-finger pinch/pan/twist, 3-finger 3D orbit/tilt, Apple Pencil hover & double-tap, trackpad scroll & right-drag).
  - `UndergroundView.swift` — CoreGraphics 2D subway cutaway renderer with cached terrain/water backdrop, tunnels, surface/express/elevated lines, portals, stations, animated trains, and build preview.
- **`Zoneborough/Audio/` (2 files):** `Soundtrack.swift` (`AVAudioPlayer`, 12 Lyria tracks with lighting-matched cues) and `SoundEffects.swift` (`AVAudioEngine` + pooled `AVAudioPlayerNode`s + distance-scaled looping harbor ambience).
- **`Zoneborough/Session/` (4 files):** `GameSession`, `DeviceIdentity`, `MultiplayerClient`, and `AwayModeClient` using `URLSessionWebSocketTask` against an optional Cityscape Node server's `/city-room` endpoint (with matching `Origin` header).
- **`Zoneborough/UI/`, `Views/`, `Models/`, `Services/`:** Native SwiftUI HUD (`HUDView`, `PanelsView`, `GameController`, `Theme`, vector `CityArt`, `MinimapView`, `ReportsView`, `BridgePickerView`, `AtlasView`, `GrowthClient` / `GrowthPanelView`), `iPadSettingsView`, `SaveStore` (durable `Application Support/Cityscape/Saves/` storage + `.zoneborough.json` Files export/import excluding private `cityscape.browser.v1` and `cityscape.away.v1` tokens), `AudioSessionManager`, `HapticsManager`, and `ShareSheet`.

## Companion server (development only)

Solo play, all four regional cities (New York City, San Francisco Bay, Seattle & Puget Sound, Los Angeles Basin), textures, and audio run offline on iPhone and iPad. To enable Multiplayer rooms, Grow city, Resolve growth, and AI Autopilot, enter your Cityscape Node server URL in **Settings → Controls, backups and privacy** (or press `⌘,`).
