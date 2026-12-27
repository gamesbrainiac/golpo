import 'package:golpo/features/player/text/reader/external_link_target.dart';
import 'package:golpo/features/player/text/reader/reader_layout.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The confirmation before an address from a book is opened (add-companion-
// texts task 2.13, spec "Ebook content is never executed or fetched"). The
// reader never opens an address by itself; it asks here, showing the FULL
// address as selectable text, and opens it only on "Open".

/// Opens an address in the system browser. The app uses
/// `UrlLauncherExternalLinkLauncher` (url_launcher), supplied by
/// `externalLinkLauncherProvider`; [UnwiredExternalLinkLauncher] is the
/// stand-in that answers false, for tests.
abstract interface class ExternalLinkLauncher {
  /// Opens [address]; false when it could not be opened.
  Future<bool> open(Uri address);
}

/// A launcher that opens nothing and answers false; tests use it so that no
/// browser is started.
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

/// What the sheet says about an address of a book.
const externalLinkFromBookText =
    'This address comes from the book. It opens in your browser '
    'only if you choose Open.';

/// Handles a tap on an address of the book: refuses what
/// [classifyExternalLink] does not allow (silently, as the spec says), and
/// otherwise shows the confirmation and opens only after "Open".
///
/// [explanation] says where the address comes from. [onNotOpened] replaces the
/// short message shown when the address could not be opened.
Future<void> confirmExternalLink(
  BuildContext context,
  String address,
  ExternalLinkLauncher launcher, {
  String explanation = externalLinkFromBookText,
  VoidCallback? onNotOpened,
}) async {
  // One source of truth: the sheet shows, and the launcher is given, what
  // [resolveExternalLink] derived (TXT-220-3). Anything it refuses is ignored.
  final link = resolveExternalLink(address);
  if (link == null) return;
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ExternalLinkSheet(link: link, explanation: explanation),
  );
  if (confirmed != true) return;
  var opened = false;
  try {
    opened = await launcher.open(link.launchUri);
    // A launcher that throws is a link that did not open, nothing more.
  } on Object {
    opened = false;
  }
  if (!opened && context.mounted) {
    if (onNotOpened != null) return onNotOpened();
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('Could not open the link')));
  }
}

/// The content of the confirmation.
class ExternalLinkSheet extends StatelessWidget {
  const ExternalLinkSheet({
    super.key,
    required this.link,
    this.explanation = externalLinkFromBookText,
  });

  final ResolvedExternalLink link;

  /// Where the address comes from, above the address.
  final String explanation;

  @override
  Widget build(BuildContext context) {
    final info = link.info;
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
            Text(explanation, style: theme.textTheme.bodyMedium),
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
            const SizedBox(height: 8),
            // The host the browser will contact, in ASCII (TXT-220-3). Read
            // first, as text.
            Text(
              'Site: ${link.host}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: link.hostDiffers ? FontWeight.w700 : null,
              ),
            ),
            if (link.hostDiffers)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Written in the book as: '
                  '${neutralizeForDisplay(link.writtenHost)}',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            if (info.mixedScriptHost)
              _Warning(
                'The site name mixes letters from different alphabets, a '
                'common way to imitate another site. Be careful.',
                color: palette.danger,
              )
            else if (link.hostDiffers)
              _Warning(
                'The site name uses international characters. Your browser '
                'will open the plain-letter form on the Site line, which can '
                'look very different from how the book wrote it. Be careful.',
                color: palette.danger,
              )
            else if (info.internationalizedHost)
              _Warning(
                'The site name uses international characters, shown here in '
                'its encoded form (xn--). Be careful.',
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
