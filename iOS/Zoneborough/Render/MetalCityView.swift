import Foundation
import MetalKit
import SwiftUI
import UIKit

// MARK: Input Delegate

/// Receives native iOS touch, Apple Pencil, and trackpad/mouse interactions
/// from `CityMTKView` in view-space points.
@MainActor
protocol CityInputDelegate: AnyObject {
  /// Primary 1-finger touch, Apple Pencil contact, or left-button drag began.
  /// `isTouch` is `true` for direct finger touches (so build previews can lift above a fingertip).
  func cityInputDidBeginPointer(at point: CGPoint, isTouch: Bool)
  /// Primary pointer moved during an active drag.
  func cityInputDidMovePointer(at point: CGPoint, delta: CGPoint, isTouch: Bool)
  /// Primary pointer lifted. `wasTap` is `true` when total travel stayed within the tap threshold.
  func cityInputDidEndPointer(at point: CGPoint, isTouch: Bool, wasTap: Bool)
  /// Primary pointer was cancelled (for example, when a second finger started a pinch/pan).
  func cityInputDidCancelPointer()
  /// Apple Pencil or trackpad/mouse hover moved to `point`, or exited when `nil`.
  func cityInputDidHover(at point: CGPoint?)
  /// Two-finger pan delta in view-space points.
  func cityInputDidPan(delta: CGPoint)
  /// Two-finger pinch or scroll-wheel zoom multiplier anchored at `anchor` (in view-space points).
  func cityInputDidZoom(scale: CGFloat, at anchor: CGPoint)
  /// Camera orbit/tilt delta in radians (from 1-finger orbit mode, 2-finger twist,
  /// 3-finger drag, or secondary-click right-drag).
  func cityInputDidOrbit(deltaYaw: Float, deltaPitch: Float)
  /// Apple Pencil double-tap gesture fired.
  func cityInputDidPencilDoubleTap()
}

extension CityInputDelegate {
  func cityInputDidHover(at point: CGPoint?) {}
  func cityInputDidPencilDoubleTap() {}
}

// MARK: File-Local Constants

private let kTapSlopPoints: CGFloat = 6.0
private let kOrbitRadiansPerPoint: Float = 0.0065
private let kScrollZoomSensitivity: CGFloat = 0.0045

// MARK: CityMTKView

/// `MTKView` subclass wired for iOS multi-touch, Apple Pencil hover/double-tap,
/// and trackpad/mouse scroll-wheel zoom and secondary-click orbit.
final class CityMTKView: MTKView, UIGestureRecognizerDelegate, UIPencilInteractionDelegate {
  weak var renderer: CityRenderer? {
    didSet {
      guard renderer !== oldValue else { return }
      if oldValue?.attachedView === self {
        oldValue?.attachedView = nil
      }
      renderer?.attachedView = self
      delegate = renderer
      syncDrawableSize()
    }
  }

  weak var inputDelegate: CityInputDelegate?

  /// When `true`, a 1-finger drag orbits/tilts the camera instead of sending pointer build/pan events.
  var orbitMode: Bool = false

  private let pinchRecognizer = UIPinchGestureRecognizer()
  private let twoFingerPanRecognizer = UIPanGestureRecognizer()
  private let rotationRecognizer = UIRotationGestureRecognizer()
  private let threeFingerPanRecognizer = UIPanGestureRecognizer()
  private let scrollRecognizer = UIPanGestureRecognizer()
  private let hoverRecognizer = UIHoverGestureRecognizer()
  private let pencilInteraction = UIPencilInteraction()

  private var activeTouches = Set<UITouch>()
  private var primaryTouch: UITouch?
  private var primaryStartPoint: CGPoint = .zero
  private var primaryLastPoint: CGPoint = .zero
  private var primaryIsTouch: Bool = false
  private var primaryMovedPastSlop: Bool = false
  private var primaryIsOrbiting: Bool = false
  private var lastSyncedBounds: CGSize = .zero
  private var lastSyncedScale: CGFloat = 0

  override init(frame frameRect: CGRect, device: MTLDevice?) {
    super.init(frame: frameRect, device: device)
    configureView()
    configureGestures()
  }

  required init(coder: NSCoder) {
    super.init(coder: coder)
    configureView()
    configureGestures()
  }

  private func configureView() {
    colorPixelFormat = CityscapePixelFormats.drawableColor
    depthStencilPixelFormat = .invalid
    framebufferOnly = true
    autoResizeDrawable = false
    preferredFramesPerSecond = 60
    isPaused = false
    enableSetNeedsDisplay = false
    isOpaque = true
    isMultipleTouchEnabled = true
    backgroundColor = .black
  }

  private func configureGestures() {
    pinchRecognizer.addTarget(self, action: #selector(handlePinch(_:)))
    pinchRecognizer.delegate = self
    pinchRecognizer.cancelsTouchesInView = true
    addGestureRecognizer(pinchRecognizer)

    twoFingerPanRecognizer.addTarget(self, action: #selector(handleTwoFingerPan(_:)))
    twoFingerPanRecognizer.minimumNumberOfTouches = 2
    twoFingerPanRecognizer.maximumNumberOfTouches = 2
    twoFingerPanRecognizer.allowedScrollTypesMask = []
    twoFingerPanRecognizer.delegate = self
    twoFingerPanRecognizer.cancelsTouchesInView = true
    addGestureRecognizer(twoFingerPanRecognizer)

    rotationRecognizer.addTarget(self, action: #selector(handleRotation(_:)))
    rotationRecognizer.delegate = self
    rotationRecognizer.cancelsTouchesInView = true
    addGestureRecognizer(rotationRecognizer)

    threeFingerPanRecognizer.addTarget(self, action: #selector(handleThreeFingerPan(_:)))
    threeFingerPanRecognizer.minimumNumberOfTouches = 3
    threeFingerPanRecognizer.maximumNumberOfTouches = 3
    threeFingerPanRecognizer.allowedScrollTypesMask = []
    threeFingerPanRecognizer.delegate = self
    threeFingerPanRecognizer.cancelsTouchesInView = true
    addGestureRecognizer(threeFingerPanRecognizer)

    // Scroll-only pan recognizer for trackpad continuous scrolling and mouse wheels.
    scrollRecognizer.addTarget(self, action: #selector(handleScroll(_:)))
    scrollRecognizer.allowedScrollTypesMask = [.continuous, .discrete]
    scrollRecognizer.allowedTouchTypes = []
    scrollRecognizer.delegate = self
    scrollRecognizer.cancelsTouchesInView = false
    addGestureRecognizer(scrollRecognizer)

    hoverRecognizer.addTarget(self, action: #selector(handleHover(_:)))
    hoverRecognizer.delegate = self
    addGestureRecognizer(hoverRecognizer)

    pencilInteraction.delegate = self
    addInteraction(pencilInteraction)
  }

  // MARK: Layout

  override func layoutSubviews() {
    super.layoutSubviews()
    syncDrawableSize()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { cancelPrimaryPointerIfNeeded() }
    syncDrawableSize()
  }

  private func syncDrawableSize() {
    let size = bounds.size
    let scale = max(traitCollection.displayScale, 1.0)
    if contentScaleFactor != scale { contentScaleFactor = scale }
    if size != lastSyncedBounds || scale != lastSyncedScale {
      // A stroke belongs to the projection it started on. Never commit it on a new display.
      cancelPrimaryPointerIfNeeded()
      guard size.width > 0, size.height > 0, let renderer else { return }
      lastSyncedBounds = size
      lastSyncedScale = scale
      renderer.resize(size: size, scale: scale)
    } else if let renderer, drawableSize != renderer.drawablePixelSize {
      drawableSize = renderer.drawablePixelSize
    }
  }

  // MARK: Primary Touch, Pencil, and Mouse Drag

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesBegan(touches, with: event)
    activeTouches.formUnion(touches)

    if activeTouches.count > 1 {
      cancelPrimaryPointerIfNeeded()
      return
    }

    guard primaryTouch == nil, let touch = touches.first else { return }
    let point = touch.location(in: self)
    let isSecondary = event?.buttonMask.contains(.secondary) == true
    let isDirectTouch = touch.type == .direct

    primaryTouch = touch
    primaryStartPoint = point
    primaryLastPoint = point
    primaryIsTouch = isDirectTouch
    primaryMovedPastSlop = false
    primaryIsOrbiting = isSecondary || orbitMode

    if !primaryIsOrbiting {
      inputDelegate?.cityInputDidBeginPointer(at: point, isTouch: isDirectTouch)
    }
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesMoved(touches, with: event)
    guard activeTouches.count == 1, let touch = primaryTouch, touches.contains(touch) else {
      return
    }

    let point = touch.location(in: self)
    let delta = CGPoint(x: point.x - primaryLastPoint.x, y: point.y - primaryLastPoint.y)
    primaryLastPoint = point

    if !primaryMovedPastSlop {
      let dist = hypot(point.x - primaryStartPoint.x, point.y - primaryStartPoint.y)
      if dist > kTapSlopPoints {
        primaryMovedPastSlop = true
      }
    }

    if primaryIsOrbiting {
      emitOrbit(
        deltaYaw: -Float(delta.x) * kOrbitRadiansPerPoint,
        deltaPitch: Float(delta.y) * kOrbitRadiansPerPoint
      )
    } else {
      inputDelegate?.cityInputDidMovePointer(at: point, delta: delta, isTouch: primaryIsTouch)
    }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesEnded(touches, with: event)
    activeTouches.subtract(touches)

    guard let touch = primaryTouch, touches.contains(touch) else { return }
    let point = touch.location(in: self)
    let wasTap = !primaryMovedPastSlop
    let wasOrbiting = primaryIsOrbiting
    let wasTouch = primaryIsTouch
    clearPrimaryState()

    if !wasOrbiting {
      inputDelegate?.cityInputDidEndPointer(at: point, isTouch: wasTouch, wasTap: wasTap)
    }
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesCancelled(touches, with: event)
    activeTouches.subtract(touches)
    if let touch = primaryTouch, touches.contains(touch) {
      cancelPrimaryPointerIfNeeded()
    }
  }

  private func cancelPrimaryPointerIfNeeded() {
    guard primaryTouch != nil else { return }
    let wasOrbiting = primaryIsOrbiting
    clearPrimaryState()
    if !wasOrbiting {
      inputDelegate?.cityInputDidCancelPointer()
    }
  }

  private func clearPrimaryState() {
    primaryTouch = nil
    primaryMovedPastSlop = false
    primaryIsOrbiting = false
    primaryIsTouch = false
  }

  // MARK: Gesture Handlers

  @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
    switch recognizer.state {
    case .began:
      cancelPrimaryPointerIfNeeded()
      recognizer.scale = 1.0
    case .changed:
      let factor = recognizer.scale
      recognizer.scale = 1.0
      guard recognizer.numberOfTouches <= 2, factor.isFinite, factor > 0 else { return }
      let anchor = recognizer.location(in: self)
      emitZoom(scale: factor, at: anchor)
    default:
      break
    }
  }

  @objc private func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
    switch recognizer.state {
    case .began:
      cancelPrimaryPointerIfNeeded()
      recognizer.setTranslation(.zero, in: self)
    case .changed:
      let delta = recognizer.translation(in: self)
      recognizer.setTranslation(.zero, in: self)
      emitPan(delta: delta)
    default:
      break
    }
  }

  @objc private func handleRotation(_ recognizer: UIRotationGestureRecognizer) {
    switch recognizer.state {
    case .began:
      cancelPrimaryPointerIfNeeded()
      recognizer.rotation = 0
    case .changed:
      let angle = Float(recognizer.rotation)
      recognizer.rotation = 0
      guard recognizer.numberOfTouches <= 2, angle.isFinite, angle != 0 else { return }
      emitOrbit(deltaYaw: angle, deltaPitch: 0)
    default:
      break
    }
  }

  @objc private func handleThreeFingerPan(_ recognizer: UIPanGestureRecognizer) {
    switch recognizer.state {
    case .began:
      cancelPrimaryPointerIfNeeded()
      recognizer.setTranslation(.zero, in: self)
    case .changed:
      let delta = recognizer.translation(in: self)
      recognizer.setTranslation(.zero, in: self)
      emitOrbit(
        deltaYaw: -Float(delta.x) * kOrbitRadiansPerPoint,
        deltaPitch: Float(delta.y) * kOrbitRadiansPerPoint
      )
    default:
      break
    }
  }

  @objc private func handleScroll(_ recognizer: UIPanGestureRecognizer) {
    switch recognizer.state {
    case .began, .changed:
      let translation = recognizer.translation(in: self)
      recognizer.setTranslation(.zero, in: self)
      guard translation.y != 0 else { return }
      let rawFactor = exp(translation.y * kScrollZoomSensitivity)
      let factor = min(max(rawFactor, 0.5), 2.0)
      let anchor = recognizer.location(in: self)
      emitZoom(scale: factor, at: anchor)
    default:
      break
    }
  }

  @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
    switch recognizer.state {
    case .began, .changed:
      inputDelegate?.cityInputDidHover(at: recognizer.location(in: self))
    case .ended, .cancelled, .failed:
      inputDelegate?.cityInputDidHover(at: nil)
    default:
      break
    }
  }

  // MARK: Event Forwarding

  private func emitPan(delta: CGPoint) {
    if let delegate = inputDelegate {
      delegate.cityInputDidPan(delta: delta)
    } else {
      renderer?.panScreen(deltaX: Float(delta.x), deltaY: Float(delta.y))
    }
  }

  private func emitZoom(scale: CGFloat, at anchor: CGPoint) {
    if let delegate = inputDelegate {
      delegate.cityInputDidZoom(scale: scale, at: anchor)
    } else {
      renderer?.scale(Float(scale), screenX: Float(anchor.x), screenY: Float(anchor.y))
    }
  }

  private func emitOrbit(deltaYaw: Float, deltaPitch: Float) {
    if let delegate = inputDelegate {
      delegate.cityInputDidOrbit(deltaYaw: deltaYaw, deltaPitch: deltaPitch)
    } else {
      renderer?.turn(deltaYaw, deltaPitch, direct: true)
    }
  }

  // MARK: UIGestureRecognizerDelegate

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  ) -> Bool {
    if gestureRecognizer === hoverRecognizer || otherGestureRecognizer === hoverRecognizer {
      return true
    }
    if gestureRecognizer === scrollRecognizer || otherGestureRecognizer === scrollRecognizer {
      return true
    }
    if gestureRecognizer === threeFingerPanRecognizer
      || otherGestureRecognizer === threeFingerPanRecognizer
    {
      return false
    }
    let twoFingerSet: Set<ObjectIdentifier> = [
      ObjectIdentifier(pinchRecognizer),
      ObjectIdentifier(twoFingerPanRecognizer),
      ObjectIdentifier(rotationRecognizer),
    ]
    return twoFingerSet.contains(ObjectIdentifier(gestureRecognizer))
      && twoFingerSet.contains(ObjectIdentifier(otherGestureRecognizer))
  }

  // MARK: UIPencilInteractionDelegate

  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    inputDelegate?.cityInputDidPencilDoubleTap()
  }
}

// MARK: MetalCityView

/// SwiftUI wrapper around `CityMTKView` driven by `CityRenderer`.
struct MetalCityView: UIViewRepresentable {
  let renderer: CityRenderer
  var inputDelegate: CityInputDelegate? = nil
  var orbitMode: Bool = false
  var isPaused: Bool = false
  var preferredFramesPerSecond: Int = 60
  var conservingPower = false

  func makeUIView(context: Context) -> CityMTKView {
    let view = CityMTKView(frame: .zero, device: renderer.device)
    renderer.conservingPower = conservingPower
    view.renderer = renderer
    view.inputDelegate = inputDelegate
    view.orbitMode = orbitMode
    view.isPaused = isPaused
    view.preferredFramesPerSecond = preferredFramesPerSecond
    return view
  }

  func updateUIView(_ uiView: CityMTKView, context: Context) {
    if uiView.renderer !== renderer {
      uiView.device = renderer.device
      uiView.renderer = renderer
    }
    if renderer.conservingPower != conservingPower {
      renderer.conservingPower = conservingPower
    }
    uiView.inputDelegate = inputDelegate
    uiView.orbitMode = orbitMode
    if uiView.isPaused != isPaused {
      uiView.isPaused = isPaused
    }
    if uiView.preferredFramesPerSecond != preferredFramesPerSecond {
      uiView.preferredFramesPerSecond = preferredFramesPerSecond
    }
  }
}
