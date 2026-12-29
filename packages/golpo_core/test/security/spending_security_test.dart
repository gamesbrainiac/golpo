// The security regression tests of spending (task 4.4 of
// add-search-and-downloads; search-to-listen spec, "No spend path skips the
// confirmation"). `dart test --tags security` runs these and the two
// scenarios of `features/search-to-listen/journey.feature` tagged @security.
//
// Every path that can reach a plugin's `acquire`, or passes near it:
//
// | path | why it cannot spend by itself | walked in |
// | --- | --- | --- |
// | book page, "Use N credits" | the one spend: sheet, confirm(), acquire() | here |
// | a tap on a search row | only opens the book page | here |
// | "Try again" | opens the sheet again | here |
// | pending checks, "Check again" | `getDownload` only | here |
// | a restart, before or after the call | the approval is lost; the record stops a second spend | here |
// | sign-in | details and account are read again | here |
// | "Download", its retries, preparing | `getDownload` only | here |
// | download queue, link refresh, relaunch, a transfer the background engine finished | `getDownload` only | plugin host |
// | plugin update | the update itself calls nothing; a queued spend reaches neither version | plugin host |
//
// "plugin host" is
// `packages/golpo_plugin_host/test/security/spend_and_isolation_test.dart`.
//
// A confirmation binds the book, the plugin, the price, the time, and the
// plugin's generation: its version and its account. That the generation rises
// when it must, and is compared as the call is handed over, is walked with
// the real sandbox in
// `packages/golpo_plugin_host/test/gateway/spend_generation_test.dart`.
@Tags(['security'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/spend_path_scan.dart';
import '../support/spend_path_world.dart';

void main() {
  final root = findRepoRoot();

  group('structure: one chain from the sheet to the plugin', () {
    late final sources = shippedSources(root);

    test('nobody else takes a step of it', () {
      expect(sources, hasLength(greaterThan(100)));
      expect(spendPathViolations(sources), isEmpty);
    });

    // The guard is worth what it catches: each of these is a way someone
    // could add a spend without the sheet.
    const shortcuts = {
      'a second screen confirms by itself':
          'final a = await controller.confirm(); await controller.acquire(a!);',
      'a tear-off of confirm': 'final yes = controller.confirm;',
      'the queue calls the port':
          'await ports.acquire.acquire(title, 1, approval);',
      'a tear-off of acquire': 'final buy = controller.acquire;',
      'a call over several lines':
          'await gateway\n    .acquire(id, book, m, confirmation);',
      'the scheduler is called directly':
          "scheduler.call(id, 'acquire', args: [book]);",
      'a tear-off of the scheduler': 'final run = host.scheduler.call;',
      'the entry point is hidden in a variable':
          'host.scheduler.call(id, entryPoints[3], args: [book]);',
      'the name comes from the capability list':
          'final names = PluginCapability.account.entryPoints;',
      'another port': 'final class Quick implements AcquirePort {}',
      'a port that extends the real one':
          'class Quick extends Object implements Port, AcquirePort {}',
      'a second issuer': 'final issuer = SpendConfirmationIssuer();',
      'the old mint': 'issuer.issueAfterUserConfirmed(offer);',
      'an approval redeemed elsewhere':
          'c.redeemApproval(a, pluginId: p, sourceId: s, credits: 1);',
    };
    for (final MapEntry(key: name, value: code) in shortcuts.entries) {
      test('catches: $name', () {
        const path = 'app/lib/features/downloads/shortcut.dart';
        expect(spendPathViolations({path: code}), contains(startsWith(path)));
      });
    }

    test('catches a second call inside an allowed file', () {
      const path = 'app/lib/features/book_detail/plugin_book_spend.dart';
      final twice = '${sources[path]}\nvoid x(c, a) => c.acquire(a);';
      expect(spendPathViolations({...sources, path: twice}), [
        '$path calls acquire 2 time(s), 1 allowed',
      ]);
    });

    test('catches a step that moved away unnoticed', () {
      const path =
          'packages/golpo_plugin_host/lib/src/gateway/plugin_gateway.dart';
      expect(spendPathViolations({...sources}..remove(path)), isNotEmpty);
    });
  });

  group('structure: the version and account travel with the spend', () {
    late final sources = shippedSources(root);
    const lib = 'packages/golpo_core/lib/acquisition';
    const host = 'packages/golpo_plugin_host/lib/src';

    test('every step carries it and the last one compares it', () {
      expect(unboundSpends(sources), isEmpty);
    });

    for (final (what, path, from, to) in [
      (
        'an approval made without it',
        '$lib/acquisition_controller.dart',
        '      pluginGeneration: _flowGeneration!,\n',
        '',
      ),
      (
        'an approval that no longer requires it',
        '$lib/acquisition_controller.dart',
        '    required this.pluginGeneration,\n',
        '    this.other = 0,\n',
      ),
      (
        'a confirmation minted without it',
        '$host/gateway/spend_confirmation.dart',
        '      pluginGeneration: approval.pluginGeneration,\n',
        '',
      ),
      (
        'a gateway that keeps it to itself',
        '$host/gateway/plugin_gateway.dart',
        'generation: confirmation.pluginGeneration,',
        '',
      ),
      (
        'an await between the comparison and the call',
        '$host/runtime/plugin_scheduler.dart',
        '      final future = rt.call(',
        '      await null;\n      final future = rt.call(',
      ),
    ]) {
      test('catches: $what', () {
        final code = sources[path]!;
        expect(code, contains(from));
        expect(
          unboundSpends({...sources, path: code.replaceFirst(from, to)}),
          hasLength(1),
        );
      });
    }
  });

  group('behaviour: every path needs its own confirmation', () {
    for (final (:name, :confirmed, :walk) in spendPaths) {
      test('$name: $confirmed confirmed spend(s)', () async {
        final w = SpendWorld();
        await walk(w);
        w.checkConfirmed(spent: confirmed);
      });
    }
  });

  group('a confirmation is for one book, plugin and price, once', () {
    test('used again after the spend: nothing is sent', () async {
      final w = SpendWorld()..answer = (_) => const AcquireRejected('x');
      await w.tapUseCredits();
      final approval = (await w.controller.confirm())!;
      await w.controller.acquire(approval);
      await w.controller.acquire(approval);
      // Also while another confirmation waits for its spend.
      await w.controller.load();
      await w.controller.retry();
      await w.controller.confirm();
      await w.controller.acquire(approval);
      w.checkConfirmed(spent: 1);
    });

    for (final (what, other) in [
      (
        'another book',
        const PluginTitle(
          pluginId: 'test.store.a',
          pluginName: 'Mock Store',
          sourceId: 'carmilla',
        ),
      ),
      (
        'another plugin',
        const PluginTitle(
          pluginId: 'test.store.b',
          pluginName: 'Mock Store',
          sourceId: 'dracula',
        ),
      ),
    ]) {
      test('$what: nothing is sent, even when its own sheet was '
          'confirmed', () async {
        final w = SpendWorld();
        await w.tapUseCredits();
        final approval = (await w.controller.confirm())!;
        final page = w.open(other);
        await page.load();
        await page.tapPrimaryAction();
        expect(await page.confirm(), isNotNull);
        await page.acquire(approval);
        await pumpEventQueue();
        w.checkConfirmed(spent: 0);
      });
    }

    test('after a restart: nothing is sent', () async {
      final w = SpendWorld()..entitled = const EntitlementDenied();
      await w.tapUseCredits();
      final approval = (await w.controller.confirm())!;
      await w.restart();
      expect(
        w.controller.redeemApproval(
          approval,
          pluginId: spendTitle.pluginId,
          sourceId: spendTitle.sourceId,
          credits: 1,
        ),
        isA<ApprovalRefused>(),
      );
      w.checkConfirmed(spent: 0);
    });

    test('the price rose while the sheet was open: the sheet asks again '
        'with the new price', () async {
      final w = SpendWorld();
      await w.tapUseCredits();
      w
        ..details = const AcquisitionDetails(
          title: 'Dracula',
          methods: ['credit'],
          credits: 5,
        )
        ..clock.advance(detailsFreshness);
      expect(await w.controller.confirm(), isNull);
      w.checkConfirmed(spent: 0);
      final state = w.controller.state as AcquisitionConfirming;
      expect(state.sheet.credits, 5);
      expect(state.sheet.notice, 'Cost changed');
      await w.confirmAndSpend();
      w.checkConfirmed(spent: 1);
      expect(w.spends.single.call.credits, 5);
    });

    for (final cause in PluginGenerationCause.values) {
      test('${cause.wireName} after Confirm: nothing is sent, and the next '
          'spend has its own confirmation', () async {
        final w = SpendWorld();
        await w.tapUseCredits();
        final approval = (await w.controller.confirm())!;
        w.generations.raise(spendTitle.pluginId, cause);
        await w.controller.acquire(approval);
        await pumpEventQueue();
        w.checkConfirmed(spent: 0);
        await w.tapUseCredits();
        await w.confirmAndSpend();
        w.checkConfirmed(spent: 1);
      });
    }

    test('a minute after Confirm: nothing is sent', () async {
      final w = SpendWorld();
      await w.tapUseCredits();
      final approval = (await w.controller.confirm())!;
      w.clock.advance(spendApprovalLifetime);
      await w.controller.acquire(approval);
      w.checkConfirmed(spent: 0);
    });
  });

  test('the @security scenarios are exactly those of the spec', () {
    // In the change until it is archived, then in openspec/specs.
    final requirement = Directory('${root.path}/openspec')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('/search-to-listen/spec.md'))
        .expand((f) => f.readAsStringSync().split('### Requirement: '))
        .firstWhere(
          (r) => r.startsWith('No spend path skips the confirmation'),
        );
    final inSpec = [
      for (final m in RegExp(
        r'^#### Scenario: (.+)$',
        multiLine: true,
      ).allMatches(requirement))
        m[1]!.trim(),
    ];
    final tagged = [
      // The tag in every other capability is checked by
      // companion_security_index_test.dart.
      for (final file in discoverFeatureFiles(root))
        if (file.path.contains('/features/search-to-listen/'))
          for (final s in parseFeature(
            file.readAsStringSync(),
            file: file.path,
          ).scenarios)
            if (s.tags.contains(securityTag)) s,
    ];
    expect(inSpec, hasLength(2));
    expect([for (final s in tagged) s.name], inSpec);
    for (final s in tagged) {
      expect(isDomainScenario(s), isTrue, reason: s.name);
      expect(shouldSkip(s.tags), isNull, reason: s.name);
    }
  });
}
