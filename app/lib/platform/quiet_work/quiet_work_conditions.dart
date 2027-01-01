/// Whether the device charges on a network that costs nothing
/// (add-book-summaries task 4.2, design D11).
///
/// `connectivity_plus` only knows the kind of network, and a phone hotspot is
/// Wi-Fi to it; the platform code asks the system whether the network is
/// metered.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// See the library comment.
abstract interface class QuietWorkConditions {
  /// Whether both hold now. What the system does not say counts as a no.
  /// Never throws.
  Future<bool> areMet();
}

/// The method channel of `QuietWorkChannel.kt` and of `QuietWork` in
/// `AppDelegate.swift`.
const quietWorkChannelName = 'me.nafiulis.golpo/quiet_work';

/// [QuietWorkConditions] over [quietWorkChannelName].
final class ChannelQuietWorkConditions implements QuietWorkConditions {
  const ChannelQuietWorkConditions();

  static const _channel = MethodChannel(quietWorkChannelName);

  @override
  Future<bool> areMet() async {
    try {
      final now = await _channel.invokeMapMethod<String, Object?>('conditions');
      return now?['charging'] == true && now?['unmetered'] == true;
    } on Object catch (error) {
      debugPrint('Quiet work conditions: ${error.runtimeType}');
      return false;
    }
  }
}

/// Overridden in tests.
final quietWorkConditionsProvider = Provider<QuietWorkConditions>(
  (ref) => const ChannelQuietWorkConditions(),
);
