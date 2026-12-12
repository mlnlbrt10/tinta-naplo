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
  @Published var accentColor: Color = .blue
  @Published var isDark: Bool = true
  @Published var fontSize: CGFloat = 12.0
  @Published var isCapsuleTrack: Bool = false
}

private struct NativeIosGlassSegmentedBarSwiftUIView: View {
  @ObservedObject var model: NativeIosGlassSegmentedBarModel
  let onSelect: (Int) -> Void

  @Namespace private var selectionNamespace
  @State private var dragIndex: Int?

  private var highlightedIndex: Int {
    let count = max(1, model.items.count)
    return min(max(0, dragIndex ?? model.selectedIndex), count - 1)
  }

  var body: some View {
    GeometryReader { geo in
      containerBody(totalWidth: max(1, geo.size.width))
        .contentShape(Capsule())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              guard !model.items.isEmpty else { return }
              let count = model.items.count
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
              guard !model.items.isEmpty else {
                dragIndex = nil
                return
              }
              let count = model.items.count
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
  private func containerBody(totalWidth: CGFloat) -> some View {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: 4) {
        ZStack {
          Capsule()
            .fill(Color.clear)
            .glassEffect(.regular.interactive(), in: .capsule)
          segmentRow
            .padding(3)
        }
        .frame(width: totalWidth)
        .frame(maxHeight: .infinity)
      }
    } else {
      fallbackTrack(totalWidth: totalWidth)
    }
    #else
    fallbackTrack(totalWidth: totalWidth)
    #endif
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
              : (model.isDark ? Color.white.opacity(0.76) : Color.black.opacity(0.68)))

        Group {
          if let sub = item.subLabel, !sub.isEmpty {
            VStack(spacing: 1) {
              Text(item.label)
                .font(.system(size: model.fontSize, weight: isSelected ? .bold : .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.68)
              Text(sub)
                .font(.system(size: max(9.0, model.fontSize - 1.5), weight: isSelected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.68)
                .opacity(isSelected ? 0.92 : 0.74)
            }
          } else {
            let hasIcon = item.sfSymbol.map { !$0.isEmpty } ?? false
            HStack(spacing: hasIcon ? 4 : 0) {
              if let symbol = item.sfSymbol, !symbol.isEmpty {
                Image(systemName: symbol)
                  .font(.system(size: min(14.0, model.fontSize + 1.5), weight: isSelected ? .semibold : .regular))
              }
              if !item.label.isEmpty {
                Text(item.label)
                  .font(.system(size: model.fontSize, weight: isSelected ? .bold : .semibold))
                  .lineLimit(1)
                  .allowsTightening(true)
                  .minimumScaleFactor(0.60)
              }
            }
            .padding(.horizontal, hasIcon ? 4 : 2)
          }
        }
        .foregroundStyle(fgColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
          if isSelected {
            activeDroplet
          }
        }
      }
    }
  }

  @ViewBuilder
  private var activeDroplet: some View {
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
  private func fallbackTrack(totalWidth: CGFloat) -> some View {
    segmentRow
      .padding(3)
      .frame(width: totalWidth)
      .frame(maxHeight: .infinity)
      .background(.ultraThinMaterial, in: Capsule())
      .overlay(
        Capsule()
          .strokeBorder(
            Color.white.opacity(model.isDark ? (model.isCapsuleTrack ? 0.22 : 0.16) : 0.45),
            lineWidth: 0.75
          )
      )
  }

  private var fallbackDroplet: some View {
    Capsule()
      .fill(Color.white.opacity(model.isDark ? 0.14 : 0.42))
      .matchedGeometryEffect(id: "selected_pill_geo", in: selectionNamespace)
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
    self.containerView = UIView(frame: frame)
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
      if let capsuleTrack = params?["isCapsuleTrack"] as? Bool {
        self.model.isCapsuleTrack = capsuleTrack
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
