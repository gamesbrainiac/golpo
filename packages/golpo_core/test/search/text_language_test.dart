@Timeout(Duration(seconds: 30))
library;

// TXT-129: a text result carries the item's language tag, and the tag has a
// spoken name.
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  const source = SearchSource.text(id: 'org.example.g', displayName: 'G');
  TextItem item({String? language}) => TextItem(
    id: 'a',
    title: 'Dracula',
    authors: const ['Bram Stoker'],
    language: language,
    formats: const [TextFormatOffer(format: TextFormat.epub)],
  );

  test('the language of the item reaches the result', () {
    expect(
      SearchResultVm.fromTextItem(source, item(language: 'en')).language,
      'en',
    );
  });

  test('an absent language stays absent', () {
    expect(SearchResultVm.fromTextItem(source, item()).language, isNull);
  });

  test('names of tags; unknown or missing ones have none', () {
    expect(SearchStrings.languageName('en'), 'English');
    expect(SearchStrings.languageName('pt-BR'), 'Portuguese');
    expect(SearchStrings.languageName('DE'), 'German');
    expect(SearchStrings.languageName('xx'), isNull);
    expect(SearchStrings.languageName(''), isNull);
    expect(SearchStrings.languageName(null), isNull);
  });
}
