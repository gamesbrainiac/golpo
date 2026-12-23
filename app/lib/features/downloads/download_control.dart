import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Smallest tap target, in logical pixels (project rule).
const double downloadTarget = 44;

/// One text button of at least 44 by 44 points, spoken as "Pause Dracula".
///
/// Each tap runs [onPressed] once: while it is running the button is
/// disabled (and says so to a screen reader), so a double tap never fires
/// twice.
class DownloadControl extends StatefulWidget {
  const DownloadControl({
    required this.text,
    required this.label,
    required this.onPressed,
    this.target = downloadTarget,
    super.key,
  });

  /// Smallest tap target in logical pixels (48 for "Try again").
  final double target;

  final String text;
  final String label;
  final Future<void> Function() onPressed;

  @override
  State<DownloadControl> createState() => _DownloadControlState();
}

class _DownloadControlState extends State<DownloadControl> {
  bool _busy = false;

  Future<void> _tap() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: !_busy,
    label: widget.label,
    excludeSemantics: true,
    onTap: _busy ? null : () => unawaited(_tap()),
    child: TextButton(
      onPressed: _busy ? null : () => unawaited(_tap()),
      style: TextButton.styleFrom(
        minimumSize: Size(widget.target, widget.target),
      ),
      child: Text(widget.text),
    ),
  );
}
