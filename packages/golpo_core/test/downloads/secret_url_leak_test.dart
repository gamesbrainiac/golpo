/// No Dart output of a download shows its link's query (add-librivox-debrid
/// task 2.7, design D10; downloads delta "Token absent everywhere").
///
/// `SecretUrlLeakWorld` drives the real manager, the real range engine
/// (against `tools/fake-range-server/` standing in for TorBox's CDN) and a
/// database file through success, a 403, a refused redirect and a failure,
/// with links that carry two sentinels as `token=` and `key=`. Once with the
/// file marked as carrying a registered secret, once unmarked: the second
/// half proves the engine and the manager never print a URL's query at all,
/// whatever the redaction registry knows. Then a backup is made, and every
/// text, row and file byte (inside compressed backup entries too) is searched
/// for each sentinel as typed, percent- and form-encoded, in base64 and
/// base64url at three alignments and in hex.
///
/// Controls: the scan finds the sentinels in the requests the manager built
/// and in what reached the server (where the token must go), in a line made
/// to print the link, and in a backup of a settings row holding the link.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/secret_url_leak_world.dart';

void main() {
  for (final registered in [true, false]) {
    final half = registered ? 'registered' : 'not registered';

    test('$half: success, 403, refused redirect and failure leave the token '
        'in no engine output, row, file or backup', () async {
      final world = await SecretUrlLeakWorld.start();
      await world.runFlows(registered: registered);

      // The flows did what they say.
      expect(
        (await world.outcomeOf(LeakFlow.success, registered: registered)).$1,
        DownloadEntryState.finished,
      );
      expect(
        await world.outcomeOf(LeakFlow.refusedRedirect, registered: registered),
        (DownloadEntryState.needsAttention, 'unsafe-link', 'unsafe-link'),
      );
      final forbidden = await world.outcomeOf(
        LeakFlow.forbidden,
        registered: registered,
      );
      expect(forbidden.$1, DownloadEntryState.needsAttention);
      final failure = await world.outcomeOf(
        LeakFlow.failure,
        registered: registered,
      );
      expect(failure.$1, DownloadEntryState.needsAttention);
      expect(failure.$3, 'server-error');
      final requests = await world.server.requests();
      expect(
        [for (final r in requests) r['url']! as String],
        everyElement(isNot(contains('/files/x.bin'))),
        reason: 'no request reached the refused redirect target',
      );
      // The marked file's allowlist was narrowed; the unmarked one's not.
      expect(
        world.started.first.allowlist.patterns,
        registered ? ['*.weur.tb-cdn.st'] : leakPluginNetwork,
      );

      // Controls: the token went where it must, and the scan sees it there.
      for (final r in world.started) {
        expect(
          SecretUrlLeakWorld.find('${r.url}'),
          containsAll(['$leakSentinel/raw', '$leakSentinelB/form']),
        );
      }
      expect(
        SecretUrlLeakWorld.find(requests.map((r) => r['url']).join('\n')),
        isNotEmpty,
      );

      expect(world.texts.length, greaterThan(12));
      for (final text in world.texts) {
        expect(SecretUrlLeakWorld.find(text), isEmpty, reason: text);
        expect(text, isNot(contains('/files/')), reason: text);
      }
      for (final row in await world.rows()) {
        expect(SecretUrlLeakWorld.find(row), isEmpty, reason: row);
        expect(row, isNot(contains(leakCdnHost)), reason: row);
      }
      final backup = await world.exportBackup();
      expect(backup.lengthSync(), greaterThan(0));
      expect(await world.scanFiles(), isEmpty);
    });
  }

  test('control: a line printing the link and a backup of a row holding it '
      'are caught, in every form', () async {
    final world = await SecretUrlLeakWorld.start();
    final link = SecretUrlLeakWorld.link(LeakFlow.success, registered: false);
    expect(
      SecretUrlLeakWorld.find('GET $link'),
      containsAll(['$leakSentinel/raw', '$leakSentinelB/form']),
    );
    for (final s in leakSentinels) {
      expect(
        SecretUrlLeakWorld.find('x ${Uri.encodeComponent(s)} y'),
        contains('$s/percent'),
      );
    }
    await DriftSettingsStore(world.db).setString('debug.lastLink', '$link');
    await world.exportBackup();
    final hits = await world.scanFiles();
    expect(hits.where((h) => h.contains('.zip!')), isNotEmpty, reason: '$hits');
    expect(hits.where((h) => h.contains('golpo.db')), isNotEmpty);
  });
}
