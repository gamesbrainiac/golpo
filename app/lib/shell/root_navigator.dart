import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The app router's root navigator (above the tab shell), one per provider
/// scope. `GolpoApp` gives it to the router; sheets that must cover the
/// whole app, such as plugin sign-in (design W6), are pushed on it.
final rootNavigatorKeyProvider = Provider<GlobalKey<NavigatorState>>(
  (ref) => GlobalKey<NavigatorState>(debugLabel: 'root'),
);
