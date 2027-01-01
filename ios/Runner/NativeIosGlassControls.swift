import Flutter
import SwiftUI
import UIKit

/// Interactive container view keeping its hosted SwiftUI view strictly sized
/// to Flutter's assigned `UiKitView` bounds on every layout pass.
private final class InteractiveControlHostingContainerView: UIView {
  var onWindowAttach: (() -> Void)?
  var clipShapeKind: String?
  var targetCornerRadius: CGFloat = 18.0
  private var didRefreshForCurrentWindow = false

  override init(frame: CGRect) {
    super.init(frame: frame)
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

  func applyTransparentShapeMask() {
    backgroundColor = .clear
    isOpaque = false
    layer.backgroundColor = UIColor.clear.cgColor
    layer.shadowOpacity = 0
    layer.borderWidth = 0
    layer.borderColor = nil

    guard let shape = clipShapeKind else {
      clipsToBounds = false
      layer.cornerRadius = 0
      for subview in subviews {
        subview.backgroundColor = .clear
        subview.isOpaque = false
        subview.layer.backgroundColor = UIColor.clear.cgColor
        subview.layer.shadowOpacity = 0
        subview.clipsToBounds = false
        subview.layer.cornerRadius = 0
      }
      return
    }

    let radius: CGFloat
    let curve: CALayerCornerCurve
    switch shape {
    case "circle", "capsule":
      radius = max(0.0, min(bounds.width, bounds.height) * 0.5)
      curve = .circular
    case "roundedRect":
      radius = max(0.0, targetCornerRadius)
      curve = .continuous
    default:
      radius = max(0.0, min(bounds.width, bounds.height) * 0.5)
      curve = .circular
    }

    layer.cornerRadius = radius
    layer.cornerCurve = curve
    // Allow interactive subviews to expand smoothly beyond resting bounds on
    // touch-down & drag stretch without clipping the outer glass bubble.
    clipsToBounds = false
    for subview in subviews {
      subview.backgroundColor = .clear
      subview.isOpaque = false
      subview.layer.backgroundColor = UIColor.clear.cgColor
      subview.layer.shadowOpacity = 0
      subview.layer.borderWidth = 0
      subview.layer.borderColor = nil
      subview.layer.cornerRadius = radius
      subview.layer.cornerCurve = curve
      subview.clipsToBounds = false
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    for subview in subviews {
      if subview.transform.isIdentity {
        subview.frame = bounds
      } else {
        subview.bounds = bounds
        subview.center = CGPoint(x: bounds.midX, y: bounds.midY)
      }
      subview.backgroundColor = .clear
      subview.isOpaque = false
      subview.layer.backgroundColor = UIColor.clear.cgColor
      subview.layer.shadowOpacity = 0
      subview.clipsToBounds = false
    }
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      backgroundColor = .clear
      isOpaque = false
      clipsToBounds = false
      layer.backgroundColor = UIColor.clear.cgColor
      layer.shadowOpacity = 0
      layer.cornerRadius = 0
      for subview in subviews {
        subview.layer.cornerRadius = 0
      }
      return
    }
    #endif
    applyTransparentShapeMask()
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
  @Published var isOled: Bool = false
  @Published var badgeCount: Int = 0
  @Published var fontSize: CGFloat = 13.0
  @Published var iconSize: CGFloat = 17.0
  @Published var glassRefreshID: UUID = UUID()
}

private struct NativeIosLiquidGlassButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(
        x: configuration.isPressed ? 1.07 : 1.0,
        y: configuration.isPressed ? 1.05 : 1.0
      )
      .animation(
        .interactiveSpring(response: 0.28, dampingFraction: 0.68),
        value: configuration.isPressed
      )
  }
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
          .offset(x: -1, y: 1)
          .allowsHitTesting(false)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.clear)
    .preferredColorScheme(model.isDark ? .dark : .light)
  }

  @ViewBuilder
  private var buttonContent: some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      GlassEffectContainer {
        interactiveNativeButton
      }
      .id(model.glassRefreshID)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      fallbackButtonView
    }
    #else
    fallbackButtonView
    #endif
  }

  @available(iOS 26.0, *)
  @ViewBuilder
  private var interactiveNativeButton: some View {
    let baseButton = Button {
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
      onTap()
    } label: {
      buttonLabel
        .background(tintedShapeBackground)
    }
    .buttonStyle(.plain)

    switch model.shapeKind {
    case "circle":
      baseButton
        .contentShape(Circle())
        .glassEffect(.regular.interactive(), in: .circle)
    case "roundedRect":
      let rectShape = RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
      baseButton
        .contentShape(rectShape)
        .glassEffect(.regular.interactive(), in: rectShape)
    default:
      baseButton
        .contentShape(Capsule())
        .glassEffect(.regular.interactive(), in: .capsule)
    }
  }

  @ViewBuilder
  private var tintedShapeBackground: some View {
    if let tint = model.tintColor {
      let fill = tint.opacity(model.isDark ? (model.isOled ? 0.22 : 0.24) : 0.16)
      switch model.shapeKind {
      case "circle":
        Circle().fill(fill)
      case "roundedRect":
        RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous).fill(fill)
      default:
        Capsule().fill(fill)
      }
    } else if model.isOled && model.isDark {
      let fill = Color.black.opacity(0.62)
      switch model.shapeKind {
      case "circle":
        Circle().fill(fill)
      case "roundedRect":
        RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous).fill(fill)
      default:
        Capsule().fill(fill)
      }
    } else {
      Color.clear
    }
  }

  private var fallbackButtonView: some View {
    let contentButton = Button {
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
      onTap()
    } label: {
      buttonLabel
    }
    .buttonStyle(NativeIosLiquidGlassButtonStyle())
    .frame(maxWidth: .infinity, maxHeight: .infinity)

    return ZStack {
      fallbackGlassBackground
        .zIndex(0)
      switch model.shapeKind {
      case "circle":
        contentButton
          .contentShape(Circle())
          .clipShape(Circle())
          .zIndex(1)
      case "roundedRect":
        let shape = RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
        contentButton
          .contentShape(shape)
          .clipShape(shape)
          .zIndex(1)
      default:
        contentButton
          .contentShape(Capsule())
          .clipShape(Capsule())
          .zIndex(1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var buttonLabel: some View {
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
  }

  @ViewBuilder
  private var fallbackGlassBackground: some View {
    let oledDark = model.isOled && model.isDark
    let tintFill = model.tintColor?.opacity(model.isDark ? (oledDark ? 0.20 : 0.22) : 0.16)
      ?? (oledDark ? Color.black.opacity(0.54) : Color.clear)
    let strokeAlpha = model.isDark ? (oledDark ? 0.14 : 0.22) : 0.45
    switch model.shapeKind {
    case "circle":
      Circle()
        .fill(.ultraThinMaterial)
        .overlay(Circle().fill(tintFill))
        .overlay(
          Circle().strokeBorder(
            Color.white.opacity(strokeAlpha),
            lineWidth: 0.75
          )
        )
        .allowsHitTesting(false)
    case "roundedRect":
      let shape = RoundedRectangle(cornerRadius: model.cornerRadius, style: .continuous)
      shape
        .fill(.ultraThinMaterial)
        .overlay(shape.fill(tintFill))
        .overlay(
          shape.strokeBorder(
            Color.white.opacity(strokeAlpha),
            lineWidth: 0.75
          )
        )
        .allowsHitTesting(false)
    default:
      Capsule()
        .fill(.ultraThinMaterial)
        .overlay(Capsule().fill(tintFill))
        .overlay(
          Capsule().strokeBorder(
            Color.white.opacity(strokeAlpha),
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

private final class NativeGlassCapsuleControl: UIControl, UIGestureRecognizerDelegate {
  let effectView = UIVisualEffectView(effect: nil)
  private let tintOverlayView = UIView()
  private let stackView = UIStackView()
  private let iconView = UIImageView()
  private let titleLabel = UILabel()
  private let badgeLabel = UILabel()

  var shapeKind: String = "capsule"
  var targetCornerRadius: CGFloat = 18.0
  var isDark: Bool = true
  var isOled: Bool = false
  var badgeCount: Int = 0
  var tintUIColor: UIColor?
  var foregroundUIColor: UIColor = .white
  var fontSize: CGFloat = 13.0
  var iconSize: CGFloat = 17.0
  var sfSymbol: String?
  var titleText: String = ""
  var onTapAction: (() -> Void)?
  private var panStretchRecognizer: UIPanGestureRecognizer?
  private var longPressStretchRecognizer: UILongPressGestureRecognizer?
  private var isRubberStretched: Bool = false
  private var dragAnchorInSuperview: CGPoint?

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    layer.backgroundColor = UIColor.clear.cgColor
    layer.shadowOpacity = 0
    layer.borderWidth = 0

    effectView.isUserInteractionEnabled = false
    effectView.backgroundColor = .clear
    effectView.isOpaque = false
    effectView.clipsToBounds = true
    effectView.layer.shadowOpacity = 0
    addSubview(effectView)

    tintOverlayView.isUserInteractionEnabled = false
    tintOverlayView.backgroundColor = .clear
    effectView.contentView.addSubview(tintOverlayView)

    stackView.isUserInteractionEnabled = false
    stackView.axis = .horizontal
    stackView.alignment = .center
    stackView.distribution = .fill
    stackView.spacing = 5.0
    effectView.contentView.addSubview(stackView)

    iconView.contentMode = .scaleAspectFit
    iconView.setContentHuggingPriority(.required, for: .horizontal)
    iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

    titleLabel.textAlignment = .center
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.adjustsFontSizeToFitWidth = true
    titleLabel.minimumScaleFactor = 0.72

    stackView.addArrangedSubview(iconView)
    stackView.addArrangedSubview(titleLabel)

    badgeLabel.isUserInteractionEnabled = false
    badgeLabel.textColor = .white
    badgeLabel.backgroundColor = UIColor(red: 1.0, green: 0.32, blue: 0.32, alpha: 1.0)
    badgeLabel.font = UIFont.systemFont(ofSize: 10.0, weight: .black)
    badgeLabel.textAlignment = .center
    badgeLabel.clipsToBounds = true
    badgeLabel.isHidden = true
    addSubview(badgeLabel)

    addTarget(self, action: #selector(handleTouchUpInside), for: .touchUpInside)

    let press = UILongPressGestureRecognizer(target: self, action: #selector(handleCapsuleTouchPress(_:)))
    press.minimumPressDuration = 0.0
    press.cancelsTouchesInView = false
    press.delegate = self
    addGestureRecognizer(press)
    longPressStretchRecognizer = press

    let pan = UIPanGestureRecognizer(target: self, action: #selector(handleCapsulePan(_:)))
    pan.cancelsTouchesInView = false
    pan.delegate = self
    addGestureRecognizer(pan)
    panStretchRecognizer = pan
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  ) -> Bool {
    return true
  }

  private func animateTouchDownStretch() {
    if !isRubberStretched {
      isRubberStretched = true
    }
    UIView.animate(
      withDuration: 0.22,
      delay: 0,
      usingSpringWithDamping: 0.72,
      initialSpringVelocity: 0.6,
      options: [.allowUserInteraction, .beginFromCurrentState]
    ) {
      self.transform = CGAffineTransform(scaleX: 1.07, y: 1.07)
    }
  }

  private func animateDragDeformation(dx: CGFloat, dy: CGFloat) {
    let shiftX = 3.5 * (dx / (abs(dx) + 32.0))
    let shiftY = 3.5 * (dy / (abs(dy) + 32.0))
    UIView.animate(
      withDuration: 0.16,
      delay: 0,
      usingSpringWithDamping: 0.72,
      initialSpringVelocity: 0.6,
      options: [.allowUserInteraction, .beginFromCurrentState]
    ) {
      self.transform = CGAffineTransform(translationX: shiftX, y: shiftY)
        .scaledBy(x: 1.07, y: 1.07)
    }
  }

  private func animateElasticRelease(emitHaptic: Bool) {
    let wasStretched = isRubberStretched
    isRubberStretched = false
    dragAnchorInSuperview = nil
    if emitHaptic && wasStretched {
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    UIView.animate(
      withDuration: 0.32,
      delay: 0,
      usingSpringWithDamping: 0.72,
      initialSpringVelocity: 0.6,
      options: [.allowUserInteraction, .beginFromCurrentState]
    ) {
      self.transform = .identity
    }
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesBegan(touches, with: event)
    if let touch = touches.first {
      dragAnchorInSuperview = touch.location(in: superview ?? self)
    }
    animateTouchDownStretch()
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesMoved(touches, with: event)
    guard let touch = touches.first, let anchor = dragAnchorInSuperview else { return }
    let current = touch.location(in: superview ?? self)
    animateDragDeformation(dx: current.x - anchor.x, dy: current.y - anchor.y)
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesEnded(touches, with: event)
    animateElasticRelease(emitHaptic: true)
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesCancelled(touches, with: event)
    animateElasticRelease(emitHaptic: false)
  }

  @objc private func handleCapsuleTouchPress(_ recognizer: UILongPressGestureRecognizer) {
    let host = superview ?? self
    switch recognizer.state {
    case .began:
      dragAnchorInSuperview = recognizer.location(in: host)
      animateTouchDownStretch()
    case .changed:
      guard let anchor = dragAnchorInSuperview else { return }
      let pt = recognizer.location(in: host)
      animateDragDeformation(dx: pt.x - anchor.x, dy: pt.y - anchor.y)
    case .ended:
      animateElasticRelease(emitHaptic: true)
    case .cancelled, .failed:
      animateElasticRelease(emitHaptic: false)
    default:
      break
    }
  }

  @objc private func handleCapsulePan(_ recognizer: UIPanGestureRecognizer) {
    let host = superview ?? self
    switch recognizer.state {
    case .began, .changed:
      let tr = recognizer.translation(in: host)
      if !isRubberStretched {
        animateTouchDownStretch()
      }
      animateDragDeformation(dx: tr.x, dy: tr.y)
    case .ended:
      animateElasticRelease(emitHaptic: true)
    case .cancelled, .failed:
      animateElasticRelease(emitHaptic: false)
    default:
      break
    }
  }

  @objc private func handleTouchUpInside() {
    animateElasticRelease(emitHaptic: true)
    onTapAction?()
  }

  func refreshAppearance(forceRebind: Bool = false) {
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    overrideUserInterfaceStyle = style
    effectView.overrideUserInterfaceStyle = style

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      if forceRebind {
        effectView.effect = nil
      }
      let glass = UIGlassEffect(style: .regular)
      glass.isInteractive = true
      glass.tintColor = (isOled && isDark)
        ? UIColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 0.62)
        : nil
      effectView.effect = glass
      effectView.contentView.backgroundColor = .clear
      switch shapeKind {
      case "circle":
        effectView.cornerConfiguration = .capsule()
      case "roundedRect":
        effectView.cornerConfiguration = .uniformCorners(radius: .fixed(Double(targetCornerRadius)))
      default:
        effectView.cornerConfiguration = .capsule()
      }
      effectView.layer.borderWidth = 0
      effectView.layer.borderColor = nil
    } else {
      applyLegacyBlur()
    }
    #else
    applyLegacyBlur()
    #endif

    if let tint = tintUIColor {
      tintOverlayView.backgroundColor = tint.withAlphaComponent(isDark ? 0.24 : 0.16)
    } else {
      tintOverlayView.backgroundColor = .clear
    }

    if let sym = sfSymbol, !sym.isEmpty {
      let cfg = UIImage.SymbolConfiguration(pointSize: iconSize, weight: .semibold)
      iconView.image = UIImage(systemName: sym, withConfiguration: cfg)?.withRenderingMode(.alwaysTemplate)
      iconView.tintColor = foregroundUIColor
      iconView.isHidden = false
    } else {
      iconView.image = nil
      iconView.isHidden = true
    }

    if !titleText.isEmpty {
      titleLabel.text = titleText
      titleLabel.font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
      titleLabel.textColor = foregroundUIColor
      titleLabel.isHidden = false
    } else {
      titleLabel.text = nil
      titleLabel.isHidden = true
    }

    if badgeCount > 0 {
      badgeLabel.text = badgeCount > 99 ? "99+" : "\(badgeCount)"
      badgeLabel.isHidden = false
    } else {
      badgeLabel.isHidden = true
    }

    setNeedsLayout()
  }

  private func applyLegacyBlur() {
    let oledDark = isOled && isDark
    effectView.effect = UIBlurEffect(
      style: isDark
        ? (oledDark ? .systemChromeMaterialDark : .systemUltraThinMaterialDark)
        : .systemUltraThinMaterialLight
    )
    effectView.contentView.backgroundColor = oledDark
      ? UIColor.black.withAlphaComponent(0.54)
      : .clear
    effectView.layer.borderWidth = 0.75
    effectView.layer.borderColor = UIColor.white
      .withAlphaComponent(isDark ? (oledDark ? 0.14 : 0.22) : 0.45)
      .cgColor
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let b = bounds
    guard b.width > 0, b.height > 0 else { return }

    let r: CGFloat
    let curve: CALayerCornerCurve
    switch shapeKind {
    case "circle", "capsule":
      r = max(0.0, min(b.width, b.height) * 0.5)
      curve = .circular
    case "roundedRect":
      r = max(0.0, targetCornerRadius)
      curve = .continuous
    default:
      r = max(0.0, min(b.width, b.height) * 0.5)
      curve = .circular
    }

    layer.cornerRadius = r
    layer.cornerCurve = curve
    clipsToBounds = false

    effectView.frame = b
    effectView.layer.cornerRadius = r
    effectView.layer.cornerCurve = curve
    effectView.clipsToBounds = true

    tintOverlayView.frame = effectView.contentView.bounds

    let hPad: CGFloat = (shapeKind == "circle") ? 0.0 : 8.0
    let maxContentW = max(1.0, b.width - hPad * 2.0)
    let fitted = stackView.systemLayoutSizeFitting(
      CGSize(width: maxContentW, height: b.height),
      withHorizontalFittingPriority: .fittingSizeLevel,
      verticalFittingPriority: .fittingSizeLevel
    )
    let w = min(maxContentW, fitted.width)
    let h = min(b.height, fitted.height)
    stackView.frame = CGRect(
      x: (b.width - w) * 0.5,
      y: (b.height - h) * 0.5,
      width: w,
      height: h
    )

    if !badgeLabel.isHidden {
      badgeLabel.sizeToFit()
      let bw = max(18.0, badgeLabel.bounds.width + 8.0)
      let bh: CGFloat = 18.0
      badgeLabel.frame = CGRect(x: b.width - bw - 1.0, y: 1.0, width: bw, height: bh)
      badgeLabel.layer.cornerRadius = bh * 0.5
    }
  }
}

final class NativeIosGlassButtonPlatformView: NSObject, FlutterPlatformView {
  private let containerView: InteractiveControlHostingContainerView
  private let model: NativeIosGlassButtonModel
  private let hostingController: UIHostingController<NativeIosGlassButtonSwiftUIView>?
  private let pillControl: NativeGlassCapsuleControl?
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

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      let controller = UIHostingController(
        rootView: NativeIosGlassButtonSwiftUIView(
          model: model,
          onTap: {
            channel.invokeMethod("onTap", arguments: nil)
          }
        )
      )
      self.hostingController = controller
      self.pillControl = nil
    } else {
      self.hostingController = nil
      self.pillControl = NativeGlassCapsuleControl(frame: frame)
    }
    #else
    self.hostingController = nil
    self.pillControl = NativeGlassCapsuleControl(frame: frame)
    #endif

    super.init()

    containerView.backgroundColor = .clear
    containerView.isOpaque = false
    containerView.clipsToBounds = false
    containerView.layer.backgroundColor = UIColor.clear.cgColor
    containerView.layer.shadowOpacity = 0

    if let controller = hostingController {
      configureTransparentHostingController(controller)
      controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      controller.view.frame = containerView.bounds
      containerView.addSubview(controller.view)
      containerView.onWindowAttach = { [weak self] in
        guard let self = self else { return }
        self.model.glassRefreshID = UUID()
        self.containerView.setNeedsLayout()
        self.hostingController?.view.setNeedsLayout()
        self.hostingController?.view.layoutIfNeeded()
      }
    } else if let control = pillControl {
      control.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      control.frame = containerView.bounds
      control.onTapAction = { [weak self] in
        self?.channel.invokeMethod("onTap", arguments: nil)
      }
      containerView.addSubview(control)
      containerView.onWindowAttach = { [weak self] in
        self?.pillControl?.refreshAppearance(forceRebind: true)
      }
    }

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
    let apply = { [weak self] in
      guard let self = self else { return }
      if let title = params?["title"] as? String {
        self.model.title = title
        self.pillControl?.titleText = title
      }
      if params?.keys.contains("sfSymbol") == true {
        let sym = params?["sfSymbol"] as? String
        self.model.sfSymbol = sym
        self.pillControl?.sfSymbol = sym
      }
      if let shape = params?["shape"] as? String {
        self.model.shapeKind = shape
        self.containerView.clipShapeKind = shape
        self.pillControl?.shapeKind = shape
      }
      if let radius = params?["cornerRadius"] as? NSNumber {
        let r = CGFloat(max(0.0, radius.doubleValue))
        self.model.cornerRadius = r
        self.containerView.targetCornerRadius = r
        self.pillControl?.targetCornerRadius = r
      }
      if let tint = params?["tintColor"] as? NSNumber {
        let argb = tint.intValue
        self.model.tintColor = Color(tintaArgb: argb)
        self.pillControl?.tintUIColor = UIColor(tintaArgb: argb)
      } else if params?.keys.contains("tintColor") == true {
        self.model.tintColor = nil
        self.pillControl?.tintUIColor = nil
      }
      if let fg = params?["foregroundColor"] as? NSNumber {
        let argb = fg.intValue
        self.model.foregroundColor = Color(tintaArgb: argb)
        self.pillControl?.foregroundUIColor = UIColor(tintaArgb: argb)
      }
      if let dark = params?["isDark"] as? Bool {
        self.model.isDark = dark
        self.pillControl?.isDark = dark
      }
      if let oled = params?["isOled"] as? Bool {
        self.model.isOled = oled
        self.pillControl?.isOled = oled
      }
      if let badge = params?["badgeCount"] as? NSNumber {
        let count = max(0, badge.intValue)
        self.model.badgeCount = count
        self.pillControl?.badgeCount = count
      }
      if let fontSize = params?["fontSize"] as? NSNumber {
        let fs = CGFloat(max(9.0, fontSize.doubleValue))
        self.model.fontSize = fs
        self.pillControl?.fontSize = fs
      }
      if let iconSize = params?["iconSize"] as? NSNumber {
        let isz = CGFloat(max(10.0, iconSize.doubleValue))
        self.model.iconSize = isz
        self.pillControl?.iconSize = isz
      }
      let style: UIUserInterfaceStyle = self.model.isDark ? .dark : .light
      self.containerView.overrideUserInterfaceStyle = style
      self.hostingController?.view.overrideUserInterfaceStyle = style
      self.pillControl?.refreshAppearance(forceRebind: false)
      self.containerView.setNeedsLayout()
      self.hostingController?.view.setNeedsLayout()
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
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

final class NativeIosGlassSwitchPlatformView: NSObject, FlutterPlatformView, UIGestureRecognizerDelegate {
  private let containerView: InteractiveControlHostingContainerView
  private let uiSwitch: UISwitch
  private let channel: FlutterMethodChannel
  private var isDark: Bool = true
  private var panStartValue: Bool = false
  private var panRecognizer: UIPanGestureRecognizer?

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
    self.channel = channel
    self.containerView = InteractiveControlHostingContainerView(frame: frame)
    self.uiSwitch = UISwitch(frame: .zero)
    super.init()

    containerView.backgroundColor = .clear
    containerView.isOpaque = false
    containerView.clipsToBounds = false
    containerView.layer.backgroundColor = UIColor.clear.cgColor
    containerView.layer.shadowOpacity = 0

    uiSwitch.translatesAutoresizingMaskIntoConstraints = false
    uiSwitch.addTarget(self, action: #selector(handleSwitchChanged(_:)), for: .valueChanged)
    containerView.addSubview(uiSwitch)
    NSLayoutConstraint.activate([
      uiSwitch.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
      uiSwitch.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
    ])

    let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSwitchPan(_:)))
    pan.cancelsTouchesInView = false
    pan.delegate = self
    containerView.addGestureRecognizer(pan)
    panRecognizer = pan

    applyParams(args as? [String: Any], animated: false)

    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.applyParams(call.arguments as? [String: Any], animated: true)
      result(nil)
    }
  }

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  ) -> Bool {
    return true
  }

  @objc private func handleSwitchPan(_ recognizer: UIPanGestureRecognizer) {
    guard uiSwitch.isEnabled else { return }
    switch recognizer.state {
    case .began:
      panStartValue = uiSwitch.isOn
      UIView.animate(
        withDuration: 0.18,
        delay: 0,
        usingSpringWithDamping: 0.70,
        initialSpringVelocity: 0.4,
        options: [.allowUserInteraction, .beginFromCurrentState]
      ) {
        self.uiSwitch.transform = CGAffineTransform(scaleX: 1.07, y: 1.04)
      }
    case .changed:
      let dx = recognizer.translation(in: containerView).x
      let targetOn: Bool?
      if dx >= 10.0 {
        targetOn = true
      } else if dx <= -10.0 {
        targetOn = false
      } else {
        targetOn = nil
      }
      if let next = targetOn, next != uiSwitch.isOn {
        uiSwitch.setOn(next, animated: true)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        channel.invokeMethod("onChanged", arguments: next)
      }
    case .ended, .cancelled, .failed:
      let vx = recognizer.velocity(in: containerView).x
      let dx = recognizer.translation(in: containerView).x
      if abs(vx) > 180.0 {
        let next = vx > 0
        if next != uiSwitch.isOn {
          uiSwitch.setOn(next, animated: true)
          UIImpactFeedbackGenerator(style: .light).impactOccurred()
          channel.invokeMethod("onChanged", arguments: next)
        }
      } else if abs(dx) >= 10.0 {
        let next = dx > 0
        if next != uiSwitch.isOn {
          uiSwitch.setOn(next, animated: true)
          UIImpactFeedbackGenerator(style: .light).impactOccurred()
          channel.invokeMethod("onChanged", arguments: next)
        }
      }
      UIView.animate(
        withDuration: 0.28,
        delay: 0,
        usingSpringWithDamping: 0.65,
        initialSpringVelocity: 0.5,
        options: [.allowUserInteraction, .beginFromCurrentState]
      ) {
        self.uiSwitch.transform = .identity
      }
    default:
      break
    }
  }

  @objc private func handleSwitchChanged(_ sender: UISwitch) {
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    channel.invokeMethod("onChanged", arguments: sender.isOn)
  }

  func view() -> UIView {
    return containerView
  }

  private func applyParams(_ params: [String: Any]?, animated: Bool) {
    if let val = params?["value"] as? Bool, uiSwitch.isOn != val {
      uiSwitch.setOn(val, animated: animated)
    }
    if let enabled = params?["enabled"] as? Bool {
      uiSwitch.isEnabled = enabled
    }
    if let accent = params?["accentColor"] as? NSNumber {
      uiSwitch.onTintColor = UIColor(tintaArgb: accent.intValue)
    }
    if let dark = params?["isDark"] as? Bool {
      isDark = dark
    }
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    uiSwitch.overrideUserInterfaceStyle = style
  }

  deinit {
    uiSwitch.removeTarget(self, action: #selector(handleSwitchChanged(_:)), for: .valueChanged)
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
