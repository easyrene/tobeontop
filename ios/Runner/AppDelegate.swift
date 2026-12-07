import Flutter
import UIKit

private final class RouteFileStreamHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private var pendingUrls: [URL] = []

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    let queuedUrls = pendingUrls
    pendingUrls.removeAll()
    queuedUrls.forEach(deliver)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  func enqueue(_ url: URL) {
    guard url.pathExtension.lowercased() == "gpx" else { return }
    guard eventSink != nil else {
      pendingUrls.append(url)
      return
    }
    deliver(url)
  }

  private func deliver(_ url: URL) {
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let hasScopedAccess = url.startAccessingSecurityScopedResource()
      defer {
        if hasScopedAccess {
          url.stopAccessingSecurityScopedResource()
        }
      }

      do {
        let contents = try Data(contentsOf: url)
        let payload: [String: Any] = [
          "name": url.lastPathComponent,
          "bytes": FlutterStandardTypedData(bytes: contents),
        ]
        DispatchQueue.main.async {
          self?.eventSink?(payload)
        }
      } catch {
        DispatchQueue.main.async {
          self?.eventSink?(
            FlutterError(
              code: "ROUTE_FILE_OPEN_FAILED",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let routeFileStreamHandler = RouteFileStreamHandler()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL {
      routeFileStreamHandler.enqueue(url)
    }
    GeneratedPluginRegistrant.register(with: self)
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterEventChannel(
        name: "com.simplebit.be_on_top/route_files",
        binaryMessenger: controller.binaryMessenger
      ).setStreamHandler(routeFileStreamHandler)
    }
    return launched
  }

  override func application(
    _ application: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    guard url.pathExtension.lowercased() == "gpx" else {
      return super.application(application, open: url, options: options)
    }
    routeFileStreamHandler.enqueue(url)
    return true
  }
}
