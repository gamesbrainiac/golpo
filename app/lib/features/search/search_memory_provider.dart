/// The remembered answers of plugins and what makes the app forget them
/// (SRD-422; design D2 of add-search-and-downloads).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_settings.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart'
    show WidgetsBinding, WidgetsBindingObserver;

/// The clock of the waits, the deadlines, the rate-limit countdown and the
/// age of remembered answers.
final searchClockProvider = Provider<Clock>(
  (ref) => ref.watch(playbackClockProvider),
);

/// One memory for the Search tab and the Link a text screen: the same query
/// to the same source has the same answer in both. It lives as long as the
/// app runs and is never written to disk or a log.
///
/// The answers of a plugin are forgotten when anything about it changes: its
/// record or state (update, removal, off and on, a pause), its account (a
/// sign-in or sign-out, or another balance after spending credits, which may
/// change what is owned) and its settings, secret ones too. Whether it is
/// included in search changes nothing about its answers.
final searchMemoryProvider = Provider<SearchMemory>((ref) {
  final memory = SearchMemory(clock: ref.read(searchClockProvider));

  final settings = <String, StreamSubscription<void>>{};
  void watchSettings(List<InstalledPluginView> plugins) {
    final port = ref.read(pluginSettingsPortProvider);
    final ids = {for (final p in plugins) p.pluginId};
    for (final id in settings.keys.toList()) {
      if (!ids.contains(id)) unawaited(settings.remove(id)!.cancel());
    }
    for (final id in ids) {
      settings[id] ??= port
          .settingsChanges(id)
          .listen((_) => memory.forgetPlugin(id), onError: (Object _) {});
    }
  }

  ref.listen(installedPluginsProvider, fireImmediately: true, (before, next) {
    final now = next.value;
    if (now == null) return;
    final views = {for (final p in now) p.pluginId: p};
    for (final old in before?.value ?? const <InstalledPluginView>[]) {
      if (views[old.pluginId] != old) memory.forgetPlugin(old.pluginId);
    }
    watchSettings(now);
  });

  final accounts = <String, (PluginAccountState, PluginAccountSummary?)>{};
  StreamSubscription<void>? accountChanges;
  ref.listen(pluginHostPortProvider, fireImmediately: true, (_, host) {
    unawaited(accountChanges?.cancel());
    accountChanges = host.accountChanges.listen((change) {
      final now = (change.snapshot.state, change.snapshot.summary);
      // A refresh that found nothing new says so too.
      if (accounts[change.pluginId] == now) return;
      accounts[change.pluginId] = now;
      memory.forgetPlugin(change.pluginId);
    }, onError: (Object _) {});
  });

  // What the views cannot show: the same version installed again, a sign-in
  // that starts or ends.
  StreamSubscription<void>? generations;
  ref
    ..listen(pluginHostProvider, fireImmediately: true, (_, next) {
      unawaited(generations?.cancel());
      final handle = next.value;
      generations = handle is PluginHostReady
          ? handle.host.scheduler.generationChanges.listen(memory.forgetPlugin)
          : null;
    })
    // Every plugin whose count rose: while the screen is not visible Riverpod
    // holds the changes back and tells only the last state.
    ..listen(pluginSecretChangesProvider, (before, now) {
      for (final MapEntry(key: id, value: count) in now.entries) {
        if (before?[id] != count) memory.forgetPlugin(id);
      }
    });

  final pressure = _MemoryPressure(memory.clear);
  WidgetsBinding.instance.addObserver(pressure);
  ref.onDispose(() {
    WidgetsBinding.instance.removeObserver(pressure);
    unawaited(accountChanges?.cancel());
    unawaited(generations?.cancel());
    for (final s in settings.values) {
      unawaited(s.cancel());
    }
    memory.clear();
  });
  return memory;
});

final class _MemoryPressure with WidgetsBindingObserver {
  _MemoryPressure(this._onPressure);

  final void Function() _onPressure;

  @override
  void didHaveMemoryPressure() => _onPressure();
}
