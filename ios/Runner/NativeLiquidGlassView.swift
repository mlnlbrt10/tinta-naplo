import Flutter
import UIKit

/// Transparent passthrough container that never intercepts touches or swipes.
private final class PassThroughGlassContainerView: UIView {
  var cornerRadius: CGFloat = 20.0
  var isCapsule: Bool = false

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .clear
    isOpaque = false
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    return nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let resolvedRadius = isCapsule ? (bounds.height * 0.5) : cornerRadius
    for subview in subviews {
      subview.frame = bounds
      subview.layer.cornerCurve = .continuous
      subview.layer.cornerRadius = resolvedRadius
    }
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

/// Native iOS Liquid Glass platform view:
/// - iOS 26+: genuine `UIVisualEffectView(effect: UIGlassEffect(style: .regular))`
///   with configurable `cornerRadius`, `tintColor`, `tintOpacity`, `isInteractive`,
///   and `isCapsule`.
/// - iOS < 26: graceful `UIBlurEffect` (`systemUltraThinMaterialDark` / `Light`)
///   with a subtle specular rim border and tint overlay.
final class NativeLiquidGlassPlatformView: NSObject, FlutterPlatformView {
  private let containerView: PassThroughGlassContainerView
  private let effectView: UIVisualEffectView
  private let tintOverlayView: UIView
  private let updateChannel: FlutterMethodChannel

  private var cornerRadius: CGFloat = 20.0
  private var tintColorInt: Int?
  private var tintOpacity: CGFloat = 0.18
  private var isInteractive: Bool = false
  private var isDark: Bool = true
  private var isCapsule: Bool = false

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    self.containerView = PassThroughGlassContainerView(frame: frame)
    self.effectView = UIVisualEffectView(effect: nil)
    self.tintOverlayView = UIView(frame: .zero)
    self.updateChannel = FlutterMethodChannel(
      name: "tinta/native_liquid_glass_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    effectView.isUserInteractionEnabled = false
    effectView.clipsToBounds = true
    effectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]

    tintOverlayView.isUserInteractionEnabled = false
    tintOverlayView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    effectView.contentView.addSubview(tintOverlayView)

    containerView.addSubview(effectView)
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
    if let r = params?["cornerRadius"] as? NSNumber {
      cornerRadius = CGFloat(max(0.0, r.doubleValue))
    }
    if let rawTint = params?["tintColor"] as? NSNumber {
      tintColorInt = rawTint.intValue
    } else if params?.keys.contains("tintColor") == true {
      tintColorInt = nil
    }
    if let op = params?["tintOpacity"] as? NSNumber {
      tintOpacity = CGFloat(min(1.0, max(0.0, op.doubleValue)))
    }
    if let interactive = params?["isInteractive"] as? Bool {
      isInteractive = interactive
    }
    if let dark = params?["isDark"] as? Bool {
      isDark = dark
    }
    if let capsule = params?["isCapsule"] as? Bool {
      isCapsule = capsule
    }

    containerView.cornerRadius = cornerRadius
    containerView.isCapsule = isCapsule
    containerView.overrideUserInterfaceStyle = isDark ? .dark : .light

    let parsedTint = tintColorInt.map { Self.uiColor(fromArgb: $0) }
    var appliedNativeGlass = false

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      let glassEffect = UIGlassEffect(style: .regular)
      glassEffect.isInteractive = isInteractive
      if let tint = parsedTint {
        glassEffect.tintColor = tint.withAlphaComponent(tintOpacity)
      }
      effectView.effect = glassEffect
      effectView.layer.borderWidth = 0.5
      effectView.layer.borderColor = UIColor.white
        .withAlphaComponent(isDark ? 0.18 : 0.42)
        .cgColor
      tintOverlayView.backgroundColor = .clear
      appliedNativeGlass = true
    }
    #endif

    if !appliedNativeGlass {
      let blurStyle: UIBlurEffect.Style = isDark
          ? .systemUltraThinMaterialDark
          : .systemUltraThinMaterialLight
      effectView.effect = UIBlurEffect(style: blurStyle)
      if let tint = parsedTint {
        tintOverlayView.backgroundColor = tint.withAlphaComponent(tintOpacity * 0.45)
      } else {
        tintOverlayView.backgroundColor = (isDark ? UIColor.black : UIColor.white)
          .withAlphaComponent(isDark ? 0.08 : 0.14)
      }
      effectView.layer.borderWidth = 0.75
      effectView.layer.borderColor = UIColor.white
        .withAlphaComponent(isDark ? 0.22 : 0.52)
        .cgColor
    }

    containerView.setNeedsLayout()
  }

  private static func uiColor(fromArgb argb: Int) -> UIColor {
    let unsigned = UInt32(bitPattern: Int32(truncatingIfNeeded: argb))
    let a = CGFloat((unsigned >> 24) & 0xFF) / 255.0
    let r = CGFloat((unsigned >> 16) & 0xFF) / 255.0
    let g = CGFloat((unsigned >> 8) & 0xFF) / 255.0
    let b = CGFloat(unsigned & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: a)
  }

  deinit {
    updateChannel.setMethodCallHandler(nil)
  }
}
