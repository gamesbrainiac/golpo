/// To which server text may be sent ahead of time (add-book-summaries design
/// D11, decided by the owner on 2026-12-31).
library;

import 'ai_server_address.dart';

/// Whether summaries may be made ahead of time with the server at [address]:
/// over HTTPS, and over plain HTTP only on this device.
///
/// On another Wi-Fi a different device can have the same home address, or
/// answer to the same name. Over plain HTTP it would receive the token and the
/// text, and with this work nobody looks on. Over HTTPS it cannot prove to be
/// the server. Golpo does not try to recognise the home network: its name needs
/// the permission for the location, and its addresses are the same elsewhere.
bool mayPrepareAhead(AiServerAddress address) =>
    !address.isPlainHttp || _isThisDevice(address);

bool _isThisDevice(AiServerAddress address) {
  final host = address.host.toLowerCase();
  return host == 'localhost' ||
      host == '::1' ||
      address.isLiteral && host.startsWith('127.');
}
