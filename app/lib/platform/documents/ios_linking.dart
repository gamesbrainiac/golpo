import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether picked files and folders are linked on iOS (add-library design
/// L11): played from where they are, not copied. On since LIB-231, when
/// linked books could be played, checked, found again and deleted there.
///
/// Off, an iPhone copies picked files again and offers no folder; books that
/// are linked already keep working.
const bool iosLinkingEnabled = true;

/// [iosLinkingEnabled], replaceable in tests.
final iosLinkingEnabledProvider = Provider<bool>((_) => iosLinkingEnabled);
