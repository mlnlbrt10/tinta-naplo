import Flutter
import SwiftUI
import UIKit

internal extension Color {
  init(tintaArgb: Int) {
    let unsigned = UInt32(bitPattern: Int32(truncatingIfNeeded: tintaArgb))
    let a = Double((unsigned >> 24) & 0xFF) / 255.0
    let r = Double((unsigned >> 16) & 0xFF) / 255.0
    let g = Double((unsigned >> 8) & 0xFF) / 255.0
    let b = Double(unsigned & 0xFF) / 255.0
    self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
  }
}

internal extension UIColor {
  convenience init(tintaArgb: Int) {
    let unsigned = UInt32(bitPattern: Int32(truncatingIfNeeded: tintaArgb))
    let a = CGFloat((unsigned >> 24) & 0xFF) / 255.0
    let r = CGFloat((unsigned >> 16) & 0xFF) / 255.0
    let g = CGFloat((unsigned >> 8) & 0xFF) / 255.0
    let b = CGFloat(unsigned & 0xFF) / 255.0
    self.init(red: r, green: g, blue: b, alpha: a)
  }
}

internal func configureTransparentHostingController<Content: View>(
  _ controller: UIHostingController<Content>
) {
  controller.view.backgroundColor = .clear
  controller.view.isOpaque = false
  controller.view.layer.backgroundColor = UIColor.clear.cgColor
  controller.view.layer.shadowOpacity = 0
  controller.view.layer.borderWidth = 0
  controller.view.layer.borderColor = nil
  if #available(iOS 16.4, *) {
    controller.safeAreaRegions = []
  }
  if #available(iOS 16.0, *) {
    controller.sizingOptions = []
  }
}

internal struct TintaClearPresentationModifier: ViewModifier {
  func body(content: Content) -> some View {
    if #available(iOS 16.4, *) {
      content.presentationBackground(.clear)
    } else {
      content
    }
  }
}

/// Transparent passthrough container that never intercepts touches or swipes
/// and triggers a backdrop refresh when attached to a window on iOS 26+.
private final class PassThroughGlassContainerView: UIView {
  var onWindowAttach: (() -> Void)?
  var onLayoutBounds: ((CGRect) -> Void)?
  private var didRefreshForCurrentWindow = false

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    layer.backgroundColor = UIColor.clear.cgColor
    layer.shadowOpacity = 0
    layer.borderWidth = 0
    layer.borderColor = nil
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    return nil
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil {
      didRefreshForCurrentWindow = false
      return
    }
    guard !didRefreshForCurrentWindow else { return }
    didRefreshForCurrentWindow = true
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.window != nil else { return }
      self.onWindowAttach?()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    for subview in subviews {
      subview.frame = bounds
    }
    onLayoutBounds?(bounds)
  }
}

/// Factory creating non-interactive native iOS Liquid Glass platform views
/// registered under `"tinta/native_liquid_glass"`.
final class NativeLiquidGlassViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return NativeLiquidGlassPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }
}

/// Native iOS UIKit Liquid Glass platform view:
/// - iOS 26+: genuine UIKit `UIVisualEffectView(effect: UIGlassEffect(style: .regular))`
///   with `cornerConfiguration` and first-launch window backdrop rebinding.
/// - iOS < 26: graceful native `UIBlurEffect(style: .systemUltraThinMaterial)` fallback.
final class NativeLiquidGlassPlatformView: NSObject, FlutterPlatformView {
  private let containerView: PassThroughGlassContainerView
  private let effectView: UIVisualEffectView
  private let updateChannel: FlutterMethodChannel

  private var cornerRadius: CGFloat = 20.0
  private var bottomCornerRadius: CGFloat?
  private var isInteractive: Bool = false
  private var isDark: Bool = true
  private var isOled: Bool = false
  private var isCapsule: Bool = false

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.containerView = PassThroughGlassContainerView(frame: frame)
    self.effectView = UIVisualEffectView(effect: nil)
    self.updateChannel = FlutterMethodChannel(
      name: "tinta/native_liquid_glass_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    effectView.isUserInteractionEnabled = false
    effectView.backgroundColor = .clear
    effectView.isOpaque = false
    effectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    effectView.frame = containerView.bounds

    containerView.addSubview(effectView)
    containerView.onWindowAttach = { [weak self] in
      self?.refreshGlassEffect(forceRebind: true)
    }
    containerView.onLayoutBounds = { [weak self] bounds in
      self?.applyContainerCornerClipping(for: bounds)
    }

    applyParams(args as? [String: Any])

    updateChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.applyParams(call.arguments as? [String: Any])
      result(nil)
    }
  }

  func view() -> UIView {
    return containerView
  }

  private func applyParams(_ params: [String: Any]?) {
    let apply = { [weak self] in
      guard let self = self else { return }
      if let r = params?["cornerRadius"] as? NSNumber {
        self.cornerRadius = CGFloat(max(0.0, r.doubleValue))
      }
      if let br = params?["bottomCornerRadius"] as? NSNumber {
        self.bottomCornerRadius = CGFloat(max(0.0, br.doubleValue))
      } else if params?.keys.contains("bottomCornerRadius") == true {
        self.bottomCornerRadius = nil
      }
      if let interactive = params?["isInteractive"] as? Bool {
        self.isInteractive = interactive
      }
      if let dark = params?["isDark"] as? Bool {
        self.isDark = dark
      }
      if let oled = params?["isOled"] as? Bool {
        self.isOled = oled
      }
      if let capsule = params?["isCapsule"] as? Bool {
        self.isCapsule = capsule
      }
      self.refreshGlassEffect(forceRebind: false)
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  private func applyContainerCornerClipping(for bounds: CGRect) {
    let needsEdgeClip = !isCapsule && (cornerRadius <= 0.5 || (bottomCornerRadius.map { $0 <= 0.5 } ?? false))
    containerView.layer.shadowOpacity = 0
    containerView.layer.borderWidth = 0
    containerView.layer.borderColor = nil

    #if compiler(>=6.2)
    if #available(iOS 26.0, *), !needsEdgeClip {
      // Let iOS 26's native UIGlassEffect cornerConfiguration shape the
      // glass so specular rim highlights and refraction halos are never clipped.
      containerView.layer.cornerRadius = 0
      containerView.clipsToBounds = false
      return
    }
    #endif

    let resolvedRadius = isCapsule
      ? max(0.0, min(bounds.width, bounds.height) * 0.5)
      : cornerRadius
    containerView.layer.cornerRadius = resolvedRadius
    containerView.layer.cornerCurve = isCapsule ? .circular : .continuous
    if !isCapsule, let bottomR = bottomCornerRadius, bottomR <= 0.5 {
      containerView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    } else {
      containerView.layer.maskedCorners = [
        .layerMinXMinYCorner,
        .layerMaxXMinYCorner,
        .layerMinXMaxYCorner,
        .layerMaxXMaxYCorner,
      ]
    }
    containerView.clipsToBounds = true
  }

  private func refreshGlassEffect(forceRebind: Bool) {
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    effectView.overrideUserInterfaceStyle = style
    applyContainerCornerClipping(for: containerView.bounds)

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      if forceRebind {
        effectView.effect = nil
      }
      let glass = UIGlassEffect(style: .regular)
      glass.isInteractive = isInteractive
      glass.tintColor = (isOled && isDark)
        ? UIColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 0.68)
        : nil
      effectView.effect = glass
      effectView.contentView.backgroundColor = .clear
      if isCapsule {
        effectView.cornerConfiguration = .capsule()
      } else if let bottomR = bottomCornerRadius {
        effectView.cornerConfiguration = .uniformEdges(
          topRadius: .fixed(Double(cornerRadius)),
          bottomRadius: .fixed(Double(bottomR))
        )
      } else {
        effectView.cornerConfiguration = .uniformCorners(
          radius: .fixed(Double(cornerRadius))
        )
      }
      let needsEdgeClip = !isCapsule && (cornerRadius <= 0.5 || (bottomCornerRadius.map { $0 <= 0.5 } ?? false))
      effectView.clipsToBounds = needsEdgeClip
      effectView.layer.shadowOpacity = 0
      effectView.layer.borderWidth = 0.0
      effectView.layer.borderColor = nil
      containerView.setNeedsLayout()
      return
    }
    #endif

    let blurStyle: UIBlurEffect.Style = isDark
      ? (isOled ? .systemChromeMaterialDark : .systemUltraThinMaterialDark)
      : .systemUltraThinMaterialLight
    effectView.effect = UIBlurEffect(style: blurStyle)
    effectView.contentView.backgroundColor = (isOled && isDark)
      ? UIColor.black.withAlphaComponent(0.56)
      : .clear
    effectView.clipsToBounds = true
    effectView.layer.cornerCurve = .continuous
    effectView.layer.cornerRadius = isCapsule
      ? max(0.0, min(containerView.bounds.width, containerView.bounds.height) * 0.5)
      : cornerRadius
    if !isCapsule, let bottomR = bottomCornerRadius, bottomR <= 0.5 {
      effectView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    } else {
      effectView.layer.maskedCorners = [
        .layerMinXMinYCorner,
        .layerMaxXMinYCorner,
        .layerMinXMaxYCorner,
        .layerMaxXMaxYCorner,
      ]
    }
    effectView.layer.borderWidth = 0.75
    effectView.layer.borderColor = UIColor.white
      .withAlphaComponent(isDark ? (isOled ? 0.14 : 0.22) : 0.50)
      .cgColor
    containerView.setNeedsLayout()
  }

  deinit {
    updateChannel.setMethodCallHandler(nil)
  }
}
