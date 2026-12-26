import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/widgets/text_metrics.dart';

void main() {
  testWidgets('charactersThatFit never cuts an emoji in half', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    const title = '📚📖🎧📚📖🎧📚📖🎧📚';
    const style = TextStyle(fontSize: 16);
    for (var width = 10.0; width < 400; width += 7) {
      final kept = charactersThatFit(context, title, style, width);
      // Half an emoji is not valid text: Flutter reports it as an error.
      expect(tester.takeException(), isNull, reason: 'width $width');
      expect(kept.isEven, isTrue, reason: 'width $width kept $kept');
    }
    expect(charactersThatFit(context, title, style, 5000), title.length);
  });
}
