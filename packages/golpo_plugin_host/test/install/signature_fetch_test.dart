// Tests for the `signature` request of the unpacked form (task 1.19 of
// add-plugin-runtime; design D9 "Signature fetch", D15; plugin-package spec,
// "Signature fetch errors fail the install").
//
// Only a definite "there is no signature" (HTTP 404 or 410, or a repository
// release that lists no `signature` asset) means unsigned. A timeout, being
// offline, a 5xx or other status, a refused redirect and an oversized body
// fail the install with `package.signature-unavailable`: no consent is asked,
// the package is never shown as unverified, and nothing is left behind. So a
// host that makes the signature unreachable cannot downgrade a signed plugin
// to "unsigned, unverified".
//
// Every case runs the real installer, package fetcher and repository
// resolver against the loopback fake release server; nothing touches the
// real network. The timeout uses a test clock (a zone that holds the
// response-head timer until the signature request has reached the server),
// never a wall-clock wait.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart' show PackageErrorCode;
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/https_harness.dart' show publicAddress, testCaContext;
import '../support/install_residue.dart';
import '../support/link_update_rig.dart';
import '../support/package_signer.dart';

const _repo = 'https://github.com/acme/store-plugin';
const _tag = 'v1.2.0';
const _linkDir = 'https://$fakeAssetHost/acme/plugins/p/';
const _releaseDir = 'https://$fakeAssetHost/acme/store-plugin/$_tag/';

/// The response-head timeout of the fetcher under test: so long that it
/// never passes by itself; [_HeldClock] makes it pass.
const _headTimeout = Duration(hours: 1);

enum _Form { link, release }

String _dirOf(_Form form) => form == _Form.release ? _releaseDir : _linkDir;

Matcher _invalid(PackageErrorCode code) =>
    isA<PackageInvalid>().having((o) => o.error.code, 'code', code);

/// A clock for the fetcher's response-head timeout: timers of
/// [_headTimeout] created inside [run] wait until [elapse]; once it was
/// called, such a timer fires at once.
final class _HeldClock {
  final _held = <_HeldTimer>[];
  var _elapsed = false;

  Future<T> run<T>(Future<T> Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, callback) {
        if (duration != _headTimeout) {
          return parent.createTimer(zone, duration, callback);
        }
        if (_elapsed) return parent.createTimer(zone, Duration.zero, callback);
        final timer = _HeldTimer(callback);
        _held.add(timer);
        return timer;
      },
    ),
  );

  /// Lets the response-head timeout of every pending request pass.
  void elapse() {
    _elapsed = true;
    for (final timer in [..._held]) {
      timer.fire();
    }
  }
}

final class _HeldTimer implements Timer {
  _HeldTimer(this._callback);

  final void Function() _callback;
  var _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() => _active = false;

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }
}

void main() {
  late LinkUpdateRig rig;
  late RecordedConsent consents;
  late InstallState before;
  late _HeldClock clock;

  setUp(() async {
    rig = await LinkUpdateRig.start();
    addTearDown(rig.close);
    consents = RecordedConsent();
    clock = _HeldClock();
    before = await InstallState.capture(rig.scratch, rig.db);
  });

  PackageFetcher fetcher() => PackageFetcher(
    resolver: rig.server.harness.resolver,
    connector: rig.server.harness.connector,
    timeouts: const SecureHttpTimeouts(responseHead: _headTimeout),
    trustedRootsForTesting: testCaContext(),
  );

  /// The files of a package signed by [signer] (unsigned when null).
  Future<Map<String, List<int>>> packageFiles(TestSigningKey? signer) async => {
    for (final e in await signedPackageEntries(
      signer,
      withIcon: false,
      overrides: {'id': linkPluginId, 'version': '1.2.0'},
    ))
      e.name: e.data,
  };

  /// Publishes [files] through [form]; a release lists exactly [files]
  /// (plus [listed]) as its assets. Routes may be changed afterwards.
  Future<InstallSource> publish(
    _Form form,
    Map<String, List<int>> files, {
    List<String> listed = const [],
  }) async {
    for (final MapEntry(:key, :value) in files.entries) {
      rig.server.serve('${_dirOf(form)}$key', value);
    }
    switch (form) {
      case _Form.link:
        return ManifestLinkSource(
          '${_linkDir}manifest.json',
          fetcher: fetcher(),
        );
      case _Form.release:
        rig.server.serveLatestRelease(
          'acme',
          'store-plugin',
          tag: _tag,
          assets: {...files.keys, ...listed}.toList(),
        );
        final release = await rig.server.resolver().latestRelease(
          RepositoryAddress.tryParse(_repo)!,
        );
        expect(release.unpacked, isTrue);
        return release.source(release.onlyAsset!, fetcher());
    }
  }

  Future<InstallOutcome> attempt(InstallSource source) => clock.run(
    () => rig.updater.installer.install(source, consent: consents.decline),
  );

  List<String> requestedPaths() => [
    for (final r in rig.server.requests)
      if (r.host == fakeAssetHost) r.path,
  ];

  String signaturePath(_Form form) =>
      Uri.parse('${_dirOf(form)}signature').path;

  /// The install failed with `package.signature-unavailable`: no consent
  /// (so never shown as unverified), no file, no row.
  Future<void> expectUnavailable(InstallOutcome outcome) async {
    expect(outcome, _invalid(PackageErrorCode.packageSignatureUnavailable));
    expect(consents.requests, isEmpty, reason: 'consent was asked');
    await expectNoResidue(rig.scratch, rig.db, before);
  }

  /// The package reached consent as unsigned, so unverified with the risk
  /// tick.
  void expectUnsigned(InstallOutcome outcome) {
    expect(outcome, isA<InstallCancelled>());
    final request = consents.requests.single;
    expect(request.trust, TrustLevel.unverified);
    expect(request.signerKeyId, isNull);
    expect(request.requiresRiskAcknowledgement, isTrue);
  }

  /// Answers the signature of [form] with [status] and no body.
  void signatureAnswers(_Form form, int status) =>
      rig.server.harness.on('${_dirOf(form)}signature', (r) {
        r.response.statusCode = status;
        return r.response.close();
      });

  for (final form in _Form.values) {
    group('through a ${form.name}', () {
      group('not found means unsigned', () {
        for (final status in [404, 410]) {
          test('HTTP $status for an unsigned manifest is unsigned', () async {
            final source = await publish(
              form,
              await packageFiles(null),
              listed: ['signature'],
            );
            signatureAnswers(form, status);

            final outcome = await attempt(source);

            expectUnsigned(outcome);
            expect(requestedPaths(), contains(signaturePath(form)));
          });

          test('HTTP $status for a manifest that names a key is refused, '
              'never unsigned', () async {
            final files = await packageFiles(rig.publisher);
            final source = await publish(form, files);
            signatureAnswers(form, status);

            final outcome = await attempt(source);

            expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
            expect(consents.requests, isEmpty);
            await expectNoResidue(rig.scratch, rig.db, before);
          });
        }
      });

      test('a timeout is signature-unavailable', () async {
        final source = await publish(form, await packageFiles(rig.publisher));
        // The signature request reaches the server, which never answers;
        // then the response-head timeout passes.
        rig.server.harness.on('${_dirOf(form)}signature', (r) {
          clock.elapse();
        });

        final outcome = await attempt(source);

        await expectUnavailable(outcome);
        expect(requestedPaths().last, signaturePath(form));
        expect((outcome as PackageInvalid).error.detail, startsWith('timeout'));
      });

      test('being offline is signature-unavailable', () async {
        final files = await packageFiles(rig.publisher);
        final source = await publish(form, files);
        // The network goes away once the bundle has been served.
        rig.server.harness.on('${_dirOf(form)}plugin.js', (r) {
          rig.server.harness.resolver.answers[fakeAssetHost] = () =>
              throw const SocketException('offline (test)');
          r.response.add(files['plugin.js']!);
          return r.response.close();
        });

        final outcome = await attempt(source);

        await expectUnavailable(outcome);
        expect(requestedPaths(), isNot(contains(signaturePath(form))));
        expect((outcome as PackageInvalid).error.detail, startsWith('offline'));
      });

      test('a refused connection is signature-unavailable', () async {
        final files = await packageFiles(rig.publisher);
        final source = await publish(form, files);
        rig.server.harness.on('${_dirOf(form)}plugin.js', (r) {
          rig.server.harness.connector.refused.add(publicAddress);
          r.response.add(files['plugin.js']!);
          return r.response.close();
        });

        final outcome = await attempt(source);

        await expectUnavailable(outcome);
      });

      for (final status in [403, 429, 500, 502, 503, 504]) {
        test('HTTP $status is signature-unavailable', () async {
          final source = await publish(form, await packageFiles(rig.publisher));
          signatureAnswers(form, status);

          final outcome = await attempt(source);

          await expectUnavailable(outcome);
        });
      }

      group('a refused redirect is signature-unavailable', () {
        final targets = <String, String>{
          'to http': 'http://cdn.example.net/signature',
          'to a private address': 'https://10.0.0.1/signature',
          'to loopback': 'https://127.0.0.1/signature',
          'with user info': 'https://user:pw@cdn.example.net/signature',
        };
        for (final MapEntry(key: label, value: target) in targets.entries) {
          test(label, () async {
            final source = await publish(
              form,
              await packageFiles(rig.publisher),
            );
            rig.server.redirect('${_dirOf(form)}signature', target);

            final outcome = await attempt(source);

            await expectUnavailable(outcome);
          });
        }

        test('too many redirects', () async {
          final source = await publish(form, await packageFiles(rig.publisher));
          final first = rig.server.redirectChain(
            'https://cdn.example.net/loop',
            packageMaxRedirects + 1,
            'https://cdn.example.net/final',
          );
          rig.server.redirect('${_dirOf(form)}signature', first);

          final outcome = await attempt(source);

          await expectUnavailable(outcome);
        });

        test('a redirect to a permitted host is followed (control)', () async {
          final files = await packageFiles(rig.publisher);
          final source = await publish(form, files);
          rig.server
            ..serve('https://cdn.example.net/sig', files['signature']!)
            ..redirect(
              '${_dirOf(form)}signature',
              'https://cdn.example.net/sig',
            );

          final outcome = await attempt(source);

          expect(outcome, isA<InstallCancelled>());
          expect(consents.requests.single.signerKeyId, rig.publisher.keyId);
        });
      });

      group('an oversized signature', () {
        test('past the signature limit is signature-unavailable', () async {
          final source = await publish(form, await packageFiles(rig.publisher));
          rig.server.serveOversized(
            '${_dirOf(form)}signature',
            maxSignatureBytes + 1,
          );

          final outcome = await attempt(source);

          await expectUnavailable(outcome);
        });

        test('that never ends is signature-unavailable', () async {
          final source = await publish(form, await packageFiles(rig.publisher));
          rig.server.serveEndless('${_dirOf(form)}signature');

          final outcome = await attempt(source);

          await expectUnavailable(outcome);
        });

        test('within its own limit but past what is left of the 5 MB '
            'budget is refused, never unsigned', () async {
          final files = await packageFiles(rig.publisher);
          final used = files['manifest.json']!.length;
          // A bundle that leaves less room than the signature takes, and a
          // signature under its own limit: the package is over 5 MB
          // ("Unpacked form size limits"). The fetcher stops reading at the
          // budget, which the adapter sees as a broken signature body
          // (signature-unavailable); a fetcher that delivers the extra bytes
          // is cut off by the adapter (too-large, unpacked_source_test).
          // Either way the install fails and nothing is downgraded.
          final bundle = utf8.encode(
            '//${' ' * (maxPackageBytes - used - 64 - 3)}\n',
          );
          final big = await signedPackageEntries(
            rig.publisher,
            withIcon: false,
            bundle: bundle,
            overrides: {'id': linkPluginId, 'version': '1.2.0'},
          );
          final sized = {for (final e in big) e.name: e.data};
          expect(
            sized['signature']!.length,
            allOf(lessThan(maxSignatureBytes), greaterThan(64)),
          );
          final source = await publish(form, sized);

          final outcome = await attempt(source);

          expect(
            outcome,
            isA<PackageInvalid>().having(
              (o) => o.error.code,
              'code',
              isIn([
                PackageErrorCode.packageSignatureUnavailable,
                PackageErrorCode.packageTooLarge,
              ]),
            ),
          );
          expect(consents.requests, isEmpty);
          await expectNoResidue(rig.scratch, rig.db, before);
        });
      });

      test('a signature that is present but does not verify is refused, '
          'never unsigned', () async {
        final manifest = packageManifest(
          withIcon: false,
          keyId: rig.publisher.keyId,
          overrides: {'id': linkPluginId, 'version': '1.2.0'},
        );
        final files = await packageFiles(rig.publisher);
        final source = await publish(form, {
          ...files,
          'signature': await rig.other.signatureFileFor(
            manifest,
            keyId: rig.publisher.keyId,
          ),
        });

        final outcome = await attempt(source);

        expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
        expect(consents.requests, isEmpty);
        await expectNoResidue(rig.scratch, rig.db, before);
      });

      test('a signature that verifies is attributed (control)', () async {
        final source = await publish(form, await packageFiles(rig.publisher));

        final outcome = await attempt(source);

        expect(outcome, isA<InstallCancelled>());
        expect(consents.requests.single.signerKeyId, rig.publisher.keyId);
      });
    });
  }

  group('a repository release', () {
    test('that lists no signature asset is unsigned, and the signature is '
        'never requested', () async {
      final files = await packageFiles(null);
      final source = await publish(_Form.release, files);
      // Even a signature served beside the manifest is not read: the
      // release does not have one.
      rig.server.serve(
        '${_releaseDir}signature',
        utf8.encode('{"not":"read"}'),
      );

      final outcome = await attempt(source);

      expectUnsigned(outcome);
      expect(requestedPaths(), isNot(contains(signaturePath(_Form.release))));
    });

    test('that lists no signature asset for a manifest naming a key is '
        'refused, never unsigned', () async {
      final files = await packageFiles(rig.publisher)
        ..remove('signature');
      final source = await publish(_Form.release, files);

      final outcome = await attempt(source);

      expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
      expect(consents.requests, isEmpty);
      await expectNoResidue(rig.scratch, rig.db, before);
    });
  });

  group('a manifest file', () {
    test('without a signature file is unsigned', () async {
      final files = await packageFiles(null);

      final outcome = await attempt(
        ManifestFileSource.bytes(
          manifest: files['manifest.json']!,
          bundle: files['plugin.js']!,
        ),
      );

      expectUnsigned(outcome);
    });

    test('with a signature file that cannot be read is '
        'signature-unavailable', () async {
      final files = await packageFiles(rig.publisher);

      final outcome = await attempt(
        ManifestFileSource(
          manifest: Stream.value(files['manifest.json']!),
          bundle: Stream.value(files['plugin.js']!),
          signature: Stream.error(const FileSystemException('unreadable')),
        ),
      );

      await expectUnavailable(outcome);
    });

    test('with an oversized signature file is signature-unavailable', () async {
      final files = await packageFiles(rig.publisher);

      final outcome = await attempt(
        ManifestFileSource.bytes(
          manifest: files['manifest.json']!,
          bundle: files['plugin.js']!,
          signature: List<int>.filled(maxSignatureBytes + 1, 0x20),
        ),
      );

      await expectUnavailable(outcome);
    });
  });
}
