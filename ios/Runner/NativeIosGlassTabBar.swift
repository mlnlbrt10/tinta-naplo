import Flutter
import UIKit

private struct NativeTabItemSpec: Equatable {
  let title: String
  let sfSymbol: String
  let selectedSfSymbol: String
  let hasBadge: Bool
  let badgeArgb: Int?
}

/// Strictly transparent UIKit container hosting a real `UITabBar` pinned flush
/// to the bottom edge so iOS 26 renders native Liquid Glass refraction,
/// specular rims, and boomerang/droplet stretch physics without clipping.
private final class NativeUITabBarContainerView: UIView {
  let tabBar: UITabBar
  var preferredContentHeight: CGFloat = 54.0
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
    let minIntrinsic = max(49.0, preferredContentHeight) + safeAreaInsets.bottom
    let targetHeight = min(bounds.height, max(fitted.height, minIntrinsic))
    let y = max(0.0, bounds.height - targetHeight)
    tabBar.frame = CGRect(x: 0.0, y: y, width: bounds.width, height: targetHeight)
  }
}

/// Factory for native iOS 26 UIKit `UITabBar` Liquid Glass bottom tab bar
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

final class NativeIosGlassTabBarPlatformView: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let containerView: NativeUITabBarContainerView
  private let tabBar: UITabBar
  private let channel: FlutterMethodChannel

  private var specs: [NativeTabItemSpec] = []
  private var selectedIndex: Int = 0
  private var accentColor: UIColor = .systemBlue
  private var isDark: Bool = true
  private var isOled: Bool = false
  private var isMinimalist: Bool = false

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
    let tabBar = UITabBar(frame: frame)
    self.channel = channel
    self.tabBar = tabBar
    self.containerView = NativeUITabBarContainerView(frame: frame, tabBar: tabBar)
    super.init()

    tabBar.delegate = self
    tabBar.barTintColor = nil
    tabBar.backgroundImage = nil
    tabBar.shadowImage = nil
    tabBar.isTranslucent = true
    tabBar.itemPositioning = .automatic

    containerView.onWindowAttach = { [weak self] in
      self?.refreshAppearanceAndSelection()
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

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    let idx = item.tag
    selectedIndex = idx
    UISelectionFeedbackGenerator().selectionChanged()
    channel.invokeMethod("onTabSelected", arguments: idx)
  }

  private func applyParams(_ params: [String: Any]?, animated: Bool) {
    let apply = { [weak self] in
      guard let self = self else { return }
      var itemsNeedRebuild = false

      if let dark = params?["isDark"] as? Bool, self.isDark != dark {
        self.isDark = dark
      }
      if let oled = params?["isOled"] as? Bool, self.isOled != oled {
        self.isOled = oled
      }
      if let accent = params?["accentColor"] as? NSNumber {
        self.accentColor = UIColor(tintaArgb: accent.intValue)
      }
      if let isMin = params?["isMinimalist"] as? Bool, self.isMinimalist != isMin {
        self.isMinimalist = isMin
        itemsNeedRebuild = true
      }
      if let h = params?["height"] as? NSNumber {
        self.containerView.preferredContentHeight = CGFloat(max(49.0, h.doubleValue))
      }

      if let rawTabs = params?["tabs"] as? [[String: Any]] {
        let nextSpecs = rawTabs.map { dict -> NativeTabItemSpec in
          let rawSymbol = (dict["sfSymbol"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "circle.fill"
          let rawSelected = (dict["selectedSfSymbol"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
          return NativeTabItemSpec(
            title: dict["title"] as? String ?? "",
            sfSymbol: rawSymbol.isEmpty ? "circle.fill" : rawSymbol,
            selectedSfSymbol: (rawSelected?.isEmpty == false) ? rawSelected! : (rawSymbol.isEmpty ? "circle.fill" : rawSymbol),
            hasBadge: (dict["hasBadge"] as? Bool) ?? false,
            badgeArgb: (dict["badgeColor"] as? NSNumber)?.intValue
          )
        }
        if self.specs != nextSpecs {
          self.specs = nextSpecs
          itemsNeedRebuild = true
        }
      }

      if let sel = params?["selectedIndex"] as? NSNumber {
        let maxIdx = max(0, self.specs.count - 1)
        let clamped = self.specs.isEmpty ? max(0, sel.intValue) : min(max(0, sel.intValue), maxIdx)
        self.selectedIndex = clamped
      }

      if itemsNeedRebuild || (self.tabBar.items?.isEmpty ?? true) {
        self.rebuildTabBarItems(animated: animated && !(self.tabBar.items?.isEmpty ?? true))
      }

      self.refreshAppearanceAndSelection()
    }

    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  private func rebuildTabBarItems(animated: Bool) {
    let symbolConfig = UIImage.SymbolConfiguration(pointSize: 18.0, weight: .semibold)
    let fallbackSymbols = ["house.fill", "star.fill", "calendar", "clock.fill", "envelope.fill"]
    let items: [UITabBarItem] = specs.enumerated().map { idx, spec in
      let fallbackName = idx < fallbackSymbols.count ? fallbackSymbols[idx] : "circle.fill"
      let baseImg = UIImage(systemName: spec.sfSymbol, withConfiguration: symbolConfig)
        ?? UIImage(systemName: fallbackName, withConfiguration: symbolConfig)
      let selImg = UIImage(systemName: spec.selectedSfSymbol, withConfiguration: symbolConfig)
        ?? baseImg
      let title: String? = isMinimalist ? nil : spec.title
      let item = UITabBarItem(title: title, image: baseImg, selectedImage: selImg)
      item.tag = idx
      if isMinimalist {
        item.imageInsets = UIEdgeInsets(top: 5, left: 0, bottom: -5, right: 0)
      }
      if spec.hasBadge {
        item.badgeValue = ""
        item.badgeColor = spec.badgeArgb.map { UIColor(tintaArgb: $0) } ?? .systemRed
        item.setBadgeTextAttributes(
          [.font: UIFont.systemFont(ofSize: 8.0, weight: .bold)],
          for: .normal
        )
      } else {
        item.badgeValue = nil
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

    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      // Preserve iOS 26's native Liquid Glass UITabBar appearance (optical
      // lens refraction, specular rim highlights, and boomerang scrub physics)
      // by avoiding opaque background overrides.
      tabBar.isTranslucent = true
      tabBar.backgroundColor = .clear
      tabBar.barTintColor = nil
    } else {
      applyLegacyTranslucentAppearance()
    }
    #else
    applyLegacyTranslucentAppearance()
    #endif

    if let items = tabBar.items, !items.isEmpty {
      let clamped = min(max(0, selectedIndex), items.count - 1)
      let target = items[clamped]
      if tabBar.selectedItem !== target {
        tabBar.selectedItem = target
      }
    }
    containerView.setNeedsLayout()
  }

  private func applyLegacyTranslucentAppearance() {
    let appearance = UITabBarAppearance()
    appearance.configureWithDefaultBackground()
    if isOled && isDark {
      appearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
      appearance.backgroundColor = UIColor.black.withAlphaComponent(0.84)
      appearance.shadowColor = UIColor.white.withAlphaComponent(0.10)
    } else {
      appearance.backgroundEffect = UIBlurEffect(
        style: isDark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight
      )
    }
    tabBar.standardAppearance = appearance
    if #available(iOS 15.0, *) {
      tabBar.scrollEdgeAppearance = appearance
    }
  }

  deinit {
    tabBar.delegate = nil
    channel.setMethodCallHandler(nil)
  }
}
