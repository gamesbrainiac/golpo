/// The question before text goes to the user's AI server for the first time
/// (add-book-summaries design D4 and D14), for the settings and for the first
/// summary.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const aiConsentSheetKey = ValueKey('ai-consent-sheet');
const aiConsentYesKey = ValueKey('ai-consent-yes');
const aiConsentNoKey = ValueKey('ai-consent-no');

/// The model to make a summary with, after the user has been asked if there is
/// no consent for the source in use yet. Null after a no, and when no server or no
/// model is set up. Every call asks again until the user agrees; nothing is
/// sent before. When Android wants a permission for the home network that Golpo
/// does not have, it is explained and asked for next, and a "not now" is null
/// too. Fails like `AiServerController` does; `aiServerErrorText` has the words
/// for it.
///
/// While [canAsk] says no, a question that would be needed is not shown and
/// counts as a no: the user has gone elsewhere meanwhile.
Future<SummaryModel?> summaryModelAfterConsent(
  BuildContext context, {
  bool Function()? canAsk,
}) async {
  bool mayAsk() => context.mounted && (canAsk?.call() ?? true);
  // Taken now: the widget of [context] may be gone when the answer comes.
  final container = ProviderScope.containerOf(context, listen: false);
  final setup = await container.read(aiServerProvider.future);
  final source = setup.inUse;
  final address = source?.address;
  if (source == null || address == null || setup.modelName == null) {
    return container.read(summaryModelProvider);
  }
  if (setup.model == null && !setup.hasConsent) {
    if (!mayAsk() ||
        !context.mounted ||
        !await askForAiConsent(
          context,
          address,
          sourceName: aiSourceNameIfSeveral(setup, source),
        )) {
      return null;
    }
    // For the source that the question was about, whatever is in use by now.
    await container
        .read(aiServerProvider.notifier)
        .giveConsent(source.id, address);
  }
  if (context.mounted &&
      !await askForLocalNetwork(
        context,
        address,
        isNew: false,
        canAsk: mayAsk,
      )) {
    return null;
  }
  // The questions were about one source; for another one they are asked anew.
  if (container.read(aiServerProvider).value?.inUse?.id != source.id) {
    return null;
  }
  return container.read(summaryModelProvider);
}

/// The name of [source] for the question, when there are others it could be
/// taken for.
String? aiSourceNameIfSeveral(AiServerSetup setup, AiSource source) =>
    setup.sources.length > 1 ? source.name : null;

/// Shows what is sent to [address] and what is not, and answers whether the
/// user agreed. Closing it in any other way is a no. It stores nothing. With
/// several sources [sourceName] says which one it is about.
Future<bool> askForAiConsent(
  BuildContext context,
  AiServerAddress address, {
  String? sourceName,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (_) => _ConsentSheet(address: address, sourceName: sourceName),
    ) ??
    false;

class _ConsentSheet extends StatelessWidget {
  const _ConsentSheet({required this.address, this.sourceName});

  final AiServerAddress address;
  final String? sourceName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final company = AiCompany.forAddress(address);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    const minimum = Size(120, 48);
    return SingleChildScrollView(
      key: aiConsentSheetKey,
      padding: const EdgeInsets.fromLTRB(
        GolpoSpacing.xl,
        0,
        GolpoSpacing.xl,
        GolpoSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              aiConsentTitleFor(address),
              style: theme.textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: GolpoSpacing.md),
          const Text(aiConsentSent),
          const SizedBox(height: GolpoSpacing.md),
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.raised,
              borderRadius: BorderRadius.circular(GolpoSpacing.md),
            ),
            child: Padding(
              padding: const EdgeInsets.all(GolpoSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (company != null)
                    Text(company.name, style: theme.textTheme.titleMedium),
                  Text(
                    address.origin,
                    style: company == null
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.bodySmall,
                  ),
                  if (sourceName case final name?)
                    Text(
                      aiConsentSource(name),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ),
          if (company != null) ...[
            const SizedBox(height: GolpoSpacing.md),
            const Text(aiConsentCompany),
          ],
          const SizedBox(height: GolpoSpacing.md),
          const Text(aiConsentNotSent),
          const SizedBox(height: GolpoSpacing.md),
          Text(
            sourceName == null
                ? aiConsentScope
                : '$aiConsentScope $aiConsentScopeSeveral',
          ),
          if (address.isPlainHttp) ...[
            const SizedBox(height: GolpoSpacing.md),
            Text(
              aiServerPlainHttpWarning,
              style: TextStyle(color: palette.accent),
            ),
          ],
          const SizedBox(height: GolpoSpacing.xl),
          Wrap(
            spacing: GolpoSpacing.md,
            runSpacing: GolpoSpacing.sm,
            children: [
              FilledButton(
                key: aiConsentYesKey,
                style: FilledButton.styleFrom(minimumSize: minimum),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(aiConsentYes),
              ),
              TextButton(
                key: aiConsentNoKey,
                style: TextButton.styleFrom(minimumSize: minimum),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(aiConsentNo),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
