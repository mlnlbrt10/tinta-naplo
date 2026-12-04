import Flutter
import SwiftUI
import UIKit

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
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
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
              withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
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
        segmentRow
          .padding(3)
          .frame(width: totalWidth)
          .frame(maxHeight: .infinity)
          .glassEffect(.regular.interactive(), in: Capsule())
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
            HStack(spacing: 4) {
              if let symbol = item.sfSymbol, !symbol.isEmpty {
                Image(systemName: symbol)
                  .font(.system(size: min(14.0, model.fontSize + 1.5), weight: isSelected ? .semibold : .regular))
              }
              if !item.label.isEmpty {
                Text(item.label)
                  .font(.system(size: model.fontSize, weight: isSelected ? .bold : .semibold))
                  .lineLimit(1)
                  .minimumScaleFactor(0.66)
              }
            }
            .padding(.horizontal, 4)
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
      Capsule()
        .fill(model.accentColor.opacity(model.isDark ? 0.18 : 0.14))
        .glassEffect(.regular.interactive(), in: Capsule())
        .glassEffectID("activeSegmentDroplet", in: segmentNamespace)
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
      .fill(model.accentColor.opacity(model.isDark ? 0.22 : 0.16))
      .matchedGeometryEffect(id: "activeSegmentDroplet", in: segmentNamespace)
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
    if let rawItems = params?["items"] as? [[String: Any]] {
      model.items = rawItems.enumerated().map { idx, dict in
        NativeGlassSegmentItem(
          id: idx,
          label: dict["label"] as? String ?? "",
          subLabel: dict["subLabel"] as? String,
          sfSymbol: dict["sfSymbol"] as? String,
          isHighlighted: (dict["isHighlighted"] as? Bool) ?? false
        )
      }
    }
    containerView.overrideUserInterfaceStyle = model.isDark ? .dark : .light
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }
}
