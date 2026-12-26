import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The platform view type of `RoutePickerView.swift` (`AVRoutePickerView`).
const routePickerViewType = 'me.nafiulis.golpo/route_picker_view';

/// The channel of `RoutePickerView.swift`; method `present` opens the system
/// picker through the live view.
const routePickerChannelName = 'me.nafiulis.golpo/route_picker';

/// Asks the native route picker view to open the system picker: the path of
/// VoiceOver and Switch Control, whose activation reaches the Flutter button
/// and not the native view under it. True when it opened; false when there is
/// no native view (not iOS, or not built yet). Never throws.
Future<bool> openNativeRoutePicker([MethodChannel? channel]) async {
  try {
    final opened =
        await (channel ?? const MethodChannel(routePickerChannelName))
            .invokeMethod<bool>('present');
    return opened ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

/// The real native view: Apple's `AVRoutePickerView` on iOS, nothing
/// elsewhere. Tests override `routePickerViewBuilderProvider` instead.
Widget nativeRoutePickerView(BuildContext context) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
    return const SizedBox.shrink();
  }
  return const UiKitView(viewType: routePickerViewType);
}

/// Lays [native] (the system's picker view, invisible) over [button] so a
/// touch opens the system picker, while the Flutter [button] stays the one
/// accessibility element: the native view is excluded from semantics here and
/// hides itself from accessibility there.
class RoutePickerButton extends StatelessWidget {
  /// Creates the button over the native view built by [native].
  const RoutePickerButton({
    required this.button,
    required this.native,
    super.key,
  });

  /// The visible, labelled Flutter button.
  final Widget button;

  /// Builds the native view.
  final WidgetBuilder native;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        button,
        Positioned.fill(child: ExcludeSemantics(child: native(context))),
      ],
    );
  }
}
