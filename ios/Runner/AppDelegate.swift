import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let ownerNotifChannelName = "com.bospanglong.pos/owner_notifications"
  private var ownerNotifChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Atur delegate notifikasi lokal di level proses (aman untuk UIScene lifecycle iOS 27).
    // Jangan akses `window` atau register plugin di sini karena Scene belum terbentuk.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // MARK: - FlutterImplicitEngineDelegate (Wajib untuk UIScene lifecycle di Xcode 27 / iOS 27)

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: ownerNotifChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    self.ownerNotifChannel = channel

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "requestPermission":
        self.requestNotificationPermission(result: result)
      case "showTransactionNotification":
        guard let args = call.arguments as? [String: Any] else {
          result(false)
          return
        }
        let id = (args["id"] as? Int) ?? Int(Date().timeIntervalSince1970)
        let title = (args["title"] as? String) ?? "Transaksi Baru"
        let body = (args["body"] as? String) ?? ""
        self.showTransactionNotification(id: id, title: title, body: body, result: result)
      case "startBackgroundMonitor":
        // Aman untuk Sideloadly Free Apple ID (tanpa entitlement aps-environment)
        result(false)
      case "stopBackgroundMonitor":
        result(true)
      case "isBackgroundMonitorRunning":
        result(false)
      case "isBatteryOptimizationIgnored":
        result(true)
      case "requestIgnoreBatteryOptimization":
        result(true)
      case "openChannelSettings":
        DispatchQueue.main.async {
          if let url = URL(string: UIApplication.openSettingsURLString),
             UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
          }
        }
        result(true)
      case "cancelAll":
        let notifCenter = UNUserNotificationCenter.current()
        notifCenter.removeAllDeliveredNotifications()
        notifCenter.removeAllPendingNotificationRequests()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func requestNotificationPermission(result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
      DispatchQueue.main.async {
        result(granted)
      }
    }
  }

  private func showTransactionNotification(
    id: Int,
    title: String,
    body: String,
    result: @escaping FlutterResult
  ) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    if #available(iOS 15.0, *) {
      content.interruptionLevel = .active
      content.relevanceScore = 1.0
    }

    let request = UNNotificationRequest(
      identifier: "owner_tx_\(id)",
      content: content,
      trigger: nil
    )

    UNUserNotificationCenter.current().add(request) { error in
      DispatchQueue.main.async {
        result(error == nil)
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
}
