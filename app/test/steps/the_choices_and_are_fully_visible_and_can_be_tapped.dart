import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/import_widgets.dart';

/// Usage: the choices {'Files'} and {'Folder'} are fully visible and can be tapped
///
/// Each choice lies inside the window and the topmost thing at its centre.
Future<void> theChoicesAndAreFullyVisibleAndCanBeTapped(
  WidgetTester tester,
  String first,
  String second,
) async {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  for (final (key, text) in [
    (importChooseFilesKey, first),
    (importChooseFolderKey, second),
  ]) {
    expect(find.text(text), findsOneWidget);
    final rect = tester.getRect(find.byKey(key));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(window.width));
    expect(rect.bottom, lessThanOrEqualTo(window.height));
    expect(find.byKey(key).hitTestable(), findsOneWidget);
  }
}
