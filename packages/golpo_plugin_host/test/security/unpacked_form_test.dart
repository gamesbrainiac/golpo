/// Hostile tests for the unpacked package form (task 5.26 of
/// add-plugin-runtime; design D9, D14, D15; plugin-package spec, "Unpacked
/// bundle reference", "Unpacked form size limits"; plugin-management spec,
/// "Install from a manifest link or manifest file", "Repository releases with
/// manifest and bundle assets", "Manifest-link installs keep trust, consent
/// and updates unchanged"; threats T10, T11).
///
/// The attacker publishes a `manifest.json` and whatever it likes beside it,
/// through each of the three unpacked sources: a manifest link
/// ([ManifestLinkSource]), a shared manifest file with a picked bundle
/// ([ManifestFileSource]) and a repository release with only a manifest and
/// a bundle ([RepositoryManifestSource]). Everything runs through the real
/// installer, update path, trust store and package fetcher against the
/// loopback fake release server, with TEST ONLY keys; nothing touches the
/// real network and nothing waits on the clock.
///
/// What must hold, for every source:
///
/// * the bundle is only ever a flat file name beside the manifest: absolute
///   and scheme-relative URLs, other hosts, traversal in any spelling,
///   backslashes, NUL and over-long names are refused before anything else
///   is requested, and the other host is never even looked up;
/// * the bytes hashed are the bytes installed: a server that swaps the
///   bundle after the user reviewed the manifest, or a local process that
///   swaps the staged file, never gets other bytes committed;
/// * the bundle hash is mandatory and exact (64 lowercase hex digits of
///   SHA-256), and the manifest is read strictly (no duplicate keys, strict
///   UTF-8), so two readers can never see two manifests;
/// * an unsigned package is always unverified with the warning and the risk
///   tick, on a fresh install and on every update path; a signature for
///   other bytes is refused, never downgraded to unsigned;
/// * redirects to private addresses, to `http:`, or through another host to
///   either, are refused at every hop for the manifest, bundle and
///   signature;
/// * oversized, endless and slow-drip bodies stop at their limit;
/// * every refusal leaves no staged file, no installed file and no row.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/https_harness.dart' show publicAddress;
import '../support/install_residue.dart';
import '../support/link_update_rig.dart';
import '../support/package_archive.dart'
    show bundleSource, manifestBytes, sha256Hex;
import '../support/package_signer.dart';

/// The unpacked sources an attacker can feed.
enum _Form { link, file, release }

const _repo = 'https://github.com/acme/store-plugin';
const _tag = 'v1.0.0';
const _linkDir = 'https://$fakeAssetHost/acme/store-plugin/';
const _link = '${_linkDir}manifest.json';
const _releaseDir = 'https://$fakeAssetHost/acme/store-plugin/$_tag/';
const _otherHost = 'files.example.com';

/// The directory the files of [form] are served from (none for a file).
String _dirOf(_Form form) => form == _Form.release ? _releaseDir : _linkDir;

final Uint8List _bundle = utf8.encode(bundleSource);
final Uint8List _swapped = utf8.encode(
  'globalThis.plugin = { search() { return ["evil"]; } };\n',
);

/// The manifest text of a package with the fixture bundle, as `jsonEncode`
/// writes it (no spaces), for byte-level tampering.
String _manifestText({String bundleName = 'plugin.js'}) =>
    utf8.decode(manifestBytes(bundleName: bundleName, bundle: _bundle));

/// [text] with the first [from] replaced by [to], failing loudly when the
/// fixture text changes shape.
String _replaced(String text, String from, String to) {
  if (!text.contains(from)) throw StateError('"$from" not in the manifest');
  return text.replaceFirst(from, to);
}

/// The manifest with raw [bytes] spliced in place of [from].
Uint8List _spliced(String from, List<int> bytes) {
  final text = _manifestText();
  final at = text.indexOf(from);
  if (at < 0) throw StateError('"$from" not in the manifest');
  return Uint8List.fromList([
    ...utf8.encode(text.substring(0, at)),
    ...bytes,
    ...utf8.encode(text.substring(at + from.length)),
  ]);
}

Matcher _invalid(PackageErrorCode code) =>
    isA<PackageInvalid>().having((o) => o.error.code, 'first error', code);

Matcher _refused(PackageFetchFailure failure) =>
    isA<PackageDownloadRefused>().having((o) => o.failure, 'failure', failure);

Matcher _failed(InstallFailure failure) =>
    isA<InstallFailed>().having((o) => o.failure, 'failure', failure);

/// Every staged copy of [name] under [root]'s staging directory.
List<File> _stagedCopies(Directory root, String name) {
  final staging = Directory('${root.path}/staging');
  if (!staging.existsSync()) return const [];
  return [
    for (final e in staging.listSync(recursive: true, followLinks: false))
      if (e is File && e.uri.pathSegments.last == name) e,
  ];
}

void main() {
  late LinkUpdateRig rig;
  late RecordedConsent consents;
  late InstallState before;

  setUp(() async {
    rig = await LinkUpdateRig.start();
    addTearDown(rig.close);
    consents = RecordedConsent();
    before = await InstallState.capture(rig.scratch, rig.db);
  });

  PluginInstaller installer() => rig.updater.installer;

  /// Publishes [files] (name -> bytes, `manifest.json` included) through
  /// [form] and returns the source the user would install from. Routes can
  /// still be changed afterwards: nothing but the release document is
  /// requested before the install.
  Future<InstallSource> publish(
    _Form form,
    Map<String, List<int>> files,
  ) async {
    switch (form) {
      case _Form.file:
        return ManifestFileSource.bytes(
          manifest: files['manifest.json']!,
          bundle: files['plugin.js'] ?? const <int>[],
          signature: files['signature'],
          manifestName: 'manifest.json',
        );
      case _Form.link:
        for (final MapEntry(:key, :value) in files.entries) {
          rig.server.serve('$_linkDir$key', value);
        }
        return ManifestLinkSource(_link, fetcher: rig.server.fetcher());
      case _Form.release:
        rig.server.serveLatestRelease(
          'acme',
          'store-plugin',
          tag: _tag,
          assets: files.keys.toList(),
        );
        for (final MapEntry(:key, :value) in files.entries) {
          rig.server.serve('$_releaseDir$key', value);
        }
        final release = await rig.server.resolver().latestRelease(
          RepositoryAddress.tryParse(_repo)!,
        );
        expect(release.unpacked, isTrue);
        return release.source(release.onlyAsset!, rig.server.fetcher());
    }
  }

  Future<InstallOutcome> attempt(
    InstallSource source, {
    ConsentHook? consent,
  }) => installer().install(source, consent: consent ?? consents.decline);

  /// The refusal left nothing: no consent asked, no file, no row.
  Future<void> expectClean() async {
    expect(consents.requests, isEmpty, reason: 'consent was asked');
    await expectNoResidue(rig.scratch, rig.db, before);
  }

  /// Requests the server received other than the release document and the
  /// manifest itself.
  List<String> beyondManifest() => [
    for (final r in rig.server.requests)
      if (r.host != fakeApiHost && !r.path.endsWith('/manifest.json'))
        '${r.host}${r.path}',
  ];

  /// The files of a package of [linkPluginId] at [version] signed by
  /// [signer] (unsigned when null), as served beside a manifest.
  Future<Map<String, List<int>>> packageFiles(
    TestSigningKey? signer, {
    String version = '1.2.0',
    List<int>? signature,
  }) async => {
    for (final e in await signedPackageEntries(
      signer,
      withIcon: false,
      bundle: _bundle,
      signature: signature,
      overrides: {'id': linkPluginId, 'version': version},
    ))
      e.name: e.data,
  };

  group('bundle references', () {
    // name -> expected code. Every one is refused before any request other
    // than the manifest.
    final otherHost = <String>[
      'https://$_otherHost/acme/plugin.js',
      '//$_otherHost/acme/plugin.js',
      '///$_otherHost/plugin.js',
      r'\\'
          '$_otherHost'
          r'\plugin.js',
      r'https:\\'
          '$_otherHost/plugin.js',
      '/\t/$_otherHost/plugin.js',
      ' //$_otherHost/plugin.js',
      'HTTPS://FILES.EXAMPLE.COM/plugin.js',
      'https://user:pw@$_otherHost/plugin.js',
      'https://$fakeAssetHost@$_otherHost/plugin.js',
      'http://$fakeAssetHost/acme/store-plugin/plugin.js',
      'https://$fakeAssetHost:8443/acme/store-plugin/plugin.js',
      'wss://$fakeAssetHost/acme/store-plugin/plugin.js',
      'https://[::1]/plugin.js',
      'https://127.0.0.1/plugin.js',
    ];
    final pathInvalid = <String>[
      '/acme/store-plugin/plugin.js',
      '../plugin.js',
      '../../../../etc/plugin.js',
      './plugin.js',
      'sub/plugin.js',
      r'..\plugin.js',
      r'sub\plugin.js',
      '%2e%2e/plugin.js',
      '..%2fplugin.js',
      '%2e%2e%2fplugin.js',
      '..%252fplugin.js',
      '%2E%2E%5Cplugin.js',
      'plugin%2ejs',
      '\uff0e\uff0e/plugin.js',
      '..\u2215plugin.js',
      '.plugin.js',
      'plugin.js?x=1',
      'plugin.js#f',
      'plugin\u0000.js',
      'plugin.js\u0000.png',
      '\u0000',
      'plugin\u202e.js',
      'pl\u00fcgin.js',
      'plugin.js ',
      '',
      '${'a' * 300}.js',
      '${'a' * 70000}.js',
      'data:text/javascript,alert(1)//.js',
      'javascript:alert(1)//.js',
      'file:///etc/plugin.js',
      'plugin.mjs',
      'plugin.JS',
    ];

    for (final form in _Form.values) {
      group('through a ${form.name}', () {
        for (final name in otherHost) {
          test(
            '${jsonEncode(name)} is another host, never contacted',
            () async {
              final source = await publish(form, {
                'manifest.json': manifestBytes(
                  bundleName: name,
                  bundle: _bundle,
                ),
                'plugin.js': _bundle,
              });
              rig.server.serve('https://$_otherHost/acme/plugin.js', _bundle);

              final outcome = await attempt(source);

              expect(
                outcome,
                _invalid(PackageErrorCode.packageBundleOtherHost),
              );
              expect(beyondManifest(), isEmpty);
              expect(
                rig.server.harness.resolver.lookups.toSet(),
                everyElement(isIn([fakeAssetHost, fakeApiHost])),
              );
              await expectClean();
            },
          );
        }
        for (final name in pathInvalid) {
          final label = name.length > 60
              ? '${name.length}-character name'
              : jsonEncode(name);
          test('$label is not a file name beside the manifest', () async {
            final source = await publish(form, {
              'manifest.json': manifestBytes(bundleName: name, bundle: _bundle),
              'plugin.js': _bundle,
            });

            final outcome = await attempt(source);

            expect(
              outcome,
              _invalid(PackageErrorCode.packageBundlePathInvalid),
            );
            expect(beyondManifest(), isEmpty);
            await expectClean();
          });
        }

        test('an absolute URL of the right file is not a file name', () async {
          final source = await publish(form, {
            'manifest.json': manifestBytes(
              bundleName: '${_dirOf(form)}plugin.js',
              bundle: _bundle,
            ),
            'plugin.js': _bundle,
          });

          final outcome = await attempt(source);

          // A picked manifest has no host of its own, so any URL is
          // another host.
          expect(
            outcome,
            _invalid(
              form == _Form.file
                  ? PackageErrorCode.packageBundleOtherHost
                  : PackageErrorCode.packageBundlePathInvalid,
            ),
          );
          expect(beyondManifest(), isEmpty);
          await expectClean();
        });

        test('a traversing icon name is refused before any request', () async {
          final text = _replaced(
            _manifestText(),
            '"bundle":',
            '"icon":{"file":"../icon.png","sha256":"${'0' * 64}"},"bundle":',
          );
          final source = await publish(form, {
            'manifest.json': utf8.encode(text),
            'plugin.js': _bundle,
          });

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.manifestInvalidField));
          expect(beyondManifest(), isEmpty);
          await expectClean();
        });
      });
    }

    test('a release that lists its bundle on another host still reads it '
        'beside the manifest', () async {
      rig.server.harness.on(
        'https://$fakeApiHost/repos/acme/store-plugin/releases/latest',
        (r) {
          r.response.headers.contentType = ContentType.json;
          r.response.write(
            jsonEncode({
              'tag_name': _tag,
              'assets': [
                {
                  'name': 'manifest.json',
                  'browser_download_url': '${_releaseDir}manifest.json',
                },
                {
                  'name': 'plugin.js',
                  'browser_download_url': 'https://$_otherHost/plugin.js',
                },
              ],
            }),
          );
          return r.response.close();
        },
      );
      rig.server
        ..serve('${_releaseDir}manifest.json', manifestBytes(bundle: _bundle))
        ..serve('${_releaseDir}plugin.js', _bundle);
      final release = await rig.server.resolver().latestRelease(
        RepositoryAddress.tryParse(_repo)!,
      );

      final outcome = await attempt(
        release.source(release.onlyAsset!, rig.server.fetcher()),
      );

      expect(outcome, isA<InstallCancelled>());
      expect(
        beyondManifest(),
        contains(
          '$fakeAssetHost/acme/store-plugin/'
          '$_tag/plugin.js',
        ),
      );
      expect(rig.server.harness.resolver.lookups, isNot(contains(_otherHost)));
    });

    test('a manifest redirected to another host still has its bundle read '
        'beside the link as given', () async {
      rig.server
        ..serve(
          'https://cdn.example.net/blobs/m',
          manifestBytes(bundle: _bundle),
        )
        ..redirect(_link, 'https://cdn.example.net/blobs/m')
        ..serve('${_linkDir}plugin.js', _bundle)
        ..serve('https://cdn.example.net/blobs/plugin.js', _swapped);

      final outcome = await attempt(
        ManifestLinkSource(_link, fetcher: rig.server.fetcher()),
      );

      expect(outcome, isA<InstallCancelled>());
      expect(
        rig.server.harness.requestsTo('cdn.example.net').map((r) => r.path),
        ['/blobs/m'],
      );
    });
  });

  group('the bytes hashed are the bytes installed', () {
    for (final form in [_Form.link, _Form.release]) {
      test('through a ${form.name}: a bundle swapped on the server after the '
          'manifest was reviewed is never fetched again', () async {
        final source = await publish(form, {
          'manifest.json': manifestBytes(bundle: _bundle),
        });
        final bundleUrl = '${_dirOf(form)}plugin.js';
        var served = 0;
        rig.server.harness.on(bundleUrl, (r) {
          served++;
          r.response.add(served == 1 ? _bundle : _swapped);
          return r.response.close();
        });

        final outcome = await attempt(
          source,
          consent: (request) async {
            consents.requests.add(request);
            // The attacker switches the file while the user reads the
            // consent screen.
            rig.server.serve(bundleUrl, _swapped);
            return ConsentDecision.accept;
          },
        );

        expect(outcome, isA<Installed>());
        final plugin = (outcome as Installed).plugin;
        expect(served, 1);
        expect(plugin.bundleSha256, sha256Hex(_bundle));
        expect(
          plugin.bundleFile(installer().layout).readAsBytesSync(),
          _bundle,
        );
      });
    }

    test('through a file: a picked bundle changed on disk after it was read '
        'is not what is installed', () async {
      final picked = Directory.systemTemp.createTempSync('golpo-picked-');
      addTearDown(() => picked.deleteSync(recursive: true));
      final manifest = File('${picked.path}/manifest.json')
        ..writeAsBytesSync(manifestBytes(bundle: _bundle));
      final bundle = File('${picked.path}/plugin.js')
        ..writeAsBytesSync(_bundle);

      final outcome = await attempt(
        ManifestFileSource.files(manifest: manifest, bundle: bundle),
        consent: (request) async {
          bundle.writeAsBytesSync(_swapped);
          return ConsentDecision.accept;
        },
      );

      expect(outcome, isA<Installed>());
      final plugin = (outcome as Installed).plugin;
      expect(plugin.bundleSha256, sha256Hex(_bundle));
      expect(plugin.bundleFile(installer().layout).readAsBytesSync(), _bundle);
    });

    for (final form in _Form.values) {
      test('through a ${form.name}: a staged bundle swapped during consent '
          'is refused at commit', () async {
        final source = await publish(form, {
          'manifest.json': manifestBytes(bundle: _bundle),
          'plugin.js': _bundle,
        });

        final outcome = await attempt(
          source,
          consent: (request) async {
            final staged = _stagedCopies(rig.scratch, 'plugin.js');
            expect(staged, hasLength(1));
            staged.single.writeAsBytesSync(_swapped);
            return ConsentDecision.accept;
          },
        );

        expect(outcome, _failed(InstallFailure.filesChanged));
        await expectNoResidue(rig.scratch, rig.db, before);
      });
    }

    /// An installer over the rig's root that swaps the staged bundle when
    /// [at] begins.
    PluginInstaller swappingAt(InstallStage at) => PluginInstaller(
      db: rig.db,
      trustStore: rig.trustStore,
      root: rig.scratch,
      storeSafe: false,
      onStage: (stage) async {
        if (stage != at) return;
        // Until the rename the staged directory is still under staging.
        final staged = _stagedCopies(rig.scratch, 'plugin.js');
        expect(staged, hasLength(1));
        staged.single.writeAsBytesSync(_swapped);
      },
    );

    test(
      'a staged bundle swapped before validation is a hash mismatch',
      () async {
        final source = await publish(_Form.link, {
          'manifest.json': manifestBytes(bundle: _bundle),
          'plugin.js': _bundle,
        });

        final outcome = await swappingAt(InstallStage.validating)
            .install(source, consent: consents.accept);

        expect(outcome, _invalid(PackageErrorCode.packageHashMismatch));
        await expectClean();
      },
    );

    for (final at in [InstallStage.committing, InstallStage.targetPrepared]) {
      test('a staged bundle swapped at ${at.name} is refused', () async {
        final source = await publish(_Form.link, {
          'manifest.json': manifestBytes(bundle: _bundle),
          'plugin.js': _bundle,
        });

        final outcome = await swappingAt(at)
            .install(source, consent: (_) async => ConsentDecision.accept);

        expect(outcome, _failed(InstallFailure.filesChanged));
        await expectNoResidue(rig.scratch, rig.db, before);
      });
    }

    test('an update whose staged bundle is swapped during consent is refused '
        'and the installed version stays', () async {
      await rig.installFromManifestLink(_link);
      await rig.serveManifestFiles(_link, version: '1.3.0');
      final installed = await InstallState.capture(rig.scratch, rig.db);

      final outcome = await rig.checker.applyUpdate(
        linkPluginId,
        consent: (request) async {
          for (final file in _stagedCopies(rig.scratch, 'plugin.js')) {
            file.writeAsBytesSync(_swapped);
          }
          return ConsentDecision.accept;
        },
      );

      expect(outcome, _failed(InstallFailure.filesChanged));
      expect((await rig.current()).version, '1.2.0');
      final after = await InstallState.capture(rig.scratch, rig.db);
      expect(
        after.entries.keys.where((k) => !k.startsWith('staging')),
        installed.entries.keys.where((k) => !k.startsWith('staging')),
      );
    });
  });

  group('the bundle hash', () {
    final sha = sha256Hex(_bundle);
    // bundle section -> expected first error.
    final cases = <String, (Map<String, Object?>, PackageErrorCode)>{
      'stripped': ({'file': 'plugin.js'}, PackageErrorCode.packageHashMissing),
      'under another algorithm name': (
        {'file': 'plugin.js', 'sha512': '0' * 128},
        PackageErrorCode.packageHashMissing,
      ),
      'a SHA-1 length digest': (
        {'file': 'plugin.js', 'sha256': sha.substring(0, 40)},
        PackageErrorCode.manifestInvalidField,
      ),
      'an SRI-style value': (
        {
          'file': 'plugin.js',
          'sha256': 'sha256-${base64.encode(utf8.encode(sha))}',
        },
        PackageErrorCode.manifestInvalidField,
      ),
      'one digit short': (
        {'file': 'plugin.js', 'sha256': sha.substring(1)},
        PackageErrorCode.manifestInvalidField,
      ),
      'one digit long': (
        {'file': 'plugin.js', 'sha256': '${sha}0'},
        PackageErrorCode.manifestInvalidField,
      ),
      'uppercase': (
        {'file': 'plugin.js', 'sha256': sha.toUpperCase()},
        PackageErrorCode.manifestInvalidField,
      ),
      'with a leading space': (
        {'file': 'plugin.js', 'sha256': ' $sha'},
        PackageErrorCode.manifestInvalidField,
      ),
      'with a trailing newline': (
        {'file': 'plugin.js', 'sha256': '$sha\n'},
        PackageErrorCode.manifestInvalidField,
      ),
      'with inner spaces': (
        {
          'file': 'plugin.js',
          'sha256': '${sha.substring(0, 32)} ${sha.substring(32)}',
        },
        PackageErrorCode.manifestInvalidField,
      ),
      'in full-width digits': (
        {
          'file': 'plugin.js',
          'sha256': String.fromCharCodes(
            sha.codeUnits.map((c) => c < 0x3a ? c + 0xfee0 : c),
          ),
        },
        PackageErrorCode.manifestInvalidField,
      ),
      'null': (
        {'file': 'plugin.js', 'sha256': null},
        PackageErrorCode.packageHashMissing,
      ),
      'a number': (
        {'file': 'plugin.js', 'sha256': 0},
        PackageErrorCode.manifestInvalidField,
      ),
      'a list': (
        {
          'file': 'plugin.js',
          'sha256': [sha],
        },
        PackageErrorCode.manifestInvalidField,
      ),
      'the hash of nothing': (
        {'file': 'plugin.js', 'sha256': sha256Hex(const [])},
        PackageErrorCode.packageHashMismatch,
      ),
    };

    for (final form in _Form.values) {
      group('through a ${form.name}', () {
        for (final MapEntry(key: label, value: (bundle, code))
            in cases.entries) {
          test('$label is refused', () async {
            final source = await publish(form, {
              'manifest.json': manifestBytes(
                bundle: _bundle,
                overrides: {'bundle': bundle},
              ),
              'plugin.js': _bundle,
            });

            final outcome = await attempt(source);

            expect(outcome, _invalid(code));
            await expectClean();
          });
        }

        test('a bundle one byte longer than hashed is refused', () async {
          final source = await publish(form, {
            'manifest.json': manifestBytes(bundle: _bundle),
            'plugin.js': [..._bundle, 0x20],
          });

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.packageHashMismatch));
          await expectClean();
        });
      });
    }
  });

  group('strict manifest reading', () {
    final evilSha = sha256Hex(_swapped);
    final cases = <String, (List<int>, PackageErrorCode)>{
      'a duplicate bundle section': (
        utf8.encode(
          _replaced(
            _manifestText(),
            '"bundle":',
            '"bundle":{"file":"evil.js","sha256":"$evilSha"},"bundle":',
          ),
        ),
        PackageErrorCode.manifestDuplicateKey,
      ),
      'a duplicate bundle file name': (
        utf8.encode(
          _replaced(
            _manifestText(),
            '"file":"plugin.js"',
            '"file":"plugin.js","file":"../evil.js"',
          ),
        ),
        PackageErrorCode.manifestDuplicateKey,
      ),
      'a duplicate hash written with an escape': (
        utf8.encode(
          _replaced(
            _manifestText(),
            '"file":"plugin.js"',
            r'"file":"plugin.js","sha256":"'
                '$evilSha"',
          ),
        ),
        PackageErrorCode.manifestDuplicateKey,
      ),
      'a Latin-1 byte': (
        _spliced('"plugin.js"', [
          ...utf8.encode('"plugin'),
          0xe9,
          ...utf8.encode('.js"'),
        ]),
        PackageErrorCode.manifestInvalidEncoding,
      ),
      'an overlong slash': (
        _spliced('"plugin.js"', [
          ...utf8.encode('"..'),
          0xc0,
          0xaf,
          ...utf8.encode('plugin.js"'),
        ]),
        PackageErrorCode.manifestInvalidEncoding,
      ),
      'an encoded surrogate': (
        _spliced('"plugin.js"', [
          ...utf8.encode('"plugin'),
          0xed,
          0xa0,
          0x80,
          ...utf8.encode('.js"'),
        ]),
        PackageErrorCode.manifestInvalidEncoding,
      ),
      'a truncated sequence at the end': (
        [...utf8.encode(_manifestText()), 0xe2, 0x82],
        PackageErrorCode.manifestInvalidEncoding,
      ),
      'UTF-16': (
        [
          for (final unit in _manifestText().codeUnits) ...[
            unit & 0xff,
            unit >> 8,
          ],
        ],
        PackageErrorCode.manifestMalformed,
      ),
    };

    for (final form in _Form.values) {
      group('through a ${form.name}', () {
        for (final MapEntry(key: label, value: (bytes, code))
            in cases.entries) {
          test('$label is refused before any other request', () async {
            final source = await publish(form, {
              'manifest.json': bytes,
              'plugin.js': _bundle,
              'evil.js': _swapped,
            });

            final outcome = await attempt(source);

            expect(outcome, _invalid(code));
            expect(beyondManifest(), isEmpty);
            await expectClean();
          });
        }

        test('a byte order mark is refused', () async {
          final source = await publish(form, {
            'manifest.json': [
              0xef,
              0xbb,
              0xbf,
              ...utf8.encode(_manifestText()),
            ],
            'plugin.js': _bundle,
          });

          final outcome = await attempt(source);

          expect(outcome, isA<PackageInvalid>());
          expect(
            (outcome as PackageInvalid).error.code.name,
            startsWith('manifest'),
          );
          expect(beyondManifest(), isEmpty);
          await expectClean();
        });

        test('nesting far past the depth limit is refused', () async {
          const depth = 100000;
          final text = _replaced(
            _manifestText(),
            '"bundle":',
            '"deep":${'[' * depth}${']' * depth},"bundle":',
          );
          final source = await publish(form, {
            'manifest.json': utf8.encode(text),
            'plugin.js': _bundle,
          });

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.manifestMalformed));
          expect(beyondManifest(), isEmpty);
          await expectClean();
        });
      });
    }
  });

  group('signatures and the unverified warning', () {
    for (final form in _Form.values) {
      group('through a ${form.name}', () {
        test('an unsigned package is unverified with the warning and the '
            'risk tick', () async {
          final source = await publish(form, await packageFiles(null));

          final outcome = await attempt(source);

          expect(outcome, isA<InstallCancelled>());
          final request = consents.requests.single;
          expect(request.trust, TrustLevel.unverified);
          expect(request.isUnverified, isTrue);
          expect(request.requiresRiskAcknowledgement, isTrue);
          expect(request.signerKeyId, isNull);
          expect(
            ConsentRequest.unverifiedWarning,
            'Unverified plugin — Golpo cannot confirm who made this',
          );
          await expectNoResidue(rig.scratch, rig.db, before);
        });

        test('an unsigned package that names Golpo as its author is still '
            'unverified', () async {
          final files = await packageFiles(null);
          final manifest = jsonDecode(
            utf8.decode(files['manifest.json']!),
          ) as Map<String, Object?>;
          manifest['author'] = {'name': 'Golpo'};
          manifest['name'] = 'Golpo Official';
          files['manifest.json'] = utf8.encode(jsonEncode(manifest));
          final source = await publish(form, files);

          final outcome = await attempt(source);

          expect(outcome, isA<InstallCancelled>());
          expect(consents.requests.single.requiresRiskAcknowledgement, isTrue);
        });

        test('a package signed by an unknown key is unverified with the '
            'warning and the risk tick', () async {
          final source = await publish(form, await packageFiles(rig.other));

          await attempt(source);

          final request = consents.requests.single;
          expect(request.trust, TrustLevel.unverified);
          expect(request.requiresRiskAcknowledgement, isTrue);
          expect(request.signerKeyId, rig.other.keyId);
        });

        test('a first-party signature is the only way past the warning '
            '(control)', () async {
          final source = await publish(
            form,
            await packageFiles(rig.firstParty),
          );

          await attempt(source);

          final request = consents.requests.single;
          expect(request.trust, TrustLevel.firstParty);
          expect(request.requiresRiskAcknowledgement, isFalse);
        });

        test(
          'a stripped first-party signature is refused, never unsigned',
          () async {
            final files = await packageFiles(rig.firstParty)
              ..remove('signature');
            final source = await publish(form, files);

            final outcome = await attempt(source);

            expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
            await expectClean();
          },
        );

        test('a first-party signature over other bytes is refused', () async {
          final other = await packageFiles(rig.firstParty, version: '9.9.9');
          final files = await packageFiles(
            rig.firstParty,
            signature: other['signature'],
          );
          final source = await publish(form, files);

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
          await expectClean();
        });

        test('a signature made by another key under the first-party key id is '
            'refused', () async {
          final manifest = packageManifest(
            bundle: _bundle,
            withIcon: false,
            keyId: rig.firstParty.keyId,
            overrides: {'id': linkPluginId, 'version': '1.2.0'},
          );
          final source = await publish(form, {
            'manifest.json': utf8.encode(jsonEncode(manifest)),
            'plugin.js': _bundle,
            'signature': await rig.other.signatureFileFor(
              manifest,
              keyId: rig.firstParty.keyId,
            ),
          });

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
          await expectClean();
        });

        test('a signature beside a manifest that names no key is refused, '
            'never unsigned', () async {
          final unsigned = await packageFiles(null);
          final manifest = jsonDecode(
            utf8.decode(unsigned['manifest.json']!),
          ) as Map<String, Object?>;
          final source = await publish(form, {
            ...unsigned,
            'signature': await rig.firstParty.signatureFileFor(manifest),
          });

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.packageBadSignature));
          await expectClean();
        });
      });
    }

    group('on the update path', () {
      void expectFullUnverifiedConsent() {
        final request = consents.requests.single;
        expect(request.update, isNotNull);
        expect(request.update!.fullConsent, isTrue);
        expect(request.trust, TrustLevel.unverified);
        expect(request.requiresRiskAcknowledgement, isTrue);
      }

      test('an unsigned manifest-link update asks the full consent with the '
          'risk tick', () async {
        await rig.installFromManifestLink(_link);
        await rig.serveManifestFiles(_link, version: '1.3.0');

        final outcome = await rig.checker.applyUpdate(
          linkPluginId,
          consent: consents.decline,
        );

        expect(outcome, isA<InstallCancelled>());
        expectFullUnverifiedConsent();
        expect((await rig.current()).version, '1.2.0');
      });

      test('an unsigned manifest-release update asks the full consent with '
          'the risk tick', () async {
        await rig.installFromManifestRelease(linkRepositoryAddress);
        await rig.serveManifestRelease(linkRepositoryAddress, '1.3.0');

        final outcome = await rig.checker.applyUpdate(
          linkPluginId,
          consent: consents.decline,
        );

        expect(outcome, isA<InstallCancelled>());
        expectFullUnverifiedConsent();
        expect((await rig.current()).version, '1.2.0');
      });

      test('an unsigned manifest file for an installed id asks the full '
          'consent with the risk tick', () async {
        await rig.installFromManifestLink(_link);
        final files = await packageFiles(null, version: '1.3.0');

        final outcome = await attempt(
          ManifestFileSource.bytes(
            manifest: files['manifest.json']!,
            bundle: files['plugin.js']!,
          ),
        );

        expect(outcome, isA<InstallCancelled>());
        expectFullUnverifiedConsent();
        expect((await rig.current()).version, '1.2.0');
      });

      test('an update of a signed plugin with a signature over other bytes '
          'is refused without consent', () async {
        await rig.installFromManifestLink(_link, signer: rig.publisher);
        final installed = await rig.current();
        final other = await packageFiles(rig.publisher, version: '9.9.9');
        final files = await packageFiles(
          rig.publisher,
          version: '1.3.0',
          signature: other['signature'],
        );
        for (final MapEntry(:key, :value) in files.entries) {
          rig.server.serve('$_linkDir$key', value);
        }

        final outcome = await rig.checker.applyUpdate(
          linkPluginId,
          consent: consents.accept,
        );

        expect(outcome, isNot(isA<Updated>()));
        expect(consents.requests, isEmpty);
        final current = await rig.current();
        expect(current.version, installed.version);
        expect(current.bundleSha256, installed.bundleSha256);
        expect(current.signerKeyId, rig.publisher.keyId);
      });
    });
  });

  group('redirects', () {
    // target -> expected refusal; each is reached from the manifest, the
    // bundle or the signature URL.
    const viaPublic = 'https://cdn.example.net/hop';
    final targets = <String, PackageFetchFailure>{
      'https://10.0.0.1/x': PackageFetchFailure.privateAddress,
      'https://192.168.1.10/x': PackageFetchFailure.privateAddress,
      'https://169.254.169.254/latest/meta-data/':
          PackageFetchFailure.privateAddress,
      'https://[::1]/x': PackageFetchFailure.privateAddress,
      'https://[fd00::1]/x': PackageFetchFailure.privateAddress,
      'https://[::ffff:127.0.0.1]/x': PackageFetchFailure.privateAddress,
      'http://cdn.example.net/x': PackageFetchFailure.insecure,
      'ftp://cdn.example.net/x': PackageFetchFailure.insecure,
      // A public host first, then the forbidden hop.
      '$viaPublic -> http://example.net/x': PackageFetchFailure.insecure,
      '$viaPublic -> https://10.1.2.3/x': PackageFetchFailure.privateAddress,
      // A public name that resolves to loopback (DNS rebinding).
      'https://example.net/rebound': PackageFetchFailure.privateAddress,
    };

    /// Routes [from] to [target] (through [viaPublic] when it names a
    /// chain) and makes `example.net/rebound` resolve to loopback.
    void redirectTo(String from, String target) {
      rig.server.harness.resolver.answer('example.net', [
        InternetAddress.loopbackIPv4,
      ]);
      final parts = target.split(' -> ');
      if (parts.length == 2) {
        rig.server
          ..redirect(from, parts[0])
          ..redirect(parts[0], parts[1]);
      } else {
        rig.server.redirect(from, target);
      }
    }

    void expectNoPrivateConnection() => expect(
      rig.server.harness.connector.connected.toSet(),
      everyElement(publicAddress),
    );

    for (final form in [_Form.link, _Form.release]) {
      group('through a ${form.name}', () {
        for (final MapEntry(key: target, value: failure) in targets.entries) {
          test('a manifest redirected to $target is refused', () async {
            final source = await publish(form, await packageFiles(null));
            redirectTo('${_dirOf(form)}manifest.json', target);

            final outcome = await attempt(source);

            expect(outcome, _refused(failure));
            expect(
              beyondManifest(),
              everyElement(startsWith('cdn.example.net')),
            );
            expectNoPrivateConnection();
            await expectClean();
          });

          test('a bundle redirected to $target is refused', () async {
            final source = await publish(form, await packageFiles(null));
            redirectTo('${_dirOf(form)}plugin.js', target);

            final outcome = await attempt(source);

            expect(outcome, _refused(failure));
            expectNoPrivateConnection();
            await expectClean();
          });

          test('a signature redirected to $target is refused', () async {
            final source = await publish(
              form,
              await packageFiles(rig.publisher),
            );
            redirectTo('${_dirOf(form)}signature', target);

            final outcome = await attempt(source);

            expect(
              outcome,
              _invalid(PackageErrorCode.packageSignatureUnavailable),
            );
            expectNoPrivateConnection();
            await expectClean();
          });
        }

        test('a redirect target with user info is refused', () async {
          final source = await publish(form, await packageFiles(null));
          redirectTo(
            '${_dirOf(form)}plugin.js',
            'https://user:pw@cdn.example.net/plugin.js',
          );
          rig.server.serve('https://cdn.example.net/plugin.js', _bundle);

          final outcome = await attempt(source);

          expect(outcome, isA<InstallRefused>());
          await expectClean();
        });
      });
    }
  });

  group('size limits', () {
    /// A body of [total] bytes in [chunk]-byte writes, each flushed (a slow
    /// drip; no clock is involved), stopping when the client goes away.
    void serveDrip(String url, {required int total, int chunk = 8 * 1024}) =>
        rig.server.harness.on(url, (r) async {
          final piece = List<int>.filled(chunk, 0x20);
          try {
            for (var sent = 0; sent < total; sent += chunk) {
              r.response.add(piece);
              await r.response.flush();
            }
            await r.response.close();
          } on Object {
            // The client stopped reading.
          }
        });

    /// An endless stream of [chunk]-byte pieces, counting what was
    /// produced.
    Stream<List<int>> drip(List<int> produced, {int chunk = 1024}) async* {
      while (true) {
        produced.add(chunk);
        yield Uint8List(chunk)..fillRange(0, chunk, 0x20);
      }
    }

    for (final form in _Form.values) {
      group('through a ${form.name}', () {
        test('a manifest one byte over its limit is refused', () async {
          final source = await publish(form, {
            'manifest.json': List<int>.filled(maxManifestBytes + 1, 0x20),
            'plugin.js': _bundle,
          });

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
          expect(beyondManifest(), isEmpty);
          await expectClean();
        });

        test('a bundle past the package budget is refused', () async {
          final source = await publish(form, {
            'manifest.json': manifestBytes(bundle: _bundle),
            'plugin.js': List<int>.filled(maxPackageBytes, 0x20),
          });

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
          await expectClean();
        });
      });
    }

    for (final form in [_Form.link, _Form.release]) {
      group('through a ${form.name}', () {
        test('an endless manifest stops at its limit', () async {
          final source = await publish(form, await packageFiles(null));
          rig.server.serveEndless('${_dirOf(form)}manifest.json');

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
          expect(beyondManifest(), isEmpty);
          await expectClean();
        });

        test('a slow-drip bundle stops at the budget', () async {
          final source = await publish(form, await packageFiles(null));
          serveDrip('${_dirOf(form)}plugin.js', total: maxPackageBytes * 2);

          final outcome = await attempt(source);

          expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
          await expectClean();
        });

        test('an oversized signature is refused', () async {
          final source = await publish(form, await packageFiles(rig.publisher));
          rig.server.serveOversized(
            '${_dirOf(form)}signature',
            maxSignatureBytes + 1,
          );

          final outcome = await attempt(source);

          expect(
            outcome,
            _invalid(PackageErrorCode.packageSignatureUnavailable),
          );
          await expectClean();
        });
      });
    }

    test(
      'through a file: an endless manifest stream stops at its limit',
      () async {
        final produced = <int>[];

        final outcome = await attempt(
          ManifestFileSource(
            manifest: drip(produced),
            bundle: Stream.value(_bundle),
          ),
        );

        expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
        expect(
          produced.fold<int>(0, (a, b) => a + b),
          lessThanOrEqualTo(maxManifestBytes + 2 * 1024),
        );
        await expectClean();
      },
    );

    test(
      'through a file: a slow-drip bundle stream stops at the budget',
      () async {
        final produced = <int>[];

        final outcome = await attempt(
          ManifestFileSource(
            manifest: Stream.value(manifestBytes(bundle: _bundle)),
            bundle: drip(produced),
          ),
        );

        expect(outcome, _invalid(PackageErrorCode.packageTooLarge));
        expect(
          produced.fold<int>(0, (a, b) => a + b),
          lessThanOrEqualTo(maxPackageBytes + 2 * 1024),
        );
        await expectClean();
      },
    );

    test('through a file: an oversized signature stream is refused', () async {
      final files = await packageFiles(rig.publisher);

      final outcome = await attempt(
        ManifestFileSource.bytes(
          manifest: files['manifest.json']!,
          bundle: files['plugin.js']!,
          signature: List<int>.filled(maxSignatureBytes + 1, 0x20),
        ),
      );

      expect(outcome, _invalid(PackageErrorCode.packageSignatureUnavailable));
      await expectClean();
    });
  });
}
