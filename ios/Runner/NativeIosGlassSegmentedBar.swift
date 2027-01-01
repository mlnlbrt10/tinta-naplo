import Flutter
import SwiftUI
import UIKit

private struct NativeGlassSegmentItem: Identifiable, Equatable {
  let id: Int
  let label: String
  let subLabel: String?
  let sfSymbol: String?
  let isHighlighted: Bool
}

private final class NativeIosGlassSegmentedBarModel: ObservableObject {
  @Published var selectedIndex: Int = 0
  @Published var items: [NativeGlassSegmentItem] = []
  @Published var accentColor: Color = .white
  @Published var isDark: Bool = true
  @Published var fontSize: CGFloat = 13.0
  @Published var height: CGFloat = 44.0
  @Published var isCapsuleTrack: Bool = false
  @Published var equalFlex: Bool = false
  @Published var glassRefreshID: UUID = UUID()
}

/// Strictly transparent container keeping the hosted native SwiftUI Liquid Glass
/// segmented bar pinned to Flutter's assigned bounds with zero clipping on
/// iOS 26+ so specular rims and interactive refraction fringes stay intact.
private final class GlassSegmentedBarHostingContainerView: UIView {
  var onWindowAttach: (() -> Void)?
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
      self.setNeedsLayout()
      self.layoutIfNeeded()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    layer.shadowOpacity = 0
    layer.borderWidth = 0
    layer.borderColor = nil

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      layer.cornerRadius = 0
      clipsToBounds = false
      for subview in subviews {
        subview.frame = bounds
        subview.backgroundColor = .clear
        subview.isOpaque = false
        subview.layer.backgroundColor = UIColor.clear.cgColor
        subview.layer.shadowOpacity = 0
        subview.layer.cornerRadius = 0
        subview.clipsToBounds = false
      }
      return
    }
    #endif

    let radius = max(0.0, min(bounds.width, bounds.height) * 0.5)
    layer.cornerRadius = radius
    layer.cornerCurve = .circular
    clipsToBounds = true
    for subview in subviews {
      subview.frame = bounds
      subview.backgroundColor = .clear
      subview.isOpaque = false
      subview.layer.backgroundColor = UIColor.clear.cgColor
      subview.layer.shadowOpacity = 0
      subview.layer.cornerRadius = radius
      subview.layer.cornerCurve = .circular
      subview.clipsToBounds = true
    }
  }
}

/// Fixed, uniformly full-width native SwiftUI Liquid Glass segmented bar
/// matching the bottom navigation bar (`NativeIosGlassTabBar`) 1:1 on iOS 26+.
private struct NativeIosGlassSegmentedBarSwiftUIView: View {
  @ObservedObject var model: NativeIosGlassSegmentedBarModel
  let onSelect: (Int) -> Void

  @Namespace private var selectionNamespace
  @State private var dragIndex: Int?
  @State private var dragLocationX: CGFloat?
  @State private var dragVelocityStretch: CGFloat = 0.0
  @State private var dragTranslation: CGSize = .zero
  @State private var isScrubbing: Bool = false

  private var highlightedIndex: Int {
    let count = max(1, model.items.count)
    return min(max(0, dragIndex ?? model.selectedIndex), count - 1)
  }

  private struct SegmentLayout {
    let fontSize: CGFloat
    let slotWidths: [CGFloat]
    let slotOrigins: [CGFloat]
    let contentWidth: CGFloat

    func slotIndex(atContentX x: CGFloat) -> Int {
      guard !slotWidths.isEmpty else { return 0 }
      let clampedX = max(0.0, x)
      var acc: CGFloat = 0.0
      for (idx, w) in slotWidths.enumerated() {
        if clampedX < acc + w || idx == slotWidths.count - 1 {
          return idx
        }
        acc += w
      }
      return slotWidths.count - 1
    }

    func centerX(for idx: Int) -> CGFloat {
      guard idx >= 0, idx < slotWidths.count, idx < slotOrigins.count else { return 0.0 }
      return slotOrigins[idx] + slotWidths[idx] * 0.5
    }

    func width(for idx: Int) -> CGFloat {
      guard idx >= 0, idx < slotWidths.count else { return 44.0 }
      return slotWidths[idx]
    }
  }

  private func measureNaturalWidths(fontSize: CGFloat, padH: CGFloat) -> [CGFloat] {
    let boldFont = UIFont.systemFont(ofSize: fontSize, weight: .bold)
    let subFont = UIFont.systemFont(ofSize: max(9.5, fontSize - 2.0), weight: .bold)
    return model.items.map { item in
      if let sub = item.subLabel, !sub.isEmpty {
        let topW = ceil((item.label as NSString).size(withAttributes: [.font: boldFont]).width)
        let subW = ceil((sub as NSString).size(withAttributes: [.font: subFont]).width)
        return max(32.0, max(topW, subW) + padH * 2.0)
      }
      let textW: CGFloat = item.label.isEmpty
        ? 0.0
        : ceil((item.label as NSString).size(withAttributes: [.font: boldFont]).width)
      let hasIcon = item.sfSymbol.map { !$0.isEmpty } ?? false
      let iconW: CGFloat = hasIcon
        ? (max(12.0, fontSize + 1.0) + (item.label.isEmpty ? 0.0 : 4.0))
        : 0.0
      return max(32.0, textW + iconW + padH * 2.0)
    }
  }

  private func makeOrigins(for widths: [CGFloat]) -> [CGFloat] {
    var origins: [CGFloat] = []
    origins.reserveCapacity(widths.count)
    var acc: CGFloat = 0.0
    for w in widths {
      origins.append(acc)
      acc += w
    }
    return origins
  }

  /// Always computes fixed slot widths spanning the exact full `innerWidth`
  /// (no horizontal scrolling).
  private func computeSegmentLayout(innerWidth: CGFloat) -> SegmentLayout {
    let count = model.items.count
    guard count > 0 else {
      return SegmentLayout(
        fontSize: max(11.5, min(model.fontSize, 13.5)),
        slotWidths: [],
        slotOrigins: [],
        contentWidth: innerWidth
      )
    }

    if model.equalFlex {
      let slotW = max(1.0, innerWidth / CGFloat(count))
      var resolvedFont = min(max(12.0, model.fontSize), 13.5)
      let maxLabelW = max(16.0, slotW - 8.0)
      while resolvedFont > 10.0 {
        let font = UIFont.systemFont(ofSize: resolvedFont, weight: .bold)
        let widest = model.items.map {
          ceil(($0.label as NSString).size(withAttributes: [.font: font]).width)
        }.max() ?? 0.0
        if widest <= maxLabelW { break }
        resolvedFont -= 0.5
      }
      let widths = Array(repeating: slotW, count: count)
      return SegmentLayout(
        fontSize: resolvedFont,
        slotWidths: widths,
        slotOrigins: makeOrigins(for: widths),
        contentWidth: innerWidth
      )
    }

    var candidateFont = min(max(12.0, model.fontSize), 13.5)
    while candidateFont >= 10.5 - 0.01 {
      let padH: CGFloat = candidateFont >= 12.5 ? 9.0 : (candidateFont >= 11.5 ? 7.0 : 5.0)
      let widths = measureNaturalWidths(fontSize: candidateFont, padH: padH)
      let total = widths.reduce(0.0, +)
      if total <= innerWidth + 0.5 {
        let extraPerItem = max(0.0, innerWidth - total) / CGFloat(count)
        let finalWidths = widths.map { $0 + extraPerItem }
        return SegmentLayout(
          fontSize: candidateFont,
          slotWidths: finalWidths,
          slotOrigins: makeOrigins(for: finalWidths),
          contentWidth: innerWidth
        )
      }
      candidateFont -= 0.5
    }

    let minFont: CGFloat = 10.5
    let rawWidths = measureNaturalWidths(fontSize: minFont, padH: 5.0)
    let rawTotal = max(1.0, rawWidths.reduce(0.0, +))
    let scale = innerWidth / rawTotal
    let scaledWidths = rawWidths.map { max(1.0, $0 * scale) }
    return SegmentLayout(
      fontSize: minFont,
      slotWidths: scaledWidths,
      slotOrigins: makeOrigins(for: scaledWidths),
      contentWidth: innerWidth
    )
  }

  var body: some View {
    GeometryReader { geo in
      let totalWidth = max(1.0, geo.size.width)
      let targetHeight = max(32.0, model.height)
      let barHeight = max(1.0, geo.size.height > 0 ? min(targetHeight, geo.size.height) : targetHeight)
      let inset: CGFloat = 3.0
      let innerWidth = max(1.0, totalWidth - inset * 2.0)
      let layout = computeSegmentLayout(innerWidth: innerWidth)
      let isWideBar = totalWidth >= 180.0
      let outerStretchX: CGFloat = isScrubbing ? (isWideBar ? 1.018 : 1.045) : 1.0
      let outerStretchY: CGFloat = isScrubbing ? (isWideBar ? 1.028 : 1.045) : 1.0
      let shiftX: CGFloat = isScrubbing
        ? (2.5 * (dragTranslation.width / (abs(dragTranslation.width) + 32.0)))
        : 0.0
      let shiftY: CGFloat = isScrubbing
        ? (2.5 * (dragTranslation.height / (abs(dragTranslation.height) + 32.0)))
        : 0.0

      containerBody(
        totalWidth: totalWidth,
        barHeight: barHeight,
        inset: inset,
        layout: layout
      )
      .scaleEffect(x: outerStretchX, y: outerStretchY)
      .offset(x: shiftX, y: shiftY)
      .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.72), value: isScrubbing)
      .contentShape(Capsule())
      .simultaneousGesture(
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
          .onChanged { value in
            guard !model.items.isEmpty else { return }
            dragTranslation = value.translation
            if !isScrubbing {
              UIImpactFeedbackGenerator(style: .light).impactOccurred()
              withAnimation(.interactiveSpring(response: 0.26, dampingFraction: 0.56)) {
                isScrubbing = true
              }
            }

            let prevX = dragLocationX ?? value.location.x
            let deltaX = value.location.x - prevX
            dragLocationX = value.location.x
            dragVelocityStretch = min(0.14, abs(deltaX) * 0.010)

            let clampedX = min(max(0.0, value.location.x - inset), innerWidth - 0.01)
            let idx = layout.slotIndex(atContentX: clampedX)
            if dragIndex != idx {
              withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
                dragIndex = idx
              }
              UISelectionFeedbackGenerator().selectionChanged()
            }
          }
          .onEnded { value in
            guard !model.items.isEmpty else {
              dragIndex = nil
              dragLocationX = nil
              dragVelocityStretch = 0.0
              dragTranslation = .zero
              isScrubbing = false
              return
            }
            let clampedX = min(max(0.0, value.location.x - inset), innerWidth - 0.01)
            let idx = layout.slotIndex(atContentX: clampedX)
            let shouldCommit = model.selectedIndex != idx
            withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
              dragIndex = nil
              dragLocationX = nil
              dragVelocityStretch = 0.0
              dragTranslation = .zero
              isScrubbing = false
              if shouldCommit {
                model.selectedIndex = idx
              }
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onSelect(idx)
          }
      )
      .frame(width: totalWidth, height: barHeight, alignment: .center)
      .frame(width: totalWidth, height: max(barHeight, geo.size.height), alignment: .center)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.clear)
    .preferredColorScheme(model.isDark ? .dark : .light)
  }

  private func rubberBandEdgeOffset(rawCenter: CGFloat, minCenter: CGFloat, maxCenter: CGFloat) -> CGFloat {
    if rawCenter < minCenter {
      let over = minCenter - rawCenter
      return minCenter - (12.0 * (over / (over + 54.0)))
    }
    if rawCenter > maxCenter {
      let over = rawCenter - maxCenter
      return maxCenter + (12.0 * (over / (over + 54.0)))
    }
    return rawCenter
  }

  @ViewBuilder
  private func containerBody(
    totalWidth: CGFloat,
    barHeight: CGFloat,
    inset: CGFloat,
    layout: SegmentLayout
  ) -> some View {
    let innerHeight = max(26.0, barHeight - inset * 2.0)
    let activeSlotWidth = layout.width(for: highlightedIndex)
    let firstHalf = layout.width(for: 0) * 0.5
    let lastHalf = layout.width(for: max(0, model.items.count - 1)) * 0.5
    let minCenter = inset + firstHalf
    let maxCenter = inset + layout.contentWidth - lastHalf
    let targetSlotCenter = inset + layout.centerX(for: highlightedIndex)
    let liveCenter: CGFloat = {
      if isScrubbing, let lx = dragLocationX {
        return rubberBandEdgeOffset(rawCenter: lx, minCenter: minCenter, maxCenter: maxCenter)
      }
      return targetSlotCenter
    }()
    let edgePullStretch: CGFloat = {
      guard isScrubbing, let lx = dragLocationX else { return 0.0 }
      if lx < minCenter {
        return min(0.10, (minCenter - lx) * 0.0025)
      }
      if lx > maxCenter {
        return min(0.10, (lx - maxCenter) * 0.0025)
      }
      return 0.0
    }()
    let stretchX = 1.0 + (isScrubbing ? max(0.03, dragVelocityStretch + edgePullStretch) : 0.0)
    let stretchY = 1.0 + (isScrubbing ? 0.04 : 0.0)

    ZStack(alignment: .leading) {
      #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        // Outer crystal-clear iOS 26 Liquid Glass capsule matching UITabBar
        // refraction and specular rims inside its own GlassEffectContainer.
        GlassEffectContainer {
          Capsule()
            .fill(Color.clear)
            .glassEffect(.regular.interactive(), in: .capsule)
            .frame(width: totalWidth, height: barHeight)
        }
        .id(model.glassRefreshID)
        .allowsHitTesting(false)
        .zIndex(0)

        // Single persistent selection pill in its own GlassEffectContainer
        // using clear glass to avoid double-frosting over the outer bar while
        // preserving smooth 120Hz spring glide and drag-stretch physics.
        GlassEffectContainer(spacing: 8) {
          if !model.items.isEmpty {
            activeDroplet
              .frame(width: activeSlotWidth, height: innerHeight)
              .scaleEffect(x: stretchX, y: stretchY)
              .position(x: liveCenter, y: barHeight * 0.5)
          }
        }
        .id(model.glassRefreshID)
        .frame(width: totalWidth, height: barHeight)
        .allowsHitTesting(false)
        .zIndex(1)
      } else {
        fallbackTrack(
          totalWidth: totalWidth,
          barHeight: barHeight,
          inset: inset,
          layout: layout,
          innerHeight: innerHeight
        )
        .zIndex(0)
      }
      #else
      fallbackTrack(
        totalWidth: totalWidth,
        barHeight: barHeight,
        inset: inset,
        layout: layout,
        innerHeight: innerHeight
      )
      .zIndex(0)
      #endif

      segmentRow(layout: layout, innerHeight: innerHeight)
        .padding(.horizontal, inset)
        .frame(width: totalWidth, height: barHeight)
        .allowsHitTesting(false)
        .zIndex(2)
    }
    .frame(width: totalWidth, height: barHeight)
  }

  @ViewBuilder
  private func segmentLabelView(item: NativeGlassSegmentItem, fontSize: CGFloat) -> some View {
    let isSelected = item.id == highlightedIndex
    let selectedColor: Color = model.isDark ? .white : .black
    let unselectedColor: Color = item.isHighlighted
      ? model.accentColor
      : (model.isDark ? .white.opacity(0.72) : .black.opacity(0.62))
    let fgColor: Color = isSelected ? selectedColor : unselectedColor

    Group {
      if let sub = item.subLabel, !sub.isEmpty {
        VStack(spacing: 1) {
          Text(item.label)
            .font(.system(size: fontSize, weight: isSelected ? .bold : .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .foregroundStyle(fgColor)
          Text(sub)
            .font(.system(size: max(9.5, fontSize - 2.0), weight: isSelected ? .bold : .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .foregroundStyle(isSelected ? selectedColor.opacity(0.92) : unselectedColor)
        }
      } else {
        let hasIcon = item.sfSymbol.map { !$0.isEmpty } ?? false
        HStack(spacing: (hasIcon && !item.label.isEmpty) ? 4 : 0) {
          if let symbol = item.sfSymbol, !symbol.isEmpty {
            Image(systemName: symbol)
              .renderingMode(.template)
              .symbolRenderingMode(.monochrome)
              .font(.system(size: max(12.0, fontSize + 1.0), weight: isSelected ? .bold : .semibold))
              .foregroundStyle(fgColor)
          }
          if !item.label.isEmpty {
            Text(item.label)
              .font(.system(size: fontSize, weight: isSelected ? .bold : .semibold))
              .lineLimit(1)
              .minimumScaleFactor(0.72)
              .foregroundStyle(fgColor)
          }
        }
        .padding(.horizontal, 4)
      }
    }
    .foregroundStyle(fgColor)
  }

  @ViewBuilder
  private func segmentRow(layout: SegmentLayout, innerHeight: CGFloat) -> some View {
    HStack(spacing: 0) {
      ForEach(model.items) { item in
        segmentLabelView(item: item, fontSize: layout.fontSize)
          .frame(width: layout.width(for: item.id), height: innerHeight)
      }
    }
  }

  @ViewBuilder
  private var activeDroplet: some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      Capsule()
        .fill(model.isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.68))
        .glassEffect(.clear.interactive(), in: .capsule)
        .glassEffectID("selected_pill", in: selectionNamespace)
    } else {
      fallbackDroplet
    }
    #else
    fallbackDroplet
    #endif
  }

  @ViewBuilder
  private func fallbackTrack(
    totalWidth: CGFloat,
    barHeight: CGFloat,
    inset: CGFloat,
    layout: SegmentLayout,
    innerHeight: CGFloat
  ) -> some View {
    let activeOrigin = highlightedIndex < layout.slotOrigins.count
      ? layout.slotOrigins[highlightedIndex]
      : 0.0
    ZStack(alignment: .leading) {
      Capsule()
        .fill(.ultraThinMaterial)
        .overlay(
          Capsule()
            .strokeBorder(
              Color.white.opacity(model.isDark ? (model.isCapsuleTrack ? 0.22 : 0.16) : 0.45),
              lineWidth: 0.75
            )
        )
        .frame(width: totalWidth, height: barHeight)
        .zIndex(0)

      fallbackDroplet
        .frame(width: layout.width(for: highlightedIndex), height: innerHeight)
        .offset(x: inset + activeOrigin)
        .zIndex(1)
    }
    .frame(width: totalWidth, height: barHeight)
  }

  private var fallbackDroplet: some View {
    Capsule()
      .fill(Color.white.opacity(model.isDark ? 0.14 : 0.35))
      .overlay(
        Capsule()
          .strokeBorder(Color.white.opacity(model.isDark ? 0.28 : 0.55), lineWidth: 0.75)
      )
      .matchedGeometryEffect(id: "selected_pill_geo", in: selectionNamespace)
  }
}

/// Factory for native iOS 26 Liquid Glass segmented bars
/// registered under `"tinta/native_ios_glass_segmented_bar"`.
final class NativeIosGlassSegmentedBarFactory: NSObject, FlutterPlatformViewFactory {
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
    return NativeIosGlassSegmentedBarPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }
}

final class NativeIosGlassSegmentedBarPlatformView: NSObject, FlutterPlatformView {
  private let containerView: GlassSegmentedBarHostingContainerView
  private let model: NativeIosGlassSegmentedBarModel
  private let hostingController: UIHostingController<NativeIosGlassSegmentedBarSwiftUIView>
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    let channel = FlutterMethodChannel(
      name: "tinta/native_ios_glass_segmented_bar_\(viewId)",
      binaryMessenger: messenger
    )
    let model = NativeIosGlassSegmentedBarModel()
    self.channel = channel
    self.model = model
    self.containerView = GlassSegmentedBarHostingContainerView(frame: frame)
    self.hostingController = UIHostingController(
      rootView: NativeIosGlassSegmentedBarSwiftUIView(
        model: model,
        onSelect: { idx in
          channel.invokeMethod("onSegmentSelected", arguments: idx)
        }
      )
    )
    super.init()

    configureTransparentHostingController(hostingController)
    hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    hostingController.view.frame = containerView.bounds
    containerView.addSubview(hostingController.view)

    containerView.onWindowAttach = { [weak self] in
      guard let self = self else { return }
      self.model.glassRefreshID = UUID()
      self.refreshContainerStyle()
      self.containerView.setNeedsLayout()
      self.hostingController.view.setNeedsLayout()
      self.hostingController.view.layoutIfNeeded()
    }

    applyParams(args as? [String: Any], animated: false)

    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setSelectedIndex":
        if let idx = call.arguments as? NSNumber {
          self?.applyParams(["selectedIndex": idx], animated: true)
        } else if let params = call.arguments as? [String: Any] {
          self?.applyParams(params, animated: true)
        }
        result(nil)
      case "update":
        self?.applyParams(call.arguments as? [String: Any], animated: true)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func view() -> UIView {
    return containerView
  }

  private func refreshContainerStyle() {
    let style: UIUserInterfaceStyle = model.isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    containerView.backgroundColor = .clear
    containerView.isOpaque = false
    containerView.clipsToBounds = false
    containerView.layer.backgroundColor = UIColor.clear.cgColor
    containerView.layer.shadowOpacity = 0
    hostingController.view.overrideUserInterfaceStyle = style
    hostingController.view.backgroundColor = .clear
    hostingController.view.isOpaque = false
    hostingController.view.clipsToBounds = false
  }

  private func applyParams(_ params: [String: Any]?, animated: Bool) {
    let apply = { [weak self] in
      guard let self = self else { return }
      if let rawItems = params?["items"] as? [[String: Any]] {
        let nextItems = rawItems.enumerated().map { idx, dict in
          NativeGlassSegmentItem(
            id: idx,
            label: dict["label"] as? String ?? "",
            subLabel: dict["subLabel"] as? String,
            sfSymbol: dict["sfSymbol"] as? String,
            isHighlighted: (dict["isHighlighted"] as? Bool) ?? false
          )
        }
        if self.model.items != nextItems {
          self.model.items = nextItems
        }
      }
      if let sel = params?["selectedIndex"] as? NSNumber {
        let maxIdx = max(0, self.model.items.count - 1)
        let clamped = self.model.items.isEmpty ? max(0, sel.intValue) : min(max(0, sel.intValue), maxIdx)
        if self.model.selectedIndex != clamped {
          if animated {
            withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
              self.model.selectedIndex = clamped
            }
          } else {
            self.model.selectedIndex = clamped
          }
        }
      }
      if let accent = params?["accentColor"] as? NSNumber {
        self.model.accentColor = Color(tintaArgb: accent.intValue)
      }
      if let dark = params?["isDark"] as? Bool {
        self.model.isDark = dark
      }
      if let fontSize = params?["fontSize"] as? NSNumber {
        self.model.fontSize = CGFloat(max(9.5, fontSize.doubleValue))
      }
      if let h = params?["height"] as? NSNumber {
        self.model.height = CGFloat(max(32.0, h.doubleValue))
      }
      if let capsuleTrack = params?["isCapsuleTrack"] as? Bool {
        self.model.isCapsuleTrack = capsuleTrack
      }
      if let eq = params?["equalFlex"] as? Bool {
        self.model.equalFlex = eq
      }

      self.refreshContainerStyle()
      self.containerView.setNeedsLayout()
      self.hostingController.view.setNeedsLayout()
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
