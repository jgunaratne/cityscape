import Foundation

/// The HUD uses the safe content rect, not an orientation or a device model.
struct CityViewport {
  let size: CGSize

  var isShort: Bool { size.height < 480 }
  var isNarrow: Bool { size.width < 360 }
  var showsExpandedControls: Bool { size.width >= 600 && size.height >= 510 }
  var showsMinimapInAdaptive: Bool { showsExpandedControls && size.height >= 640 }
  var showsFullHUD: Bool {
    // The full height includes the camera rails, subway key, brush and dock.
    (size.width >= 960 && size.height >= 760) || (size.width >= 740 && size.height >= 960)
  }
  // Below this width the header needs two rows, and the dock needs a row to itself.
  var hasTwoRowHeader: Bool { showsFullHUD && size.width < 1100 }
  /// The large dock, map and city needs only fit side by side on the widest screens.
  var hasRoomForLargeDock: Bool { size.width >= 1260 }
  var panelTop: CGFloat {
    // Portrait tablets show stats and camera modes on a second row.
    hasTwoRowHeader ? 128 : 80
  }
  var showsStats: Bool { size.width >= 640 }
  var showsCityName: Bool { size.width >= 400 }
  var dockInset: CGFloat { showsFullHUD ? 16 : 8 }
  var mapSide: CGFloat { max(0, min(size.width - 2 * dockInset, size.height - 32, 440)) }

  func panelSize(atlas: Bool) -> CGSize {
    let topClearance: CGFloat = !atlas && showsExpandedControls ? panelTop : 8
    return CGSize(
      width: max(0, min(size.width - 16, atlas ? 920 : 372)),
      height: max(0, size.height - topClearance - 8)
    )
  }
}

enum DetailLevel: String, CaseIterable, Codable, Equatable, Hashable {
  case low, auto, high
}

/// Metal uses the full drawable area. World projection and picking stay in points.
struct CityRenderBudget {
  let pixels: CGSize
  let samples: Int

  init(size: CGSize, scale: CGFloat, detail: DetailLevel, conservingPower: Bool) {
    let smallDisplay = min(size.width, size.height) < 700
    let cap: CGFloat
    switch detail {
    case .low: cap = 500_000
    case .auto: cap = smallDisplay ? 1_200_000 : 1_650_000
    case .high: cap = 2_500_000
    }
    let budget = conservingPower ? min(cap, 850_000) : cap
    let area = max(1, size.width * size.height)
    let ratio = min(max(scale, 1), 2, sqrt(budget / area))
    pixels = CGSize(
      width: max(1, floor(size.width * ratio)), height: max(1, floor(size.height * ratio))
    )
    // Avoid allocating two extra multisampled render targets in compact windows.
    samples = !conservingPower && (detail == .high || (detail == .auto && !smallDisplay)) ? 4 : 1
  }
}
