import AVFoundation
#if os(iOS)
import Accessibility
import Flutter
import UIKit
#else
import AppKit
import FlutterMacOS
#endif

/// Answers on the same channels as ListenerPlugin.kt does on Android.
public final class ListenerPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private let assets: (String) -> URL
    private let listener: Listener

    private init(assets: @escaping (String) -> URL) {
        self.assets = assets
        listener = Listener(models: assets("assets/speech"))
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        #if os(iOS)
        let messenger = registrar.messenger()
        #else
        let messenger = registrar.messenger
        #endif
        let plugin = ListenerPlugin {
            Bundle.main.bundleURL.appendingPathComponent(registrar.lookupKey(forAsset: $0))
        }
        registrar.addMethodCallDelegate(
            plugin, channel: FlutterMethodChannel(name: "ana/listener", binaryMessenger: messenger)
        )
        registrar.register(GlassFactory(), withId: "ana/glass")
        FlutterEventChannel(name: "ana/listener/events", binaryMessenger: messenger)
            .setStreamHandler(plugin)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "start":
            listener.start()
            result(nil)
        case "stop":
            listener.stop()
            result(nil)
        case "mute":
            listener.mute(call.arguments as! Bool)
            result(nil)
        case "keep":
            listener.keep(call.arguments as! Int)
            result(nil)
        case "hasMicrophone":
            result(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        case "requestMicrophone":
            AVCaptureDevice.requestAccess(for: .audio) { allowed in
                DispatchQueue.main.async { result(allowed) }
            }
        case "openSettings":
            #if os(iOS)
            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            #else
            NSWorkspace.shared.open(URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
            )!)
            #endif
            result(nil)
        case "openVoiceSettings":
            #if os(iOS)
            openVoiceSettings()
            #else
            NSWorkspace.shared.open(URL(
                string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent"
            )!)
            #endif
            result(nil)
        case "install":
            // Assets are ordinary files here, so there is nothing to unpack.
            result(assets(call.arguments as! String).path)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    #if os(iOS)
    private func openVoiceSettings() {
        let ownSettings = URL(string: UIApplication.openSettingsURLString)!
        guard #available(iOS 18, *) else { return UIApplication.shared.open(ownSettings) }
        Task { @MainActor in
            do {
                // Apps can only open a few pages. This one is right below
                // the voices, one step back.
                try await AccessibilitySettings.openSettings(
                    for: .personalVoiceAllowAppsToRequestToUse
                )
            } catch {
                await UIApplication.shared.open(ownSettings)
            }
        }
    }
    #endif

    public func onListen(
        withArguments _: Any?, eventSink sink: @escaping FlutterEventSink
    ) -> FlutterError? {
        listener.onEvent = { event in
            sink(event.mapValues { value in
                (value as? [Float]).map { floats in
                    FlutterStandardTypedData(float32: floats.withUnsafeBytes { Data($0) })
                } ?? value ?? NSNull()
            })
        }
        return nil
    }

    public func onCancel(withArguments _: Any?) -> FlutterError? {
        // With nobody to answer, don't keep the microphone open.
        listener.onEvent = nil
        listener.stop()
        return nil
    }
}
