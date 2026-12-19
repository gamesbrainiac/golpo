import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

void main() {
  test(
    'the audit store wired to the plugin log redactor hides secrets',
    () async {
      final registry = InMemorySecretRegistry();
      final redactor = SecretRedactor(registry);
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = DriftAcquisitionAuditStore(
        db,
        redact: redactor.redactText,
        newId: () => 'a1',
      );
      final a = await store.start(
        pluginId: 'test.account.credit',
        pluginName: 'Credit Store',
        sourceId: 'dracula',
        title: 'Dracula',
        creditCost: 1,
      );
      final f = await store.fail(
        a.id,
        errorCode: 'plugin-fault',
        errorMessage: 'Authorization: Bearer sk-live-9876543210abcdef failed',
      );
      expect(f.errorMessage, isNot(contains('sk-live-9876543210abcdef')));
      expect(f.errorMessage, contains(redactionMarker));
    },
  );
}
