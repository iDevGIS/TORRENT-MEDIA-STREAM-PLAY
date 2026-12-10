import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    WebRtcTeardown.watch()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}

// ------------------------------------------------------- WebRTC on the way out
//
// From Desktop Deck (its AppDelegate, TestFlight 0.2.14 crash): flutter_webrtc 1.7.0 crashes when the Flutter engine
// goes away (the app is swiped away) while a peer connection still holds a data channel:
// -[FlutterWebRTCPlugin detachFromEngineForRegistrar:] walks each connection's dataChannels *dictionary* as if it held
// channels and sets eventSink on an NSString -> "unrecognized selector" -> SIGABRT. The P2P channels from outside the
// home (deck/p2p.dart) are open while watching, so: just before the scene / app goes, close those connections and
// empty their channel maps. All by name through the Objective-C runtime; a later plugin without these names is left
// alone.
enum WebRtcTeardown {
  static func watch() {
    let nc = NotificationCenter.default
    nc.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: nil) { _ in run() }
    nc.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: nil) { _ in run() }
  }

  static func run() {
    guard let cls = NSClassFromString("FlutterWebRTCPlugin") as? NSObject.Type else { return }
    let shared = NSSelectorFromString("sharedSingleton")
    guard cls.responds(to: shared),
      let plugin = cls.perform(shared)?.takeUnretainedValue() as? NSObject,
      plugin.responds(to: NSSelectorFromString("peerConnections")),
      let pcs = plugin.value(forKey: "peerConnections") as? NSDictionary
    else { return }
    let close = NSSelectorFromString("close")
    let channels = NSSelectorFromString("dataChannels")
    for case let pc as NSObject in pcs.allValues {
      if pc.responds(to: close) { _ = pc.perform(close) }
      if pc.responds(to: channels) {
        (pc.value(forKey: "dataChannels") as? NSMutableDictionary)?.removeAllObjects()
      }
    }
  }
}
