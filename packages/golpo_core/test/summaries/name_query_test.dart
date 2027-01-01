// Finding a name in a text (add-book-summaries 3.1, design D14).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  void check(String name, Map<String, bool> texts) {
    final query = NameQuery(name);
    texts.forEach((text, occurs) {
      test('"$name" ${occurs ? 'is' : 'is not'} in "$text"', () {
        expect(query.occursIn(text), occurs);
      });
    });
  }

  group('whole words, no case, no accents', () {
    check('Ann', {
      'Ann came in.': true,
      '“Ann!” he said': true,
      'and ANN laughed': true,
      'Anna came in.': false,
      'Joann came in.': false,
      '': false,
    });
    check('zoe', {'Then Zoë spoke.': true, 'Zoe\u0308 spoke': true});
    check('ZOË', {'then zoe spoke': true});
    check('Дмитрий', {'ДМИТРИЙ вошёл': true, 'Дмитрия не было': false});
    check('Alexander', {'Alex\u00ADander slept': true});
  });

  group('possessive endings', () {
    check('Syme', {
      "Syme's hat": true,
      'Syme’s hat': true,
      'SYME’S HAT': true,
      'Symes had a hat': false,
    });
    check('James', {
      "James' hat": true,
      'James’ hat': true,
      'James’s hat': true,
    });
    check('Don', {
      "Don's hat": true,
      "I don't know": false,
      'I don’t': false,
      "I don't, but Don does": true,
    });
    check('Ali', {'Ali’nin evi': true});
  });

  group('apostrophes inside', () {
    check("O'Brien", {'O’Brien’s house': true, 'Brien’s house': false});
    check('Emma', {'le mari d’Emma': true, "l'Emma": true});
    check('s', {"Syme's hat": false});
    check('ll', {"he'll go": false});
  });

  group('several words', () {
    check('Saffron Park', {
      'the suburb of Saffron Park lay': true,
      'the suburb of Saffron\nPark lay': true,
      'the suburb of Saffron \r\n  Park lay': true,
      'Saffron\u00A0Park’s lanes': true,
      'Saffron, Park and Hill': false,
      'He saw “Saffron” Park': false,
      'Saffron Parker': false,
      'Park Saffron': false,
    });
    check('Dr. Bull', {'DR BULL': true, 'Dr.\nBull': true});
    check('Jean Paul', {'Jean-Paul left': true});
    check('J.R. Smith', {'J. R. Smith': true, 'J.R. Smith': true});
  });

  group('scripts without spaces', () {
    check('太郎', {'昨日、太郎は家にいた。': true, '次郎は家にいた。': false});
    check('山田 太郎', {'山田太郎は': true, '山田\n太郎は': true, '山田、太郎は': false});
    check('アン', {'アンは笑った': true, 'アン・シャーリー': true, 'アンドレは笑った': false});
    check('アン・シャーリー', {'アンシャーリーは': true, 'アン シャーリーは': true});
    check('สมชาย', {'วันนี้สมชายไปตลาด': true, 'วันนี้ไปตลาด': false});
    check('철수', {'철수는 갔다': true, '김철수는 갔다': false});
    check('Anna', {'昨日Annaは家にいた': true});
    check('Anna 太郎', {'Anna太郎は': true, 'Anna 太郎は': true});
    check('太郎 Smith', {'太郎Smithは': true, '太郎 Smithは': true});
  });

  test('a name without letters occurs nowhere', () {
    for (final name in ['', '  ', '?!', "'"]) {
      expect(NameQuery(name).isEmpty, isTrue);
      expect(NameQuery(name).occursIn('What?! A name.'), isFalse);
    }
  });

  test('places: the letters of the name, without what follows', () {
    String at(NamePlace p) =>
        String.fromCharCodes(p.runes.sublist(p.start, p.end));
    List<String> places(String name, String text) => [
      for (final p in NameQuery(name).placesIn(FoldedText(text))) at(p),
    ];
    expect(places('dr bull', '😀 Dr. Bull’s dog, DR. BULL!'), [
      'Dr. Bull',
      'DR. BULL',
    ]);
    expect(places('Emma', "L'Emma; d\u2019E\u00ADmma"), ['Emma', 'E\u00ADmma']);
    expect(places('Ægir', 'Then Ægir, and ÆGIR.'), ['Ægir', 'ÆGIR']);
    expect(places('森', '森の森'), ['森', '森']);
    expect(places('Ann', 'Anna'), isEmpty);
    expect(places('', 'Anna'), isEmpty);
  });
}
