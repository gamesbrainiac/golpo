import 'dart:async';

import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the warning's parts, for tests.
const anyWebsiteDialogKey = ValueKey('plugin-any-website-dialog');
const anyWebsiteCancelKey = ValueKey('plugin-any-website-cancel');
const anyWebsiteConfirmKey = ValueKey('plugin-any-website-confirm');

/// How long the confirming button stays disabled after the warning appears,
/// so a second tap meant for the switch cannot confirm. Same value as the
/// remove and spend confirmations.
const Duration anyWebsiteArmDelay = Duration(milliseconds: 600);

const double _minTarget = 48;

/// Warns before the plugin [name] may contact any website. Resolves true only
/// when "Allow any website" is pressed there; Cancel, a tap outside and back
/// resolve false. Focus starts on Cancel. [keys]: the plugin may hold keys the
/// user entered.
Future<bool> confirmAnyWebsite(
  BuildContext context, {
  required String name,
  required bool keys,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _AnyWebsiteDialog(name: name, keys: keys),
    ) ??
    false;

class _AnyWebsiteDialog extends StatefulWidget {
  const _AnyWebsiteDialog({required this.name, required this.keys});

  final String name;
  final bool keys;

  @override
  State<_AnyWebsiteDialog> createState() => _AnyWebsiteDialogState();
}

class _AnyWebsiteDialogState extends State<_AnyWebsiteDialog> {
  late final Timer _arm;
  var _armed = false;
  var _closing = false;

  @override
  void initState() {
    super.initState();
    _arm = Timer(anyWebsiteArmDelay, () {
      if (mounted) setState(() => _armed = true);
    });
  }

  @override
  void dispose() {
    _arm.cancel();
    super.dispose();
  }

  void _close({required bool confirmed}) {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop(confirmed);
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return AlertDialog(
      key: anyWebsiteDialogKey,
      title: Text(allowAnyWebsiteTitle(widget.name)),
      // Title and text scroll together, so a long plugin name at a large text
      // size cannot push the buttons off the screen.
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(allowAnyWebsiteBody(widget.name, keys: widget.keys)),
          const SizedBox(height: GolpoSpacing.lg),
          const Text(allowAnyWebsiteAdvice),
        ],
      ),
      actions: [
        TextButton(
          key: anyWebsiteCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
          ),
          onPressed: () => _close(confirmed: false),
          child: const Text(allowAnyWebsiteCancelLabel),
        ),
        FilledButton(
          key: anyWebsiteConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: const Size(_minTarget, _minTarget),
            backgroundColor: palette.danger,
            foregroundColor: palette.onAccent,
          ),
          onPressed: _armed ? () => _close(confirmed: true) : null,
          child: const Text(allowAnyWebsiteLabel),
        ),
      ],
    );
  }
}
