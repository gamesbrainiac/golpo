import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/about/install_source.dart';
import 'package:golpo/features/settings/about/install_source_text.dart';
import 'package:golpo/platform/install_source/installer_lookup.dart';

/// The installer lookup. Tests override it with a fake. Only the open
/// edition's About reads it.
final installerLookupProvider = Provider<InstallerLookup>(
  (ref) => ChannelInstallerLookup(),
);

/// The mapped installer of this Android copy. Reads nothing and calls no
/// channel unless [installSourceCompiledIn] (false in every store build); the
/// open About watches it only on Android.
final installSourceProvider = FutureProvider<InstallSource>((ref) async {
  if (!installSourceCompiledIn) return InstallSource.unknown;
  final package = await ref.watch(installerLookupProvider).installerPackage();
  return installSourceFromPackage(package);
});
