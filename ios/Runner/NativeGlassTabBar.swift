import Flutter
import UIKit

/// Native iOS UIKit `UITabBar` Liquid Glass floating bottom tab bar factory
/// registered under `"native_ios_glass_tab_bar"`.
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

private final class LegacyNativeTabBarContainerView: UIView {
  let tabBar: UITabBar
  var onWindowAttach: (() -> Void)?
  private var didRefreshForCurrentWindow = false

  init(frame: CGRect, tabBar: UITabBar) {
    self.tabBar = tabBar
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    layer.backgroundColor = UIColor.clear.cgColor
    layer.shadowOpacity = 0

    tabBar.translatesAutoresizingMaskIntoConstraints = true
    tabBar.backgroundColor = .clear
    tabBar.isOpaque = false
    tabBar.isTranslucent = true
    tabBar.clipsToBounds = false
    addSubview(tabBar)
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
    let fitted = tabBar.sizeThatFits(
      CGSize(width: bounds.width, height: bounds.height)
    )
    let targetHeight = min(bounds.height, max(fitted.height, 49.0 + safeAreaInsets.bottom))
    let y = max(0.0, bounds.height - targetHeight)
    tabBar.frame = CGRect(x: 0.0, y: y, width: bounds.width, height: targetHeight)
  }
}

final class NativeGlassTabBarPlatformView: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let containerView: LegacyNativeTabBarContainerView
  private let tabBar: UITabBar
  private let channel: FlutterMethodChannel

  private var titles: [String] = ["Főoldal", "Jegyek", "Órarend", "Hiányzások"]
  private var selectedIndex: Int = 0
  private var accentColor: UIColor = .systemBlue
  private var isDark: Bool = true
  private var hasAbsencesBadge: Bool = false
  private var absencesBadgeColor: UIColor = .systemRed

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
    let tabBar = UITabBar(frame: frame)
    self.channel = channel
    self.tabBar = tabBar
    self.containerView = LegacyNativeTabBarContainerView(frame: frame, tabBar: tabBar)
    super.init()

    tabBar.delegate = self
    tabBar.barTintColor = nil
    tabBar.backgroundImage = nil
    tabBar.shadowImage = nil
    tabBar.isTranslucent = true

    containerView.onWindowAttach = { [weak self] in
      self?.refreshAppearanceAndSelection()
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

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    selectedIndex = item.tag
    UISelectionFeedbackGenerator().selectionChanged()
    channel.invokeMethod("onTabSelected", arguments: item.tag)
  }

  private func applySelectedIndex(_ index: Int) {
    let apply = { [weak self] in
      guard let self = self else { return }
      let clamped = min(max(0, index), max(0, self.titles.count - 1))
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
    guard let params = params else {
      rebuildItems(animated: false)
      refreshAppearanceAndSelection()
      return
    }
    let apply = { [weak self] in
      guard let self = self else { return }
      var needsRebuild = self.tabBar.items?.isEmpty ?? true

      if let nextTitles = params["titles"] as? [String], !nextTitles.isEmpty, self.titles != nextTitles {
        self.titles = nextTitles
        needsRebuild = true
      }
      if let sel = params["selectedIndex"] as? NSNumber {
        let clamped = min(max(0, sel.intValue), max(0, self.titles.count - 1))
        self.selectedIndex = clamped
      }
      if let accent = params["accentColor"] as? NSNumber {
        self.accentColor = UIColor(tintaArgb: accent.intValue)
      }
      if let dark = params["isDark"] as? Bool {
        self.isDark = dark
      }
      if let hasBadge = params["hasAbsencesBadge"] as? Bool, self.hasAbsencesBadge != hasBadge {
        self.hasAbsencesBadge = hasBadge
        needsRebuild = true
      }
      if let badgeColor = params["absencesBadgeColor"] as? NSNumber {
        self.absencesBadgeColor = UIColor(tintaArgb: badgeColor.intValue)
        needsRebuild = true
      }

      if needsRebuild {
        self.rebuildItems(animated: animated && !(self.tabBar.items?.isEmpty ?? true))
      }
      self.refreshAppearanceAndSelection()
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  private func rebuildItems(animated: Bool) {
    let symbols = ["house.fill", "star.fill", "calendar", "clock.fill", "envelope.fill"]
    let config = UIImage.SymbolConfiguration(pointSize: 18.0, weight: .semibold)
    let items: [UITabBarItem] = titles.enumerated().map { idx, title in
      let symbol = idx < symbols.count ? symbols[idx] : "circle.fill"
      let img = UIImage(systemName: symbol, withConfiguration: config)
      let item = UITabBarItem(title: title, image: img, selectedImage: img)
      item.tag = idx
      if idx == 3 && hasAbsencesBadge {
        item.badgeValue = ""
        item.badgeColor = absencesBadgeColor
        item.setBadgeTextAttributes(
          [.font: UIFont.systemFont(ofSize: 8.0, weight: .bold)],
          for: .normal
        )
      }
      return item
    }
    tabBar.setItems(items, animated: animated)
  }

  private func refreshAppearanceAndSelection() {
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    containerView.overrideUserInterfaceStyle = style
    tabBar.overrideUserInterfaceStyle = style
    tabBar.tintColor = accentColor
    tabBar.unselectedItemTintColor = isDark
      ? UIColor.white.withAlphaComponent(0.68)
      : UIColor.black.withAlphaComponent(0.58)

    if let items = tabBar.items, !items.isEmpty {
      let clamped = min(max(0, selectedIndex), items.count - 1)
      let target = items[clamped]
      if tabBar.selectedItem !== target {
        tabBar.selectedItem = target
      }
    }
    containerView.setNeedsLayout()
  }

  deinit {
    tabBar.delegate = nil
    channel.setMethodCallHandler(nil)
  }
}
