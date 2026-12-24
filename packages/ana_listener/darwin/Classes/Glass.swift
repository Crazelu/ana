#if os(iOS)
import Flutter
import UIKit

/// Liquid Glass to put behind Flutter's widgets, or the closest thing on
/// systems from before it. Takes no touches.
final class GlassFactory: NSObject, FlutterPlatformViewFactory {
    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }

    func create(
        withFrame frame: CGRect, viewIdentifier _: Int64, arguments: Any?
    ) -> FlutterPlatformView {
        Glass(frame: frame, radius: arguments as? Double)
    }

    private final class Glass: NSObject, FlutterPlatformView {
        private let glass: GlassView
        init(frame: CGRect, radius: Double?) {
            glass = GlassView(radius: radius)
            glass.frame = frame
        }
        func view() -> UIView { glass }
    }
}

private final class GlassView: UIVisualEffectView {
    /// Nil makes the ends round.
    private let radius: Double?

    init(radius: Double?) {
        self.radius = radius
        if #available(iOS 26, *) {
            super.init(effect: UIGlassEffect(style: .regular))
            cornerConfiguration = radius.map { .corners(radius: .fixed($0)) } ?? .capsule()
        } else {
            super.init(effect: UIBlurEffect(style: .systemThinMaterial))
            clipsToBounds = true
            layer.cornerCurve = .continuous
        }
        isUserInteractionEnabled = false
    }

    required init?(coder _: NSCoder) { fatalError("Not from a storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #unavailable(iOS 26) { layer.cornerRadius = radius ?? bounds.height / 2 }
    }
}
#else
import AppKit
import FlutterMacOS

/// Liquid Glass to put behind Flutter's widgets, or the closest thing on
/// systems from before it. Takes no clicks.
final class GlassFactory: NSObject, FlutterPlatformViewFactory {
    func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
        FlutterStandardMessageCodec.sharedInstance()
    }

    func create(withViewIdentifier _: Int64, arguments: Any?) -> NSView {
        GlassView(radius: arguments as? Double)
    }
}

private final class GlassView: NSView {
    /// Nil makes the ends round.
    private let radius: Double?
    private let glass: NSView

    init(radius: Double?) {
        self.radius = radius
        if #available(macOS 26, *) {
            glass = NSGlassEffectView()
        } else {
            let blur = NSVisualEffectView()
            blur.material = .popover
            blur.blendingMode = .withinWindow
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.masksToBounds = true
            glass = blur
        }
        super.init(frame: .zero)
        addSubview(glass)
    }

    required init?(coder _: NSCoder) { fatalError("Not from a storyboard") }

    override func hitTest(_: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        glass.frame = bounds
        let radius = radius ?? bounds.height / 2
        if #available(macOS 26, *), let glass = glass as? NSGlassEffectView {
            glass.cornerRadius = radius
        } else {
            glass.layer?.cornerRadius = radius
        }
    }
}
#endif
