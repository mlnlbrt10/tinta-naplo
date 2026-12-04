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

internal func configureTransparentHostingController<Content: View>(
  _ controller: UIHostingController<Content>
) {
  controller.view.backgroundColor = .clear
  controller.view.isOpaque = false
  if #available(iOS 16.4, *) {
    controller.safeAreaRegions = []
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

/// Transparent passthrough container that never intercepts touches or swipes.
private final class PassThroughGlassContainerView: UIView {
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
    for subview in subviews {
      subview.frame = bounds
    }
  }
}

private final class NativeLiquidGlassModel: ObservableObject {
  @Published var cornerRadius: CGFloat = 20.0
  @Published var tintColor: Color?
  @Published var tintOpacity: Double = 0.16
  @Published var isInteractive: Bool = false
  @Published var isDark: Bool = true
  @Published var isCapsule: Bool = false
}

private struct NativeGlassSurfaceSwiftUIView: View {
  @ObservedObject var model: NativeLiquidGlassModel

  var body: some View {
    surfaceBody
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.clear)
      .modifier(TintaClearPresentationModifier())
      .allowsHitTesting(false)
      .preferredColorScheme(model.isDark ? .dark : .light)
  }

  @ViewBuilder
  private var surfaceBody: some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      GlassEffectContainer {
        if model.isCapsule {
          capsuleGlassView
        } else {
          roundedRectGlassView
        }
      }
    } else {
      fallbackMaterialView
    }
    #else
    fallbackMaterialView
    #endif
  }

  #if compiler(>=6.2)
  @available(iOS 26.0, *)
  @ViewBuilder
  private var capsuleGlassView: some View {
    if model.isInteractive {
      if let tint = model.tintColor {
        Color.clear
          .glassEffect(
            .regular.tint(tint.opacity(model.tintOpacity)).interactive(),
            in: Capsule()
          )
      } else {
        Color.clear
          .glassEffect(.regular.interactive(), in: Capsule())
      }
    } else if let tint = model.tintColor {
      Color.clear
        .glassEffect(
          .regular.tint(tint.opacity(model.tintOpacity)),
          in: Capsule()
        )
    } else {
      Color.clear
        .glassEffect(.regular, in: Capsule())
    }
  }

  @available(iOS 26.0, *)
  @ViewBuilder
  private var roundedRectGlassView: some View {
    let shape = RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
    if model.isInteractive {
      if let tint = model.tintColor {
        Color.clear
          .glassEffect(
            .regular.tint(tint.opacity(model.tintOpacity)).interactive(),
            in: shape
          )
      } else {
        Color.clear
          .glassEffect(.regular.interactive(), in: shape)
      }
    } else if let tint = model.tintColor {
      Color.clear
        .glassEffect(
          .regular.tint(tint.opacity(model.tintOpacity)),
          in: shape
        )
    } else {
      Color.clear
        .glassEffect(.regular, in: shape)
    }
  }
  #endif

  @ViewBuilder
  private var fallbackMaterialView: some View {
    if model.isCapsule {
      Capsule()
        .fill(.ultraThinMaterial)
        .overlay(
          Capsule()
            .fill(fallbackTintOverlay)
        )
        .overlay(
          Capsule()
            .strokeBorder(
              Color.white.opacity(model.isDark ? 0.22 : 0.50),
              lineWidth: 0.75
            )
        )
    } else {
      let shape = RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
      shape
        .fill(.ultraThinMaterial)
        .overlay(
          shape
            .fill(fallbackTintOverlay)
        )
        .overlay(
          shape
            .strokeBorder(
              Color.white.opacity(model.isDark ? 0.22 : 0.50),
              lineWidth: 0.75
            )
        )
    }
  }

  private var fallbackTintOverlay: Color {
    if let tint = model.tintColor {
      return tint.opacity(model.tintOpacity * 0.45)
    }
    return (model.isDark ? Color.black : Color.white)
      .opacity(model.isDark ? 0.08 : 0.14)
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

/// Native iOS SwiftUI Liquid Glass platform view:
/// - iOS 26+: genuine SwiftUI `GlassEffectContainer` + `.glassEffect(...)`
///   hosted inside a transparent `UIHostingController`.
/// - iOS < 26: graceful native `.ultraThinMaterial` SwiftUI fallback.
final class NativeLiquidGlassPlatformView: NSObject, FlutterPlatformView {
  private let containerView: PassThroughGlassContainerView
  private let model: NativeLiquidGlassModel
  private let hostingController: UIHostingController<NativeGlassSurfaceSwiftUIView>
  private let updateChannel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    let model = NativeLiquidGlassModel()
    self.model = model
    self.containerView = PassThroughGlassContainerView(frame: frame)
    self.hostingController = UIHostingController(
      rootView: NativeGlassSurfaceSwiftUIView(model: model)
    )
    self.updateChannel = FlutterMethodChannel(
      name: "tinta/native_liquid_glass_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    configureTransparentHostingController(hostingController)
    hostingController.view.isUserInteractionEnabled = false
    hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    hostingController.view.frame = containerView.bounds

    containerView.addSubview(hostingController.view)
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
      model.cornerRadius = CGFloat(max(0.0, r.doubleValue))
    }
    if let rawTint = params?["tintColor"] as? NSNumber {
      model.tintColor = Color(tintaArgb: rawTint.intValue)
    } else if params?.keys.contains("tintColor") == true {
      model.tintColor = nil
    }
    if let op = params?["tintOpacity"] as? NSNumber {
      model.tintOpacity = min(1.0, max(0.0, op.doubleValue))
    }
    if let interactive = params?["isInteractive"] as? Bool {
      model.isInteractive = interactive
    }
    if let dark = params?["isDark"] as? Bool {
      model.isDark = dark
    }
    if let capsule = params?["isCapsule"] as? Bool {
      model.isCapsule = capsule
    }
    containerView.overrideUserInterfaceStyle = model.isDark ? .dark : .light
  }

  deinit {
    updateChannel.setMethodCallHandler(nil)
  }
}
