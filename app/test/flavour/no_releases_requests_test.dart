// The store edition never contacts the open channel (add-open-distribution
// task 1.16; build-flavours spec, "No requests from the store build").
//
// Runs the widget BDD journeys listed in `journeys` below with every outbound
// request of the app recorded at the seams in support/outbound_requests.dart,
// then asserts that none went to the releases repository, its API host, its
// raw and Pages addresses, or a release-asset host.
//
// The real assertion needs the store defines, because it is the store build
// that must never contact the channel (the open build's update check will
// legitimately do so). It runs with:
//   flutter test test/flavour/no_releases_requests_test.dart \
//     --dart-define=GOLPO_FLAVOUR=store
// `make test` (tools/test.sh) runs it that way. Without the store defines
// the journeys are skipped; the controls (the recorder can see and reject a
// request to the forbidden hosts at each seam) run in every flavour.
//
// The recorded requests of the journey run are written to
// `build/outbound-requests-store.json` for the @build-flavours tooling step.
@Timeout(Duration(minutes: 10))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart' show Flavour, golpoFlavour;
import 'package:golpo_core/golpo_core.dart' show DomainAllowlist;
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show
        SecureHttpException,
        SecureHttpFailure,
        SecureHttpRequest,
        SecureHttpClient;

import '../bdd/features/app-shell/about_test.dart' as j0;
import '../bdd/features/app-shell/accessibility_test.dart' as j1;
import '../bdd/features/app-shell/empty-states_test.dart' as j2;
import '../bdd/features/app-shell/landscape-navigation_test.dart' as j3;
import '../bdd/features/app-shell/launch_test.dart' as j4;
import '../bdd/features/app-shell/navigation_test.dart' as j5;
import '../bdd/features/app-shell/orientation_test.dart' as j6;
import '../bdd/features/app-shell/theme_test.dart' as j7;
import '../bdd/features/audio-output/ios-route-selection_test.dart' as j8;
import '../bdd/features/audio-output/landscape-picker-layout_test.dart' as j9;
import '../bdd/features/audio-output/nearby-devices-permission_test.dart'
    as j10;
import '../bdd/features/audio-output/output-indicator_test.dart' as j11;
import '../bdd/features/audio-output/permissions-on-first-use_test.dart' as j12;
import '../bdd/features/audio-output/picker-accessibility_test.dart' as j13;
import '../bdd/features/audio-output/play-on-picker_test.dart' as j14;
import '../bdd/features/book-acquisition/account-and-credit-balance-display-screen_test.dart'
    as j15;
import '../bdd/features/book-acquisition/acquisition-audit-record-screen_test.dart'
    as j16;
import '../bdd/features/book-acquisition/acquisition-history-clear_test.dart'
    as j17;
import '../bdd/features/book-acquisition/book-detail-content_test.dart' as j18;
import '../bdd/features/book-acquisition/confirmation-cannot-be-skipped-screen_test.dart'
    as j19;
import '../bdd/features/book-acquisition/detail-screen-accessibility-and-layout_test.dart'
    as j20;
import '../bdd/features/book-acquisition/details-loading-and-failure-screen_test.dart'
    as j21;
import '../bdd/features/book-acquisition/host-owned-confirmation-before-spending-screen_test.dart'
    as j22;
import '../bdd/features/book-acquisition/no-money-purchase-actions-screen_test.dart'
    as j23;
import '../bdd/features/book-acquisition/sample-playback_test.dart' as j24;
import '../bdd/features/book-acquisition/sign-in-hand-off-screen_test.dart'
    as j25;
import '../bdd/features/bookmarks/bookmark-list_test.dart' as j26;
import '../bdd/features/bookmarks/edit-and-delete_test.dart' as j27;
import '../bdd/features/bookmarks/export_test.dart' as j28;
import '../bdd/features/bookmarks/settings_test.dart' as j29;
import '../bdd/features/build-flavours/about-states-the-flavour_test.dart'
    as j30;
import '../bdd/features/chapter-matching/accessibility-of-the-estimate-screen_test.dart'
    as j32;
import '../bdd/features/chapter-matching/audiobooks-without-chapter-metadata-screen_test.dart'
    as j33;
import '../bdd/features/chapter-matching/auto-scroll-while-following-screen_test.dart'
    as j34;
import '../bdd/features/chapter-matching/chapters-are-matched-screen_test.dart'
    as j35;
import '../bdd/features/chapter-matching/correction-points-are-durable-and-clearable-screen_test.dart'
    as j36;
import '../bdd/features/chapter-matching/correction-points-im-hearing-this-screen_test.dart'
    as j37;
import '../bdd/features/chapter-matching/estimate-boundaries-and-fallbacks-screen_test.dart'
    as j38;
import '../bdd/features/chapter-matching/estimated-place-and-follow-indicator-screen_test.dart'
    as j44;
import '../bdd/features/chapter-matching/leaving-follow-mode-screen_test.dart'
    as j39;
import '../bdd/features/chapter-matching/listen-from-about-here-screen_test.dart'
    as j40;
import '../bdd/features/chapter-matching/listen-from-this-chapter-screen_test.dart'
    as j41;
import '../bdd/features/chapter-matching/manual-correction-screen_test.dart'
    as j42;
import '../bdd/features/chapter-matching/manual-scroll-turns-following-off-screen_test.dart'
    as j43;
import '../bdd/features/chapter-matching/match-summary-and-confidence-screen_test.dart'
    as j45;
import '../bdd/features/chapter-matching/text-tab-follows-the-audio-chapter-screen_test.dart'
    as j46;
import '../bdd/features/chapter-matching/turning-follow-back-on-screen_test.dart'
    as j47;
import '../bdd/features/chapter-matching/unmatched-chapters-screen_test.dart'
    as j48;
import '../bdd/features/companion-texts/accessibility-of-linking-flows_test.dart'
    as j49;
import '../bdd/features/companion-texts/choosing-a-file-from-the-device_test.dart'
    as j50;
import '../bdd/features/companion-texts/companion-text-card-on-the-book-detail-screen_test.dart'
    as j51;
import '../bdd/features/companion-texts/link-a-text-screen_test.dart' as j52;
import '../bdd/features/companion-texts/offline-behaviour_test.dart' as j53;
import '../bdd/features/companion-texts/one-companion-text-per-audiobook-screen_test.dart'
    as j54;
import '../bdd/features/companion-texts/read-opens-the-text-tab_test.dart'
    as j55;
import '../bdd/features/companion-texts/replacing-a-link-screen_test.dart'
    as j56;
import '../bdd/features/companion-texts/texts-in-unified-search-screen_test.dart'
    as j57;
import '../bdd/features/companion-texts/unlinked-texts-on-this-device-screen_test.dart'
    as j58;
import '../bdd/features/companion-texts/unlinking-keeps-or-deletes-the-file-screen_test.dart'
    as j59;
import '../bdd/features/downloads/android-download-progress-notification_test.dart'
    as j60;
import '../bdd/features/downloads/background-transfer-and-notifications-screen_test.dart'
    as j61;
import '../bdd/features/downloads/download-finished-and-needs-attention-notifications_test.dart'
    as j62;
import '../bdd/features/downloads/download-kinds-and-hand-off-screen_test.dart'
    as j63;
import '../bdd/features/downloads/download-notification-settings_test.dart'
    as j64;
import '../bdd/features/downloads/downloads-accessibility-and-layout_test.dart'
    as j65;
import '../bdd/features/downloads/downloads-tab-content_test.dart' as j66;
import '../bdd/features/downloads/dynamic-island-presentations_test.dart'
    as j67;
import '../bdd/features/downloads/ios-download-live-activity_test.dart' as j68;
import '../bdd/features/downloads/needs-attention-fixes_test.dart' as j69;
import '../bdd/features/downloads/pause-resume-cancel-and-retry-screen_test.dart'
    as j70;
import '../bdd/features/downloads/play-while-downloading-screen_test.dart'
    as j71;
import '../bdd/features/downloads/plugin-settings-fix_test.dart' as j72;
import '../bdd/features/downloads/preparing_test.dart' as j73;
import '../bdd/features/downloads/storage-checks-screen_test.dart' as j74;
import '../bdd/features/downloads/storage-summary-and-deleting-downloads_test.dart'
    as j75;
import '../bdd/features/library-import/add-books-choice_test.dart' as j76;
import '../bdd/features/library-import/import-progress_test.dart' as j77;
import '../bdd/features/library-import/import-summary-accessibility_test.dart'
    as j78;
import '../bdd/features/library-import/import-with-file-picker_test.dart'
    as j79;
import '../bdd/features/library-import/large-files-ui-responsive_test.dart'
    as j80;
import '../bdd/features/library-import/offline-imports_test.dart' as j81;
import '../bdd/features/library-import/share-sheet-and-open-in_test.dart'
    as j82;
import '../bdd/features/library-import/watched-folder-settings_test.dart'
    as j83;
import '../bdd/features/library-organization/continue-listening_test.dart'
    as j84;
import '../bdd/features/library-organization/delete-confirmation_test.dart'
    as j85;
import '../bdd/features/library-organization/edit-validation_test.dart' as j86;
import '../bdd/features/library-organization/empty-state_test.dart' as j87;
import '../bdd/features/library-organization/filter_test.dart' as j88;
import '../bdd/features/library-organization/folder-navigation_test.dart'
    as j89;
import '../bdd/features/library-organization/landscape_test.dart' as j90;
import '../bdd/features/library-organization/library-list_test.dart' as j91;
import '../bdd/features/library-organization/move-and-reorder-accessibility_test.dart'
    as j92;
import '../bdd/features/library-organization/multi-select_test.dart' as j93;
import '../bdd/features/library-organization/open-book_test.dart' as j94;
import '../bdd/features/library-organization/reset-progress_test.dart' as j95;
import '../bdd/features/library-organization/search-results_test.dart' as j96;
import '../bdd/features/library-organization/sort-accessibility_test.dart'
    as j97;
import '../bdd/features/library-persistence/backup-controls_test.dart' as j98;
import '../bdd/features/library-persistence/missing-files-ui_test.dart' as j99;
import '../bdd/features/library-persistence/platform-backup-exclusion_test.dart'
    as j100;
import '../bdd/features/library-persistence/schema-migrations-ui_test.dart'
    as j101;
// The open edition's update scenarios (in-app-update-check, updates-are-never-silent...) are not run here: they
// check the open build's updater, which the store build does not have (its absence is update_checker_store_build_test).
// The refresh note of the open iOS About (refresh-constraint-is-stated-and-supported-app) is open-only too; the store
// About's lack of it is checked in test/features/about/ios_open_about_test.dart.
import '../bdd/features/open-distribution-android/cast-unavailable_test.dart'
    as j102;
import '../bdd/features/open-distribution-ios/entitlements-that-sideloading-cannot-grant-degrade-gracefully-app_test.dart'
    as j105;
import '../bdd/features/open-distribution-ios/live-activity-extension-may-be-removed-app_test.dart'
    as j106;
import '../bdd/features/playback-background/output-route-display_test.dart'
    as j108;
import '../bdd/features/playback-background/restore-on-open_test.dart' as j109;
import '../bdd/features/playback-background/system-media-controls-tap_test.dart'
    as j110;
import '../bdd/features/player-ui/accessibility-labels_test.dart' as j111;
import '../bdd/features/player-ui/accessible-scrubber_test.dart' as j112;
import '../bdd/features/player-ui/chapter-list_test.dart' as j113;
import '../bdd/features/player-ui/dismissal-and-state_test.dart' as j114;
import '../bdd/features/player-ui/full-screen-player_test.dart' as j115;
import '../bdd/features/player-ui/landscape-layout_test.dart' as j116;
import '../bdd/features/player-ui/mini-player_test.dart' as j117;
import '../bdd/features/player-ui/open-from-library_test.dart' as j118;
import '../bdd/features/player-ui/playback-settings_test.dart' as j119;
import '../bdd/features/player-ui/queue-management_test.dart' as j120;
import '../bdd/features/player-ui/scrubber_test.dart' as j121;
import '../bdd/features/player-ui/sheets-in-landscape_test.dart' as j122;
import '../bdd/features/player-ui/speed-control_test.dart' as j123;
import '../bdd/features/player-ui/text-scaling-and-small-screens_test.dart'
    as j124;
import '../bdd/features/player-ui/theming-and-offline_test.dart' as j125;
import '../bdd/features/plugin-host-api/entry-points-acquisition-sheet_test.dart'
    as j126;
import '../bdd/features/plugin-host-api/entry-points-credit-alert_test.dart'
    as j127;
import '../bdd/features/plugin-host-api/entry-points-sign-in-sheet_test.dart'
    as j128;
import '../bdd/features/plugin-host-api/entry-points-sign-in-warning_test.dart'
    as j129;
import '../bdd/features/plugin-management/book-details-candidates_test.dart'
    as j130;
import '../bdd/features/plugin-management/consent_test.dart' as j131;
import '../bdd/features/plugin-management/plugin-detail_test.dart' as j132;
import '../bdd/features/plugin-management/plugin-host-unavailable_test.dart'
    as j133;
import '../bdd/features/plugin-management/plugin-list-accessibility_test.dart'
    as j134;
import '../bdd/features/plugin-management/plugin-list_test.dart' as j135;
import '../bdd/features/plugin-management/removal-cancels-downloads_test.dart'
    as j136;
import '../bdd/features/sleep-timer/cancel-and-background_test.dart' as j137;
import '../bdd/features/sleep-timer/countdown-display_test.dart' as j138;
import '../bdd/features/sleep-timer/notification-setting_test.dart' as j139;
import '../bdd/features/sleep-timer/notifications_test.dart' as j140;
import '../bdd/features/sleep-timer/settings_test.dart' as j141;
import '../bdd/features/text-reader/appearance-settings-screen_test.dart'
    as j142;
import '../bdd/features/text-reader/cover-and-text-switch-in-the-player_test.dart'
    as j143;
import '../bdd/features/text-reader/ebook-content-is-never-executed-or-fetched-screen_test.dart'
    as j144;
import '../bdd/features/text-reader/epub-navigation-and-internal-links-screen_test.dart'
    as j145;
import '../bdd/features/text-reader/gutter-and-paragraph-actions-in-the-text-tab_test.dart'
    as j147;
import '../bdd/features/text-reader/landscape-and-tablet-layout_test.dart'
    as j146;
import '../bdd/features/text-reader/reader-chrome-and-gestures_test.dart'
    as j148;
import '../bdd/features/text-reader/reader-states-and-failures_test.dart'
    as j149;
import '../bdd/features/text-reader/screen-reader-support-and-text-scaling_test.dart'
    as j150;
import '../bdd/features/unified-search/choosing-search-sources-screen_test.dart'
    as j151;
import '../bdd/features/unified-search/hostile-and-invalid-plugin-results-screen_test.dart'
    as j152;
import '../bdd/features/unified-search/incremental-arrival-per-source-screen_test.dart'
    as j153;
import '../bdd/features/unified-search/per-source-loading-error-and-sign-in-states-screen_test.dart'
    as j154;
import '../bdd/features/unified-search/per-source-pagination-screen_test.dart'
    as j155;
import '../bdd/features/unified-search/recent-searches-screen_test.dart'
    as j156;
import '../bdd/features/unified-search/result-rows-and-covers_test.dart'
    as j157;
import '../bdd/features/unified-search/results-grouped-by-source-screen_test.dart'
    as j158;
import '../bdd/features/unified-search/search-history-settings_test.dart'
    as j159;
import '../bdd/features/unified-search/search-screen-accessibility-and-states_test.dart'
    as j160;
import '../bdd/features/unified-search/single-search-box-screen_test.dart'
    as j161;
import '../bdd/features/unified-search/source-filter-chips_test.dart' as j162;
import '../bdd/features/unified-search/texts-plugins-in-search-screen_test.dart'
    as j163;
import '../support/outbound_requests.dart';

/// The releases repository (`owner/name`), read from the one file that names
/// it for the build scripts (the open flavour passes it as GOLPO_RELEASES_REPO).
String _releasesRepo() {
  final line = File('../tools/versions.env')
      .readAsLinesSync()
      .firstWhere((l) => l.startsWith('RELEASES_REPO='));
  return line.substring('RELEASES_REPO='.length).trim();
}

void main() {
  final channel = ReleasesChannel(_releasesRepo());
  final repo = _releasesRepo();
  final latest = Uri.parse(
    'https://api.github.com/repos/$repo/releases/latest',
  );
  final asset = Uri.parse(
    'https://github.com/$repo/releases/download/v1.0.0/golpo-open-1.0.0.apk',
  );

  group('the recorder can see and reject a request to the open channel', () {
    late OutboundRecorder recorder;
    late void Function() restore;

    setUp(() {
      recorder = OutboundRecorder();
      restore = recorder.install();
    });
    tearDown(() => restore());

    test('the matcher is case-insensitive and exact about the repository', () {
      expect(channel.matches(latest), isTrue);
      expect(
        channel.matches(
          Uri.parse(
            'https://API.GitHub.COM./Repos/${repo.toUpperCase()}/releases',
          ),
        ),
        isTrue,
      );
      expect(channel.matches(asset), isTrue);
      expect(
        channel.matches(
          Uri.parse('https://RAW.githubusercontent.com/$repo/main/a.json'),
        ),
        isTrue,
      );
      expect(
        channel.matches(
          Uri.parse(
            'https://${repo.split('/').first}.github.io/${repo.split('/').last}/s.json',
          ),
        ),
        isTrue,
      );
      expect(
        channel.matches(Uri.parse('https://objects.githubusercontent.com/x')),
        isTrue,
      );
      expect(
        channel.matches(
          Uri.parse('https://Release-Assets.GithubUserContent.com/x'),
        ),
        isTrue,
      );
      // Not the channel.
      expect(channel.matches(Uri.parse('https://example.org/')), isFalse);
      expect(
        channel.matches(Uri.parse('https://github.com/someone/else/releases')),
        isFalse,
      );
      expect(
        channel.matches(Uri.parse('https://api.github.com/repos/o/other')),
        isFalse,
      );
      expect(channel.matches(Uri.parse('https://$repo.example/')), isFalse);
    });

    test('a dart:io HttpClient request is seen and rejected', () async {
      final request = await HttpClient().getUrl(latest);
      await expectLater(request.close(), throwsA(isA<SocketException>()));
      expect(recorder.toChannel(channel).map((r) => r.uri), [latest]);
    });

    testWidgets('the same inside a widget test', (tester) async {
      // Widget tests install their own HttpClient seam at binding start; the
      // recorder must still be the one in effect for the test body.
      await tester.runAsync(() async {
        final request = await HttpClient().getUrl(asset);
        await expectLater(request.close(), throwsA(isA<SocketException>()));
      });
      expect(recorder.toChannel(channel).map((r) => r.uri), [asset]);
    });

    test('a redirect from an innocent host to the channel is seen', () async {
      recorder.redirects['updates.example.org'] = asset.toString();
      final request = await HttpClient().getUrl(
        Uri.parse('https://updates.example.org/latest'),
      );
      await expectLater(request.close(), throwsA(isA<SocketException>()));
      expect(recorder.requests.map((r) => r.uri.host), [
        'updates.example.org',
        'github.com',
      ]);
      expect(recorder.toChannel(channel).map((r) => r.uri), [asset]);
    });

    test('a redirect to a release-asset host is seen', () async {
      recorder.redirects['github.com'] =
          'https://release-assets.githubusercontent.com/a?x=1';
      final request = await HttpClient().getUrl(
        Uri.parse('https://github.com/$repo/releases/download/v1/a.apk'),
      );
      await expectLater(request.close(), throwsA(isA<SocketException>()));
      expect(recorder.toChannel(channel), hasLength(2));
    });

    test('a Socket connection to the channel is seen', () async {
      await expectLater(
        Socket.connect('api.github.com', 443),
        throwsA(isA<SocketException>()),
      );
      expect(recorder.toChannel(channel), hasLength(1));
    });

    test('host.fetch\'s client: the resolver and connector see it', () async {
      final client = SecureHttpClient(
        allowlist: DomainAllowlist.parse(['api.github.com']),
        resolver: RecordingResolver(recorder),
        connector: RecordingConnector(recorder),
      );
      await expectLater(
        client.send(SecureHttpRequest(latest.toString())),
        throwsA(
          isA<SecureHttpException>().having(
            (e) => e.failure,
            'failure',
            isNot(SecureHttpFailure.insecureScheme),
          ),
        ),
      );
      final seen = recorder.requests.map((r) => r.seam).toSet();
      expect(seen, containsAll(['dns', 'connect']));
      expect(recorder.toChannel(channel).map((r) => r.seam), contains('dns'));
    });

    test(
      'a request to an unrelated host is recorded but not flagged',
      () async {
        final request = await HttpClient().getUrl(
          Uri.parse('https://example.org/'),
        );
        await expectLater(request.close(), throwsA(isA<SocketException>()));
        expect(recorder.requests, hasLength(1));
        expect(recorder.toChannel(channel), isEmpty);
      },
    );
  });

  group(
    'the store build\'s journeys make no request to the open channel',
    () {
      final recorder = OutboundRecorder();
      late void Function() restore;

      group('journeys', () {
        setUpAll(() => restore = recorder.install());
        tearDownAll(() => restore());
        j0.main();
        j1.main();
        j2.main();
        j3.main();
        j4.main();
        j5.main();
        j6.main();
        j7.main();
        j8.main();
        j9.main();
        j10.main();
        j11.main();
        j12.main();
        j13.main();
        j14.main();
        j15.main();
        j16.main();
        j17.main();
        j18.main();
        j19.main();
        j20.main();
        j21.main();
        j22.main();
        j23.main();
        j24.main();
        j25.main();
        j26.main();
        j27.main();
        j28.main();
        j29.main();
        j30.main();
        // j31 (open edition source and update path) is open-only: its words are compiled out of a store build, so
        // it cannot run under the store defines. It is the open edition's journey, not one of the store's.
        j32.main();
        j33.main();
        j34.main();
        j35.main();
        j36.main();
        j37.main();
        j38.main();
        j39.main();
        j40.main();
        j41.main();
        j42.main();
        j43.main();
        j44.main();
        j45.main();
        j46.main();
        j47.main();
        j48.main();
        j49.main();
        j50.main();
        j51.main();
        j52.main();
        j53.main();
        j54.main();
        j55.main();
        j56.main();
        j57.main();
        j58.main();
        j59.main();
        j60.main();
        j61.main();
        j62.main();
        j63.main();
        j64.main();
        j65.main();
        j66.main();
        j67.main();
        j68.main();
        j69.main();
        j70.main();
        j71.main();
        j72.main();
        j73.main();
        j74.main();
        j75.main();
        j76.main();
        j77.main();
        j78.main();
        j79.main();
        j80.main();
        j81.main();
        j82.main();
        j83.main();
        j84.main();
        j85.main();
        j86.main();
        j87.main();
        j88.main();
        j89.main();
        j90.main();
        j91.main();
        j92.main();
        j93.main();
        j94.main();
        j95.main();
        j96.main();
        j97.main();
        j98.main();
        j99.main();
        j100.main();
        j101.main();
        j102.main();
        j105.main();
        j106.main();
        j108.main();
        j109.main();
        j110.main();
        j111.main();
        j112.main();
        j113.main();
        j114.main();
        j115.main();
        j116.main();
        j117.main();
        j118.main();
        j119.main();
        j120.main();
        j121.main();
        j122.main();
        j123.main();
        j124.main();
        j125.main();
        j126.main();
        j127.main();
        j128.main();
        j129.main();
        j130.main();
        j131.main();
        j132.main();
        j133.main();
        j134.main();
        j135.main();
        j136.main();
        j137.main();
        j138.main();
        j139.main();
        j140.main();
        j141.main();
        j142.main();
        j143.main();
        j144.main();
        j145.main();
        j146.main();
        j147.main();
        j148.main();
        j149.main();
        j150.main();
        j151.main();
        j152.main();
        j153.main();
        j154.main();
        j155.main();
        j156.main();
        j157.main();
        j158.main();
        j159.main();
        j160.main();
        j161.main();
        j162.main();
        j163.main();
      });

      test('the store defines are on', () {
        expect(golpoFlavour, Flavour.store);
      });

      test('no recorded request went to the releases repository', () {
        final out = File('build/outbound-requests-store.json');
        out.parent.createSync(recursive: true);
        out.writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert([
            for (final r in recorder.requests)
              {'seam': r.seam, 'method': r.method, 'url': r.uri.toString()},
          ]),
        );
        expect(
          recorder.toChannel(channel),
          isEmpty,
          reason: 'the store build contacted the open channel',
        );
      });
    },
    skip: golpoFlavour == Flavour.store
        ? false
        : 'needs --dart-define=GOLPO_FLAVOUR=store',
  );
}
