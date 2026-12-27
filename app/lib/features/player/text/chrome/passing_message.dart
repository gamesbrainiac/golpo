import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// A message of the Text tab that goes by itself (locate-by-listening task 6.4,
// spec "Messages of the Text tab do not stay"). It lies over the last lines of
// the text, so no line moves when it comes or goes.

/// Key of the message.
const passingMessageKey = ValueKey('text-tab-message');

/// How long a message shows.
const Duration passingMessageTime = Duration(seconds: 6);

/// The same while a screen reader or another aid is on: it takes longer to
/// get to the message.
const Duration passingMessageTimeAssisted = Duration(seconds: 20);

/// The one message the Text tab shows now, or null.
class PassingMessage extends ValueNotifier<String?> {
  PassingMessage() : super(null);

  Timer? _timer;

  /// Shows [text] in place of the message before it, for as long as somebody
  /// with the settings of [context] needs.
  void show(BuildContext context, String text) {
    _timer?.cancel();
    _timer = Timer(
      MediaQuery.accessibleNavigationOf(context)
          ? passingMessageTimeAssisted
          : passingMessageTime,
      hide,
    );
    value = text;
  }

  /// Takes the message away; with [only] just when it is this one.
  void hide([String? only]) {
    if (only != null && value != only) return;
    _timer?.cancel();
    _timer = null;
    value = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// [message] at the lower edge of the text it is laid over. A tap takes it
/// away.
class PassingMessageView extends StatelessWidget {
  const PassingMessageView({required this.message, super.key});

  final PassingMessage message;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: message,
    builder: (context, text, _) {
      if (text == null) return const SizedBox.shrink();
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(GolpoSpacing.sm),
          child: Material(
            key: passingMessageKey,
            color: scheme.surfaceContainerHighest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GolpoSpacing.sm),
              side: BorderSide(color: scheme.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: message.hide,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: GolpoSpacing.md,
                  vertical: GolpoSpacing.sm,
                ),
                child: Semantics(
                  container: true,
                  child: Text(
                    text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
