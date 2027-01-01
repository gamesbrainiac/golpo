import 'package:flutter/widgets.dart';

/// Calls [onResumed] whenever the app is back in front, for example from the
/// system settings. Add it to the [WidgetsBinding] and remove it again.
class ResumeObserver with WidgetsBindingObserver {
  ResumeObserver(this.onResumed);

  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResumed();
  }
}
