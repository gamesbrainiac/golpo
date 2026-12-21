/// The detail screen of a PLUGIN search result (task SRD-209 of
/// add-search-and-downloads; design "book detail"). The library-audiobook
/// mode of the detail screen is a separate later task (TXT-113).
///
/// The header (title, authors, cover through the plugin host's cover loader)
/// comes from the search result and shows at once. Everything else is what
/// the core `AcquisitionController` computed: the screen never decides cost,
/// ownership or which action is offered, and every plugin string is plain
/// [Text].
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/book_detail/plugin_book_text.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/search/search_covers.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const pluginBookBackKey = ValueKey('plugin-book-back');
const pluginBookPrimaryKey = ValueKey('plugin-book-primary');
const pluginBookRetryKey = ValueKey('plugin-book-retry');
const pluginBookLoadingKey = ValueKey('plugin-book-loading');
const pluginBookChaptersToggleKey = ValueKey('plugin-book-chapters-toggle');
const pluginBookCoverKey = ValueKey('plugin-book-cover');
const pluginBookAccountKey = ValueKey('plugin-book-account');
const pluginBookBalanceKey = ValueKey('plugin-book-balance');

const double _minTarget = 48;
const double _coverSize = 112;
const double _maxWidth = 640;

/// The screen. [result] is the tapped search result (null when the route was
/// restored without it: the header then fills in from the details).
class PluginBookDetailScreen extends ConsumerWidget {
  const PluginBookDetailScreen({
    required this.pluginId,
    required this.itemId,
    this.result,
    super.key,
  });

  final String pluginId;
  final String itemId;
  final SearchResultVm? result;

  PluginBookRequest get _request => PluginBookRequest(
    pluginId: pluginId,
    pluginName: result?.source.displayName ?? pluginId,
    itemId: itemId,
    title: result?.title ?? '',
    authors: result?.authors ?? const [],
    badge: result?.badge,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = _request;
    final session = ref.watch(pluginBookSessionProvider(request));
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxWidth),
            child: switch (session) {
              AsyncData(:final value) => _SessionView(
                key: ValueKey('${request.pluginId}/${request.itemId}'),
                session: value,
                request: request,
                result: result,
              ),
              AsyncError() => _Frame(
                request: request,
                result: result,
                details: null,
                children: [
                  _Message(
                    PluginBookText.failure(
                      request.pluginName,
                      AcquisitionStrings.generic,
                    ),
                  ),
                  _RetryButton(
                    onPressed: () =>
                        ref.invalidate(pluginBookSessionProvider(request)),
                  ),
                ],
              ),
              _ => _Frame(
                request: request,
                result: result,
                details: null,
                children: const [_Loading()],
              ),
            },
          ),
        ),
      ),
    );
  }
}

class _SessionView extends ConsumerStatefulWidget {
  const _SessionView({
    required this.session,
    required this.request,
    required this.result,
    super.key,
  });

  final PluginBookSession session;
  final PluginBookRequest request;
  final SearchResultVm? result;

  @override
  ConsumerState<_SessionView> createState() => _SessionViewState();
}

class _SessionViewState extends ConsumerState<_SessionView> {
  late AcquisitionState _state;
  StreamSubscription<AcquisitionState>? _sub;
  Timer? _backoff;
  bool _retryBlocked = false;
  bool _allChapters = false;

  /// Asked once: the sample control re-checks `sampleUrl` against it.
  late final Future<DomainAllowlist?> _allowlist = widget.session.services.ports
      .allowlistOf(widget.request.pluginId);

  AcquisitionController get _controller => widget.session.controller;

  @override
  void initState() {
    super.initState();
    _state = _controller.state;
    _watch(_state);
    _sub = _controller.changes.listen((s) {
      if (!mounted) return;
      setState(() {
        _state = s;
        _watch(s);
      });
    });
  }

  /// A rate-limited failure keeps "Try again" off until the plugin's wait is
  /// over; the wait is a one-shot timer on the app clock, cancelled on
  /// dispose, so it never keeps a frame scheduled.
  void _watch(AcquisitionState s) {
    _backoff?.cancel();
    _backoff = null;
    _retryBlocked = false;
    if (s is AcquisitionFailed &&
        s.failure.reason == AcquisitionFailureReason.rateLimited) {
      final seconds = s.failure.retryAfterSeconds;
      if (seconds != null) {
        _retryBlocked = true;
        _backoff = widget.session.services.clock.schedule(
          Duration(seconds: seconds),
          () {
            if (!mounted) return;
            setState(() => _retryBlocked = false);
          },
        );
      }
    }
  }

  @override
  void dispose() {
    _backoff?.cancel();
    unawaited(_sub?.cancel());
    super.dispose();
  }

  PluginTitle get _title => widget.request.pluginTitle;

  PluginBookDetails? get _full =>
      widget.session.services.ports.fullDetails(_title);

  Future<void> _tapPrimary(PrimaryAction action) async {
    final actions = ref.read(pluginBookActionsProvider);
    final target = PluginBookActionTarget(
      controller: _controller,
      title: _title,
      action: action,
    );
    if (action is SignInAction) {
      await _controller.startSignIn();
    } else if (action is UseCreditsAction) {
      // The confirmation sheet and the spend live behind the hook; nothing
      // here mints an approval or calls the plugin.
      await actions.spendCredits(context, target);
    } else {
      final gate = await _controller.tapPrimaryAction();
      if (!mounted) return;
      switch (gate) {
        case ActionGate.play:
          await actions.openInLibrary(context, target);
        case ActionGate.proceed:
          await actions.startDownload(context, target);
        case ActionGate.confirm || ActionGate.offline || ActionGate.unavailable:
          break;
      }
    }
  }

  /// "Try again": after a failed or uncertain spend the controller asks for
  /// a NEW confirmation, which the host sheet then shows; otherwise it just
  /// loads again.
  Future<void> _retryTap() async {
    await _controller.retry();
    final state = _controller.state;
    if (!mounted || state is! AcquisitionConfirming) return;
    await ref
        .read(pluginBookActionsProvider)
        .resumeConfirmation(
          context,
          PluginBookActionTarget(
            controller: _controller,
            title: _title,
            action: UseCreditsAction(state.sheet.credits),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final children = <Widget>[];
    PluginBookDetails? details;
    switch (s) {
      case AcquisitionLoading():
        children.add(const _Loading());
      case AcquisitionReady():
        details = _full;
        children.addAll(_ready(s, details));
      case AcquisitionSignInRequired():
        children
          ..add(_Message(s.message))
          ..add(
            _ActionButton(
              label: s.actionLabel,
              onPressed: () => unawaited(_controller.startSignIn()),
            ),
          );
      case AcquisitionStillWaiting():
        children
          ..add(_Message(s.message, live: true))
          ..add(_Message(AcquisitionStrings.waitingFor(s.pluginName)))
          ..add(
            _ActionButton(
              label: s.actionLabel!,
              onPressed: s.checking
                  ? null
                  : () => unawaited(_controller.checkAgain()),
            ),
          );
      case AcquisitionPending():
        children.add(_Message(s.message, live: true));
        if (s.issue != null) children.add(_Message(s.issue!));
      case AcquisitionEntitled():
        children
          ..add(const _Message(PluginBookText.entitledMessage))
          ..add(
            _ActionButton(
              label: 'Download',
              onPressed: () => unawaited(
                ref
                    .read(pluginBookActionsProvider)
                    .startDownload(
                      context,
                      PluginBookActionTarget(
                        controller: _controller,
                        title: _title,
                        action: const DownloadOwnedAction(),
                      ),
                    ),
              ),
            ),
          );
      case AcquisitionCheckingCost() ||
          AcquisitionConfirming() ||
          AcquisitionConfirmed() ||
          AcquisitionAcquiring() ||
          AcquisitionVerifying():
        children.add(const _Loading(label: PluginBookText.checking));
      case AcquisitionRefused():
        children
          ..add(_Message(s.message, live: true))
          ..addAll([if (s.detail != null) _Message(s.detail!)])
          ..addAll(_retry(s));
      case AcquisitionOffline() ||
          AcquisitionNotFound() ||
          AcquisitionUnverified() ||
          AcquisitionUncertain():
        children
          ..add(_Message(_attributed(s), live: true))
          ..addAll(_retry(s));
      case AcquisitionFailed():
        children
          ..add(_Message(_attributed(s), live: true))
          ..addAll(_retry(s));
    }
    return _Frame(
      request: widget.request,
      result: widget.result,
      details: details,
      slivers: s is AcquisitionReady ? _chapterSlivers(details) : const [],
      children: children,
    );
  }

  String _attributed(AcquisitionState s) => switch (s) {
    AcquisitionFailed() || AcquisitionOffline() => PluginBookText.failure(
      widget.request.pluginName,
      s.message ?? '',
    ),
    _ => s.message ?? '',
  };

  List<Widget> _retry(AcquisitionState s) => [
    if (s is AcquisitionFailed &&
        s.failure.reason == AcquisitionFailureReason.rateLimited &&
        s.failure.retryAfterSeconds != null)
      _Message(SearchStrings.tryAgainIn(s.failure.retryAfterSeconds)),
    if (s.canRetry)
      _RetryButton(
        onPressed: _retryBlocked ? null : () => unawaited(_retryTap()),
      ),
  ];

  List<Widget> _ready(AcquisitionReady s, PluginBookDetails? full) {
    final theme = Theme.of(context);
    final result = widget.result;
    final item = full?.item;
    final narrators = item?.narrators ?? result?.narrators ?? const <String>[];
    final seconds = item?.durationSeconds ?? result?.durationSeconds;
    final size = full?.sizeBytes;
    final facts = [
      if (narrators.isNotEmpty) PluginBookText.narrators(narrators),
      ?seconds == null ? null : SearchScreenText.duration(seconds),
      ?size == null ? null : PluginBookText.size(formatBookSize(size)),
    ];
    final description = full?.description;
    final action = s.decision.action;
    return [
      for (final f in facts) Text(f, style: theme.textTheme.bodyMedium),
      ..._account(s),
      if (s.message != null) _Message(s.message!, live: true),
      PluginSampleControl(
        title: full?.item.title ?? widget.request.title,
        url: full?.sampleUrl,
        allowlist: _allowlist,
      ),
      const SizedBox(height: 8),
      if (action.isButton)
        _ActionButton(
          key: pluginBookPrimaryKey,
          label: action.label,
          onPressed: s.accountRefreshing ? null : () => _tapPrimary(action),
        )
      else
        _Message(action.label),
      if (s.canRetry) _RetryButton(onPressed: () => unawaited(_retryTap())),
      if (description != null && description.isNotEmpty) ...[
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            PluginBookText.descriptionHeading,
            style: theme.textTheme.titleMedium,
          ),
        ),
        Text(description, style: theme.textTheme.bodyMedium),
      ],
    ];
  }

  /// The account area: the balance (with its age), or the sign-in line;
  /// nothing for a plugin without an account.
  List<Widget> _account(AcquisitionReady s) {
    final theme = Theme.of(context);
    if (!s.account.hasAccount) return const [];
    final services = widget.session.services;
    if (!s.account.signedIn) {
      return [
        Padding(
          key: pluginBookAccountKey,
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            PluginBookText.signInTo(widget.request.pluginName),
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ];
    }
    final label = s.balanceLabel;
    if (label == null) return const [];
    final known = services.ports.account.lastKnown(widget.request.pluginId);
    final now = services.clock.now();
    return [
      Padding(
        key: pluginBookAccountKey,
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              key: pluginBookBalanceKey,
              style: theme.textTheme.titleSmall,
            ),
            if (!s.accountUnavailable && known != null)
              Text(
                PluginBookText.updated(
                  now.difference(known.updatedAt),
                  AcquisitionStrings.when(known.updatedAt, now),
                ),
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _chapterSlivers(PluginBookDetails? full) {
    final chapters = full?.chapters ?? const [];
    if (chapters.isEmpty) return const [];
    final theme = Theme.of(context);
    final shown = _allChapters
        ? chapters.length
        : chapters.length.clamp(0, PluginBookText.chaptersShown);
    final hasMore = chapters.length > PluginBookText.chaptersShown;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Semantics(
            header: true,
            child: Text(
              PluginBookText.chaptersTitle(chapters.length),
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
      ),
      SliverList.builder(
        itemCount: shown,
        itemBuilder: (context, i) {
          final c = chapters[i];
          final d = c.durationSeconds;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              PluginBookText.chapterLine(
                c.title,
                d == null ? null : SearchScreenText.duration(d),
              ),
              style: theme.textTheme.bodyMedium,
            ),
          );
        },
      ),
      if (hasMore)
        SliverToBoxAdapter(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _ActionButton(
              key: pluginBookChaptersToggleKey,
              label: _allChapters
                  ? PluginBookText.showFewerChapters
                  : PluginBookText.showAllChapters,
              onPressed: () => setState(() => _allChapters = !_allChapters),
              filled: false,
            ),
          ),
        ),
    ];
  }
}

/// The scrolling frame: back control, the instant header, then the state's
/// [children] and any list [slivers].
class _Frame extends ConsumerWidget {
  const _Frame({
    required this.request,
    required this.result,
    required this.details,
    required this.children,
    this.slivers = const [],
  });

  final PluginBookRequest request;
  final SearchResultVm? result;
  final PluginBookDetails? details;
  final List<Widget> children;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final title = result?.title ?? details?.item.title ?? request.title;
    final authors = result?.authors ?? details?.item.authors ?? const [];
    final url = result?.coverUrl ?? details?.item.coverUrl;
    Widget cover(Uint8List? bytes) => BookCover(
      key: pluginBookCoverKey,
      title: title,
      imageBytes: bytes,
      size: _coverSize,
    );
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: _minTarget,
                    minHeight: _minTarget,
                  ),
                  child: IconButton(
                    key: pluginBookBackKey,
                    tooltip: PluginBookText.back,
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (url == null)
                    cover(null)
                  else
                    FutureBuilder<Uint8List?>(
                      future: ref
                          .read(searchCoverCacheProvider)
                          .cover(request.pluginId, url),
                      builder: (context, snapshot) => cover(snapshot.data),
                    ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                        if (authors.isNotEmpty)
                          Text(
                            PluginBookText.authors(authors),
                            style: theme.textTheme.bodyLarge,
                          ),
                        Text(
                          request.pluginName,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ...children,
            ]),
          ),
        ),
        if (slivers.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverMainAxisGroup(slivers: slivers),
          ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({this.label = PluginBookText.loading});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: label,
      child: Row(
        key: pluginBookLoadingKey,
        children: [
          const SizedBox.square(
            dimension: 24,
            // A fixed value: an animated indicator would keep a frame
            // scheduled and hang pumpAndSettle.
            child: CircularProgressIndicator(value: 0.3, strokeWidth: 3),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.live = false});

  final String text;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
    );
    return live ? Semantics(liveRegion: true, child: child) : child;
  }
}

class _RetryButton extends StatelessWidget {
  const _RetryButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => _ActionButton(
    key: pluginBookRetryKey,
    label: PluginBookText.tryAgain,
    onPressed: onPressed,
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.filled = true,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(_minTarget, _minTarget)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: filled
          ? FilledButton(onPressed: onPressed, style: style, child: Text(label))
          : TextButton(onPressed: onPressed, style: style, child: Text(label)),
    );
  }
}
