import 'package:go_router/go_router.dart';
import 'package:golpo/shell/app_router.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The application root: themed [MaterialApp.router] over the tab shell.
class GolpoApp extends StatefulWidget {
  const GolpoApp({super.key, this.initialLocation = AppRoutes.library});

  /// Where the router starts; the library on a normal launch.
  final String initialLocation;

  @override
  State<GolpoApp> createState() => _GolpoAppState();
}

class _GolpoAppState extends State<GolpoApp> {
  late final GoRouter _router = buildRouter(
    initialLocation: widget.initialLocation,
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Golpo',
      theme: GolpoTheme.light(),
      darkTheme: GolpoTheme.dark(),
      themeMode: ThemeMode.system,
      routerConfig: _router,
    );
  }
}
