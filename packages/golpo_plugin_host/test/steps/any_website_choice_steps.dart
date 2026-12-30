/// Steps of the user's choice to let one plugin contact any website
/// (`features/plugin-host-api/any-website-by-choice.feature` and
/// `features/plugin-management/any-website-choice-ends.feature`; design D12
/// of allow-any-host): a real [PluginHost] whose plugins fetch through it. The
/// outcomes are kept where the secure fetch steps look for them.
library;

import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/any_website_rig.dart';

const _first = 'org.example.first';
const _second = 'org.example.second';

AnyWebsiteRig _rig(ScenarioContext ctx) =>
    ctx['any-website.rig']! as AnyWebsiteRig;

Future<void> _installed(ScenarioContext ctx, List<String> ids) async {
  final rig = ctx['any-website.rig'] = await AnyWebsiteRig.start();
  for (final id in ids) {
    expect(await rig.install(id, by: rig.author), isA<Installed>());
  }
}

Future<void> _fetch(ScenarioContext ctx, String id, String url) async {
  final outcomes = (ctx['fetch.outcomes'] ??= <Object?>[]) as List<Object?>;
  outcomes.add(await _rig(ctx).fetch(id, url));
}

/// Registers the steps.
void registerAnyWebsiteChoiceSteps(StepRegistry registry) {
  registry
    ..define('two plugins that list only {string}', (ctx, args) async {
      expect(args.single, listedHost);
      await _installed(ctx, [_first, _second]);
    })
    ..define(
      'the user allowed the first one any website',
      (ctx, args) => _rig(ctx).allow(_first),
    )
    ..define(
      'a plugin that lists only {string} and that the user allowed any website',
      (ctx, args) async {
        expect(args.single, listedHost);
        await _installed(ctx, [_first]);
        await _rig(ctx).allow(_first);
      },
    )
    ..define('each of them fetches {string}', (ctx, args) async {
      final url = args.single! as String;
      _rig(ctx).https.ok(url, 'file');
      await _fetch(ctx, _first, url);
      await _fetch(ctx, _second, url);
    })
    ..define(
      'the request of the first is made and that of the second is refused',
      (ctx, args) {
        final [first, second] = ctx['fetch.outcomes']! as List<Object?>;
        expect((first! as Map<String, Object?>)['body'], 'file');
        expect(second, isA<HostCallError>());
        expect((second! as HostCallError).reason, 'domain-not-allowed');
        expect(_rig(ctx).https.requests, hasLength(1));
      },
    )
    ..define(
      'it fetches a private address, an IP literal and a plain HTTP address',
      (ctx, args) async {
        _rig(ctx).https.resolver
            .answer(unlistedHost, [InternetAddress('192.168.1.10')]);
        await _fetch(ctx, _first, 'https://$unlistedHost/file');
        await _fetch(ctx, _first, 'https://93.184.215.14/file');
        await _fetch(ctx, _first, 'http://$listedHost/file');
      },
    )
    ..define('each of these requests is refused', (ctx, args) {
      expect(
        [
          for (final o in ctx['fetch.outcomes']! as List<Object?>)
            (o! as HostCallError).reason,
        ],
        ['address-not-allowed', 'domain-not-allowed', 'insecure-scheme'],
      );
      expect(_rig(ctx).https.requests, isEmpty);
    })
    ..define(
      'the user turns "Allow any website" off and the plugin fetches {string}',
      (ctx, args) async {
        final url = args.single! as String;
        final rig = _rig(ctx);
        rig.https.ok(url, 'file');
        // It worked until now, on the services the plugin already uses.
        expect(await rig.fetch(_first, url), isA<Map<String, Object?>>());
        await rig.allow(_first, allowed: false);
        await _fetch(ctx, _first, url);
        expect(rig.https.requests, hasLength(1));
      },
    )
    ..define('it is updated to a version with another signing key', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      expect(await rig.allowed(_first), [listedHost, '*']);
      expect(
        await rig.install(
          _first,
          by: rig.otherAuthor,
          version: '1.1.0',
          rotatedFrom: rig.author,
        ),
        isA<Updated>(),
      );
    })
    ..define(
      'an unsigned plugin that lists only {string} and that the user allowed '
      'any website',
      (ctx, args) async {
        expect(args.single, listedHost);
        final rig = ctx['any-website.rig'] = await AnyWebsiteRig.start();
        expect(await rig.install(_first, by: null), isA<Installed>());
        await rig.allow(_first);
        expect(await rig.allowed(_first), [listedHost, '*']);
      },
    )
    ..define('it is updated to a new version', (ctx, args) async {
      expect(
        await _rig(ctx).install(_first, by: null, version: '1.1.0'),
        isA<Updated>(),
      );
    })
    ..define('the update screen was told that the choice ends', (ctx, args) {
      expect(
        _rig(ctx).lastRequest!.update!.anyWebsite,
        AnyWebsiteAfterUpdate.ends,
      );
    })
    ..define('the plugin may contact only the websites it lists', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      expect(await rig.allowed(_first), [listedHost]);
      final refused = await rig.fetch(_first, 'https://$unlistedHost/file');
      expect((refused! as HostCallError).reason, 'domain-not-allowed');
    });
}
