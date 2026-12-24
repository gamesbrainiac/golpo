/// TEST ONLY doubles for the transfer network security tests (task 3.7):
/// a scripted resolver (no real DNS), a connector that records the vetted
/// address of every connection and routes it to a loopback peer, a peer
/// that records the TLS ClientHello and hangs up, and the one test-only
/// policy that lets the plain-HTTP fake range server stand in for an
/// allowlisted host. Shared by `test/downloads/security_test.dart` and the
/// downloads steps.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// Addresses that classify as public; never contacted (the connector routes
/// everything to loopback).
final firstPublic = InternetAddress('93.184.215.14');
final secondPublic = InternetAddress('151.101.1.69');

/// Answers lookups from a script: each lookup of a host takes the next
/// answer for it (the last one repeats). Records every lookup.
final class ScriptedResolver implements HostResolver {
  final Map<String, List<List<InternetAddress>>> _answers = {};
  final List<String> lookups = [];

  /// Thrown by every lookup when set.
  Object? failure;

  void answer(String host, List<List<InternetAddress>> answers) =>
      _answers[host] = [...answers];

  @override
  Future<List<InternetAddress>> lookup(String host) async {
    lookups.add(host);
    final failure = this.failure;
    if (failure != null) throw failure;
    final queue = _answers[host];
    if (queue == null || queue.isEmpty) return [firstPublic];
    return queue.length == 1 ? queue.single : queue.removeAt(0);
  }
}

/// Records each vetted address it is asked to connect to and connects to
/// [port] on loopback instead.
final class RecordingConnector implements PinnedConnector {
  RecordingConnector(this.port);

  int port;
  final List<InternetAddress> connected = [];
  final List<int> ports = [];

  @override
  PendingConnection startConnect(InternetAddress address, int port) {
    connected.add(address);
    ports.add(port);
    return PendingConnection(
      RawSocket.connect(InternetAddress.loopbackIPv4, this.port),
      () {},
    );
  }
}

/// A loopback TCP peer that reads the first bytes of each connection (the
/// TLS ClientHello) and hangs up, so every handshake fails.
final class HangUpPeer {
  HangUpPeer._(this._server) {
    _server.listen((socket) {
      accepted++;
      final hello = <int>[];
      hellos.add(hello);
      socket.listen((data) {
        hello.addAll(data);
        socket.destroy();
      }, onError: (Object _) {});
    });
  }

  static Future<HangUpPeer> start() async {
    final peer = HangUpPeer._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    );
    addTearDown(peer._server.close);
    return peer;
  }

  final ServerSocket _server;
  int accepted = 0;

  /// The first bytes of each connection.
  final List<List<int>> hellos = [];

  int get port => _server.port;

  /// Whether the [n]th ClientHello names [host] (as SNI).
  bool helloNames(int n, String host) =>
      latin1.decode(hellos[n], allowInvalid: true).contains(host);
}

/// TEST ONLY: lets hop 0 (and any hop) to the loopback fake range
/// [servers] through, because they are plain HTTP on 127.0.0.1 and stand in
/// for allowlisted hosts; every other target goes to the production
/// [inner] policy. Never use this outside tests.
final class LoopbackStandInPolicy implements TransferConnectionPolicy {
  LoopbackStandInPolicy(this.servers, this.inner);

  /// Base URLs of the stand-in servers (scheme, host and port compared).
  final List<Uri> servers;
  final TransferConnectionPolicy inner;

  /// Every check: (target, hop, decision).
  final List<({Uri target, int hop, ConnectionDecision decision})> checks = [];

  @override
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  }) async {
    final standIn = servers.any(
      (s) =>
          s.scheme == target.scheme &&
          s.host == target.host &&
          s.port == target.port,
    );
    final decision = standIn
        ? const ConnectionAllowed()
        : await inner.check(request, target, hop: hop);
    checks.add((target: target, hop: hop, decision: decision));
    return decision;
  }
}

/// TEST ONLY: lets each loopback fake range server stand in for a named
/// HTTPS host. Every hop is first put to the production URL rules
/// ([SecureTransferPolicy.urlRefusal]: https, no userinfo, port 443, no
/// address literal, on the REQUEST's allowlist) as if it went to
/// `https://<name><path>?<query>`; only when those pass does a stand-in hop
/// connect (plain HTTP to loopback). Targets that are no stand-in go to the
/// production [inner] policy. So the allowlist a transfer carries (narrowed
/// or not) decides every hop exactly as in production. Never use this
/// outside tests.
final class NamedStandInPolicy implements TransferConnectionPolicy {
  NamedStandInPolicy(this.names, this.inner);

  /// Stand-in server base URL to the host name it plays.
  final Map<Uri, String> names;
  final TransferConnectionPolicy inner;

  /// Every check: (the URL as checked, hop, decision).
  final List<({Uri checked, int hop, ConnectionDecision decision})> checks = [];

  /// The named HTTPS URL [target] stands for, or null when it is no
  /// stand-in.
  Uri? named(Uri target) {
    for (final MapEntry(key: base, value: name) in names.entries) {
      if (base.scheme == target.scheme &&
          base.host == target.host &&
          base.port == target.port) {
        return target.replace(scheme: 'https', host: name, port: 443);
      }
    }
    return null;
  }

  @override
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  }) async {
    final logical = named(target);
    final ConnectionDecision decision;
    if (logical == null) {
      decision = await inner.check(request, target, hop: hop);
    } else {
      final refusal = SecureTransferPolicy.urlRefusal(request, logical);
      decision = refusal == null
          ? const ConnectionAllowed()
          : ConnectionRefused(refusal);
    }
    checks.add((checked: logical ?? target, hop: hop, decision: decision));
    return decision;
  }
}
