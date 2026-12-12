import Flutter
import SwiftUI
import UIKit

private struct NativeGlassTabItem: Identifiable, Equatable {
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

  @Namespace private var selectionNamespace
  @State private var dragIndex: Int?

  private var highlightedIndex: Int {
    let count = max(1, model.tabs.count)
    return min(max(0, dragIndex ?? model.selectedIndex), count - 1)
  }

  var body: some View {
    GeometryReader { geo in
      contentContainer(totalWidth: max(1, geo.size.width))
        .contentShape(Capsule())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              guard !model.tabs.isEmpty else { return }
              let count = model.tabs.count
              let slotWidth = max(1.0, geo.size.width / CGFloat(count))
              let idx = min(max(0, Int(value.location.x / slotWidth)), count - 1)
              if dragIndex != idx {
                withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
                  dragIndex = idx
                }
                UISelectionFeedbackGenerator().selectionChanged()
              }
            }
            .onEnded { value in
              guard !model.tabs.isEmpty else {
                dragIndex = nil
                return
              }
              let count = model.tabs.count
              let slotWidth = max(1.0, geo.size.width / CGFloat(count))
              let idx = min(max(0, Int(value.location.x / slotWidth)), count - 1)
              withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
                dragIndex = nil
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
  private func contentContainer(totalWidth: CGFloat) -> some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: 6) {
        ZStack {
          Capsule()
            .fill(Color.clear)
            .glassEffect(.regular.interactive(), in: .capsule)
          tabRow
            .padding(4)
        }
        .frame(width: totalWidth)
        .frame(maxHeight: .infinity)
      }
    } else {
      fallbackTabBar(totalWidth: totalWidth)
    }
    #else
    fallbackTabBar(totalWidth: totalWidth)
    #endif
  }

  @ViewBuilder
  private var tabRow: some View {
    HStack(spacing: 2) {
      ForEach(model.tabs) { tab in
        let isSelected = tab.id == highlightedIndex
        let symbolName = isSelected ? tab.selectedSfSymbol : tab.sfSymbol
        VStack(spacing: model.isMinimalist ? 0 : 2) {
          ZStack(alignment: .topTrailing) {
            Image(systemName: symbolName)
              .font(.system(size: model.isMinimalist ? 18 : 20, weight: isSelected ? .semibold : .regular))
              .symbolRenderingMode(.hierarchical)
            if tab.hasBadge {
              Circle()
                .fill(tab.badgeColor)
                .frame(width: 8, height: 8)
                .overlay(
                  Circle().stroke(
                    model.isDark ? Color.black.opacity(0.8) : Color.white.opacity(0.9),
                    lineWidth: 1.2
                  )
                )
                .offset(x: 4, y: -2)
            }
          }
          if !model.isMinimalist {
            Text(tab.title)
              .font(.system(size: 10, weight: isSelected ? .bold : .medium))
              .lineLimit(1)
              .minimumScaleFactor(0.72)
          }
        }
        .foregroundStyle(
          isSelected
            ? model.accentColor
            : (model.isDark ? Color.white.opacity(0.76) : Color.black.opacity(0.72))
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
          if isSelected {
            activeDropletBackground
          }
        }
      }
    }
  }

  @ViewBuilder
  private var activeDropletBackground: some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      Color.clear
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("selected_pill", in: selectionNamespace)
        .matchedGeometryEffect(id: "selected_pill_geo", in: selectionNamespace)
    } else {
      fallbackDroplet
    }
    #else
    fallbackDroplet
    #endif
  }

  @ViewBuilder
  private func fallbackTabBar(totalWidth: CGFloat) -> some View {
    tabRow
      .padding(4)
      .frame(width: totalWidth)
      .frame(maxHeight: .infinity)
      .background(.ultraThinMaterial, in: Capsule())
      .overlay(
        Capsule()
          .strokeBorder(Color.white.opacity(model.isDark ? 0.22 : 0.45), lineWidth: 0.75)
      )
  }

  private var fallbackDroplet: some View {
    Capsule()
      .fill(Color.white.opacity(model.isDark ? 0.14 : 0.42))
      .matchedGeometryEffect(id: "selected_pill_geo", in: selectionNamespace)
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
    self.containerView = UIView(frame: frame)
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

  private func applyParams(_ params: [String: Any]?, animated: Bool) {
    let apply = { [weak self] in
      guard let self = self else { return }
      if let rawTabs = params?["tabs"] as? [[String: Any]] {
        let nextTabs = rawTabs.enumerated().map { idx, dict in
          let badgeInt = (dict["badgeColor"] as? NSNumber)?.intValue
          return NativeGlassTabItem(
            id: idx,
            title: dict["title"] as? String ?? "",
            sfSymbol: dict["sfSymbol"] as? String ?? "circle",
            selectedSfSymbol: dict["selectedSfSymbol"] as? String
              ?? (dict["sfSymbol"] as? String ?? "circle.fill"),
            hasBadge: (dict["hasBadge"] as? Bool) ?? false,
            badgeColor: badgeInt.map { Color(tintaArgb: $0) } ?? .red
          )
        }
        if self.model.tabs != nextTabs {
          self.model.tabs = nextTabs
        }
      }
      if let sel = params?["selectedIndex"] as? NSNumber {
        let maxIdx = max(0, self.model.tabs.count - 1)
        let clamped = self.model.tabs.isEmpty ? max(0, sel.intValue) : min(max(0, sel.intValue), maxIdx)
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
      if let isMin = params?["isMinimalist"] as? Bool {
        self.model.isMinimalist = isMin
      }
      self.containerView.overrideUserInterfaceStyle = self.model.isDark ? .dark : .light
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
