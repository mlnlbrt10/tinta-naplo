import Flutter
import SwiftUI
import UIKit

/// Interactive container view that keeps its hosted SwiftUI view strictly
/// synced to Flutter's assigned `UiKitView` bounds on every layout pass.
private final class InteractiveTabBarContainerView: UIView {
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

private struct NativeGlassTabItem: Identifiable {
  let id: Int
  let title: String
  let sfSymbol: String
  let selectedSfSymbol: String
  let hasBadge: Bool
  let badgeColor: Color
}

private final class NativeIosGlassTabBarModel: ObservableObject {
  @Published var selectedIndex: Int = 0
  @Published var tabs: [NativeGlassTabItem] = []
  @Published var accentColor: Color = .blue
  @Published var isDark: Bool = true
  @Published var isMinimalist: Bool = false
}

private struct NativeIosGlassTabBarSwiftUIView: View {
  @ObservedObject var model: NativeIosGlassTabBarModel
  let onSelect: (Int) -> Void

  @Namespace private var tabNamespace
  @GestureState private var dragIndex: Int? = nil

  private var highlightedIndex: Int {
    let count = max(1, model.tabs.count)
    return min(max(0, dragIndex ?? model.selectedIndex), count - 1)
  }

  var body: some View {
    GeometryReader { geo in
      let width = max(1, geo.size.width)
      let height = max(1, geo.size.height)
      contentContainer(totalWidth: width, totalHeight: height)
        .frame(width: width, height: height)
        .contentShape(Capsule())
        .gesture(
          DragGesture(minimumDistance: 0)
            .updating($dragIndex) { value, state, transaction in
              guard !model.tabs.isEmpty else { return }
              let count = model.tabs.count
              let slotWidth = max(1.0, width / CGFloat(count))
              let idx = min(max(0, Int(value.location.x / slotWidth)), count - 1)
              if state != idx {
                transaction.animation = .spring(response: 0.30, dampingFraction: 0.78)
                state = idx
                UISelectionFeedbackGenerator().selectionChanged()
              }
            }
            .onEnded { value in
              guard !model.tabs.isEmpty else { return }
              let count = model.tabs.count
              let slotWidth = max(1.0, width / CGFloat(count))
              let idx = min(max(0, Int(value.location.x / slotWidth)), count - 1)
              withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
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
  private func contentContainer(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
    // Explicit 3-layer ZStack:
    //   zIndex(0): Native Liquid Glass capsule platter (.glassEffect)
    //   zIndex(1): Sliding active selection pill (no nested glass-on-glass)
    //   zIndex(2): Foreground SF Symbols, badges, and text strictly ABOVE glass
    ZStack {
      glassTrackLayer(totalWidth: totalWidth, totalHeight: totalHeight)
        .zIndex(0)

      activeSelectionLayer(totalWidth: totalWidth, totalHeight: totalHeight)
        .zIndex(1)

      tabRow
        .padding(4)
        .frame(width: totalWidth, height: totalHeight)
        .zIndex(2)
    }
    .frame(width: totalWidth, height: totalHeight)
  }

  @ViewBuilder
  private func glassTrackLayer(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: 6) {
        Capsule()
          .fill(Color.clear)
          .frame(width: totalWidth, height: totalHeight)
          .glassEffect(.regular.interactive(), in: Capsule())
          .glassEffectID("tabBarGlassPlatter", in: tabNamespace)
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
      ForEach(model.tabs) { tab in
        Group {
          if tab.id == highlightedIndex {
            Capsule()
              .fill(
                model.isDark
                  ? Color.white.opacity(0.16)
                  : model.accentColor.opacity(0.16)
              )
              .overlay(
                Capsule()
                  .strokeBorder(
                    model.isDark
                      ? Color.white.opacity(0.28)
                      : model.accentColor.opacity(0.30),
                    lineWidth: 0.75
                  )
              )
              .matchedGeometryEffect(id: "activeTabDroplet", in: tabNamespace)
          } else {
            Color.clear
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .padding(4)
    .frame(width: totalWidth, height: totalHeight)
    .allowsHitTesting(false)
  }

  @ViewBuilder
  private var tabRow: some View {
    HStack(spacing: 2) {
      ForEach(model.tabs) { tab in
        let isSelected = tab.id == highlightedIndex
        let rawSymbol = isSelected ? tab.selectedSfSymbol : tab.sfSymbol
        let symbolName = rawSymbol.isEmpty ? (isSelected ? "circle.fill" : "circle") : rawSymbol
        let foregroundColor: Color = isSelected
          ? model.accentColor
          : (model.isDark ? Color.white.opacity(0.86) : Color.primary.opacity(0.76))

        VStack(spacing: model.isMinimalist ? 0 : 2) {
          ZStack(alignment: .topTrailing) {
            Image(systemName: symbolName)
              .renderingMode(.template)
              .symbolRenderingMode(.monochrome)
              .font(.system(size: model.isMinimalist ? 18 : 20, weight: isSelected ? .semibold : .regular))
              .foregroundStyle(foregroundColor)
              .opacity(1.0)
            if tab.hasBadge {
              Circle()
                .fill(tab.badgeColor)
                .frame(width: 8, height: 8)
                .overlay(
                  Circle().stroke(
                    model.isDark ? Color.black.opacity(0.85) : Color.white.opacity(0.95),
                    lineWidth: 1.2
                  )
                )
                .offset(x: 4, y: -2)
            }
          }
          if !model.isMinimalist && !tab.title.isEmpty {
            Text(tab.title)
              .font(.system(size: 10, weight: isSelected ? .bold : .medium))
              .lineLimit(1)
              .minimumScaleFactor(0.72)
              .foregroundStyle(foregroundColor)
              .opacity(1.0)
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
          .strokeBorder(Color.white.opacity(model.isDark ? 0.22 : 0.45), lineWidth: 0.75)
      )
      .frame(width: totalWidth, height: totalHeight)
      .allowsHitTesting(false)
  }
}

/// Factory for SwiftUI native iOS 26 floating GlassEffectContainer tab bar
/// registered under `"tinta/native_ios_glass_tab_bar"`.
final class NativeIosGlassTabBarFactory: NSObject, FlutterPlatformViewFactory {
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
    return NativeIosGlassTabBarPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }
}

final class NativeIosGlassTabBarPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private let model: NativeIosGlassTabBarModel
  private let hostingController: UIHostingController<NativeIosGlassTabBarSwiftUIView>
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    let channel = FlutterMethodChannel(
      name: "tinta/native_ios_glass_tab_bar_\(viewId)",
      binaryMessenger: messenger
    )
    let model = NativeIosGlassTabBarModel()
    self.channel = channel
    self.model = model
    self.containerView = InteractiveTabBarContainerView(frame: frame)
    self.hostingController = UIHostingController(
      rootView: NativeIosGlassTabBarSwiftUIView(
        model: model,
        onSelect: { idx in
          channel.invokeMethod("onTabSelected", arguments: idx)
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
      withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
        model.selectedIndex = max(0, sel.intValue)
      }
    }
    if let accent = params?["accentColor"] as? NSNumber {
      model.accentColor = Color(tintaArgb: accent.intValue)
    }
    if let dark = params?["isDark"] as? Bool {
      model.isDark = dark
    }
    if let isMin = params?["isMinimalist"] as? Bool {
      model.isMinimalist = isMin
    }
    if let rawTabs = params?["tabs"] as? [Any] {
      let tabDicts = rawTabs.compactMap { $0 as? [String: Any] }
      model.tabs = tabDicts.enumerated().map { idx, dict in
        let badgeInt = (dict["badgeColor"] as? NSNumber)?.intValue
        let sym = (dict["sfSymbol"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let selSym = (dict["selectedSfSymbol"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSym = (sym?.isEmpty == false) ? sym! : "circle"
        let resolvedSel = (selSym?.isEmpty == false) ? selSym! : resolvedSym
        return NativeGlassTabItem(
          id: idx,
          title: dict["title"] as? String ?? "",
          sfSymbol: resolvedSym,
          selectedSfSymbol: resolvedSel,
          hasBadge: (dict["hasBadge"] as? Bool) ?? false,
          badgeColor: badgeInt.map { Color(tintaArgb: $0) } ?? .red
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
