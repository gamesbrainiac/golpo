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
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/plugin_book_announcements.dart';
import 'package:golpo/features/book_detail/plugin_book_download_state.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/book_detail/plugin_book_text.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';
import 'package:golpo/features/downloads/preparing_view.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/search/search_covers.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const pluginBookBackKey = ValueKey('plugin-book-back');
const pluginBookPrimaryKey = ValueKey('plugin-book-primary');
const pluginBookRetryKey = ValueKey('plugin-book-retry');
const pluginBookCancelKey = ValueKey('plugin-book-cancel');
const pluginBookSettingsKey = ValueKey('plugin-book-plugin-settings');
const pluginBookLoadingKey = ValueKey('plugin-book-loading');
const pluginBookChaptersToggleKey = ValueKey('plugin-book-chapters-toggle');
const pluginBookCoverKey = ValueKey('plugin-book-cover');
const pluginBookAccountKey = ValueKey('plugin-book-account');
const pluginBookBalanceKey = ValueKey('plugin-book-balance');

const double _minTarget = 48;
const double _coverSize = 112;
const double _coverSizeStacked = 72;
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
    // The session itself failing is a state change: said once, politely.
    ref.listen(pluginBookSessionProvider(request), (previous, next) {
      if (next is AsyncError) {
        announceToScreenReader(
          context,
          PluginBookText.failure(
            request.pluginName,
            AcquisitionStrings.generic,
          ),
        );
      }
    });
    return Scaffold(
      body: SafeArea(
        bottom: false,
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
                lead: [
                  _Message(
                    PluginBookText.failure(
                      request.pluginName,
                      AcquisitionStrings.generic,
                    ),
                  ),
                ],
                actions: [
                  _retrySpec(
                    () => ref.invalidate(pluginBookSessionProvider(request)),
                  ),
                ],
              ),
              _ => _Frame(
                request: request,
                result: result,
                details: null,
                lead: const [_Loading()],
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

  /// The queue showed an entry of this title since the screen said "Added to
  /// downloads": an entry that is gone after that was cancelled or removed.
  bool _sawEntry = false;
  final _announcements = PluginBookAnnouncementPolicy();

  /// Asked once: the sample control re-checks `sampleUrl` against it.
  late final Future<DomainAllowlist?> _allowlist = widget.session.services.ports
      .allowlistOf(widget.request.pluginId);

  AcquisitionController get _controller => widget.session.controller;

  @override
  void initState() {
    super.initState();
    _state = _controller.state;
    _watch(_state);
    // The first state is said after the first frame (no context in initState).
    WidgetsBinding.instance.addPostFrameCallback((_) => _announce(_state));
    _sub = _controller.changes.listen((s) {
      if (!mounted) return;
      setState(() {
        _state = s;
        _watch(s);
      });
      _announce(s);
      _followDownload(ref.read(pluginTitleDownloadProvider(widget.request)));
    });
  }

  /// Keeps the action area in step with the title's download, whoever
  /// changed it: an entry gone after it was shown means Download again; a
  /// finished one means the book is in the library ("Play").
  void _followDownload(AsyncValue<TitleDownload> value) {
    final s = _state;
    if (!mounted ||
        s is! AcquisitionDownload ||
        s.outcome is! DownloadStarted ||
        value is! AsyncData<TitleDownload>) {
      _sawEntry = false;
      return;
    }
    switch (value.value) {
      case TitleDownloadOpen():
        _sawEntry = true;
      case TitleDownloadFinished():
        _sawEntry = false;
        unawaited(_controller.downloadFinished());
      case TitleDownloadNone():
        if (_sawEntry) {
          _sawEntry = false;
          _controller.downloadWithdrawn();
        }
    }
  }

  /// Says what the state adds, once, politely; never from `build`.
  void _announce(AcquisitionState s) {
    if (!mounted) return;
    final line = _announcements.update(
      s,
      pluginName: widget.request.pluginName,
    );
    if (line != null) announceToScreenReader(context, line);
  }

  /// A rate-limited failure, or a refused spend that came with a wait, keeps
  /// "Try again" off until the wait is over; the wait is a one-shot timer on the app clock, cancelled on
  /// dispose, so it never keeps a frame scheduled.
  void _watch(AcquisitionState s) {
    _backoff?.cancel();
    _backoff = null;
    _retryBlocked = false;
    final seconds = pluginBookWait(s);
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
    final download = ref.watch(pluginTitleDownloadProvider(widget.request));
    ref.listen(
      pluginTitleDownloadProvider(widget.request),
      (_, next) => _followDownload(next),
    );
    if (s is AcquisitionDownload &&
        s.outcome is DownloadStarted &&
        download.value is TitleDownloadOpen) {
      _sawEntry = true;
    }
    // Reading order: the header, then [lead] (facts, balance, messages,
    // sample), the pinned [actions], then [tail] (description) and the
    // chapters.
    final lead = <Widget>[];
    final actions = <_ActionSpec>[];
    var tail = const <Widget>[];
    PluginBookDetails? details;
    switch (s) {
      case AcquisitionLoading():
        lead.add(const _Loading());
      case AcquisitionReady():
        details = _full;
        _ready(s, details, lead, actions);
        tail = _description(details);
      case AcquisitionSignInRequired():
        lead.add(_Message(s.message));
        actions.add(
          _ActionSpec(
            label: s.actionLabel,
            spoken: PluginBookText.signInTo(widget.request.pluginName),
            onPressed: () => unawaited(_controller.startSignIn()),
          ),
        );
      case AcquisitionStillWaiting():
        lead
          ..add(_Message(s.message))
          ..add(_Message(AcquisitionStrings.waitingFor(s.pluginName)));
        actions.add(
          _ActionSpec(
            label: s.actionLabel!,
            onPressed: s.checking
                ? null
                : () => unawaited(_controller.checkAgain()),
          ),
        );
      case AcquisitionPending():
        lead.add(_Message(s.message));
        if (s.issue != null) lead.add(_Message(s.issue!));
      case AcquisitionEntitled():
        lead.add(const _Message(PluginBookText.entitledMessage));
        actions.add(
          _ActionSpec(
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
      case AcquisitionDownload():
        final open = s.outcome is DownloadStarted ? download.value : null;
        if (open is TitleDownloadOpen) {
          lead.add(_Message(open.line));
          final fraction = open.fraction;
          if (fraction != null) {
            lead.add(
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ExcludeSemantics(
                  child: LinearProgressIndicator(value: fraction),
                ),
              ),
            );
          }
        } else {
          lead.add(_Message(_attributed(s)));
          // The provider's name and progress, in fixed host sentences
          // (add-librivox-debrid design D15).
          if (s.outcome case final DownloadPreparing preparing) {
            lead.add(
              PreparingBlock(
                id: '${widget.request.pluginId}:${widget.request.itemId}',
                pluginName: widget.request.pluginName,
                outcome: preparing,
              ),
            );
          }
        }
        _downloadActions(s, actions);
      case AcquisitionCheckingCost() ||
          AcquisitionConfirming() ||
          AcquisitionConfirmed() ||
          AcquisitionAcquiring() ||
          AcquisitionVerifying():
        lead.add(const _Loading(label: PluginBookText.checking));
      case AcquisitionRefused():
        lead.add(_Message(s.message));
        if (s.detail != null) lead.add(_Message(s.detail!));
        _retry(s, lead, actions);
      case AcquisitionOffline() ||
          AcquisitionNotFound() ||
          AcquisitionUnverified() ||
          AcquisitionUncertain():
        lead.add(_Message(_attributed(s)));
        _retry(s, lead, actions);
      case AcquisitionFailed():
        lead.add(_Message(_attributed(s)));
        _retry(s, lead, actions);
    }
    return _Frame(
      request: widget.request,
      result: widget.result,
      details: details,
      lead: lead,
      actions: actions,
      tail: tail,
      slivers: s is AcquisitionReady ? _chapterSlivers(details) : const [],
    );
  }

  Future<void> _startDownloadAgain() => ref
      .read(pluginBookActionsProvider)
      .startDownload(
        context,
        PluginBookActionTarget(
          controller: _controller,
          title: _title,
          action: const DownloadOwnedAction(),
        ),
      );

  /// "Plugin settings": the plugin's own detail screen.
  void _openPluginSettings() =>
      unawaited(context.push(pluginDetailLocation(widget.request.pluginId)));

  _ActionSpec get _tryAgainSpec => _ActionSpec(
    key: pluginBookRetryKey,
    label: PluginSettingsFixStrings.tryAgain,
    onPressed: () => unawaited(_startDownloadAgain()),
  );

  _ActionSpec get _settingsSpec => _ActionSpec(
    key: pluginBookSettingsKey,
    label: PluginSettingsFixStrings.pluginSettings,
    onPressed: _openPluginSettings,
  );

  /// The buttons of a download outcome: Cancel while preparing, with "Plugin
  /// settings" once the provider has stood still for a while; "Try again"
  /// and "Plugin settings" after the 30 minutes or a failure of a plugin
  /// without an account; "Download now" after a failed start.
  void _downloadActions(AcquisitionDownload s, List<_ActionSpec> actions) {
    switch (s.outcome) {
      case DownloadPreparing(:final preparing, :final figureSince):
        actions.add(
          _ActionSpec(
            key: pluginBookCancelKey,
            label: PluginBookText.cancel,
            onPressed: () => _controller.cancelPreparing(),
          ),
        );
        if (watchPreparingStandstill(
          ref,
          clock: ref.watch(searchClockProvider),
          detail: preparing,
          figureSince: figureSince,
        )) {
          actions.add(_settingsSpec);
        }
      case DownloadPrepareTooLong():
        actions
          ..add(_tryAgainSpec)
          ..add(_settingsSpec);
      case DownloadNeedsPluginSettings(:final failure):
        for (final fix in failure.fixes) {
          actions.add(switch (fix) {
            PluginSettingsFix.tryAgain => _tryAgainSpec,
            PluginSettingsFix.pluginSettings => _settingsSpec,
            PluginSettingsFix.download => _ActionSpec(
              label: PluginSettingsFixStrings.download,
              onPressed: () => unawaited(_startDownloadAgain()),
            ),
          });
        }
      default:
        final label = s.actionLabel;
        if (label != null) {
          actions.add(
            _ActionSpec(
              label: label,
              onPressed: () => unawaited(_startDownloadAgain()),
            ),
          );
        }
    }
  }

  String _attributed(AcquisitionState s) => switch (s) {
    AcquisitionFailed() || AcquisitionOffline() => PluginBookText.failure(
      widget.request.pluginName,
      s.message ?? '',
    ),
    AcquisitionDownload(outcome: DownloadDescriptorRejected()) =>
      PluginBookText.failure(widget.request.pluginName, s.message),
    _ => s.message ?? '',
  };

  void _retry(
    AcquisitionState s,
    List<Widget> lead,
    List<_ActionSpec> actions,
  ) {
    final wait = pluginBookWait(s);
    if (wait != null) lead.add(_Message(SearchStrings.tryAgainIn(wait)));
    if (s.canRetry) {
      actions.add(
        _retrySpec(_retryBlocked ? null : () => unawaited(_retryTap())),
      );
    }
  }

  void _ready(
    AcquisitionReady s,
    PluginBookDetails? full,
    List<Widget> lead,
    List<_ActionSpec> actions,
  ) {
    final theme = Theme.of(context);
    final result = widget.result;
    final item = full?.item;
    final narrators = item?.narrators ?? result?.narrators ?? const <String>[];
    final seconds = item?.durationSeconds ?? result?.durationSeconds;
    final size = full?.sizeBytes;
    final action = s.decision.action;
    lead
      ..addAll([
        if (narrators.isNotEmpty)
          Text(
            PluginBookText.narrators(narrators),
            style: theme.textTheme.bodyMedium,
          ),
        if (seconds != null)
          Semantics(
            label: SearchScreenText.durationSpoken(seconds),
            excludeSemantics: true,
            child: Text(
              SearchScreenText.duration(seconds),
              style: theme.textTheme.bodyMedium,
            ),
          ),
        if (size != null)
          Text(
            PluginBookText.size(formatBookSize(size)),
            style: theme.textTheme.bodyMedium,
          ),
      ])
      ..addAll(_account(s))
      ..addAll([
        if (s.message != null) _Notice(s.message!),
        PluginSampleControl(
          pluginId: widget.request.pluginId,
          title: full?.item.title ?? widget.request.title,
          url: full?.sampleUrl,
          allowlist: _allowlist,
          loader: (url, cancelled) => widget.session.services.ports
              .downloadSample(widget.request.pluginId, url, cancelled),
        ),
        if (!action.isButton) _Message(action.label),
      ]);
    if (action.isButton) {
      actions.add(
        _ActionSpec(
          key: pluginBookPrimaryKey,
          label: action.label,
          spoken: action is SignInAction
              ? PluginBookText.signInTo(widget.request.pluginName)
              : null,
          onPressed: s.accountRefreshing ? null : () => _tapPrimary(action),
        ),
      );
    }
    if (s.canRetry) {
      actions.add(_retrySpec(() => unawaited(_retryTap())));
    }
  }

  List<Widget> _description(PluginBookDetails? full) {
    final theme = Theme.of(context);
    final description = full?.description;
    if (description == null || description.isEmpty) return const [];
    return [
      const SizedBox(height: 16),
      Semantics(
        header: true,
        container: true,
        child: Text(
          PluginBookText.descriptionHeading,
          style: theme.textTheme.titleMedium,
        ),
      ),
      Text(description, style: theme.textTheme.bodyMedium),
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
            container: true,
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

/// One button of the action area.
class _ActionSpec {
  const _ActionSpec({
    required this.label,
    required this.onPressed,
    this.spoken,
    this.key,
  });

  final String label;
  final VoidCallback? onPressed;

  /// What a screen reader says when it is more than [label] ("Sign in to
  /// Mock Store" for "Sign in"); null reads the label.
  final String? spoken;
  final Key? key;
}

_ActionSpec _retrySpec(VoidCallback? onPressed) => _ActionSpec(
  key: pluginBookRetryKey,
  label: PluginBookText.tryAgain,
  onPressed: onPressed,
);

const double _actionPad = 4;
const double _buttonPadH = 24;
const double _buttonPadV = 12;
const double _sidePad = 16;

/// The scrolling frame: back control, the instant header, the state's [lead],
/// the action area in reading order, then [tail] and any list [slivers].
///
/// The action area is "sticky": while its place in the scroll is not fully
/// on screen (below the fold at 200% text, or scrolled past), the same
/// buttons are shown in a bar under the scroll view instead, and the place
/// keeps its height. The bar is a sibling of the scroll view, so it never
/// covers content, and only one copy of the buttons exists at any time.
class _Frame extends ConsumerStatefulWidget {
  const _Frame({
    required this.request,
    required this.result,
    required this.details,
    required this.lead,
    this.actions = const [],
    this.tail = const [],
    this.slivers = const [],
  });

  final PluginBookRequest request;
  final SearchResultVm? result;
  final PluginBookDetails? details;
  final List<Widget> lead;
  final List<_ActionSpec> actions;
  final List<Widget> tail;
  final List<Widget> slivers;

  @override
  ConsumerState<_Frame> createState() => _FrameState();
}

class _FrameState extends ConsumerState<_Frame> {
  final _scroll = ScrollController();
  final _viewKey = GlobalKey();
  final _slotKey = GlobalKey();
  final _stuck = ValueNotifier<bool>(false);

  /// The height the action area has in its place (measured once laid out).
  double? _slotHeight;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_check);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_check)
      ..dispose();
    _stuck.dispose();
    super.dispose();
  }

  /// How much of the lower end the mini player covers.
  double _covered = 0;

  /// Whether the action area's place is fully inside the scroll view.
  void _check() {
    if (!mounted) return;
    if (widget.actions.isEmpty) {
      _stuck.value = false;
      return;
    }
    final view = _viewKey.currentContext?.findRenderObject();
    final slot = _slotKey.currentContext?.findRenderObject();
    if (view is! RenderBox || !view.attached || !view.hasSize) return;
    if (slot is! RenderBox || !slot.attached || !slot.hasSize) {
      // Not even built: far below or above the visible part.
      _stuck.value = true;
      return;
    }
    if (!_stuck.value) _slotHeight = slot.size.height;
    final top = slot.localToGlobal(Offset.zero).dy;
    final viewTop = view.localToGlobal(Offset.zero).dy;
    final fits =
        top >= viewTop - 0.5 &&
        top + slot.size.height <=
            viewTop + view.size.height - (_stuck.value ? 0 : _covered) + 0.5;
    _stuck.value = !fits;
  }

  /// The parts of [_Frame.lead] around a [_Notice], which gets a sliver of
  /// its own: a list does not build what is far off the screen, and the
  /// notice must be there to be scrolled to.
  List<Widget> _leadSlivers(List<Widget> first) {
    SliverPadding list(List<Widget> children) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: _sidePad),
      sliver: SliverList(delegate: SliverChildListDelegate(children)),
    );
    final lead = [...widget.lead, const SizedBox(height: 8)];
    final at = lead.indexWhere((w) => w is _Notice);
    if (at < 0) {
      return [
        list([...first, ...lead]),
      ];
    }
    return [
      list([...first, ...lead.take(at)]),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: _sidePad),
        sliver: SliverToBoxAdapter(child: lead[at]),
      ),
      list(lead.sublist(at + 1)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    _covered = MediaQuery.paddingOf(context).bottom;
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    final theme = Theme.of(context);
    final request = widget.request;
    final result = widget.result;
    final details = widget.details;
    final title = result?.title ?? details?.item.title ?? request.title;
    final authors = result?.authors ?? details?.item.authors ?? const [];
    final url = result?.coverUrl ?? details?.item.coverUrl;
    // At large text the cover sits above the text, so the title gets the
    // whole width instead of a narrow column beside the cover.
    final stacked = MediaQuery.textScalerOf(context).scale(10) >= 15;
    // The cover is labelled with the title (spec: detail screen, reading
    // order). Its own pieces are excluded so the label is the one node.
    Widget cover(Uint8List? bytes) => Semantics(
      label: PluginBookText.coverLabel(title),
      image: true,
      excludeSemantics: true,
      child: BookCover(
        key: pluginBookCoverKey,
        title: title,
        imageBytes: bytes,
        size: stacked ? _coverSizeStacked : _coverSize,
      ),
    );
    return Column(
      children: [
        Expanded(
          child: ValueListenableBuilder<bool>(
            valueListenable: _stuck,
            // While the bar below shows, it is what the mini player covers.
            builder: (context, stuck, child) => MediaQuery.removePadding(
              context: context,
              removeBottom: stuck,
              child: child!,
            ),
            child: CoveredScrollView(
              key: _viewKey,
              controller: _scroll,
              slivers: [
                const SliverPadding(padding: EdgeInsets.only(top: _sidePad)),
                ..._leadSlivers([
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
                  _header(
                    stacked: stacked,
                    cover: url == null
                        ? cover(null)
                        : FutureBuilder<Uint8List?>(
                            future: ref
                                .read(searchCoverCacheProvider)
                                .cover(request.pluginId, url),
                            builder: (context, snapshot) =>
                                cover(snapshot.data),
                          ),
                    texts: [
                      Semantics(
                        header: true,
                        container: true,
                        child: Text(
                          title,
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                      Semantics(
                        container: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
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
                ]),
                if (widget.actions.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: _sidePad),
                    sliver: SliverToBoxAdapter(
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _stuck,
                        builder: (context, stuck, _) => KeyedSubtree(
                          key: _slotKey,
                          child: stuck
                              ? SizedBox(height: _slotHeight ?? _minTarget)
                              : _Buttons(actions: widget.actions),
                        ),
                      ),
                    ),
                  ),
                if (widget.tail.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: _sidePad),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate(widget.tail),
                    ),
                  ),
                if (widget.slivers.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      _sidePad,
                      0,
                      _sidePad,
                      24,
                    ),
                    sliver: SliverMainAxisGroup(slivers: widget.slivers),
                  )
                else
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
        if (widget.actions.isNotEmpty)
          ValueListenableBuilder<bool>(
            valueListenable: _stuck,
            builder: (context, stuck, _) => stuck
                ? _StickyBar(actions: widget.actions)
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}

Widget _header({
  required bool stacked,
  required Widget cover,
  required List<Widget> texts,
}) {
  final column = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: texts,
  );
  if (stacked) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [cover, const SizedBox(height: 12), column],
    );
  }
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      cover,
      const SizedBox(width: 16),
      Expanded(child: column),
    ],
  );
}

/// The buttons of the action area, in their place or in the sticky bar.
class _Buttons extends StatelessWidget {
  const _Buttons({required this.actions});

  final List<_ActionSpec> actions;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final a in actions)
        _ActionButton(
          key: a.key,
          label: a.label,
          spoken: a.spoken,
          onPressed: a.onPressed,
        ),
    ],
  );
}

/// The action area while its place is out of sight: under the scroll view,
/// at most 40% of the window tall (it scrolls inside itself beyond that).
class _StickyBar extends StatelessWidget {
  const _StickyBar({required this.actions});

  final List<_ActionSpec> actions;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final covered = MediaQuery.paddingOf(context).bottom;
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.4 + covered),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(height: 1, thickness: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: _sidePad),
                child: _Buttons(actions: actions),
              ),
            ),
            // The mini player covers this part.
            SizedBox(height: covered),
          ],
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({this.label = PluginBookText.loading});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: pluginBookLoadingKey,
      children: [
        const ExcludeSemantics(
          child: SizedBox.square(
            dimension: 24,
            // A fixed value: an animated indicator would keep a frame
            // scheduled and hang pumpAndSettle.
            child: CircularProgressIndicator(value: 0.3, strokeWidth: 3),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
    );
  }
}

/// A line about something that just happened, scrolled into view when it
/// appears: at large text its place can be below the visible part.
class _Notice extends StatefulWidget {
  const _Notice(this.text);

  final String text;

  @override
  State<_Notice> createState() => _NoticeState();
}

class _NoticeState extends State<_Notice> {
  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(_Notice old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _reveal();
  }

  /// Twice: the action area may be pinned over the end of the page because of
  /// the first time.
  void _reveal({bool again = true}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.findRenderObject()?.showOnScreen();
        if (again) {
          _reveal(again: false);
          WidgetsBinding.instance.scheduleFrame();
        }
      });

  @override
  Widget build(BuildContext context) => _Message(widget.text);
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.spoken,
    this.filled = true,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? spoken;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(_minTarget, _minTarget)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: _buttonPadH, vertical: _buttonPadV),
      ),
    );
    final button = filled
        ? FilledButton(onPressed: onPressed, style: style, child: Text(label))
        : TextButton(onPressed: onPressed, style: style, child: Text(label));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: _actionPad),
      child: spoken == null
          ? button
          : Semantics(
              button: true,
              enabled: onPressed != null,
              label: spoken,
              excludeSemantics: true,
              onTap: onPressed,
              child: button,
            ),
    );
  }
}
