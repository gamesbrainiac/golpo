/// TCP keep-alive: the system asks the other computer every now and then
/// whether the connection still stands, also while neither side has anything to
/// say. The other *computer* answers, not the program on it, so a server that
/// is busy for an hour is no problem, and one that lost its network or went to
/// sleep is noticed (add-book-summaries design D24).
library;

import 'dart:io';
import 'dart:typed_data' show Endian, Uint8List;

/// Silence before the first question, the time between two, and how many stay
/// without an answer before the system ends the connection with an error:
/// together three minutes.
const _idleSeconds = 60;
const _betweenSeconds = 30;
const _questions = 4;

/// The options and their values, as (level, option, value); null on a system
/// whose numbers are not known here. They are from the headers of the iOS 27
/// SDK (`sys/socket.h`, `netinet/tcp.h`) and of the Android NDK
/// (`asm-generic/socket.h`, `linux/tcp.h`).
List<(int, int, int)>? get tcpKeepAliveOptions =>
    Platform.isIOS || Platform.isMacOS
    ? [
        (0xffff, 0x0008, 1),
        (RawSocketOption.levelTcp, 0x10, _idleSeconds),
        (RawSocketOption.levelTcp, 0x101, _betweenSeconds),
        (RawSocketOption.levelTcp, 0x102, _questions),
      ]
    : Platform.isAndroid || Platform.isLinux
    ? [
        (1, 9, 1),
        (RawSocketOption.levelTcp, 4, _idleSeconds),
        (RawSocketOption.levelTcp, 5, _betweenSeconds),
        (RawSocketOption.levelTcp, 6, _questions),
      ]
    : null;

/// Turns it on with [setOption] of a connected socket. It is a help and no
/// condition: a system that refuses it leaves the connection as it was.
void keepTcpAlive(void Function(RawSocketOption) setOption) {
  for (final (level, option, value)
      in tcpKeepAliveOptions ?? const <(int, int, int)>[]) {
    try {
      setOption(RawSocketOption.fromInt(level, option, value));
    } on Object {
      return;
    }
  }
}

/// What [getOption] of a socket says about each of [tcpKeepAliveOptions].
List<int> readTcpKeepAlive(Uint8List Function(RawSocketOption) getOption) => [
  for (final (level, option, _)
      in tcpKeepAliveOptions ?? const <(int, int, int)>[])
    getOption(RawSocketOption(level, option, Uint8List(4))).buffer
        .asByteData()
        .getInt32(0, Endian.host),
];
