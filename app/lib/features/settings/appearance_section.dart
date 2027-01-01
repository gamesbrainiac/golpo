import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:material_ui/material_ui.dart';

/// The names of the theme modes, in the order in which they are offered.
const themeModeNames = {
  ThemeMode.system: 'System',
  ThemeMode.dark: 'Dark',
  ThemeMode.light: 'Light',
};

/// The Appearance section: the theme mode choice.
class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeModeProvider);
    final notifier = ref.read(themeModeProvider.notifier);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Theme', style: theme.textTheme.bodySmall),
        for (final MapEntry(key: mode, value: label) in themeModeNames.entries)
          Semantics(
            button: true,
            inMutuallyExclusiveGroup: true,
            selected: mode == current,
            label: 'Theme: $label',
            excludeSemantics: true,
            onTap: () => notifier.select(mode),
            child: InkWell(
              key: ValueKey('theme-option-${mode.name}'),
              onTap: () => notifier.select(mode),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(child: Text(label)),
                    if (mode == current) const Icon(Icons.check),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
