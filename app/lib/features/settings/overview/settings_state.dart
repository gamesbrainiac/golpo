/// What the overview of Settings says about each section (settings-overview
/// design D2). Every line reads the state that the page of the section reads;
/// none of them asks for a permission or uses the network.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';
import 'package:golpo/features/downloads/live_activity_providers.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/features/settings/ai_server/ai_sources_view.dart';
import 'package:golpo/features/settings/ai_server/ai_summaries_visibility.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/appearance_section.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/notifications_controller.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/overview/settings_state_text.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/watched_folder_controller.dart';
import 'package:golpo/features/settings/watched_folder_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// The line under the name of a section.
final class SettingsState {
  const SettingsState(this.text) : isProblem = false;

  /// Something that needs the listener.
  const SettingsState.problem(this.text) : isProblem = true;

  final String text;
  final bool isProblem;
}

/// Whether this device and edition have the section. One that is not there has
/// no row.
final settingsSectionShownProvider = Provider.autoDispose
    .family<bool, SettingsSection>(
      (ref, section) => switch (section) {
        SettingsSection.listening => ref.watch(listeningSwitchShownProvider),
        SettingsSection.aiSummaries => ref.watch(aiSummariesShownProvider),
        SettingsSection.watchedFolder =>
          ref.watch(watchedFolderPlatformProvider) ==
              WatchedFolderPlatform.android,
        _ => true,
      },
    );

/// The state of a section; null while it is read and when it cannot be read.
final settingsStateProvider = Provider.autoDispose
    .family<SettingsState?, SettingsSection>(
      (ref, section) => switch (section) {
        SettingsSection.appearance => SettingsState(
          themeState(themeModeNames[ref.watch(themeModeProvider)]!),
        ),
        SettingsSection.playback => const SettingsState(playbackState),
        SettingsSection.notifications => _notifications(ref),
        SettingsSection.listening => _listening(ref),
        SettingsSection.aiSummaries => _aiSummaries(ref),
        SettingsSection.unlinkedTexts => switch (_known(
          ref.watch(unlinkedTextsProvider),
        )) {
          null => null,
          final texts => SettingsState(unlinkedTextsState(texts.length)),
        },
        SettingsSection.downloads => _downloads(ref),
        SettingsSection.watchedFolder => _watchedFolder(ref),
        SettingsSection.plugins => switch (_known(
          ref.watch(installedPluginsProvider),
        )) {
          null => null,
          final plugins => SettingsState(pluginsState(plugins.length)),
        },
        SettingsSection.backup => const SettingsState(backupState),
        SettingsSection.searchHistory => const SettingsState(
          searchHistoryState,
        ),
        SettingsSection.acquisitionHistory => const SettingsState(
          acquisitionHistoryState,
        ),
        SettingsSection.about => switch (ref.watch(appInfoProvider).version) {
          final version when version == AppInfo.unknown.version => null,
          final version => SettingsState(aboutState(version)),
        },
      },
    );

/// The value, but not one from before a failure: that may no longer be true.
T? _known<T>(AsyncValue<T> value) => value.hasError ? null : value.value;

SettingsState? _notifications(Ref ref) {
  ref.watch(notificationsRecheckProvider);
  final settings = _known(ref.watch(notificationsSettingsProvider));
  if (settings == null) return null;
  if (settings.blockedBySystem && settings.anyOn) {
    return const SettingsState.problem(notificationsBlockedState);
  }
  // The page offers no "Download progress" switch where there is no surface
  // for it.
  final hasProgress = !ref.watch(liveActivityUnsupportedProvider);
  final switches = [
    settings.sleepTimer,
    if (hasProgress) settings.downloadProgress,
    settings.downloadFinished,
    settings.downloadAttention,
  ];
  return SettingsState(
    notificationsState(
      on: switches.where((on) => on).length,
      of: switches.length,
    ),
  );
}

SettingsState? _listening(Ref ref) {
  ref.watch(listeningRecheckProvider);
  final state = _known(ref.watch(listeningSwitchProvider));
  if (state == null) return null;
  return switch (state.problem) {
    ListeningSwitchProblem.deviceUnsupported ||
    ListeningSwitchProblem.microphoneRisk => const SettingsState(
      listeningImpossibleState,
    ),
    // Nothing is missing for what the listener has turned off.
    ListeningSwitchProblem.permissionRefused ||
    ListeningSwitchProblem.permissionLost when state.on =>
      const SettingsState.problem(listeningPermissionState),
    ListeningSwitchProblem.downloadMissing when state.on =>
      const SettingsState.problem(listeningDownloadState),
    // A language the device does not know is only a note: the switch works.
    _ => SettingsState(state.shownOn ? stateOn : stateOff),
  };
}

SettingsState? _aiSummaries(Ref ref) {
  final setup = _known(ref.watch(aiServerProvider));
  if (setup == null) return null;
  if (setup.sources.isEmpty) return const SettingsState(aiNotSetUpState);
  final source = setup.inUse;
  if (source == null) {
    return SettingsState.problem(
      setup.sources.every((source) => source.isRemovalUnfinished)
          ? aiRemovalUnfinishedState
          : aiNoneInUseState,
    );
  }
  return SettingsState(
    aiSourceState(
      aiSourceNameWithoutAddress(source),
      source.modelName ?? aiSourceNoModel,
    ),
  );
}

/// What [source] is called, without its address: Golpo names a server of the
/// listener's own after its host, and the overview shows no address.
String aiSourceNameWithoutAddress(AiSource source) {
  final address = source.address;
  // The name may still be the host of an address that cannot be read.
  if (address == null) return aiSourceUnnamed;
  final name = aiSourceTitle(source);
  final shown = name.toLowerCase();
  final isCompany = AiCompany.forAddress(address) != null;
  return shown.contains('://') ||
          !isCompany && shown.contains(address.host.toLowerCase())
      ? aiServerOwnServer
      : name;
}

SettingsState? _downloads(Ref ref) {
  final settings = _known(ref.watch(downloadNetworkSettingsProvider));
  if (settings == null) return null;
  final changes = settings.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(changes.cancel);
  return SettingsState(
    settings.wifiOnly ? downloadsWifiState : downloadsAnyNetworkState,
  );
}

SettingsState? _watchedFolder(Ref ref) {
  final folder = ref.watch(watchedFolderTreeProvider);
  if (folder.hasError || !folder.hasValue) return null;
  final tree = folder.value;
  if (tree == null) return const SettingsState(watchedFolderNoneChosen);
  return _known(ref.watch(watchedFolderStatusProvider)) ==
          WatchedFolderStatus.unavailable
      ? const SettingsState.problem(watchedFolderRevokedState)
      : SettingsState(treeDisplayName(tree));
}
