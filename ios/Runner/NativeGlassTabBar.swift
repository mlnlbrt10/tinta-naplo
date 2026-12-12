import Flutter
import SwiftUI
import UIKit

private struct NativeGlassTabSpec: Identifiable, Equatable {
  let id: Int
  let title: String
  let sfSymbol: String
}

private final class NativeGlassTabBarState: ObservableObject {
  @Published var selectedIndex: Int = 0
  @Published var accentColor: Color = .blue
  @Published var isDark: Bool = true
  @Published var hasAbsencesBadge: Bool = false
  @Published var absencesBadgeColor: Color = .red
  @Published var tabs: [NativeGlassTabSpec] = [
    NativeGlassTabSpec(id: 0, title: "Főoldal", sfSymbol: "house.fill"),
    NativeGlassTabSpec(id: 1, title: "Jegyek", sfSymbol: "star.fill"),
    NativeGlassTabSpec(id: 2, title: "Órarend", sfSymbol: "calendar"),
    NativeGlassTabSpec(id: 3, title: "Hiányzások", sfSymbol: "clock.fill"),
  ]
}

private struct NativeGlassTabBarSwiftUIView: View {
  @ObservedObject var state: NativeGlassTabBarState
  let onTabSelected: (Int) -> Void

  @Namespace private var selectionNamespace
  @State private var dragIndex: Int?
  @State private var barWidth: CGFloat = 1

  private var activeIndex: Int {
    let count = max(1, state.tabs.count)
    return min(max(0, dragIndex ?? state.selectedIndex), count - 1)
  }

  var body: some View {
    barContainer
      .frame(maxWidth: .infinity)
      .frame(height: 64)
      .fixedSize(horizontal: false, vertical: true)
      .background(
        GeometryReader { geo in
          Color.clear
            .onAppear {
              barWidth = max(1, geo.size.width)
            }
            .onChange(of: geo.size.width) { newWidth in
              barWidth = max(1, newWidth)
            }
        }
      )
      .contentShape(Capsule())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            let idx = tabIndex(forX: value.location.x)
            if dragIndex != idx {
              withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
                dragIndex = idx
              }
              UISelectionFeedbackGenerator().selectionChanged()
            }
          }
          .onEnded { value in
            let idx = tabIndex(forX: value.location.x)
            withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
              dragIndex = nil
              if state.selectedIndex != idx {
                state.selectedIndex = idx
              }
            }
            onTabSelected(idx)
          }
      )
      .background(Color.clear)
      .preferredColorScheme(state.isDark ? .dark : .light)
  }

  private func tabIndex(forX x: CGFloat) -> Int {
    let count = max(1, state.tabs.count)
    let slotWidth = max(1, barWidth / CGFloat(count))
    return min(max(0, Int(x / slotWidth)), count - 1)
  }

  @ViewBuilder
  private var barContainer: some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: 6) {
        ZStack {
          Capsule()
            .fill(Color.clear)
            .glassEffect(.regular.interactive(), in: .capsule)
          tabStack(isLiquidGlass: true)
            .padding(4)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(height: 64)
      .fixedSize(horizontal: false, vertical: true)
    } else {
      fallbackBar
    }
    #else
    fallbackBar
    #endif
  }

  private var fallbackBar: some View {
    tabStack(isLiquidGlass: false)
      .padding(4)
      .frame(maxWidth: .infinity)
      .frame(height: 64)
      .fixedSize(horizontal: false, vertical: true)
      .background(.ultraThinMaterial, in: Capsule())
      .overlay(
        Capsule()
          .strokeBorder(
            Color.white.opacity(state.isDark ? 0.22 : 0.45),
            lineWidth: 0.75
          )
      )
  }

  @ViewBuilder
  private func tabStack(isLiquidGlass: Bool) -> some View {
    HStack(spacing: 2) {
      ForEach(state.tabs) { tab in
        let isSelected = tab.id == activeIndex
        VStack(spacing: 3) {
          ZStack(alignment: .topTrailing) {
            Image(systemName: tab.sfSymbol)
              .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
              .symbolRenderingMode(.hierarchical)
            if tab.id == 3 && state.hasAbsencesBadge {
              Circle()
                .fill(state.absencesBadgeColor)
                .frame(width: 8, height: 8)
                .overlay(
                  Circle().stroke(
                    state.isDark ? Color.black.opacity(0.85) : Color.white.opacity(0.92),
                    lineWidth: 1.2
                  )
                )
                .offset(x: 4, y: -2)
            }
          }
          Text(tab.title)
            .font(.system(size: 10, weight: isSelected ? .bold : .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .foregroundStyle(
          isSelected
            ? state.accentColor
            : (state.isDark ? Color.white.opacity(0.76) : Color.black.opacity(0.72))
        )
        .frame(maxWidth: .infinity)
        .frame(height: 56)
        .background {
          if isSelected {
            selectedIndicator(isLiquidGlass: isLiquidGlass)
          }
        }
      }
    }
  }

  @ViewBuilder
  private func selectedIndicator(isLiquidGlass: Bool) -> some View {
    #if compiler(>=6.2)
    if isLiquidGlass, #available(iOS 26.0, *) {
      Color.clear
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("selected_pill", in: selectionNamespace)
        .matchedGeometryEffect(id: "selected_pill_geo", in: selectionNamespace)
    } else {
      fallbackIndicator
    }
    #else
    fallbackIndicator
    #endif
  }

  private var fallbackIndicator: some View {
    Capsule()
      .fill(Color.white.opacity(state.isDark ? 0.14 : 0.42))
      .matchedGeometryEffect(id: "selected_pill_geo", in: selectionNamespace)
  }
}

/// Native iOS SwiftUI Liquid Glass floating bottom tab bar factory registered
/// under `"native_ios_glass_tab_bar"`.
final class NativeGlassTabBarFactory: NSObject, FlutterPlatformViewFactory {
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
    return NativeGlassTabBarPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: args,
      messenger: messenger
    )
  }
}

final class NativeGlassTabBarPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private let state: NativeGlassTabBarState
  private let hostingController: UIHostingController<NativeGlassTabBarSwiftUIView>
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    arguments args: Any?,
    messenger: FlutterBinaryMessenger
  ) {
    let channel = FlutterMethodChannel(
      name: "native_ios_glass_tab_bar_\(viewId)",
      binaryMessenger: messenger
    )
    let state = NativeGlassTabBarState()
    self.channel = channel
    self.state = state
    self.containerView = UIView(frame: frame)
    self.hostingController = UIHostingController(
      rootView: NativeGlassTabBarSwiftUIView(
        state: state,
        onTabSelected: { idx in
          channel.invokeMethod("onTabSelected", arguments: idx)
        }
      )
    )
    super.init()

    containerView.backgroundColor = .clear
    containerView.isOpaque = false
    containerView.clipsToBounds = false

    hostingController.view.backgroundColor = .clear
    hostingController.view.isOpaque = false
    hostingController.view.clipsToBounds = false
    if #available(iOS 16.4, *) {
      hostingController.safeAreaRegions = []
    }
    hostingController.view.translatesAutoresizingMaskIntoConstraints = false

    containerView.addSubview(hostingController.view)
    NSLayoutConstraint.activate([
      hostingController.view.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
      hostingController.view.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
      hostingController.view.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
      hostingController.view.heightAnchor.constraint(equalToConstant: 64),
    ])

    applyParams(args as? [String: Any], animated: false)

    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setSelectedIndex":
        if let idx = call.arguments as? NSNumber {
          self?.applySelectedIndex(idx.intValue)
          result(nil)
        } else if let params = call.arguments as? [String: Any],
                  let idx = params["selectedIndex"] as? NSNumber {
          self?.applySelectedIndex(idx.intValue)
          result(nil)
        } else {
          result(nil)
        }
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

  private func applySelectedIndex(_ index: Int) {
    let apply = { [weak self] in
      guard let self = self else { return }
      let clamped = min(max(0, index), max(0, self.state.tabs.count - 1))
      if self.state.selectedIndex != clamped {
        withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
          self.state.selectedIndex = clamped
        }
      }
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  private func applyParams(_ params: [String: Any]?, animated: Bool) {
    guard let params = params else { return }
    let apply = { [weak self] in
      guard let self = self else { return }
      if let titles = params["titles"] as? [String], titles.count == 4 {
        let symbols = ["house.fill", "star.fill", "calendar", "clock.fill"]
        let nextTabs = (0..<4).map { idx in
          NativeGlassTabSpec(id: idx, title: titles[idx], sfSymbol: symbols[idx])
        }
        if self.state.tabs != nextTabs {
          self.state.tabs = nextTabs
        }
      }
      if let sel = params["selectedIndex"] as? NSNumber {
        let clamped = min(max(0, sel.intValue), max(0, self.state.tabs.count - 1))
        if self.state.selectedIndex != clamped {
          if animated {
            withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78)) {
              self.state.selectedIndex = clamped
            }
          } else {
            self.state.selectedIndex = clamped
          }
        }
      }
      if let accent = params["accentColor"] as? NSNumber {
        self.state.accentColor = Color(tintaArgb: accent.intValue)
      }
      if let dark = params["isDark"] as? Bool {
        self.state.isDark = dark
        self.containerView.overrideUserInterfaceStyle = dark ? .dark : .light
      }
      if let hasBadge = params["hasAbsencesBadge"] as? Bool {
        self.state.hasAbsencesBadge = hasBadge
      }
      if let badgeColor = params["absencesBadgeColor"] as? NSNumber {
        self.state.absencesBadgeColor = Color(tintaArgb: badgeColor.intValue)
      }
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
