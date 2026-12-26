import AVKit
import Flutter
import UIKit

/// The iOS system route picker as a Flutter platform view (add-playback task
/// 7.6, design 13). AirPlay and Bluetooth cannot be chosen in code on iOS: the
/// person has to tap Apple's `AVRoutePickerView`, which then shows the
/// system's own list of outputs.
///
/// The Flutter side draws the visible button (label, icon, colours, 48 pt
/// target, one accessibility element) and lays this view over it, so a touch
/// lands here and the system picker opens. This view therefore
/// - draws nothing (clear tint and background),
/// - is hidden from accessibility (the Flutter button is the only element),
/// - never touches `AVAudioSession`: it neither starts, stops nor configures
///   audio, and it finds no devices itself. The app's existing route
///   observation sees the new route and the sheet updates from it.
///
/// Channel `me.nafiulis.golpo/route_picker`, method `present`: asks the live
/// view to open the system picker (used when VoiceOver or Switch Control
/// activates the Flutter button, which cannot receive the touch). Answers
/// `true` when a view exists, `false` otherwise.
final class RoutePickerViewFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "me.nafiulis.golpo/route_picker_view"
  static let channelName = "me.nafiulis.golpo/route_picker"

  static func register(registrar: FlutterPluginRegistrar) {
    registrar.register(RoutePickerViewFactory(), withId: viewType)
    FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        switch call.method {
        case "present":
          result(GolpoRoutePickerView.live?.present() ?? false)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    RoutePickerPlatformView(frame: frame)
  }
}

private final class RoutePickerPlatformView: NSObject, FlutterPlatformView {
  private let picker: GolpoRoutePickerView

  init(frame: CGRect) {
    picker = GolpoRoutePickerView(frame: frame)
    super.init()
  }

  func view() -> UIView { picker }
}

/// `AVRoutePickerView` with an invisible, full-size touch area.
final class GolpoRoutePickerView: AVRoutePickerView {
  /// The most recently created view, for `present`.
  static weak var live: GolpoRoutePickerView?

  override init(frame: CGRect) {
    super.init(frame: frame)
    configure()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    configure()
  }

  private func configure() {
    backgroundColor = .clear
    tintColor = .clear
    activeTintColor = .clear
    prioritizesVideoDevices = false
    // The Flutter button is the one accessibility element.
    isAccessibilityElement = false
    accessibilityElementsHidden = true
    GolpoRoutePickerView.live = self
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    // The system button sits in the middle at icon size; make all of the
    // view the touch area so the whole Flutter button reacts.
    innerButton?.frame = bounds
  }

  private var innerButton: UIButton? {
    var queue: [UIView] = subviews
    while !queue.isEmpty {
      let view = queue.removeFirst()
      if let button = view as? UIButton { return button }
      queue.append(contentsOf: view.subviews)
    }
    return nil
  }

  /// Opens the system picker as a tap on its button would.
  func present() -> Bool {
    guard let button = innerButton else { return false }
    button.sendActions(for: .touchUpInside)
    return true
  }
}
