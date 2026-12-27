import BackgroundTasks
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let bgRefreshTaskId = "hu.mlnlbrt.tintanaplo.bg_sync"
  private var dynamicIconChannel: FlutterMethodChannel?
  private var notificationsChannel: FlutterMethodChannel?
  private var homeWidgetChannel: FlutterMethodChannel?
  private var pendingNotificationPayload: String?
  private var backgroundSyncEnabled: Bool = true
  private var backgroundSyncIntervalMinutes: Int = 15

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    registerBackgroundRefreshTask()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationDidEnterBackground(_ application: UIApplication) {
    super.applicationDidEnterBackground(application)
    if backgroundSyncEnabled {
      scheduleNextBackgroundRefresh()
    }
  }

  private func registerBackgroundRefreshTask() {
    if #available(iOS 13.0, *) {
      BGTaskScheduler.shared.register(
        forTaskWithIdentifier: Self.bgRefreshTaskId,
        using: nil
      ) { [weak self] task in
        guard let refreshTask = task as? BGAppRefreshTask else {
          task.setTaskCompleted(success: false)
          return
        }
        self?.handleBackgroundRefreshTask(refreshTask)
      }
    }
  }

  private func scheduleNextBackgroundRefresh() {
    if #available(iOS 13.0, *) {
      guard backgroundSyncEnabled else {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.bgRefreshTaskId)
        return
      }
      let request = BGAppRefreshTaskRequest(identifier: Self.bgRefreshTaskId)
      let safeMinutes = max(15, backgroundSyncIntervalMinutes)
      request.earliestBeginDate = Date(timeIntervalSinceNow: TimeInterval(safeMinutes * 60))
      try? BGTaskScheduler.shared.submit(request)
    }
  }

  @available(iOS 13.0, *)
  private func handleBackgroundRefreshTask(_ task: BGAppRefreshTask) {
    scheduleNextBackgroundRefresh()
    var finished = false
    let completeOnce: (Bool) -> Void = { success in
      if !finished {
        finished = true
        task.setTaskCompleted(success: success)
      }
    }
    task.expirationHandler = {
      completeOnce(false)
    }
    DispatchQueue.main.async { [weak self] in
      _ = NativeIosLiveActivityManager.shared.refreshLiveUpdateNow()
      guard let channel = self?.notificationsChannel else {
        completeOnce(true)
        return
      }
      channel.invokeMethod("onBackgroundFetchRequested", arguments: nil) { _ in
        completeOnce(true)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 20.0) {
        completeOnce(true)
      }
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TintaDynamicIconPlugin") {
      let channel = FlutterMethodChannel(
        name: "hu.mlnlbrt.tintanaplo/dynamic_icon",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleDynamicIconCall(call, result: result)
      }
      self.dynamicIconChannel = channel
    }

    if let glassRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "TintaNativeLiquidGlassPlugin") {
      let messenger = glassRegistrar.messenger()
      glassRegistrar.register(
        NativeLiquidGlassViewFactory(messenger: messenger),
        withId: "tinta/native_liquid_glass"
      )
      glassRegistrar.register(
        NativeIosGlassTabBarFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_tab_bar"
      )
      glassRegistrar.register(
        NativeGlassTabBarFactory(messenger: messenger),
        withId: "native_ios_glass_tab_bar"
      )
      glassRegistrar.register(
        NativeIosGlassSegmentedBarFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_segmented_bar"
      )
      glassRegistrar.register(
        NativeIosGlassButtonFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_button"
      )
      glassRegistrar.register(
        NativeIosGlassSwitchFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_switch"
      )
      glassRegistrar.register(
        NativeIosGlassSliderFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_slider"
      )
    }

    if let notifRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "TintaNotificationsPlugin") {
      let channel = FlutterMethodChannel(
        name: "hu.mlnlbrt.tintanaplo/notifications",
        binaryMessenger: notifRegistrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleNotificationsCall(call, result: result)
      }
      self.notificationsChannel = channel
    }

    if let widgetRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "TintaHomeWidgetLiveActivityPlugin") {
      let widgetChannel = FlutterMethodChannel(
        name: "hu.mlnlbrt.tintanaplo/home_widget",
        binaryMessenger: widgetRegistrar.messenger()
      )
      widgetChannel.setMethodCallHandler { [weak self] call, result in
        self?.handleHomeWidgetCall(call, result: result)
      }
      self.homeWidgetChannel = widgetChannel
    }

    if let shareRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "TintaSharePlugin") {
      let shareChannel = FlutterMethodChannel(
        name: "hu.mlnlbrt.tintanaplo/share",
        binaryMessenger: shareRegistrar.messenger()
      )
      shareChannel.setMethodCallHandler { call, result in
        guard call.method == "shareImage",
              let args = call.arguments as? [String: Any],
              let path = args["filePath"] as? String,
              !path.isEmpty else {
          result(false)
          return
        }
        let text = args["text"] as? String ?? ""
        let fileUrl = URL(fileURLWithPath: path)
        DispatchQueue.main.async {
          var items: [Any] = [fileUrl]
          if !text.isEmpty {
            items.append(text)
          }
          let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
          let rootVC = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })?.rootViewController
          if let presenter = rootVC {
            if let popover = activityVC.popoverPresentationController {
              popover.sourceView = presenter.view
              popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            }
            presenter.present(activityVC, animated: true) {
              result(true)
            }
          } else {
            result(false)
          }
        }
      }
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    if let payload = (userInfo["payloadJson"] as? String) ?? (userInfo["payload"] as? String),
       !payload.isEmpty {
      pendingNotificationPayload = payload
      DispatchQueue.main.async { [weak self] in
        self?.notificationsChannel?.invokeMethod("onNotificationTapped", arguments: payload)
      }
    }
    completionHandler()
  }

  private func handleNotificationsCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "hasNotificationPermissions", "hasPermissions":
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let granted: Bool
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
          granted = true
        default:
          granted = false
        }
        DispatchQueue.main.async {
          result(granted)
        }
      }

    case "requestNotificationPermissions", "requestPermissions":
      UNUserNotificationCenter.current().requestAuthorization(
        options: [.alert, .badge, .sound]
      ) { granted, _ in
        DispatchQueue.main.async {
          result(granted)
        }
      }

    case "showNotification":
      guard let args = call.arguments as? [String: Any] else {
        result(false)
        return
      }
      let title = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Tinta Napló"
      let body = (args["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let payload = (args["payloadJson"] as? String) ?? (args["payload"] as? String)
      let rawId = (args["notificationId"] as? NSNumber) ?? (args["id"] as? NSNumber)
      let identifier = rawId != nil
          ? "tinta_notif_\(rawId!.intValue)"
          : "tinta_notif_\(UUID().uuidString)"

      let content = UNMutableNotificationContent()
      content.title = title.isEmpty ? "Tinta Napló" : title
      content.body = body
      content.sound = .default
      if let payload = payload, !payload.isEmpty {
        content.userInfo = ["payloadJson": payload]
      }

      let request = UNNotificationRequest(
        identifier: identifier,
        content: content,
        trigger: nil
      )
      UNUserNotificationCenter.current().add(request) { error in
        DispatchQueue.main.async {
          if let error = error {
            result(
              FlutterError(
                code: "IOS_NOTIFICATION_FAILED",
                message: error.localizedDescription,
                details: nil
              )
            )
          } else {
            result(true)
          }
        }
      }

    case "consumePendingNotificationPayload", "consumePendingPayload":
      let payload = pendingNotificationPayload
      pendingNotificationPayload = nil
      result(payload)

    case "configureBackgroundSync", "syncBackgroundSchedule":
      let args = call.arguments as? [String: Any]
      backgroundSyncEnabled = (args?["enabled"] as? Bool) ?? true
      backgroundSyncIntervalMinutes = (args?["intervalMinutes"] as? NSNumber)?.intValue ?? 15
      scheduleNextBackgroundRefresh()
      result(true)

    case "triggerImmediateSync":
      DispatchQueue.main.async { [weak self] in
        self?.notificationsChannel?.invokeMethod("onBackgroundFetchRequested", arguments: nil)
      }
      result(true)

    case "scheduleHomeworkReminders":
      let args = call.arguments as? [String: Any]
      let reminders = (args?["reminders"] as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
      let center = UNUserNotificationCenter.current()
      let prefix = "tinta_hw_reminder_"
      let ids = (0..<10).map { "\(prefix)\($0)" }
      center.removePendingNotificationRequests(withIdentifiers: ids)
      let nowMs = Date().timeIntervalSince1970 * 1000.0
      for (idx, item) in reminders.prefix(10).enumerated() {
        guard let triggerAtMs = (item["triggerAtMs"] as? NSNumber)?.doubleValue,
              triggerAtMs > nowMs else {
          continue
        }
        let triggerDate = Date(timeIntervalSince1970: triggerAtMs / 1000.0)
        let comps = Calendar.current.dateComponents(
          [.year, .month, .day, .hour, .minute, .second],
          from: triggerDate
        )
        let content = UNMutableNotificationContent()
        content.title = item["title"] as? String ?? "Házi feladat emlékeztető"
        content.body = item["body"] as? String ?? "Helószia! Még nincs kész minden házid holnapra 📚"
        content.sound = .default
        if let payloadJson = item["payloadJson"] as? String, !payloadJson.isEmpty {
          content.userInfo = ["payloadJson": payloadJson]
        }
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let req = UNNotificationRequest(identifier: "\(prefix)\(idx)", content: content, trigger: trigger)
        center.add(req, withCompletionHandler: nil)
      }
      result(true)

    case "cancelHomeworkReminders":
      let ids = (0..<10).map { "tinta_hw_reminder_\($0)" }
      UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleHomeWidgetCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "syncTimetableData":
      guard let json = args?["timetableJson"] as? String, !json.isEmpty else {
        result(false)
        return
      }
      let accent = (args?["accentColorArgb"] as? NSNumber)?.intValue
      let liveEnabled = args?["liveActivityEnabled"] as? Bool
      let preserve = (args?["preserveExistingLessonsIfEmpty"] as? Bool) ?? true
      let ok = NativeIosLiveActivityManager.shared.syncTimetableData(
        timetableJson: json,
        accentColorArgb: accent,
        liveActivityEnabled: liveEnabled,
        preserveExistingIfEmpty: preserve
      )
      result(ok)

    case "setLiveActivityEnabled":
      let enabled = (args?["enabled"] as? Bool) ?? false
      let ok = NativeIosLiveActivityManager.shared.setLiveActivityEnabled(enabled)
      result(ok)

    case "refreshLiveUpdateNow":
      let ok = NativeIosLiveActivityManager.shared.refreshLiveUpdateNow()
      result(ok)

    case "triggerTestLiveActivity":
      let accent = (args?["accentColorArgb"] as? NSNumber)?.intValue
      let ok = NativeIosLiveActivityManager.shared.triggerTestLiveActivity(
        accentColorArgb: accent
      )
      result(ok)

    case "endLiveActivity":
      NativeIosLiveActivityManager.shared.endAllActivities()
      result(true)

    case "areLiveActivitiesEnabled", "canPostPromotedNotifications":
      result(NativeIosLiveActivityManager.shared.areActivitiesEnabled())

    case "consumePendingOpenTimetableTab", "consumePendingOpenHomeworkTab":
      result(false)

    case "syncHomeworkData":
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleDynamicIconCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getAppIcon":
      DispatchQueue.main.async {
        let current = UIApplication.shared.alternateIconName ?? "default"
        result(current)
      }
    case "setAppIcon":
      let args = call.arguments as? [String: Any]
      let rawName = (args?["iconName"] as? String ?? "default").trimmingCharacters(in: .whitespacesAndNewlines)
      let targetIconName: String?
      switch rawName {
      case "classic", "icon_classic", ".MainActivityClassic", "MainActivityClassic":
        targetIconName = "icon_classic"
      case "xmas_oled", "icon_christmas_cookies_oled", "christmas_cookies_oled", "icon_christmas_oled", "christmas_oled":
        targetIconName = "xmas_oled"
      case "xmas_red", "icon_christmas_cookies_red", "christmas_cookies_red", "icon_christmas", "christmas":
        targetIconName = "xmas_red"
      default:
        targetIconName = nil
      }
      DispatchQueue.main.async {
        guard UIApplication.shared.supportsAlternateIcons else {
          result(nil)
          return
        }
        if UIApplication.shared.alternateIconName == targetIconName {
          result(targetIconName ?? "default")
          return
        }
        UIApplication.shared.setAlternateIconName(targetIconName) { error in
          if let error = error {
            result(
              FlutterError(
                code: "ICON_SWITCH_FAILED",
                message: error.localizedDescription,
                details: nil
              )
            )
          } else {
            result(targetIconName ?? "default")
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
