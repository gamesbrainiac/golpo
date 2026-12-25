import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/preparing_world.dart';

/// Usage: a {'LibriVox'} download is preparing with provider {'Premiumize'} and another title is transferring
Future<void> aDownloadIsPreparingWithProviderAndAnotherTitleIsTransferring(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final at = DateTime.utc(2026, 12, 25);
  DownloadEntry entry(String id, String title, DownloadEntryState state) =>
      DownloadEntry(
        id: id,
        kind: DownloadKind.audiobook,
        bookId: 'book-$id',
        pluginId: 'org.golpo.librivox',
        itemId: 'item-$id',
        title: title,
        state: state,
        queueOrder: 1,
        cellularOnce: false,
        metadataJson: state == DownloadEntryState.preparing
            ? PreparingMetadata.encode(PreparingDetail(provider: param2))
            : null,
        enqueuedAt: at,
        updatedAt: at,
      );
  preparingWorld.notificationItems = [
    DownloadItem(
      entry: entry('a', 'Prepared Title', DownloadEntryState.preparing),
      bytesDone: 0,
      totalBytes: 0,
      sampledAt: at,
      sourceName: param1,
    ),
    DownloadItem(
      entry: entry('b', 'Transferring Title', DownloadEntryState.active),
      bytesDone: 400,
      totalBytes: 1000,
      sampledAt: at,
      sourceName: param1,
    ),
  ];
}
