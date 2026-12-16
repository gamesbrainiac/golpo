import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_widgets.dart';

/// Usage: each add choice has a screen reader label and a tap target of at least {44} points
///
/// The Files choice is read as "Add audio files" and the Folder choice as
/// "Add a folder as one book".
Future<void> eachAddChoiceHasAScreenReaderLabelAndATapTargetOfAtLeastPoints(
  WidgetTester tester,
  num points,
) async {
  final handle = tester.ensureSemantics();
  try {
    for (final (key, label) in [
      (importChooseFilesKey, 'Add audio files'),
      (importChooseFolderKey, 'Add a folder as one book'),
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(points));
      expect(size.height, greaterThanOrEqualTo(points));
    }
  } finally {
    handle.dispose();
  }
}
