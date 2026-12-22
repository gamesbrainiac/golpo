import 'package:golpo/features/player/text/reader/reader_layout.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The confirmation before an address from a book is opened (add-companion-
// texts task 2.13, spec "Ebook content is never executed or fetched"). The
// reader never opens an address by itself; it asks here, showing the FULL
// address as selectable text, and opens it only on "Open".

/// Opens an address in the system browser. The app has no launcher yet (no
/// url_launcher dependency); [UnwiredExternalLinkLauncher] stands in until
/// one is wired, and answers false.
abstract interface class ExternalLinkLauncher {
  /// Opens [address]; false when it could not be opened.
  Future<bool> open(Uri address);
}

/// Placeholder until the system browser is wired: opens nothing.
final class UnwiredExternalLinkLauncher implements ExternalLinkLauncher {
  const UnwiredExternalLinkLauncher();

  @override
  Future<bool> open(Uri address) async => false;
}

/// Key of the full address text in the sheet.
const externalLinkAddressKey = ValueKey('external-link-address');

/// Key of the Open button.
const externalLinkOpenKey = ValueKey('external-link-open');

/// Key of the Cancel button.
const externalLinkCancelKey = ValueKey('external-link-cancel');

const double _minTarget = 48;

/// Handles a tap on an address of the book: refuses what
/// [classifyExternalLink] does not allow (silently, as the spec says), and
/// otherwise shows the confirmation and opens only after "Open".
Future<void> confirmExternalLink(
  BuildContext context,
  String address,
  ExternalLinkLauncher launcher,
) async {
  final info = classifyExternalLink(address);
  if (!info.canOpen) return;
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ExternalLinkSheet(info: info),
  );
  if (confirmed != true) return;
  final uri = Uri.tryParse(address);
  if (uri == null) return;
  var opened = false;
  try {
    opened = await launcher.open(uri);
    // A launcher that throws is a link that did not open, nothing more.
  } on Object {
    opened = false;
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('Could not open the link')));
  }
}

/// The content of the confirmation.
class ExternalLinkSheet extends StatelessWidget {
  const ExternalLinkSheet({super.key, required this.info});

  final ExternalLinkInfo info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final shown = neutralizeForDisplay(info.address);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Open this link?',
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This address comes from the book. It opens in your browser '
              'only if you choose Open.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            // Directionality is fixed to left to right: an address is Latin
            // text, and a right-to-left surround must not reorder its parts.
            Directionality(
              textDirection: TextDirection.ltr,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.outline),
                ),
                child: SelectableText(
                  shown,
                  key: externalLinkAddressKey,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
            if (info.host != null) ...[
              const SizedBox(height: 8),
              // The host may still hold an invisible or direction mark the
              // classifier lets through (U+061C, U+2060, U+FEFF); show it
              // escaped like the address above (TXT-220).
              Text(
                'Site: ${neutralizeForDisplay(info.host!)}',
                style: theme.textTheme.bodyMedium,
              ),
            ],
            if (info.mixedScriptHost)
              _Warning(
                'The site name mixes letters from different alphabets, a '
                'common way to imitate another site. Be careful.',
                color: palette.danger,
              )
            else if (info.internationalizedHost)
              _Warning(
                'The site name uses international characters (shown above as '
                'its plain-letter form).',
                color: palette.danger,
              ),
            if (!info.secure)
              _Warning(
                'This address is not encrypted (http).',
                color: palette.danger,
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: externalLinkCancelKey,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(_minTarget, _minTarget),
                    ),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: externalLinkOpenKey,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(_minTarget, _minTarget),
                    ),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('Open'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color),
    ),
  );
}
