import Flutter
import SwiftUI
import UIKit

/// Interactive container view keeping its hosted SwiftUI view strictly sized
/// to Flutter's assigned `UiKitView` bounds on every layout pass.
private final class InteractiveControlHostingContainerView: UIView {
  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    for subview in subviews {
      subview.frame = bounds
    }
  }
}

// MARK: - Native SwiftUI Liquid Glass Button

private final class NativeIosGlassButtonModel: ObservableObject {
  @Published var title: String = ""
  @Published var sfSymbol: String?
  @Published var shapeKind: String = "capsule"
  @Published var cornerRadius: CGFloat = 18.0
  @Published var tintColor: Color?
  @Published var foregroundColor: Color = .white
  @Published var isDark: Bool = true
  @Published var badgeCount: Int = 0
  @Published var fontSize: CGFloat = 13.0
  @Published var iconSize: CGFloat = 17.0
}

private struct NativeIosGlassButtonSwiftUIView: View {
  @ObservedObject var model: NativeIosGlassButtonModel
  let onTap: () -> Void

  var body: some View {
    ZStack(alignment: .topTrailing) {
      buttonContent
      if model.badgeCount > 0 {
        Text(model.badgeCount > 99 ? "99+" : "\(model.badgeCount)")
          .font(.system(size: 10, weight: .black))
          .foregroundStyle(Color.white)
          .padding(.horizontal, 5)
          .frame(minWidth: 18, minHeight: 18)
          .background(Color(red: 1.0, green: 0.32, blue: 0.32), in: Capsule())
          .overlay(
            Capsule().stroke(
              model.isDark ? Color.black : Color.white,
              lineWidth: 1.5
            )
          )
          .offset(x: 2, y: -2)
          .allowsHitTesting(false)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.clear)
    .preferredColorScheme(model.isDark ? .dark : .light)
  }

  @ViewBuilder
  private var buttonContent: some View {
    // Explicit ZStack so SF Symbol icons & text always render strictly ABOVE
    // the .glassEffect(...) surface with guaranteed visible foregroundStyle.
    ZStack {
      glassBackground
        .zIndex(0)
      rawButton
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .zIndex(1)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  @ViewBuilder
  private var glassBackground: some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      GlassEffectContainer {
        switch model.shapeKind {
        case "circle":
          Circle()
            .fill(Color.clear)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassEffect(buttonGlass, in: Circle())
        case "roundedRect":
          RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
            .fill(Color.clear)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassEffect(
              buttonGlass,
              in: RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
            )
        default:
          Capsule()
            .fill(Color.clear)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassEffect(buttonGlass, in: Capsule())
        }
      }
      .allowsHitTesting(false)
    } else {
      fallbackGlassBackground
    }
    #else
    fallbackGlassBackground
    #endif
  }

  #if compiler(>=6.2)
  @available(iOS 26.0, *)
  private var buttonGlass: Glass {
    if let tint = model.tintColor {
      return .regular.tint(tint.opacity(0.24)).interactive()
    }
    return .regular.interactive()
  }
  #endif

  private var rawButton: some View {
    Button {
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
      onTap()
    } label: {
      HStack(spacing: 5) {
        if let symbol = model.sfSymbol, !symbol.isEmpty {
          Image(systemName: symbol)
            .renderingMode(.template)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: model.iconSize, weight: .semibold))
            .foregroundStyle(model.foregroundColor)
            .opacity(1.0)
        }
        if !model.title.isEmpty {
          Text(model.title)
            .font(.system(size: model.fontSize, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .foregroundStyle(model.foregroundColor)
            .opacity(1.0)
        }
      }
      .padding(.horizontal, model.shapeKind == "circle" ? 0 : 8)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder
  private var fallbackGlassBackground: some View {
    switch model.shapeKind {
    case "circle":
      Circle()
        .fill(.ultraThinMaterial)
        .overlay(
          Circle().strokeBorder(
            Color.white.opacity(model.isDark ? 0.22 : 0.45),
            lineWidth: 0.75
          )
        )
        .allowsHitTesting(false)
    case "roundedRect":
      let shape = RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
      shape
        .fill(.ultraThinMaterial)
        .overlay(
          shape.strokeBorder(
            Color.white.opacity(model.isDark ? 0.22 : 0.45),
            lineWidth: 0.75
          )
        )
        .allowsHitTesting(false)
    default:
      Capsule()
        .fill(.ultraThinMaterial)
        .overlay(
          Capsule().strokeBorder(
            Color.white.opacity(model.isDark ? 0.22 : 0.45),
            lineWidth: 0.75
          )
        )
        .allowsHitTesting(false)
    }
  }
}

final class NativeIosGlassButtonFactory: NSObject, FlutterPlatformViewFactory {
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
    return NativeIosGlassButtonPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }
}

final class NativeIosGlassButtonPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private let model: NativeIosGlassButtonModel
  private let hostingController: UIHostingController<NativeIosGlassButtonSwiftUIView>
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    let channel = FlutterMethodChannel(
      name: "tinta/native_ios_glass_button_\(viewId)",
      binaryMessenger: messenger
    )
    let model = NativeIosGlassButtonModel()
    self.channel = channel
    self.model = model
    self.containerView = InteractiveControlHostingContainerView(frame: frame)
    self.hostingController = UIHostingController(
      rootView: NativeIosGlassButtonSwiftUIView(
        model: model,
        onTap: {
          channel.invokeMethod("onTap", arguments: nil)
        }
      )
    )
    super.init()

    containerView.backgroundColor = .clear
    containerView.isOpaque = false
    configureTransparentHostingController(hostingController)
    hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    hostingController.view.frame = containerView.bounds

    containerView.addSubview(hostingController.view)
    applyParams(args as? [String: Any])

    channel.setMethodCallHandler { [weak self] call, result in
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
    if let title = params?["title"] as? String {
      model.title = title
    }
    if params?.keys.contains("sfSymbol") == true {
      model.sfSymbol = params?["sfSymbol"] as? String
    }
    if let shape = params?["shape"] as? String {
      model.shapeKind = shape
    }
    if let radius = params?["cornerRadius"] as? NSNumber {
      model.cornerRadius = CGFloat(max(0.0, radius.doubleValue))
    }
    if let tint = params?["tintColor"] as? NSNumber {
      model.tintColor = Color(tintaArgb: tint.intValue)
    } else if params?.keys.contains("tintColor") == true {
      model.tintColor = nil
    }
    if let fg = params?["foregroundColor"] as? NSNumber {
      model.foregroundColor = Color(tintaArgb: fg.intValue)
    }
    if let dark = params?["isDark"] as? Bool {
      model.isDark = dark
    }
    if let badge = params?["badgeCount"] as? NSNumber {
      model.badgeCount = max(0, badge.intValue)
    }
    if let fontSize = params?["fontSize"] as? NSNumber {
      model.fontSize = CGFloat(max(9.0, fontSize.doubleValue))
    }
    if let iconSize = params?["iconSize"] as? NSNumber {
      model.iconSize = CGFloat(max(10.0, iconSize.doubleValue))
    }
    containerView.overrideUserInterfaceStyle = model.isDark ? .dark : .light
    containerView.setNeedsLayout()
    hostingController.view.setNeedsLayout()
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }
}

// MARK: - Native SwiftUI Liquid Glass Toggle Switch

private final class NativeIosGlassSwitchModel: ObservableObject {
  @Published var value: Bool = false
  @Published var enabled: Bool = true
  @Published var accentColor: Color = .green
  @Published var isDark: Bool = true
}

private struct NativeIosGlassSwitchSwiftUIView: View {
  @ObservedObject var model: NativeIosGlassSwitchModel
  let onChanged: (Bool) -> Void

  var body: some View {
    Toggle(
      "",
      isOn: Binding(
        get: { model.value },
        set: { newValue in
          guard model.value != newValue else { return }
          model.value = newValue
          onChanged(newValue)
        }
      )
    )
    .labelsHidden()
    .tint(model.accentColor)
    .disabled(!model.enabled)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.clear)
    .preferredColorScheme(model.isDark ? .dark : .light)
  }
}

final class NativeIosGlassSwitchFactory: NSObject, FlutterPlatformViewFactory {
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
    return NativeIosGlassSwitchPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }
}

final class NativeIosGlassSwitchPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private let model: NativeIosGlassSwitchModel
  private let hostingController: UIHostingController<NativeIosGlassSwitchSwiftUIView>
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    let channel = FlutterMethodChannel(
      name: "tinta/native_ios_glass_switch_\(viewId)",
      binaryMessenger: messenger
    )
    let model = NativeIosGlassSwitchModel()
    self.channel = channel
    self.model = model
    self.containerView = InteractiveControlHostingContainerView(frame: frame)
    self.hostingController = UIHostingController(
      rootView: NativeIosGlassSwitchSwiftUIView(
        model: model,
        onChanged: { nextValue in
          channel.invokeMethod("onChanged", arguments: nextValue)
        }
      )
    )
    super.init()

    containerView.backgroundColor = .clear
    containerView.isOpaque = false
    configureTransparentHostingController(hostingController)
    hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    hostingController.view.frame = containerView.bounds

    containerView.addSubview(hostingController.view)
    applyParams(args as? [String: Any])

    channel.setMethodCallHandler { [weak self] call, result in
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
    if let val = params?["value"] as? Bool {
      model.value = val
    }
    if let enabled = params?["enabled"] as? Bool {
      model.enabled = enabled
    }
    if let accent = params?["accentColor"] as? NSNumber {
      model.accentColor = Color(tintaArgb: accent.intValue)
    }
    if let dark = params?["isDark"] as? Bool {
      model.isDark = dark
    }
    containerView.overrideUserInterfaceStyle = model.isDark ? .dark : .light
    containerView.setNeedsLayout()
    hostingController.view.setNeedsLayout()
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }
}

// MARK: - Native SwiftUI Liquid Glass Slider

private final class NativeIosGlassSliderModel: ObservableObject {
  @Published var value: Double = 0.0
  @Published var minValue: Double = 0.0
  @Published var maxValue: Double = 1.0
  @Published var divisions: Int?
  @Published var enabled: Bool = true
  @Published var accentColor: Color = .blue
  @Published var isDark: Bool = true
}

private struct NativeIosGlassSliderSwiftUIView: View {
  @ObservedObject var model: NativeIosGlassSliderModel
  let onChanged: (Double) -> Void
  let onChangeEnd: (Double) -> Void

  private var sliderBinding: Binding<Double> {
    Binding(
      get: { min(max(model.value, model.minValue), max(model.minValue + 0.0001, model.maxValue)) },
      set: { nextValue in
        model.value = nextValue
        onChanged(nextValue)
      }
    )
  }

  var body: some View {
    let upper = max(model.minValue + 0.0001, model.maxValue)
    Group {
      if let div = model.divisions, div > 0 {
        let stepValue = (upper - model.minValue) / Double(div)
        Slider(
          value: sliderBinding,
          in: model.minValue...upper,
          step: stepValue,
          onEditingChanged: { editing in
            if !editing {
              onChangeEnd(model.value)
            }
          }
        )
      } else {
        Slider(
          value: sliderBinding,
          in: model.minValue...upper,
          onEditingChanged: { editing in
            if !editing {
              onChangeEnd(model.value)
            }
          }
        )
      }
    }
    .tint(model.accentColor)
    .disabled(!model.enabled)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.clear)
    .preferredColorScheme(model.isDark ? .dark : .light)
  }
}

final class NativeIosGlassSliderFactory: NSObject, FlutterPlatformViewFactory {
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
    return NativeIosGlassSliderPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }
}

final class NativeIosGlassSliderPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private let model: NativeIosGlassSliderModel
  private let hostingController: UIHostingController<NativeIosGlassSliderSwiftUIView>
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    let channel = FlutterMethodChannel(
      name: "tinta/native_ios_glass_slider_\(viewId)",
      binaryMessenger: messenger
    )
    let model = NativeIosGlassSliderModel()
    self.channel = channel
    self.model = model
    self.containerView = InteractiveControlHostingContainerView(frame: frame)
    self.hostingController = UIHostingController(
      rootView: NativeIosGlassSliderSwiftUIView(
        model: model,
        onChanged: { nextValue in
          channel.invokeMethod("onChanged", arguments: nextValue)
        },
        onChangeEnd: { finalValue in
          channel.invokeMethod("onChangeEnd", arguments: finalValue)
        }
      )
    )
    super.init()

    containerView.backgroundColor = .clear
    containerView.isOpaque = false
    configureTransparentHostingController(hostingController)
    hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    hostingController.view.frame = containerView.bounds

    containerView.addSubview(hostingController.view)
    applyParams(args as? [String: Any])

    channel.setMethodCallHandler { [weak self] call, result in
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
    if let val = params?["value"] as? NSNumber {
      model.value = val.doubleValue
    }
    if let minVal = params?["min"] as? NSNumber {
      model.minValue = minVal.doubleValue
    }
    if let maxVal = params?["max"] as? NSNumber {
      model.maxValue = maxVal.doubleValue
    }
    if let div = params?["divisions"] as? NSNumber {
      model.divisions = div.intValue
    } else if params?.keys.contains("divisions") == true {
      model.divisions = nil
    }
    if let enabled = params?["enabled"] as? Bool {
      model.enabled = enabled
    }
    if let accent = params?["accentColor"] as? NSNumber {
      model.accentColor = Color(tintaArgb: accent.intValue)
    }
    if let dark = params?["isDark"] as? Bool {
      model.isDark = dark
    }
    containerView.overrideUserInterfaceStyle = model.isDark ? .dark : .light
    containerView.setNeedsLayout()
    hostingController.view.setNeedsLayout()
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }
}
