import 'dart:ui' show Size;

import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';

/// A device the shell is tested on: its window size in portrait and the system
/// insets (display cutout, status bar, gesture bar) in each orientation.
///
/// Sizes are logical pixels; the tests use a device pixel ratio of 1 so
/// logical and physical pixels are the same.
class DeviceModel {
  const DeviceModel({
    required this.name,
    required this.portrait,
    required this.portraitInsets,
    required this.landscapeInsets,
  });

  final String name;

  /// The window size held upright (width < height).
  final Size portrait;

  /// The system insets of a device with a display cutout, in portrait.
  final EdgeInsets portraitInsets;

  /// The system insets of a device with a display cutout, in landscape.
  final EdgeInsets landscapeInsets;

  Size sizeFor({required bool landscape}) =>
      landscape ? Size(portrait.height, portrait.width) : portrait;

  @override
  String toString() => name;
}

/// A phone with a notch: 390x844 portrait, 844x390 landscape.
const phone = DeviceModel(
  name: 'phone',
  portrait: Size(390, 844),
  portraitInsets: EdgeInsets.only(top: 47, bottom: 34),
  landscapeInsets: EdgeInsets.only(left: 47, right: 47, bottom: 21),
);

/// An 11 inch tablet like the Galaxy Tab S8: about 800x1280 portrait, 1280x800
/// landscape, with a status bar and a gesture bar.
const tablet = DeviceModel(
  name: 'tablet',
  portrait: Size(800, 1280),
  portraitInsets: EdgeInsets.only(top: 24, bottom: 16),
  landscapeInsets: EdgeInsets.only(top: 24, bottom: 16),
);

/// What the next [applyDevice] puts on the test window.
class DeviceSetup {
  DeviceModel model = phone;
  bool landscape = false;

  /// Whether the system insets of [model] are applied (a notch or gesture
  /// bar); false means a plain screen with no insets.
  bool cutout = false;
  double textScale = 1;

  /// Device pixels per logical pixel; 1 everywhere but the landing-page
  /// pictures (test/landing), which are rendered at 2 or 2.5.
  double pixelRatio = 1;

  /// A window size that replaces the model's, for sizes no model has (a 320
  /// point phone); null uses the model's size for the orientation.
  Size? sizeOverride;

  Size get size => sizeOverride ?? model.sizeFor(landscape: landscape);

  EdgeInsets get insets => !cutout
      ? EdgeInsets.zero
      : landscape
      ? model.landscapeInsets
      : model.portraitInsets;
}

/// The device the current test runs on. Reset after every test.
DeviceSetup device = DeviceSetup();

bool _resetRegistered = false;

/// Puts [device] on the test window: size, insets and text scale.
///
/// Safe to call before or after the app is pumped; call `pump` after it to see
/// the app react to a changed window.
void applyDevice(WidgetTester tester) {
  if (!_resetRegistered) {
    _resetRegistered = true;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
      device = DeviceSetup();
      _resetRegistered = false;
    });
  }
  final view = tester.view;
  view.devicePixelRatio = device.pixelRatio;
  view.physicalSize = device.size * device.pixelRatio;
  final insets = device.insets;
  final padding = FakeViewPadding(
    left: insets.left,
    top: insets.top,
    right: insets.right,
    bottom: insets.bottom,
  );
  view.padding = padding;
  view.viewPadding = padding;
  tester.platformDispatcher.textScaleFactorTestValue = device.textScale;
}

/// Sets the device model, orientation, cutout and text scale in one go.
void useDevice(
  WidgetTester tester,
  DeviceModel model, {
  bool landscape = false,
  bool cutout = false,
  double textScale = 1,
  Size? size,
  double pixelRatio = 1,
}) {
  device
    ..pixelRatio = pixelRatio
    ..model = model
    ..landscape = landscape
    ..cutout = cutout
    ..textScale = textScale
    ..sizeOverride = size;
  applyDevice(tester);
}

/// Rotates the running device and lets the app settle.
Future<void> rotateDevice(
  WidgetTester tester, {
  required bool landscape,
}) async {
  device.landscape = landscape;
  applyDevice(tester);
  await tester.pumpAndSettle();
}
