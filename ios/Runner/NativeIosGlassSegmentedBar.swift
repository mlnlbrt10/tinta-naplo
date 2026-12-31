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
  @Published var accentUIColor: UIColor = .white
  @Published var isDark: Bool = true
  @Published var fontSize: CGFloat = 14.0
  @Published var height: CGFloat = 42.0
  @Published var isCapsuleTrack: Bool = false
  @Published var equalFlex: Bool = false
  @Published var glassRefreshID: UUID = UUID()
}

/// Strictly transparent container keeping the hosted native `UISegmentedControl`
/// or SwiftUI Liquid Glass segmented bar pinned to Flutter's assigned bounds,
/// with matching capsule corner clipping and zero rectangular border/shadow.
private final class GlassSegmentedBarHostingContainerView: UIView {
  var onWindowAttach: (() -> Void)?
  var onLayoutBounds: ((CGRect) -> Void)?
  var allowOverflowForStretch: Bool = true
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
    // Never clip native iOS 26 Liquid Glass specular rims, refraction fringes,
    // or interactive rubber-stretch overflow.
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      layer.cornerRadius = 0
      clipsToBounds = false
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
        subview.layer.cornerRadius = 0
        subview.clipsToBounds = false
      }
      onLayoutBounds?(bounds)
      return
    }
    #endif

    let radius = max(0.0, min(bounds.width, bounds.height) * 0.5)
    layer.cornerRadius = radius
    layer.cornerCurve = .circular
    clipsToBounds = !allowOverflowForStretch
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
      subview.layer.cornerRadius = radius
      subview.layer.cornerCurve = .circular
      subview.clipsToBounds = !allowOverflowForStretch
    }
    onLayoutBounds?(bounds)
  }
}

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
    let needsScroll: Bool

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
        return max(34.0, max(topW, subW) + padH * 2.0)
      }
      let textW: CGFloat = item.label.isEmpty
        ? 0.0
        : ceil((item.label as NSString).size(withAttributes: [.font: boldFont]).width)
      let hasIcon = item.sfSymbol.map { !$0.isEmpty } ?? false
      let iconW: CGFloat = hasIcon
        ? (max(12.0, fontSize + 1.0) + (item.label.isEmpty ? 0.0 : 4.0))
        : 0.0
      return max(34.0, textW + iconW + padH * 2.0)
    }
  }

  private func computeSegmentLayout(innerWidth: CGFloat) -> SegmentLayout {
    let count = model.items.count
    guard count > 0 else {
      return SegmentLayout(
        fontSize: max(12.0, min(model.fontSize, 13.5)),
        slotWidths: [],
        slotOrigins: [],
        contentWidth: innerWidth,
        needsScroll: false
      )
    }

    if model.equalFlex {
      let slotW = max(1.0, innerWidth / CGFloat(count))
      var resolvedFont = min(max(12.5, model.fontSize), 13.5)
      let maxLabelW = max(18.0, slotW - 6.0)
      while resolvedFont > 10.5 {
        let font = UIFont.systemFont(ofSize: resolvedFont, weight: .bold)
        let widest = model.items.map {
          ceil(($0.label as NSString).size(withAttributes: [.font: font]).width)
        }.max() ?? 0.0
        if widest <= maxLabelW { break }
        resolvedFont -= 0.5
      }
      let widths = Array(repeating: slotW, count: count)
      let origins = (0..<count).map { CGFloat($0) * slotW }
      return SegmentLayout(
        fontSize: resolvedFont,
        slotWidths: widths,
        slotOrigins: origins,
        contentWidth: innerWidth,
        needsScroll: false
      )
    }

    let startFont = min(max(12.5, model.fontSize), 13.5)
    var candidateFont = startFont
    while candidateFont >= 11.5 - 0.01 {
      let padH: CGFloat = candidateFont >= 12.5 ? 10.0 : 8.0
      let widths = measureNaturalWidths(fontSize: candidateFont, padH: padH)
      let total = widths.reduce(0.0, +)
      if total <= innerWidth + 0.5 {
        let extraPerItem = max(0.0, innerWidth - total) / CGFloat(count)
        let finalWidths = widths.map { $0 + extraPerItem }
        var origins: [CGFloat] = []
        origins.reserveCapacity(count)
        var acc: CGFloat = 0.0
        for w in finalWidths {
          origins.append(acc)
          acc += w
        }
        return SegmentLayout(
          fontSize: candidateFont,
          slotWidths: finalWidths,
          slotOrigins: origins,
          contentWidth: innerWidth,
          needsScroll: false
        )
      }
      candidateFont -= 0.5
    }

    let scrollFont: CGFloat = 12.0
    let scrollWidths = measureNaturalWidths(fontSize: scrollFont, padH: 10.0)
    var scrollOrigins: [CGFloat] = []
    scrollOrigins.reserveCapacity(count)
    var acc: CGFloat = 0.0
    for w in scrollWidths {
      scrollOrigins.append(acc)
      acc += w
    }
    return SegmentLayout(
      fontSize: scrollFont,
      slotWidths: scrollWidths,
      slotOrigins: scrollOrigins,
      contentWidth: max(innerWidth, acc),
      needsScroll: true
    )
  }

  var body: some View {
    let targetHeight = max(32.0, model.height)
    GeometryReader { geo in
      let totalWidth = max(1.0, geo.size.width)
      let barHeight = max(1.0, geo.size.height > 0 ? min(targetHeight, geo.size.height) : targetHeight)
      let inset: CGFloat = 3.0
      let innerWidth = max(1.0, totalWidth - inset * 2.0)
      let layout = computeSegmentLayout(innerWidth: innerWidth)
      let isWideBar = totalWidth >= 180.0
      let outerStretchX: CGFloat = isScrubbing ? (isWideBar ? 1.02 : 1.05) : 1.0
      let outerStretchY: CGFloat = isScrubbing ? (isWideBar ? 1.03 : 1.05) : 1.0
      let shiftX: CGFloat = isScrubbing
        ? (3.0 * (dragTranslation.width / (abs(dragTranslation.width) + 32.0)))
        : 0.0
      let shiftY: CGFloat = isScrubbing
        ? (3.0 * (dragTranslation.height / (abs(dragTranslation.height) + 32.0)))
        : 0.0
      Group {
        if layout.needsScroll {
          scrollableContainerBody(
            totalWidth: totalWidth,
            barHeight: barHeight,
            inset: inset,
            layout: layout
          )
        } else {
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
                let velocityFactor = min(0.14, abs(deltaX) * 0.010)
                dragLocationX = value.location.x
                dragVelocityStretch = velocityFactor

                let clampedX = min(max(0.0, value.location.x - inset), innerWidth - 0.01)
                let idx = layout.slotIndex(atContentX: clampedX)
                // Only animate the hovering droplet under the finger — NEVER commit onSelect mid-drag.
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
                // Strictly fire selection callback when the finger lifts off the screen.
                onSelect(idx)
              }
          )
        }
      }
      .frame(width: totalWidth, height: barHeight, alignment: .center)
    }
    .frame(height: targetHeight)
    .fixedSize(horizontal: false, vertical: true)
    .background(Color.clear)
    .preferredColorScheme(model.isDark ? .dark : .light)
  }

  private func rubberBandEdgeOffset(rawCenter: CGFloat, minCenter: CGFloat, maxCenter: CGFloat) -> CGFloat {
    if rawCenter < minCenter {
      let over = minCenter - rawCenter
      return minCenter - (14.0 * (over / (over + 54.0)))
    }
    if rawCenter > maxCenter {
      let over = rawCenter - maxCenter
      return maxCenter + (14.0 * (over / (over + 54.0)))
    }
    return rawCenter
  }

  @ViewBuilder
  private func scrollableContainerBody(
    totalWidth: CGFloat,
    barHeight: CGFloat,
    inset: CGFloat,
    layout: SegmentLayout
  ) -> some View {
    let innerHeight = max(26.0, barHeight - inset * 2.0)
    ZStack(alignment: .leading) {
      #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        GlassEffectContainer {
          Capsule()
            .fill(Color.clear)
            .glassEffect(.regular.interactive(), in: .capsule)
            .frame(width: totalWidth, height: barHeight)
        }
        .id(model.glassRefreshID)
        .allowsHitTesting(false)
        .zIndex(0)
      } else {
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
      }
      #else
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
      #endif

      ScrollViewReader { scrollProxy in
        ScrollView(.horizontal, showsIndicators: false) {
          ZStack(alignment: .leading) {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
              GlassEffectContainer(spacing: 8) {
                activeDroplet
                  .frame(width: layout.width(for: highlightedIndex), height: innerHeight)
                  .position(
                    x: inset + layout.centerX(for: highlightedIndex),
                    y: barHeight * 0.5
                  )
              }
              .id(model.glassRefreshID)
              .frame(width: layout.contentWidth + inset * 2.0, height: barHeight)
              .allowsHitTesting(false)
              .zIndex(1)
            } else {
              fallbackDroplet
                .frame(width: layout.width(for: highlightedIndex), height: innerHeight)
                .offset(x: inset + (highlightedIndex < layout.slotOrigins.count ? layout.slotOrigins[highlightedIndex] : 0.0))
                .zIndex(1)
            }
            #else
            fallbackDroplet
              .frame(width: layout.width(for: highlightedIndex), height: innerHeight)
              .offset(x: inset + (highlightedIndex < layout.slotOrigins.count ? layout.slotOrigins[highlightedIndex] : 0.0))
              .zIndex(1)
            #endif

            HStack(spacing: 0) {
              ForEach(model.items) { item in
                let w = layout.width(for: item.id)
                segmentLabelView(item: item, fontSize: layout.fontSize)
                  .frame(width: w, height: innerHeight)
                  .contentShape(Rectangle())
                  .id(item.id)
                  .onTapGesture {
                    let idx = item.id
                    withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
                      model.selectedIndex = idx
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                    onSelect(idx)
                  }
              }
            }
            .padding(.horizontal, inset)
            .frame(width: layout.contentWidth + inset * 2.0, height: barHeight)
            .zIndex(2)
          }
          .frame(height: barHeight)
        }
        .clipShape(Capsule())
        .onChange(of: model.selectedIndex) { newIdx in
          withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
            scrollProxy.scrollTo(newIdx, anchor: .center)
          }
        }
      }
      .frame(width: totalWidth, height: barHeight)
      .zIndex(2)
    }
    .frame(width: totalWidth, height: barHeight)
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
        // Genuine iOS 26 Liquid Glass outer capsule track inside its own
        // GlassEffectContainer (matching UITabBar's crisp refraction, specular
        // rim, and interactive touch swell without fusing into the droplet).
        GlassEffectContainer {
          Capsule()
            .fill(Color.clear)
            .glassEffect(.regular.interactive(), in: .capsule)
            .frame(width: totalWidth, height: barHeight)
        }
        .id(model.glassRefreshID)
        .allowsHitTesting(false)
        .zIndex(0)

        // Single persistent droplet inside GlassEffectContainer so tap switches
        // and drag scrubbing animate position, width, and stretch seamlessly at
        // 120Hz with zero branch teardown or clipped highlights.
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
      : (model.isDark ? .white.opacity(0.68) : .black.opacity(0.62))
    let fgColor: Color = isSelected ? selectedColor : unselectedColor

    Group {
      if let sub = item.subLabel, !sub.isEmpty {
        VStack(spacing: 1) {
          Text(item.label)
            .font(.system(size: fontSize, weight: isSelected ? .bold : .semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(fgColor)
          Text(sub)
            .font(.system(size: max(9.5, fontSize - 2.0), weight: isSelected ? .bold : .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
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
              .fixedSize(horizontal: true, vertical: false)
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
        .fill(Color.clear)
        .glassEffect(.regular.interactive(), in: .capsule)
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

/// Factory for native iOS 26 Liquid Glass segmented bars (`"tinta/native_ios_glass_segmented_bar"`).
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

private final class InlineSubTabBar: UITabBar {
  override var safeAreaInsets: UIEdgeInsets { .zero }

  override func layoutSubviews() {
    let count = max(1, items?.count ?? 1)
    if bounds.width > 10.0 {
      let targetItemW = floor(bounds.width / CGFloat(count))
      if abs(itemWidth - targetItemW) > 0.5 {
        itemWidth = targetItemW
      }
    }
    super.layoutSubviews()
  }

  override func sizeThatFits(_ size: CGSize) -> CGSize {
    var fitted = super.sizeThatFits(size)
    let targetW = size.width > 1.0 ? size.width : bounds.width
    if targetW > 1.0 {
      fitted.width = targetW
    }
    let targetH = bounds.height > 10.0 ? bounds.height : 62.0
    fitted.height = max(62.0, min(64.0, targetH))
    return fitted
  }
}

final class NativeIosGlassSegmentedBarPlatformView: NSObject, FlutterPlatformView, UIGestureRecognizerDelegate, UITabBarDelegate {
  private let containerView: GlassSegmentedBarHostingContainerView
  private let model: NativeIosGlassSegmentedBarModel
  private let channel: FlutterMethodChannel

  private var inlineTabBar: InlineSubTabBar?
  private var uiSegmentedControl: UISegmentedControl?
  private var hostingController: UIHostingController<NativeIosGlassSegmentedBarSwiftUIView>?
  private var usingNativeUITabBar: Bool = false
  private var usingNativeSegmentedControl: Bool = false
  private var lastRebuiltItems: [NativeGlassSegmentItem] = []
  private var lastBuiltWidth: CGFloat = 0.0
  private var pressRecognizer: UILongPressGestureRecognizer?
  private var panRecognizer: UIPanGestureRecognizer?
  private var isBubbleStretched: Bool = false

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
    super.init()

    containerView.onWindowAttach = { [weak self] in
      guard let self = self else { return }
      self.model.glassRefreshID = UUID()
      self.refreshContainerStyle()
      if self.usingNativeUITabBar {
        self.syncInlineTabBarItemsAndSelection(animated: false)
      }
      self.containerView.setNeedsLayout()
      self.hostingController?.view.setNeedsLayout()
      self.inlineTabBar?.setNeedsLayout()
      self.uiSegmentedControl?.setNeedsLayout()
    }
    containerView.onLayoutBounds = { [weak self] bounds in
      guard let self = self else { return }
      if self.usingNativeUITabBar,
         bounds.width > 1.0,
         abs(bounds.width - self.lastBuiltWidth) > 2.0 {
        self.syncInlineTabBarItemsAndSelection(animated: false)
      }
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

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  ) -> Bool {
    return true
  }

  private func shouldUseNativeUITabBar(for items: [NativeGlassSegmentItem]) -> Bool {
    return false
  }

  private func shouldUseNativeUISegmentedControl(for items: [NativeGlassSegmentItem]) -> Bool {
    return false
  }

  private func ensureActiveModeView(
    useUITabBar: Bool,
    useUISegmentedControl: Bool
  ) {
    if useUITabBar == usingNativeUITabBar &&
        useUISegmentedControl == usingNativeSegmentedControl &&
        (inlineTabBar != nil || uiSegmentedControl != nil || hostingController != nil) {
      return
    }
    usingNativeUITabBar = useUITabBar
    usingNativeSegmentedControl = useUISegmentedControl

    for subview in containerView.subviews {
      subview.removeFromSuperview()
    }
    if let pr = pressRecognizer {
      containerView.removeGestureRecognizer(pr)
      pressRecognizer = nil
    }
    if let pan = panRecognizer {
      containerView.removeGestureRecognizer(pan)
      panRecognizer = nil
    }

    if useUITabBar {
      uiSegmentedControl = nil
      hostingController = nil
      let bar = InlineSubTabBar(frame: containerView.bounds)
      bar.delegate = self
      bar.barTintColor = nil
      bar.backgroundImage = nil
      bar.shadowImage = nil
      bar.isTranslucent = true
      bar.backgroundColor = .clear
      bar.isOpaque = false
      bar.clipsToBounds = false
      bar.itemPositioning = .fill
      bar.itemSpacing = 0.0
      bar.directionalLayoutMargins = NSDirectionalEdgeInsets(
        top: 0,
        leading: 2,
        bottom: 0,
        trailing: 2,
      )
      bar.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      containerView.addSubview(bar)
      inlineTabBar = bar
      lastRebuiltItems = []
      lastBuiltWidth = 0.0
      let press = UILongPressGestureRecognizer(
        target: self,
        action: #selector(handleInlineBarTouchStretch(_:))
      )
      press.minimumPressDuration = 0.0
      press.cancelsTouchesInView = false
      press.delegate = self
      containerView.addGestureRecognizer(press)
      pressRecognizer = press

      let pan = UIPanGestureRecognizer(
        target: self,
        action: #selector(handleInlineBarPanStretch(_:))
      )
      pan.cancelsTouchesInView = false
      pan.delegate = self
      containerView.addGestureRecognizer(pan)
      panRecognizer = pan
    } else if useUISegmentedControl {
      inlineTabBar = nil
      hostingController = nil
      let control = UISegmentedControl(frame: containerView.bounds)
      control.backgroundColor = .clear
      control.isOpaque = false
      control.layer.backgroundColor = UIColor.clear.cgColor
      control.layer.shadowOpacity = 0
      control.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      control.addTarget(self, action: #selector(handleSegmentedValueChanged(_:)), for: .valueChanged)
      containerView.addSubview(control)
      uiSegmentedControl = control
      lastRebuiltItems = []

      let press = UILongPressGestureRecognizer(
        target: self,
        action: #selector(handleSegmentedTouchStretch(_:))
      )
      press.minimumPressDuration = 0.0
      press.cancelsTouchesInView = false
      press.delegate = self
      containerView.addGestureRecognizer(press)
      pressRecognizer = press

      let pan = UIPanGestureRecognizer(
        target: self,
        action: #selector(handleSegmentedPanScrub(_:))
      )
      pan.cancelsTouchesInView = false
      pan.delegate = self
      containerView.addGestureRecognizer(pan)
      panRecognizer = pan
    } else {
      inlineTabBar = nil
      uiSegmentedControl = nil
      let controller = UIHostingController(
        rootView: NativeIosGlassSegmentedBarSwiftUIView(
          model: model,
          onSelect: { [weak self] idx in
            self?.channel.invokeMethod("onSegmentSelected", arguments: idx)
          }
        )
      )
      configureTransparentHostingController(controller)
      controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      controller.view.frame = containerView.bounds
      containerView.addSubview(controller.view)
      hostingController = controller
    }
    refreshContainerStyle()
  }

  private func updateOuterCapsuleStretch(
    active: Bool,
    dragDeltaX: CGFloat = 0.0,
    dragDeltaY: CGFloat = 0.0,
    velocityX: CGFloat = 0.0
  ) {
    guard let targetView: UIView = inlineTabBar ?? uiSegmentedControl else { return }
    if active {
      let isWideBar = targetView.bounds.width >= 180.0
      let sx: CGFloat = isWideBar ? 1.025 : 1.07
      let sy: CGFloat = isWideBar ? 1.04 : 1.07
      if !isBubbleStretched {
        isBubbleStretched = true
        UIView.animate(
          withDuration: 0.22,
          delay: 0,
          usingSpringWithDamping: 0.72,
          initialSpringVelocity: 0.6,
          options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
          targetView.transform = CGAffineTransform(scaleX: sx, y: sy)
        }
        return
      }
      let shiftX = 3.5 * (dragDeltaX / (abs(dragDeltaX) + 32.0))
      let shiftY = 3.5 * (dragDeltaY / (abs(dragDeltaY) + 32.0))
      let targetTransform = CGAffineTransform(translationX: shiftX, y: shiftY)
        .scaledBy(x: sx, y: sy)
      UIView.animate(
        withDuration: 0.16,
        delay: 0,
        usingSpringWithDamping: 0.72,
        initialSpringVelocity: 0.6,
        options: [.allowUserInteraction, .beginFromCurrentState]
      ) {
        targetView.transform = targetTransform
      }
    } else {
      let wasStretched = isBubbleStretched
      isBubbleStretched = false
      if wasStretched {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
      }
      UIView.animate(
        withDuration: 0.30,
        delay: 0,
        usingSpringWithDamping: 0.72,
        initialSpringVelocity: 0.6,
        options: [.allowUserInteraction, .beginFromCurrentState]
      ) {
        targetView.transform = .identity
      }
    }
  }

  @objc private func handleInlineBarTouchStretch(_ recognizer: UILongPressGestureRecognizer) {
    switch recognizer.state {
    case .began:
      updateOuterCapsuleStretch(active: true)
    case .ended, .cancelled, .failed:
      updateOuterCapsuleStretch(active: false)
    default:
      break
    }
  }

  @objc private func handleInlineBarPanStretch(_ recognizer: UIPanGestureRecognizer) {
    switch recognizer.state {
    case .began, .changed:
      let tr = recognizer.translation(in: containerView)
      let vel = recognizer.velocity(in: containerView)
      updateOuterCapsuleStretch(
        active: true,
        dragDeltaX: tr.x,
        dragDeltaY: tr.y,
        velocityX: vel.x
      )
    case .ended, .cancelled, .failed:
      updateOuterCapsuleStretch(active: false)
    default:
      break
    }
  }

  private func segmentIndex(at location: CGPoint, in control: UISegmentedControl) -> Int? {
    let count = model.items.count
    guard count > 0, control.bounds.width > 1.0 else { return nil }
    let slotWidth = control.bounds.width / CGFloat(count)
    let clampedX = min(max(0.0, location.x), control.bounds.width - 0.01)
    return min(max(0, Int(clampedX / max(1.0, slotWidth))), count - 1)
  }

  @objc private func handleSegmentedTouchStretch(_ recognizer: UILongPressGestureRecognizer) {
    guard let control = uiSegmentedControl else { return }
    switch recognizer.state {
    case .began:
      updateOuterCapsuleStretch(active: true)
    case .changed:
      let loc = recognizer.location(in: control)
      if let idx = segmentIndex(at: loc, in: control), control.selectedSegmentIndex != idx {
        UIView.animate(withDuration: 0.20) {
          control.selectedSegmentIndex = idx
        }
        UISelectionFeedbackGenerator().selectionChanged()
      }
    case .ended, .cancelled, .failed:
      let idx = control.selectedSegmentIndex
      if idx >= 0, idx < model.items.count, model.selectedIndex != idx {
        model.selectedIndex = idx
        channel.invokeMethod("onSegmentSelected", arguments: idx)
      }
      updateOuterCapsuleStretch(active: false)
    default:
      break
    }
  }

  @objc private func handleSegmentedPanScrub(_ recognizer: UIPanGestureRecognizer) {
    guard let control = uiSegmentedControl else { return }
    switch recognizer.state {
    case .began, .changed:
      let translation = recognizer.translation(in: control)
      let velocity = recognizer.velocity(in: control)
      updateOuterCapsuleStretch(
        active: true,
        dragDeltaX: translation.x,
        velocityX: velocity.x
      )
      let loc = recognizer.location(in: control)
      if let idx = segmentIndex(at: loc, in: control), control.selectedSegmentIndex != idx {
        UIView.animate(withDuration: 0.20) {
          control.selectedSegmentIndex = idx
        }
        UISelectionFeedbackGenerator().selectionChanged()
      }
    case .ended, .cancelled, .failed:
      let loc = recognizer.location(in: control)
      if let idx = segmentIndex(at: loc, in: control) {
        if control.selectedSegmentIndex != idx {
          UIView.animate(withDuration: 0.20) {
            control.selectedSegmentIndex = idx
          }
          UISelectionFeedbackGenerator().selectionChanged()
        }
        if model.selectedIndex != idx {
          model.selectedIndex = idx
          channel.invokeMethod("onSegmentSelected", arguments: idx)
        }
      }
      updateOuterCapsuleStretch(active: false)
    default:
      break
    }
  }

  @objc private func handleSegmentedValueChanged(_ sender: UISegmentedControl) {
    let idx = sender.selectedSegmentIndex
    guard idx >= 0, idx < model.items.count else { return }
    if model.selectedIndex != idx {
      model.selectedIndex = idx
      UISelectionFeedbackGenerator().selectionChanged()
      channel.invokeMethod("onSegmentSelected", arguments: idx)
    }
  }

  private func refreshContainerStyle() {
    let style: UIUserInterfaceStyle = model.isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    containerView.backgroundColor = .clear
    containerView.isOpaque = false
    containerView.clipsToBounds = false
    containerView.allowOverflowForStretch = true
    containerView.layer.backgroundColor = UIColor.clear.cgColor
    containerView.layer.shadowOpacity = 0
    hostingController?.view.overrideUserInterfaceStyle = style
    hostingController?.view.backgroundColor = .clear
    hostingController?.view.isOpaque = false
    hostingController?.view.clipsToBounds = false

    if let bar = inlineTabBar {
      containerView.allowOverflowForStretch = true
      containerView.clipsToBounds = false
      bar.overrideUserInterfaceStyle = style
      bar.tintColor = model.accentUIColor
      bar.unselectedItemTintColor = model.isDark
        ? UIColor.white.withAlphaComponent(0.72)
        : UIColor.black.withAlphaComponent(0.62)

      #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        bar.isTranslucent = true
        bar.backgroundColor = .clear
        bar.barTintColor = nil
      } else {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundEffect = UIBlurEffect(
          style: model.isDark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight
        )
        bar.standardAppearance = appearance
        if #available(iOS 15.0, *) {
          bar.scrollEdgeAppearance = appearance
        }
      }
      #else
      let appearance = UITabBarAppearance()
      appearance.configureWithDefaultBackground()
      appearance.backgroundEffect = UIBlurEffect(
        style: model.isDark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight
      )
      bar.standardAppearance = appearance
      if #available(iOS 15.0, *) {
        bar.scrollEdgeAppearance = appearance
      }
      #endif
    }

    if let control = uiSegmentedControl {
      control.overrideUserInterfaceStyle = style
      control.backgroundColor = .clear
      control.isOpaque = false
      control.layer.backgroundColor = UIColor.clear.cgColor
      control.layer.shadowOpacity = 0

      // Equal segment widths across Home, Grades, and Timetable segmented bars.
      control.apportionsSegmentWidthsByContent = false
      // Allow UISegmentedControl's iOS 26 rubber-stretch droplet to animate cleanly
      // without clipping while keeping all container backgrounds strictly clear.
      containerView.allowOverflowForStretch = true
      containerView.clipsToBounds = false
      control.clipsToBounds = false

      let normalColor = model.isDark
        ? UIColor.white.withAlphaComponent(0.76)
        : UIColor.black.withAlphaComponent(0.64)
      let selectedColor = model.isDark ? UIColor.white : UIColor.black
      let maxLabelLen = model.items.map { $0.label.count }.max() ?? 0
      let baseFont = max(10.5, min(model.fontSize + 0.5, 13.5))
      let resolvedFontSize = (model.items.count >= 4 && maxLabelLen >= 11)
        ? min(baseFont, 11.2)
        : baseFont
      control.setTitleTextAttributes(
        [
          .font: UIFont.systemFont(ofSize: resolvedFontSize, weight: .semibold),
          .foregroundColor: normalColor,
        ],
        for: .normal
      )
      control.setTitleTextAttributes(
        [
          .font: UIFont.systemFont(ofSize: resolvedFontSize, weight: .bold),
          .foregroundColor: selectedColor,
        ],
        for: .selected
      )

      #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        control.selectedSegmentTintColor = nil
      }
      #endif
    }
  }

  private func renderSingleLineTemplateImage(
    label: String,
    sfSymbol: String?,
    maxSlotWidth: CGFloat,
    fontSize: CGFloat
  ) -> UIImage {
    let targetW = max(28.0, maxSlotWidth - 3.0)
    var resolvedFontSize = max(13.5, min(fontSize, 14.5))
    var font = UIFont.systemFont(ofSize: resolvedFontSize, weight: .semibold)
    let str = NSString(string: label)
    while resolvedFontSize > 9.5 {
      font = UIFont.systemFont(ofSize: resolvedFontSize, weight: .semibold)
      let measured = str.size(withAttributes: [.font: font]).width
      if measured <= targetW { break }
      resolvedFontSize -= 0.5
    }
    let attrs: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: UIColor.black,
    ]
    let textSize = str.size(withAttributes: attrs)
    let drawScale = textSize.width > targetW ? (targetW / max(1.0, textSize.width)) : 1.0
    let drawnW = ceil(textSize.width * drawScale)
    let imgWidth = max(24.0, drawnW + 4.0)
    let imgHeight = max(36.0, ceil(textSize.height) + 14.0)
    let size = CGSize(width: imgWidth, height: imgHeight)
    let renderer = UIGraphicsImageRenderer(size: size)
    let img = renderer.image { ctx in
      if drawScale < 0.999 {
        ctx.cgContext.saveGState()
        let x = (size.width - textSize.width * drawScale) * 0.5
        let y = (size.height - textSize.height * drawScale) * 0.5
        ctx.cgContext.translateBy(x: x, y: y)
        ctx.cgContext.scaleBy(x: drawScale, y: drawScale)
        str.draw(at: .zero, withAttributes: attrs)
        ctx.cgContext.restoreGState()
      } else {
        let x = (size.width - textSize.width) * 0.5
        let y = (size.height - textSize.height) * 0.5
        str.draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
      }
    }
    return img.withRenderingMode(.alwaysTemplate)
  }

  private func renderTwoLineTemplateImage(
    label: String,
    subLabel: String,
    fontSize: CGFloat,
    isHighlighted: Bool
  ) -> UIImage {
    let topFont = UIFont.systemFont(ofSize: max(13.5, min(fontSize, 14.5)), weight: .semibold)
    let subFont = UIFont.systemFont(ofSize: max(10.5, min(fontSize - 2.5, 11.5)), weight: .medium)
    let topStr = NSString(string: label)
    let subStr = NSString(string: isHighlighted ? "• \(subLabel)" : subLabel)
    let topAttrs: [NSAttributedString.Key: Any] = [.font: topFont, .foregroundColor: UIColor.black]
    let subAttrs: [NSAttributedString.Key: Any] = [.font: subFont, .foregroundColor: UIColor.black]
    let topSize = topStr.size(withAttributes: topAttrs)
    let subSize = subStr.size(withAttributes: subAttrs)
    let width = ceil(max(topSize.width, subSize.width)) + 6.0
    let contentH = ceil(topSize.height + subSize.height + 1.0)
    let size = CGSize(width: max(28.0, width), height: max(40.0, contentH + 14.0))
    let renderer = UIGraphicsImageRenderer(size: size)
    let img = renderer.image { _ in
      let topX = (size.width - topSize.width) * 0.5
      let subX = (size.width - subSize.width) * 0.5
      let yOffset = max(0.0, (size.height - (topSize.height + subSize.height)) * 0.5)
      topStr.draw(at: CGPoint(x: topX, y: yOffset), withAttributes: topAttrs)
      subStr.draw(at: CGPoint(x: subX, y: yOffset + topSize.height), withAttributes: subAttrs)
    }
    return img.withRenderingMode(.alwaysTemplate)
  }

  private func syncInlineTabBarItemsAndSelection(animated: Bool) {
    guard let bar = inlineTabBar, !model.items.isEmpty else { return }
    let availableW = containerView.bounds.width > 10.0 ? containerView.bounds.width : 350.0
    let slotW = availableW / CGFloat(max(1, model.items.count))
    let widthChanged = abs(availableW - lastBuiltWidth) > 2.0

    if lastRebuiltItems != model.items || (bar.items?.count ?? 0) != model.items.count || widthChanged {
      lastRebuiltItems = model.items
      lastBuiltWidth = availableW
      let symbolConfig = UIImage.SymbolConfiguration(pointSize: 16.0, weight: .semibold)
      let items: [UITabBarItem] = model.items.enumerated().map { idx, item in
        let img: UIImage?
        if let sub = item.subLabel, !sub.isEmpty {
          img = renderTwoLineTemplateImage(
            label: item.label,
            subLabel: sub,
            fontSize: model.fontSize,
            isHighlighted: item.isHighlighted
          )
        } else if item.label.isEmpty, let symbol = item.sfSymbol, !symbol.isEmpty {
          img = UIImage(systemName: symbol, withConfiguration: symbolConfig)
        } else {
          img = renderSingleLineTemplateImage(
            label: item.label,
            sfSymbol: item.sfSymbol,
            maxSlotWidth: slotW,
            fontSize: model.fontSize
          )
        }
        let tabItem = UITabBarItem(title: nil, image: img, selectedImage: img)
        tabItem.tag = idx
        tabItem.imageInsets = UIEdgeInsets(top: 4, left: 0, bottom: -4, right: 0)
        return tabItem
      }
      bar.setItems(items, animated: animated && !(bar.items?.isEmpty ?? true))
    }

    if let items = bar.items, !items.isEmpty {
      let clamped = min(max(0, model.selectedIndex), items.count - 1)
      let target = items[clamped]
      if bar.selectedItem !== target {
        bar.selectedItem = target
      }
    }
  }

  private func syncUISegmentedControlItemsAndSelection(animated: Bool) {
    guard let control = uiSegmentedControl else { return }
    if lastRebuiltItems != model.items || control.numberOfSegments != model.items.count {
      lastRebuiltItems = model.items
      control.removeAllSegments()
      let symbolConfig = UIImage.SymbolConfiguration(
        pointSize: max(12.0, model.fontSize + 2.0),
        weight: .semibold
      )
      for (idx, item) in model.items.enumerated() {
        if let sub = item.subLabel, !sub.isEmpty {
          let img = renderTwoLineTemplateImage(
            label: item.label,
            subLabel: sub,
            fontSize: model.fontSize,
            isHighlighted: item.isHighlighted
          )
          control.insertSegment(with: img, at: idx, animated: false)
        } else if item.label.isEmpty, let symbol = item.sfSymbol, !symbol.isEmpty,
           let img = UIImage(systemName: symbol, withConfiguration: symbolConfig) {
          control.insertSegment(with: img, at: idx, animated: false)
        } else {
          control.insertSegment(withTitle: item.label, at: idx, animated: false)
        }
      }
    }

    if !model.items.isEmpty {
      let clamped = min(max(0, model.selectedIndex), model.items.count - 1)
      if control.selectedSegmentIndex != clamped {
        if animated {
          UIView.animate(withDuration: 0.22) {
            control.selectedSegmentIndex = clamped
          }
        } else {
          control.selectedSegmentIndex = clamped
        }
      }
    }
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
        self.model.accentUIColor = UIColor(tintaArgb: accent.intValue)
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

      let useUITabBar = self.shouldUseNativeUITabBar(for: self.model.items)
      let useUISegmented = !useUITabBar && self.shouldUseNativeUISegmentedControl(for: self.model.items)
      self.ensureActiveModeView(
        useUITabBar: useUITabBar,
        useUISegmentedControl: useUISegmented
      )
      self.refreshContainerStyle()
      if useUITabBar {
        self.syncInlineTabBarItemsAndSelection(animated: animated)
      } else if useUISegmented {
        self.syncUISegmentedControlItemsAndSelection(animated: animated)
      }
      self.containerView.setNeedsLayout()
      self.hostingController?.view.setNeedsLayout()
      self.inlineTabBar?.setNeedsLayout()
      self.uiSegmentedControl?.setNeedsLayout()
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    let idx = item.tag
    guard idx >= 0, idx < model.items.count else { return }
    model.selectedIndex = idx
    UISelectionFeedbackGenerator().selectionChanged()
    channel.invokeMethod("onSegmentSelected", arguments: idx)
  }

  deinit {
    inlineTabBar?.delegate = nil
    uiSegmentedControl?.removeTarget(self, action: #selector(handleSegmentedValueChanged(_:)), for: .valueChanged)
    channel.setMethodCallHandler(nil)
  }
}
