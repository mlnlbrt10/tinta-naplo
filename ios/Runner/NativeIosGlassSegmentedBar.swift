import Flutter
import SwiftUI
import UIKit

/// Interactive container view that keeps its hosted SwiftUI view strictly
/// synced to Flutter's assigned `UiKitView` bounds on every layout pass.
private final class InteractiveSegmentedBarContainerView: UIView {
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

private struct NativeGlassSegmentItem: Identifiable {
  let id: Int
  let label: String
  let subLabel: String?
  let sfSymbol: String?
  let isHighlighted: Bool
}

private final class NativeIosGlassSegmentedBarModel: ObservableObject {
  @Published var selectedIndex: Int = 0
  @Published var items: [NativeGlassSegmentItem] = []
  @Published var accentColor: Color = .blue
  @Published var isDark: Bool = true
  @Published var fontSize: CGFloat = 12.0
  @Published var isCapsuleTrack: Bool = false
}

private struct NativeIosGlassSegmentedBarSwiftUIView: View {
  @ObservedObject var model: NativeIosGlassSegmentedBarModel
  let onSelect: (Int) -> Void

  @Namespace private var segmentNamespace
  @GestureState private var dragIndex: Int? = nil

  private var highlightedIndex: Int {
    let count = max(1, model.items.count)
    return min(max(0, dragIndex ?? model.selectedIndex), count - 1)
  }

  var body: some View {
    GeometryReader { geo in
      let width = max(1, geo.size.width)
      let height = max(1, geo.size.height)
      containerBody(totalWidth: width, totalHeight: height)
        .frame(width: width, height: height)
        .contentShape(Capsule())
        .gesture(
          DragGesture(minimumDistance: 0)
            .updating($dragIndex) { value, state, transaction in
              guard !model.items.isEmpty else { return }
              let count = model.items.count
              let slotWidth = max(1.0, width / CGFloat(count))
              let idx = min(max(0, Int(value.location.x / slotWidth)), count - 1)
              if state != idx {
                transaction.animation = .spring(response: 0.28, dampingFraction: 0.78)
                state = idx
                UISelectionFeedbackGenerator().selectionChanged()
              }
            }
            .onEnded { value in
              guard !model.items.isEmpty else { return }
              let count = model.items.count
              let slotWidth = max(1.0, width / CGFloat(count))
              let idx = min(max(0, Int(value.location.x / slotWidth)), count - 1)
              withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                if model.selectedIndex != idx {
                  model.selectedIndex = idx
                }
              }
              onSelect(idx)
            }
        )
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.clear)
    .preferredColorScheme(model.isDark ? .dark : .light)
  }

  @ViewBuilder
  private func containerBody(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
    // Explicit 3-layer ZStack:
    //   zIndex(0): Native Liquid Glass capsule platter (.glassEffect)
    //   zIndex(1): Sliding active segment pill (no nested glass-on-glass)
    //   zIndex(2): Foreground SF Symbols & text labels strictly ABOVE glass
    ZStack {
      glassTrackLayer(totalWidth: totalWidth, totalHeight: totalHeight)
        .zIndex(0)

      activeSelectionLayer(totalWidth: totalWidth, totalHeight: totalHeight)
        .zIndex(1)

      segmentRow
        .padding(3)
        .frame(width: totalWidth, height: totalHeight)
        .zIndex(2)
    }
    .frame(width: totalWidth, height: totalHeight)
  }

  @ViewBuilder
  private func glassTrackLayer(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: 4) {
        Capsule()
          .fill(Color.clear)
          .frame(width: totalWidth, height: totalHeight)
          .glassEffect(.regular.interactive(), in: Capsule())
          .glassEffectID("segmentedBarGlassPlatter", in: segmentNamespace)
      }
      .frame(width: totalWidth, height: totalHeight)
      .allowsHitTesting(false)
    } else {
      fallbackTrackBackground(totalWidth: totalWidth, totalHeight: totalHeight)
    }
    #else
    fallbackTrackBackground(totalWidth: totalWidth, totalHeight: totalHeight)
    #endif
  }

  @ViewBuilder
  private func activeSelectionLayer(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
    HStack(spacing: 2) {
      ForEach(model.items) { item in
        Group {
          if item.id == highlightedIndex {
            Capsule()
              .fill(
                model.isDark
                  ? Color.white.opacity(0.18)
                  : model.accentColor.opacity(0.16)
              )
              .overlay(
                Capsule()
                  .strokeBorder(
                    model.isDark
                      ? Color.white.opacity(0.30)
                      : model.accentColor.opacity(0.30),
                    lineWidth: 0.75
                  )
              )
              .matchedGeometryEffect(id: "activeSegmentDroplet", in: segmentNamespace)
          } else {
            Color.clear
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .padding(3)
    .frame(width: totalWidth, height: totalHeight)
    .allowsHitTesting(false)
  }

  @ViewBuilder
  private var segmentRow: some View {
    HStack(spacing: 2) {
      ForEach(model.items) { item in
        let isSelected = item.id == highlightedIndex
        let fgColor: Color = isSelected
          ? (model.isDark ? Color.white : model.accentColor)
          : (item.isHighlighted
              ? model.accentColor
              : (model.isDark ? Color.white.opacity(0.86) : Color.primary.opacity(0.76)))

        Group {
          if let sub = item.subLabel, !sub.isEmpty {
            VStack(spacing: 1) {
              Text(item.label)
                .font(.system(size: model.fontSize, weight: isSelected ? .bold : .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.68)
                .foregroundStyle(fgColor)
                .opacity(1.0)
              Text(sub)
                .font(.system(size: max(9.0, model.fontSize - 1.5), weight: isSelected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.68)
                .foregroundStyle(fgColor.opacity(isSelected ? 0.94 : 0.78))
            }
          } else {
            HStack(spacing: 3) {
              if let symbol = item.sfSymbol, !symbol.isEmpty {
                Image(systemName: symbol)
                  .renderingMode(.template)
                  .symbolRenderingMode(.monochrome)
                  .font(.system(size: min(13.5, model.fontSize + 1.5), weight: isSelected ? .semibold : .regular))
                  .foregroundStyle(fgColor)
                  .opacity(1.0)
              }
              if !item.label.isEmpty {
                Text(item.label)
                  .font(.system(size: model.fontSize, weight: isSelected ? .bold : .semibold))
                  .lineLimit(1)
                  .minimumScaleFactor(0.58)
                  .foregroundStyle(fgColor)
                  .opacity(1.0)
              }
            }
            .padding(.horizontal, 3)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
      }
    }
  }

  @ViewBuilder
  private func fallbackTrackBackground(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
    Capsule()
      .fill(.ultraThinMaterial)
      .overlay(
        Capsule()
          .strokeBorder(
            Color.white.opacity(model.isDark ? (model.isCapsuleTrack ? 0.22 : 0.16) : 0.45),
            lineWidth: 0.75
          )
      )
      .frame(width: totalWidth, height: totalHeight)
      .allowsHitTesting(false)
  }
}

/// Factory for native SwiftUI Liquid Glass segmented bars (`"tinta/native_ios_glass_segmented_bar"`).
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
  private let containerView: UIView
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
    self.containerView = InteractiveSegmentedBarContainerView(frame: frame)
    self.hostingController = UIHostingController(
      rootView: NativeIosGlassSegmentedBarSwiftUIView(
        model: model,
        onSelect: { idx in
          channel.invokeMethod("onSegmentSelected", arguments: idx)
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
    if let sel = params?["selectedIndex"] as? NSNumber {
      withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
        model.selectedIndex = max(0, sel.intValue)
      }
    }
    if let accent = params?["accentColor"] as? NSNumber {
      model.accentColor = Color(tintaArgb: accent.intValue)
    }
    if let dark = params?["isDark"] as? Bool {
      model.isDark = dark
    }
    if let fontSize = params?["fontSize"] as? NSNumber {
      model.fontSize = CGFloat(max(9.5, fontSize.doubleValue))
    }
    if let capsuleTrack = params?["isCapsuleTrack"] as? Bool {
      model.isCapsuleTrack = capsuleTrack
    }
    if let rawItems = params?["items"] as? [Any] {
      let itemDicts = rawItems.compactMap { $0 as? [String: Any] }
      model.items = itemDicts.enumerated().map { idx, dict in
        let rawSub = dict["subLabel"] as? String
        let rawSym = (dict["sfSymbol"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return NativeGlassSegmentItem(
          id: idx,
          label: dict["label"] as? String ?? "",
          subLabel: (rawSub?.isEmpty == false) ? rawSub : nil,
          sfSymbol: (rawSym?.isEmpty == false) ? rawSym : nil,
          isHighlighted: (dict["isHighlighted"] as? Bool) ?? false
        )
      }
    }
    containerView.overrideUserInterfaceStyle = model.isDark ? .dark : .light
    containerView.setNeedsLayout()
    hostingController.view.setNeedsLayout()
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }
}
