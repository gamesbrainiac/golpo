// Settings > AI summaries (add-book-summaries tasks 2.2 and 7.5): the address,
// token and model of an AI source, the test of the connection, the context
// size, the consent to send text, and the way to remove it all. While there is
// only one source this is the whole page; with several the page is the list of
// them (`ai_sources_view.dart`), and each opens its own.
import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart'
    show systemSettingsOpenerProvider;
import 'package:golpo/features/library/widgets/scrolling_dialog.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/settings/ai_server/ai_ahead_section.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo/features/settings/ai_server/ai_server_pickers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/ai_server/ai_sources_view.dart';
import 'package:golpo/features/settings/overview/settings_panes.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/shell/unsaved_input.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Route name and path (under Settings) of the screen.
const aiServerRouteName = 'aiServer';
const aiServerRoutePath = 'ai-summaries';
const aiServerLocation = '${AppRoutes.settings}/$aiServerRoutePath';

/// Below it: the page for a new source, and the one of a source.
const aiSourceAddRouteName = 'aiSourceAdd';
const aiSourceAddRoutePath = 'add';
const aiSourceAddLocation = '$aiServerLocation/$aiSourceAddRoutePath';
const aiSourceRouteName = 'aiSource';
const aiSourceRoutePattern = 'source/:id';
String aiSourceLocation(String id) =>
    '$aiServerLocation/source/${Uri.encodeComponent(id)}';

/// Keys for tests.
const aiServerRowKey = ValueKey('ai-server-row');
const aiServerBackKey = ValueKey('ai-server-back');
const aiServerAddressKey = ValueKey('ai-server-address');
const aiServerUnsavedKey = ValueKey('ai-server-unsaved');
const aiServerPlainHttpKey = ValueKey('ai-server-plain-http');
const aiServerTokenKey = ValueKey('ai-server-token');
const aiServerTokenReplaceKey = ValueKey('ai-server-token-replace');
const aiServerTokenKeepKey = ValueKey('ai-server-token-keep');
const aiServerTokenRemoveKey = ValueKey('ai-server-token-remove');
const aiServerTestKey = ValueKey('ai-server-test');
const aiServerStopKey = ValueKey('ai-server-stop');
const aiServerMessageKey = ValueKey('ai-server-message');
const aiServerSystemSettingsKey = ValueKey('ai-server-system-settings');
const aiServerModelKey = ValueKey('ai-server-model');
const aiServerContextKey = ValueKey('ai-server-context');
const aiServerConsentShowKey = ValueKey('ai-server-consent-show');
const aiServerConsentWithdrawKey = ValueKey('ai-server-consent-withdraw');
const aiServerRemoveKey = ValueKey('ai-server-remove');
const aiServerRemoveYesKey = ValueKey('ai-server-remove-yes');
const aiServerTryAgainKey = ValueKey('ai-server-try-again');
const aiSourceNameRowKey = ValueKey('ai-source-name-row');
const aiSourceUseKey = ValueKey('ai-source-use');

/// Smallest target on Android (the stricter of 44 pt and 48 dp).
const _minTarget = Size(48, 48);

/// The widest the form gets on a tablet.
const double _maxWidth = 640;

/// Settings > AI summaries: the sources, or the one there is.
class AiServerScreen extends StatelessWidget {
  const AiServerScreen({super.key});

  @override
  Widget build(BuildContext context) => _Page(
    title: (_) => aiServerTitle,
    back: AppRoutes.settings,
    child: (context, setup) {
      final only = setup.sources.firstOrNull;
      // One source, in use, needs no list to choose from.
      final needsList =
          setup.sources.length > 1 || only != null && setup.inUse != only;
      return needsList
          ? AiSourcesView(setup: setup)
          : _Form(key: const ValueKey('ai-only'), setup: setup, id: only?.id);
    },
  );
}

/// The page of the source [id] beside others, or of a new one when it is null.
class AiSourceScreen extends StatelessWidget {
  const AiSourceScreen({required this.id, super.key});

  final String? id;

  @override
  Widget build(BuildContext context) => _Page(
    title: (setup) =>
        id == null ? aiSourceAdd : aiSourceTitle(setup?.sourceOf(id)),
    back: aiServerLocation,
    child: (context, setup) {
      final source = setup.sourceOf(id);
      if (id != null && source == null) return const Text(aiSourceGone);
      if (source != null && source.isRemovalUnfinished) {
        return AiSourceRemovalUnfinished(
          source: source,
          onRemoved: () => _leave(context, aiServerLocation),
        );
      }
      return _Form(setup: setup, id: id, isAmongOthers: true);
    },
  );
}

void _leave(BuildContext context, String location) =>
    context.canPop() ? context.pop() : context.go(location);

/// What both pages are made of.
class _Page extends ConsumerWidget {
  const _Page({required this.title, required this.back, required this.child});

  final String Function(AiServerSetup? setup) title;

  /// Where the back button leads when there is nothing to go back to.
  final String back;
  final Widget Function(BuildContext context, AiServerSetup setup) child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(aiServerProvider);
    return PlaceholderScreen(
      title: title(setup.value),
      titleMaxLines: 3,
      leading: back == AppRoutes.settings && SettingsPanes.isBeside(context)
          ? null
          : IconButton(
              key: aiServerBackKey,
              tooltip: 'Back',
              constraints: BoxConstraints.tight(_minTarget),
              icon: const Icon(Icons.arrow_back),
              onPressed: () => _leave(context, back),
            ),
      children: [
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: CoveredScrollView.box(
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _maxWidth),
                  child: switch (setup) {
                    AsyncValue(:final value?) => child(context, value),
                    AsyncError() => _Unreadable(
                      onRetry: () => ref.invalidate(aiServerProvider),
                    ),
                    _ => const LinearProgressIndicator(),
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Unreadable extends StatelessWidget {
  const _Unreadable({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: GolpoSpacing.lg),
      const Text(aiServerStorageFailed),
      TextButton(
        key: aiServerTryAgainKey,
        style: TextButton.styleFrom(minimumSize: _minTarget),
        onPressed: onRetry,
        child: const Text(aiServerTryAgain),
      ),
    ],
  );
}

class _Form extends ConsumerStatefulWidget {
  const _Form({
    required this.setup,
    required this.id,
    this.isAmongOthers = false,
    super.key,
  });

  final AiServerSetup setup;

  /// The source to begin with, or null for a new one.
  final String? id;

  /// Whether this is a page below the list. The only source needs no name and
  /// cannot be chosen.
  final bool isAmongOthers;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  /// The source of this page; null until a new one is saved. Every change and
  /// every request names it, whichever is in use.
  late String? _id = widget.id;

  late final _address = TextEditingController(text: '${_saved?.base ?? ''}');

  /// Never given text: a saved token is not shown again. A typed one is here
  /// only until it is saved.
  final _token = TextEditingController();
  var _replacingToken = false;
  late final _fields = Listenable.merge([_address, _token]);

  /// The running test, or null.
  CancelToken? _test;

  /// A change that is being written.
  var _saving = false;

  /// Whether the running test was ended by removing the server.
  var _isRemoving = false;

  /// The models of the last test, or null when there was none.
  List<String>? _models;
  String? _message;
  var _isError = false;

  /// Whether the message sends the user to the system settings.
  var _offersSettings = false;

  /// As it is now: a change may be newer than the last frame.
  AiServerSetup get _setup => ref.read(aiServerProvider).value ?? widget.setup;

  /// What is saved; null before that.
  AiSource? get _source => _setup.sourceOf(_id);
  AiServerAddress? get _saved => _source?.address;

  /// Whether another origin would cost the source its token or its consent.
  bool get _hasMore =>
      (_source?.hasToken ?? false) || (_source?.hasConsent ?? false);

  AiServerController get _controller => ref.read(aiServerProvider.notifier);
  bool get _busy => _saving || _test != null;

  @override
  void dispose() {
    _test?.cancel();
    _address.dispose();
    _token
      ..clear()
      ..dispose();
    super.dispose();
  }

  void _say(
    String? message, {
    bool isError = false,
    bool offersSettings = false,
  }) => setState(() {
    _message = message;
    _isError = isError;
    _offersSettings = offersSettings;
  });

  /// Whether the typed address is another than the saved one. An emptied field
  /// is nothing typed.
  bool get _isAddressNew {
    final typed = _typed;
    return _address.text.trim().isNotEmpty &&
        (typed == null || typed != _saved);
  }

  /// A saved token is never read back, so any typed one counts.
  bool get _isUnsaved => _isAddressNew || _token.text.trim().isNotEmpty;

  /// Back to what is saved. A test that has not saved the input yet does not
  /// do so any more.
  void _dropTyped() {
    _test?.cancel();
    _address.text = '${_saved?.base ?? ''}';
    _token.clear();
    setState(() => _replacingToken = false);
  }

  /// Runs one change and says [done], or what went wrong.
  Future<void> _change(Future<void> Function() change, [String? done]) async {
    if (_saving) return;
    _saving = true;
    _say(null);
    try {
      await change();
      if (mounted) _say(done);
    } on Object catch (error) {
      if (mounted) {
        _say(aiServerErrorText(error), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Explains and asks for the home network where the system wants that, saves
  /// what is typed, then asks the server for its models. A failed test keeps
  /// the address: the server may only be switched off.
  Future<void> _testConnection() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final test = CancelToken();
    final controller = _controller;
    _isRemoving = false;
    setState(() => _test = test);
    _say(null);
    void checkStopped() {
      if (test.isCancelled) {
        throw const AiServerException(AiServerFailure.cancelled);
      }
    }

    final typed = _typed;
    try {
      // Something that is no address is refused by saving it.
      if (typed != null) {
        final goesOn = await askForLocalNetwork(
          context,
          typed,
          isNew: typed.origin != _saved?.origin,
          cancel: test,
        );
        if (!mounted) return;
        if (!goesOn) {
          _say(aiLocalNetworkSkipped);
          return;
        }
        checkStopped();
      }
      final id = await controller.saveServer(
        _id,
        _address.text,
        token: _token.text,
      );
      if (!mounted) return;
      setState(() => _id = id);
      _token.clear();
      _replacingToken = false;
      _models = null;
      checkStopped();
      final models = await controller.listModels(id, cancel: test);
      if (!mounted) return;
      _models = models;
      _say(
        models.isEmpty ? aiServerNoModels : aiServerConnected(models.length),
      );
      setState(() => _test = null);
      if (models.isNotEmpty && _source?.modelName == null) {
        await _chooseModel();
      }
    } on Object catch (error) {
      if (!mounted) return;
      final failure = error is AiServerException ? error.failure : null;
      final maybe =
          typed != null &&
          failure != null &&
          await mayHideRefusal(
            ProviderScope.containerOf(context, listen: false),
            typed,
            failure,
          );
      // Removing the server stopped the test, and has its own message.
      if (!mounted || failure == AiServerFailure.cancelled && _isRemoving) {
        return;
      }
      final text = aiServerErrorText(error);
      _say(
        maybe ? '$text ${aiLocalNetworkMaybe(defaultTargetPlatform)}' : text,
        isError: failure != AiServerFailure.cancelled,
        offersSettings: maybe || failure == AiServerFailure.localNetworkRefused,
      );
    } finally {
      if (mounted) setState(() => _test = null);
    }
  }

  Future<void> _chooseModel() async {
    final source = _source;
    if (source == null) return;
    final name = await pickAiModel(
      context,
      models: _models ?? const [],
      current: source.modelName,
    );
    if (name == null || !mounted) return;
    await _change(() => _controller.chooseModel(source.id, name));
  }

  Future<void> _chooseContext(AiSource source) async {
    final tokens = await pickAiContextSize(
      context,
      current: source.contextTokens,
    );
    if (tokens == null || !mounted) return;
    await _change(() => _controller.chooseContextTokens(source.id, tokens));
  }

  Future<void> _rename(AiSource source) async {
    final name = await nameAiSource(
      context,
      current: source.name,
      taken: [
        for (final other in _setup.sources)
          if (other.id != source.id) other.name,
      ],
    );
    if (name == null || !mounted) return;
    await _change(() => _controller.rename(source.id, name));
  }

  Future<void> _showConsent(AiSource source, AiServerAddress address) async {
    final agreed = await askForAiConsent(
      context,
      address,
      sourceName: aiSourceNameIfSeveral(_setup, source),
    );
    if (!agreed || !mounted) return;
    await _change(() => _controller.giveConsent(source.id, address));
  }

  Future<void> _remove(AiSource source) async {
    final isAmongOthers = widget.isAmongOthers;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => ScrollingDialog(
        title: Semantics(
          header: true,
          child: Text(
            isAmongOthers ? aiSourceRemoveTitle : aiServerRemoveTitle,
          ),
        ),
        content: Text(
          !isAmongOthers
              ? aiServerRemoveBody
              : _setup.inUse?.id == source.id
              ? '$aiSourceRemoveBody $aiSourceRemoveInUse'
              : aiSourceRemoveBody,
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: _minTarget),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(aiServerCancel),
          ),
          FilledButton(
            key: aiServerRemoveYesKey,
            style: FilledButton.styleFrom(minimumSize: _minTarget),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(aiServerRemoveYes),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    // It may still be before the request, which removing the server stops.
    _isRemoving = _test != null;
    _test?.cancel();
    await _change(() async {
      await _controller.remove(source.id);
      if (!mounted) return;
      if (isAmongOthers) {
        // With the source goes what was typed for it.
        _address.clear();
        _token.clear();
        announceToScreenReader(context, aiSourceRemoved(source.name));
        _leave(context, aiServerLocation);
        return;
      }
      _id = null;
      _address.clear();
      _token.clear();
      _replacingToken = false;
      _models = null;
    }, aiServerRemoved);
  }

  /// The typed address, or null while it is not one.
  AiServerAddress? get _typed {
    try {
      return AiServerAddress.parse(_address.text);
    } on AiServerException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return UnsavedInput(
      fields: _fields,
      isUnsaved: () => _isUnsaved,
      onDrop: _dropTyped,
      child: _content(context, palette),
    );
  }

  Widget _content(BuildContext context, GolpoPalette palette) {
    final source = _source;
    final address = _saved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: GolpoSpacing.md),
        if (!widget.isAmongOthers) ...[
          const Text(aiServerIntro),
          const SizedBox(height: GolpoSpacing.lg),
        ] else if (source != null) ...[
          ..._use(source),
          _ValueRow(
            key: aiSourceNameRowKey,
            label: aiSourceNameLabel,
            value: aiSourceTitle(source),
            onTap: _busy ? null : () => unawaited(_rename(source)),
          ),
          const SizedBox(height: GolpoSpacing.lg),
        ],
        TextField(
          key: aiServerAddressKey,
          controller: _address,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: const InputDecoration(
            labelText: aiServerAddressLabel,
            hintText: aiServerAddressHint,
          ),
        ),
        const SizedBox(height: GolpoSpacing.sm),
        Text(aiServerAddressNote, style: Theme.of(context).textTheme.bodySmall),
        // Only this part follows the typing.
        ListenableBuilder(
          listenable: _address,
          builder: (context, _) => _addressNotes(palette),
        ),
        const SizedBox(height: GolpoSpacing.lg),
        if ((source?.hasToken ?? false) && !_replacingToken)
          _savedToken()
        else
          _tokenField(),
        const SizedBox(height: GolpoSpacing.lg),
        _testRow(),
        if (_message case final message?)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                message,
                key: aiServerMessageKey,
                style: TextStyle(
                  color: _isError ? palette.danger : palette.positive,
                ),
              ),
            ),
          ),
        if (_message != null && _offersSettings)
          _textButton(
            aiServerSystemSettingsKey,
            aiLocalNetworkOpenSettings,
            () => unawaited(
              ref.read(systemSettingsOpenerProvider).openAppSettings(),
            ),
          ),
        if (source != null && address != null) ...[
          const SizedBox(height: GolpoSpacing.lg),
          _ValueRow(
            key: aiServerModelKey,
            label: aiServerModelLabel,
            value: source.modelName ?? aiServerModelNone,
            onTap: _busy ? null : () => unawaited(_chooseModel()),
          ),
          _ValueRow(
            key: aiServerContextKey,
            label: aiServerContextLabel,
            value: aiServerContextSize(source.contextTokens),
            onTap: _busy ? null : () => unawaited(_chooseContext(source)),
          ),
          Text(
            aiServerContextExplanation,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ..._consent(source, address),
          AiAheadSection(
            source: source,
            address: address,
            isInUse: _setup.inUse?.id == source.id,
          ),
          const SizedBox(height: GolpoSpacing.lg),
          if (!widget.isAmongOthers) const AiSourceAddButton(isAnother: true),
        ],
        // Also for one whose address can no longer be read.
        if (source != null)
          _textButton(
            aiServerRemoveKey,
            widget.isAmongOthers ? aiSourceRemove : aiServerRemove,
            // Also while a test runs: removing the server stops it.
            _saving ? null : () => unawaited(_remove(source)),
            color: palette.danger,
          ),
        const SizedBox(height: GolpoSpacing.xl),
      ],
    );
  }

  /// Whether all books use this one, and the way to choose it.
  List<Widget> _use(AiSource source) => [
    if (_setup.inUse?.id == source.id)
      const Text(aiSourceInUse)
    else ...[
      const Text(aiSourceNotInUse),
      _textButton(
        aiSourceUseKey,
        aiSourceUse,
        _busy
            ? null
            : () => unawaited(_change(() => _controller.use(source.id))),
      ),
    ],
    const SizedBox(height: GolpoSpacing.sm),
  ];

  Widget _addressNotes(GolpoPalette palette) {
    final saved = _saved;
    final typed = _typed;
    final drops =
        saved != null &&
        typed != null &&
        typed.origin != saved.origin &&
        _hasMore;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_isAddressNew && !_busy)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Text(
              drops ? aiServerUnsavedDropsToken : aiServerUnsaved,
              key: aiServerUnsavedKey,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (typed?.isPlainHttp ?? false)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Text(
              aiServerPlainHttpWarning,
              key: aiServerPlainHttpKey,
              style: TextStyle(color: palette.accent),
            ),
          ),
      ],
    );
  }

  Widget _savedToken() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(aiServerTokenHeading, style: Theme.of(context).textTheme.bodySmall),
      const Text(aiServerTokenSaved),
      Wrap(
        spacing: GolpoSpacing.md,
        children: [
          _textButton(
            aiServerTokenReplaceKey,
            aiServerTokenReplace,
            _busy ? null : () => setState(() => _replacingToken = true),
          ),
          _textButton(
            aiServerTokenRemoveKey,
            aiServerTokenRemove,
            _busy
                ? null
                : () => unawaited(
                    _change(
                      () => _controller.removeToken(_id!),
                      aiServerTokenRemoved,
                    ),
                  ),
          ),
        ],
      ),
    ],
  );

  Widget _tokenField() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        key: aiServerTokenKey,
        controller: _token,
        enabled: !_busy,
        obscureText: true,
        // No spelling help, no keyboard learning, and no autofill hints, so a
        // password manager is not asked to save it. Pasting still works.
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        autofillHints: null,
        keyboardType: TextInputType.visiblePassword,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(labelText: aiServerTokenLabel),
      ),
      if (_replacingToken)
        _textButton(
          aiServerTokenKeepKey,
          aiServerTokenKeep,
          _busy
              ? null
              : () => setState(() {
                  _token.clear();
                  _replacingToken = false;
                }),
        ),
    ],
  );

  Widget _testRow() {
    if (_test case final test?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: const Text(aiServerTesting),
          ),
          const SizedBox(height: GolpoSpacing.md),
          const ExcludeSemantics(child: LinearProgressIndicator()),
          _textButton(aiServerStopKey, aiServerStop, test.cancel),
        ],
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton(
        key: aiServerTestKey,
        style: FilledButton.styleFrom(minimumSize: _minTarget),
        onPressed: _busy ? null : () => unawaited(_testConnection()),
        child: const Text(aiServerTest),
      ),
    );
  }

  List<Widget> _consent(AiSource source, AiServerAddress address) => [
    const SizedBox(height: GolpoSpacing.xl),
    Semantics(
      header: true,
      child: Text(
        aiServerConsentHeading,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    ),
    const SizedBox(height: GolpoSpacing.xs),
    Text(
      source.isWithdrawalUnfinished
          ? aiServerConsentStuck
          : source.hasConsent
          ? aiServerConsentGiven(address)
          : aiServerConsentMissing,
    ),
    if (source.hasConsent || source.isWithdrawalUnfinished)
      _textButton(
        aiServerConsentWithdrawKey,
        aiServerConsentWithdraw,
        _saving
            ? null
            : () => unawaited(
                _change(
                  () => _controller.withdrawConsent(source.id),
                  aiServerConsentWithdrawn,
                ),
              ),
      )
    else
      _textButton(
        aiServerConsentShowKey,
        aiServerConsentShow,
        _busy ? null : () => unawaited(_showConsent(source, address)),
      ),
  ];

  Widget _textButton(
    Key key,
    String label,
    VoidCallback? onPressed, {
    Color? color,
  }) => Align(
    alignment: AlignmentDirectional.centerStart,
    widthFactor: 1,
    child: TextButton(
      key: key,
      style: TextButton.styleFrom(
        minimumSize: _minTarget,
        padding: EdgeInsets.zero,
        foregroundColor: color,
      ),
      onPressed: onPressed,
      child: Text(label),
    ),
  );
}

/// A setting with its value, which opens a sheet to choose another.
class _ValueRow extends StatelessWidget {
  const _ValueRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onTap != null,
    label: '$label, $value',
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: _minTarget.height),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label),
                    Text(value, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    ),
  );
}
