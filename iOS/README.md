# Cityscape for iPad (Native Swift + Metal + SwiftUI)

A full native iPadOS 17+ port of the Cityscape client (`TARGETED_DEVICE_FAMILY = 2`, bundle ID `com.gunaratne.cityscape`, Swift 5.0). There is no `WKWebView` or bundled JavaScript—the simulation, 3D renderer, shaders, 2D subway cutaway, audio engine, WebSocket client, and HUD are all written in Swift, Metal, and SwiftUI.

Everything lives inside `iOS/`; the parent web app is untouched.

## Quick start (macOS + Xcode 15.4+)

1. Copy the raw game assets (12 WebP textures, 12 Lyria MP3 tracks, 5 SFX, and `atlas.json`) into `Cityscape/Resources/GameAssets/`:

   ```bash
   ./scripts/sync-assets.sh
   ```

   (`GameAssets/` is gitignored; an Xcode pre-build script also runs `sync-assets.sh` automatically if `GameAssets/atlas.json` is missing.)

2. Open the Xcode project (or regenerate it with `xcodegen generate` from `project.yml`):

   ```bash
   open Cityscape.xcodeproj
   ```

3. Select an iPad Simulator or physical iPad (iPadOS 17.0+) and press **Run** (`⌘R`). For a physical iPad, choose your signing team under **Signing & Capabilities**.

## Architecture

- **`Cityscape/Shared/` (23 files):** Pure Swift port of `src/shared/` — 160×160 tile layers, deterministic `cityHash`, `Geography` & `World` terrain baking, `WorldSeed` (Port Azure starter city), `Catalog`, `Zoning`, `Sites`, `RoadTopology`, `Railway`, `Traffic`, `Commute`, `Municipal` (funding, pollution, land value, bonds, 24-month history), `Intercity`, `Capacity`, `UrbanCore`, `CenterPlan`, `City`, `Regions`, and `CityCodec` (JSON/RLE-compatible with `src/shared/atlas.json` and web saves). Note: `src/shared/examples.ts` is an offline build-script generator and is not needed at runtime because `atlas.json` is bundled directly.
- **`Cityscape/Render/` (48 Swift files + `CityscapeShaders.metal`):**
  - `RenderMath.swift`, `Recipe.swift`, `Primitives.swift` — SIMD `Float` math, instanced `RecipeBuilder`, and procedural primitive + `TowerShapes` meshes.
  - `Buildings/` (18 files) — `Architecture`, `Homes`, `Houseboat`, `Pier`, `Monuments`, `Density`, `DistrictStyles`, `Skyscrapers`, `TowerParcels`, `CivicBuildings`, `PowerPlants`, `CampusBuildings`, `Landmarks`, `RegionalLandmarks`, `BuildingStyles`, `WindowDetails`, `TowerHeight`, `Palette`.
  - `Transport/` (13 files) & `Waterfront.swift` — `Routes`, `BridgeRuns`, `BridgeArt` (Beam, Golden Gate, Cable-stayed, Arch, Truss), `Express`, `Transitions`, `Curves`, `Transport`, `Freeway`, `Onramp`, `GradedRoad` (including hill tunnels), `Overpass`, `Junctions`, `Viaduct` (including maglev), and `Waterfront`.
  - `Shaders/CityscapeShaders.metal` (20 entry points, MSL 2.4, linear-sRGB pipeline) — shadow map, instanced Lambert/textured/house-facade/reflective-glass/emissive shaders, terrain + beach shore, animated reflective water, sky dome, streetlights, overlays/grid, contact AO, scenery cache copy, and tilt-shift post-process.
  - `Surfaces.swift`, `SkyAndLighting.swift`, `Environment.swift`, `Illumination.swift`, `SceneryCache.swift`, `Models.swift`, `Motion.swift`, `Orcas.swift`, `Ships.swift`, and `SkyLife.swift` (vehicles, buses, trains/maglev, wind turbines, sailboats, container ships, orca pods, sky life, seabirds, observation wheel, hot air balloon).
  - `CityRenderer.swift` & `MetalCityView.swift` — `MTKViewDelegate` supporting `3D` / `ISO` / `2D` cameras, raycasting, chunk LOD caching, HUD-free postcard snapshot capture, and native iPad input (1-finger pan/build/inspect/orbit, 2-finger pinch/pan/twist, 3-finger 3D orbit/tilt, Apple Pencil hover & double-tap, trackpad scroll & right-drag).
  - `UndergroundView.swift` — CoreGraphics 2D subway cutaway renderer with cached terrain/water backdrop, tunnels, surface/express/elevated lines, portals, stations, animated trains, and build preview.
- **`Cityscape/Audio/` (2 files):** `Soundtrack.swift` (`AVAudioPlayer`, 12 Lyria tracks with lighting-matched cues) and `SoundEffects.swift` (`AVAudioEngine` + pooled `AVAudioPlayerNode`s + distance-scaled looping harbor ambience).
- **`Cityscape/Session/` (4 files):** `GameSession`, `DeviceIdentity`, `MultiplayerClient`, and `AwayModeClient` using `URLSessionWebSocketTask` against an optional Cityscape Node server's `/city-room` endpoint (with matching `Origin` header).
- **`Cityscape/UI/`, `Views/`, `Models/`, `Services/`:** Native SwiftUI HUD (`HUDView`, `PanelsView`, `GameController`, `Theme`, vector `CityArt`, `MinimapView`, `ReportsView`, `BridgePickerView`, `AtlasView`, `GrowthClient` / `GrowthPanelView`), `iPadSettingsView`, `SaveStore` (durable `Application Support/Cityscape/Saves/` storage + `.cityscape.json` Files export/import excluding private `cityscape.browser.v1` and `cityscape.away.v1` tokens), `AudioSessionManager`, `HapticsManager`, and `ShareSheet`.

## Companion server (optional)

Solo play, all four regional cities (New York City, San Francisco Bay, Seattle & Puget Sound, Los Angeles Basin), textures, and audio run completely offline on iPad. To enable Multiplayer rooms, Grow city, Resolve growth, and AI Autopilot, enter your Cityscape Node server URL in **Settings → iPad & Backups** (or press `⌘,`).
