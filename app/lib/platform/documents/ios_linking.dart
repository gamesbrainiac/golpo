import 'package:flutter_riverpod/flutter_riverpod.dart';

/// THE SWITCH for linking files on iOS (add-library design L11).
///
/// While it is false, an iPhone or iPad keeps what it has today: the picked
/// files are copied into Golpo and no folder can be chosen. Everything that
/// links is in place and tested (LIB-230), but a linked book cannot be played
/// there yet: LIB-231 (play, check, find again and delete through bookmarks)
/// sets this to true, and nothing else has to change for the option to appear.
/// Never turn it on before that: people would add books they cannot open.
const bool iosLinkingEnabled = false;

/// [iosLinkingEnabled], replaceable in tests.
final iosLinkingEnabledProvider = Provider<bool>((_) => iosLinkingEnabled);
