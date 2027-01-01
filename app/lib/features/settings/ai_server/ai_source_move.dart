/// Gets the secure storage ready before anything of an AI source is read, sent
/// or saved (add-book-summaries design D17 and D22): what an earlier install
/// left is wiped, the server set up before there were several sources becomes
/// the first one, and what a removal could not delete is deleted.
library;

import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_source_list.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// See the library comment.
final class AiSourceKeeper {
  const AiSourceKeeper(this._secure, this._record);

  final SecureKeyValueStore _secure;
  final AiServerRecord _record;

  /// Fails when the wipe or the move fails. Nothing may be used or saved then;
  /// call it again. What is only left over stops nothing.
  Future<void> prepare() async {
    if (await _record.isFreshInstall()) return _wipe();
    // A damaged list names no source, so nothing in the storage can be used.
    if (await _record.read() == null) {
      await (await _record.hasList() ? _wipe() : _move());
    }
    await _deleteLeftovers();
  }

  Future<void> _wipe() async {
    await SecureAiServerStore.wipeAll(_secure);
    await _record.write(const AiSourceList());
    await _record.markKept();
  }

  /// Makes the one server set up before the first source, in use, with all it
  /// has. Everything is copied and checked; then the list is written, in one
  /// step, and from then on the source counts; only then the old items are
  /// deleted. Interrupted before the list it begins again, with the old items
  /// untouched; after it, [_deleteLeftovers] goes on.
  Future<void> _move() async {
    final before = SecureAiServerStore.before(_secure);
    final address = await AiServerSettings(before).address();
    if (address == null) {
      return _record.write(const AiSourceList(hasBefore: true));
    }
    final first = SecureAiServerStore(_secure, firstAiSourceId);
    await before.copyTo(first);
    await first.writeName(aiSourceNameFor(address, const []));
    await _record.write(
      AiSourceList(
        entries: [
          AiSourceEntry(
            firstAiSourceId,
            isWithdrawn: await _record.wasWithdrawn(),
            isPreparing: await _record.wasPreparing(),
          ),
        ],
        inUse: firstAiSourceId,
        hasBefore: true,
      ),
    );
  }

  /// Nothing that is left counts, so a failure can wait for the next start.
  Future<void> _deleteLeftovers() async {
    try {
      await deleteBefore();
      final list = await _record.read();
      for (final entry in list?.entries ?? const <AiSourceEntry>[]) {
        if (entry.isRemoved) await delete(entry.id);
      }
    } on Object {
      // Tried again with the next start, and when the user removes it again.
    }
  }

  /// Deletes the old items of the server that became the first source. Called
  /// also when a key is removed or replaced: the old copy must go with it.
  Future<void> deleteBefore() async {
    if (!((await _record.read())?.hasBefore ?? false)) return;
    await SecureAiServerStore.before(_secure).delete();
    await _record.forgetBefore();
    await _record.update((list) => list.withoutBefore());
  }

  /// Deletes everything of the source [id], its token first, and takes it off
  /// the list.
  Future<void> delete(String id) async {
    await SecureAiServerStore(_secure, id).delete();
    await deleteBefore();
    await _record.update((list) => list.without(id));
  }
}
