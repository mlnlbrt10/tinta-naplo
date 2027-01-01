import Flutter
import UIKit

private struct NativeSegmentItem: Equatable {
  let label: String
  let subLabel: String?
  let sfSymbol: String?
  let isHighlighted: Bool
}

/// Pure transparent container keeping the native UIKit `UISegmentedControl`
/// pinned to Flutter's full assigned width with zero clipping so iOS 26
/// Liquid Glass rims and interactive selection physics render untouched.
private final class NativeSegmentedBarContainerView: UIView {
  let segmentedControl: UISegmentedControl
  var requestedHeight: CGFloat = 42.0
  var onWindowAttach: (() -> Void)?
  var onWidthChanged: ((CGFloat) -> Void)?
  private var didRefreshForCurrentWindow = false
  private var lastReportedWidth: CGFloat = 0.0

  init(frame: CGRect, segmentedControl: UISegmentedControl) {
    self.segmentedControl = segmentedControl
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    layer.backgroundColor = UIColor.clear.cgColor
    layer.shadowOpacity = 0

    segmentedControl.translatesAutoresizingMaskIntoConstraints = true
    segmentedControl.backgroundColor = .clear
    segmentedControl.isOpaque = false
    segmentedControl.layer.backgroundColor = UIColor.clear.cgColor
    segmentedControl.layer.shadowOpacity = 0
    segmentedControl.clipsToBounds = false
    addSubview(segmentedControl)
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
    guard bounds.width > 0, bounds.height > 0 else { return }
    let targetHeight = min(bounds.height, max(requestedHeight, 32.0))
    let y = max(0.0, (bounds.height - targetHeight) * 0.5)
    segmentedControl.frame = CGRect(
      x: 0.0,
      y: y,
      width: bounds.width,
      height: targetHeight
    )
    if abs(bounds.width - lastReportedWidth) > 2.0 {
      lastReportedWidth = bounds.width
      onWidthChanged?(bounds.width)
    }
  }
}

/// Factory for pure native UIKit `UISegmentedControl` bars registered under
/// `"tinta/native_ios_glass_segmented_bar"`, mirroring `NativeGlassTabBar`.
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
  private let containerView: NativeSegmentedBarContainerView
  private let segmentedControl: UISegmentedControl
  private let channel: FlutterMethodChannel

  private var items: [NativeSegmentItem] = []
  private var lastRebuiltItems: [NativeSegmentItem] = []
  private var lastAppliedFontSize: CGFloat = 0.0
  private var lastAppliedIsDark: Bool?
  private var selectedIndex: Int = 0
  private var accentColor: UIColor = .systemBlue
  private var isDark: Bool = true
  private var fontSize: CGFloat = 13.0
  private var requestedHeight: CGFloat = 42.0
  private var equalFlex: Bool = false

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
    let control = UISegmentedControl(frame: frame)
    self.channel = channel
    self.segmentedControl = control
    self.containerView = NativeSegmentedBarContainerView(
      frame: frame,
      segmentedControl: control
    )
    super.init()

    control.addTarget(
      self,
      action: #selector(handleValueChanged(_:)),
      for: .valueChanged
    )

    containerView.onWindowAttach = { [weak self] in
      self?.refreshAppearanceAndSelection()
    }
    containerView.onWidthChanged = { [weak self] _ in
      self?.refreshTextAttributes()
    }

    applyParams(args as? [String: Any], animated: false)

    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setSelectedIndex":
        if let idx = call.arguments as? NSNumber {
          self?.applySelectedIndex(idx.intValue)
        } else if let params = call.arguments as? [String: Any],
                  let idx = params["selectedIndex"] as? NSNumber {
          self?.applySelectedIndex(idx.intValue)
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

  @objc private func handleValueChanged(_ sender: UISegmentedControl) {
    let idx = sender.selectedSegmentIndex
    guard idx >= 0, idx < items.count else { return }
    selectedIndex = idx
    UISelectionFeedbackGenerator().selectionChanged()
    channel.invokeMethod("onSegmentSelected", arguments: idx)
  }

  private func applySelectedIndex(_ index: Int) {
    let apply = { [weak self] in
      guard let self = self else { return }
      let clamped = self.items.isEmpty
        ? max(0, index)
        : min(max(0, index), self.items.count - 1)
      self.selectedIndex = clamped
      self.refreshAppearanceAndSelection()
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  private func applyParams(_ params: [String: Any]?, animated: Bool) {
    let apply = { [weak self] in
      guard let self = self else { return }
      var needsRebuild = self.segmentedControl.numberOfSegments == 0 && !self.items.isEmpty

      if let rawItems = params?["items"] as? [[String: Any]] {
        let nextItems = rawItems.map { dict in
          NativeSegmentItem(
            label: dict["label"] as? String ?? "",
            subLabel: dict["subLabel"] as? String,
            sfSymbol: dict["sfSymbol"] as? String,
            isHighlighted: (dict["isHighlighted"] as? Bool) ?? false
          )
        }
        if self.items != nextItems {
          self.items = nextItems
          needsRebuild = true
        }
      }
      if let sel = params?["selectedIndex"] as? NSNumber {
        let clamped = self.items.isEmpty
          ? max(0, sel.intValue)
          : min(max(0, sel.intValue), self.items.count - 1)
        self.selectedIndex = clamped
      }
      if let accent = params?["accentColor"] as? NSNumber {
        self.accentColor = UIColor(tintaArgb: accent.intValue)
      }
      if let dark = params?["isDark"] as? Bool {
        self.isDark = dark
      }
      if let nextFontSize = params?["fontSize"] as? NSNumber {
        let clampedFont = CGFloat(max(9.5, nextFontSize.doubleValue))
        if abs(self.fontSize - clampedFont) > 0.01 {
          self.fontSize = clampedFont
          needsRebuild = true
        }
      }
      if let h = params?["height"] as? NSNumber {
        self.requestedHeight = CGFloat(max(32.0, h.doubleValue))
        self.containerView.requestedHeight = self.requestedHeight
      }
      if let eq = params?["equalFlex"] as? Bool {
        self.equalFlex = eq
      }

      if needsRebuild || self.lastRebuiltItems != self.items || self.segmentedControl.numberOfSegments != self.items.count {
        self.rebuildSegments()
      }
      self.refreshAppearanceAndSelection(animated: animated)
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  private func resolveSegmentFontSize() -> CGFloat {
    let preferred = min(max(11.5, fontSize), 14.0)
    let availableWidth = containerView.bounds.width
    guard availableWidth > 10.0, !items.isEmpty else {
      return preferred
    }
    let hasOnlyPlainLabels = items.allSatisfy {
      ($0.subLabel?.isEmpty ?? true) && ($0.sfSymbol?.isEmpty ?? true)
    }
    guard hasOnlyPlainLabels else {
      return preferred
    }

    var candidate = preferred
    while candidate >= 10.5 - 0.01 {
      let font = UIFont.systemFont(ofSize: candidate, weight: .bold)
      if equalFlex {
        let slotW = availableWidth / CGFloat(items.count)
        let widest = items.map {
          ceil(($0.label as NSString).size(withAttributes: [.font: font]).width)
        }.max() ?? 0.0
        if widest + 14.0 <= slotW {
          return candidate
        }
      } else {
        let total = items.reduce(CGFloat(0.0)) { acc, item in
          acc + ceil((item.label as NSString).size(withAttributes: [.font: font]).width) + 20.0
        }
        if total <= availableWidth + 0.5 {
          return candidate
        }
      }
      candidate -= 0.5
    }
    return 10.5
  }

  private func renderSingleLineTemplateImage(
    label: String,
    sfSymbol: String,
    fontSize: CGFloat
  ) -> UIImage {
    let resolvedFont = min(max(11.5, fontSize), 13.5)
    let font = UIFont.systemFont(ofSize: resolvedFont, weight: .semibold)
    let symbolConfig = UIImage.SymbolConfiguration(
      pointSize: max(12.0, resolvedFont + 1.0),
      weight: .semibold
    )
    let icon = UIImage(systemName: sfSymbol, withConfiguration: symbolConfig)
    let str = NSString(string: label)
    let attrs: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: UIColor.black,
    ]
    let textSize = label.isEmpty ? .zero : str.size(withAttributes: attrs)
    let iconSize = icon?.size ?? .zero
    let gap: CGFloat = (!label.isEmpty && icon != nil) ? 4.0 : 0.0
    let contentW = iconSize.width + gap + textSize.width
    let contentH = max(iconSize.height, textSize.height)
    let size = CGSize(
      width: max(22.0, ceil(contentW) + 4.0),
      height: max(22.0, ceil(contentH) + 4.0)
    )
    let renderer = UIGraphicsImageRenderer(size: size)
    let image = renderer.image { _ in
      var x = (size.width - contentW) * 0.5
      if let icon = icon {
        let y = (size.height - iconSize.height) * 0.5
        icon.withTintColor(.black, renderingMode: .alwaysOriginal)
          .draw(in: CGRect(origin: CGPoint(x: x, y: y), size: iconSize))
        x += iconSize.width + gap
      }
      if !label.isEmpty {
        let y = (size.height - textSize.height) * 0.5
        str.draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
      }
    }
    return image.withRenderingMode(.alwaysTemplate)
  }

  private func renderTwoLineTemplateImage(
    label: String,
    subLabel: String,
    fontSize: CGFloat,
    isHighlighted: Bool
  ) -> UIImage {
    let topFont = UIFont.systemFont(
      ofSize: max(12.0, min(fontSize, 13.5)),
      weight: .semibold
    )
    let subFont = UIFont.systemFont(
      ofSize: max(9.5, min(fontSize - 2.0, 11.0)),
      weight: .medium
    )
    let topStr = NSString(string: label)
    let subStr = NSString(string: isHighlighted ? "• \(subLabel)" : subLabel)
    let topAttrs: [NSAttributedString.Key: Any] = [
      .font: topFont,
      .foregroundColor: UIColor.black,
    ]
    let subAttrs: [NSAttributedString.Key: Any] = [
      .font: subFont,
      .foregroundColor: UIColor.black,
    ]
    let topSize = topStr.size(withAttributes: topAttrs)
    let subSize = subStr.size(withAttributes: subAttrs)
    let width = ceil(max(topSize.width, subSize.width)) + 6.0
    let contentH = topSize.height + subSize.height
    let size = CGSize(
      width: max(28.0, width),
      height: max(30.0, ceil(contentH) + 4.0)
    )
    let renderer = UIGraphicsImageRenderer(size: size)
    let image = renderer.image { _ in
      let topX = (size.width - topSize.width) * 0.5
      let subX = (size.width - subSize.width) * 0.5
      let yOffset = max(0.0, (size.height - contentH) * 0.5)
      topStr.draw(at: CGPoint(x: topX, y: yOffset), withAttributes: topAttrs)
      subStr.draw(
        at: CGPoint(x: subX, y: yOffset + topSize.height),
        withAttributes: subAttrs
      )
    }
    return image.withRenderingMode(.alwaysTemplate)
  }

  private func rebuildSegments() {
    lastRebuiltItems = items
    segmentedControl.removeAllSegments()
    let symbolConfig = UIImage.SymbolConfiguration(
      pointSize: max(13.0, min(fontSize + 2.0, 16.0)),
      weight: .semibold
    )
    for (idx, item) in items.enumerated() {
      if let sub = item.subLabel, !sub.isEmpty {
        let img = renderTwoLineTemplateImage(
          label: item.label,
          subLabel: sub,
          fontSize: fontSize,
          isHighlighted: item.isHighlighted
        )
        segmentedControl.insertSegment(with: img, at: idx, animated: false)
      } else if item.label.isEmpty,
                let symbol = item.sfSymbol, !symbol.isEmpty,
                let img = UIImage(systemName: symbol, withConfiguration: symbolConfig) {
        segmentedControl.insertSegment(with: img, at: idx, animated: false)
      } else if let symbol = item.sfSymbol, !symbol.isEmpty {
        let img = renderSingleLineTemplateImage(
          label: item.label,
          sfSymbol: symbol,
          fontSize: fontSize
        )
        segmentedControl.insertSegment(with: img, at: idx, animated: false)
      } else {
        segmentedControl.insertSegment(withTitle: item.label, at: idx, animated: false)
      }
    }
    lastAppliedFontSize = 0.0
  }

  private func refreshTextAttributes() {
    let resolvedSize = resolveSegmentFontSize()
    if abs(resolvedSize - lastAppliedFontSize) < 0.01 && lastAppliedIsDark == isDark {
      return
    }
    lastAppliedFontSize = resolvedSize
    lastAppliedIsDark = isDark
    let normalColor = isDark
      ? UIColor.white.withAlphaComponent(0.76)
      : UIColor.black.withAlphaComponent(0.64)
    let selectedColor = isDark ? UIColor.white : UIColor.black
    segmentedControl.setTitleTextAttributes(
      [
        .font: UIFont.systemFont(ofSize: resolvedSize, weight: .semibold),
        .foregroundColor: normalColor,
      ],
      for: .normal
    )
    segmentedControl.setTitleTextAttributes(
      [
        .font: UIFont.systemFont(ofSize: resolvedSize, weight: .bold),
        .foregroundColor: selectedColor,
      ],
      for: .selected
    )
  }

  private func refreshAppearanceAndSelection(animated: Bool = false) {
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    segmentedControl.overrideUserInterfaceStyle = style
    segmentedControl.tintColor = accentColor
    // Leave selectedSegmentTintColor, backgroundImage, and dividerImage nil so
    // iOS 26 applies pure native Liquid Glass automatically without glitches.
    segmentedControl.selectedSegmentTintColor = nil
    segmentedControl.apportionsSegmentWidthsByContent = !equalFlex

    refreshTextAttributes()

    if !items.isEmpty {
      let clamped = min(max(0, selectedIndex), items.count - 1)
      if segmentedControl.selectedSegmentIndex != clamped {
        if animated {
          UIView.animate(withDuration: 0.22) {
            self.segmentedControl.selectedSegmentIndex = clamped
          }
        } else {
          segmentedControl.selectedSegmentIndex = clamped
        }
      }
    } else if segmentedControl.selectedSegmentIndex != UISegmentedControl.noSegment {
      segmentedControl.selectedSegmentIndex = UISegmentedControl.noSegment
    }
    containerView.setNeedsLayout()
  }

  deinit {
    segmentedControl.removeTarget(
      self,
      action: #selector(handleValueChanged(_:)),
      for: .valueChanged
    )
    channel.setMethodCallHandler(nil)
  }
}
