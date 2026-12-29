@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/chapter_matching_fixtures.dart';

/// Classifies one title as a list of [count] titles, at [index].
MatterClass c(
  String title, {
  int index = 1,
  int count = 10,
  MatterLexicon? lexicon,
}) => classifyMatter(
  normaliseChapterTitle(title),
  index: index,
  count: count,
  lexicon: lexicon,
);

MatterClass front(MatterKind k) => MatterClass.matter(MatterPlacement.front, k);
MatterClass back(MatterKind k) => MatterClass.matter(MatterPlacement.back, k);

void main() {
  group('front matter kinds', () {
    final cases = <String, MatterClass>{
      'Title page': front(MatterKind.titlePage),
      'Half title': front(MatterKind.titlePage),
      'Contents': front(MatterKind.contents),
      'Table of Contents': front(MatterKind.contents),
      'Preface': front(MatterKind.preface),
      "Author's Preface": front(MatterKind.preface),
      'Foreword': front(MatterKind.foreword),
      'Introduction': front(MatterKind.introduction),
      'Introduction by the Reader': front(MatterKind.introduction),
      'Introduction by Jane Doe': front(MatterKind.introduction),
      'Dedication': front(MatterKind.dedication),
      'Copyright': front(MatterKind.copyright),
      'Copyright Notice': front(MatterKind.copyright),
      'Opening Credits': front(MatterKind.openingCredits),
      'LibriVox Disclaimer': front(MatterKind.disclaimer),
      'Disclaimer': front(MatterKind.disclaimer),
      'About this edition': front(MatterKind.aboutEdition),
      "Transcriber's Notes": front(MatterKind.aboutEdition),
      "Publisher's note": front(MatterKind.aboutEdition),
    };
    cases.forEach((title, expected) {
      test(title, () {
        expect(c(title, index: 0), expected);
        expect(c(title, index: 0).isMatter, isTrue);
      });
    });
  });

  group('back matter kinds', () {
    final cases = <String, MatterClass>{
      'End Credits': back(MatterKind.endCredits),
      'Closing credits': back(MatterKind.endCredits),
      'Afterword': back(MatterKind.afterword),
      'Afterward': back(MatterKind.afterword),
      'Appendix': back(MatterKind.appendix),
      'Appendices': back(MatterKind.appendix),
      'Notes': back(MatterKind.notes),
      'Endnotes': back(MatterKind.notes),
      'Glossary': back(MatterKind.glossary),
      'Index': back(MatterKind.bookIndex),
      'About the Author': back(MatterKind.aboutAuthor),
    };
    cases.forEach((title, expected) {
      test(title, () {
        expect(c(title, index: 9), expected);
      });
    });
  });

  group('flexible kinds are placed by position', () {
    test('licence and acknowledgements', () {
      expect(c('Licence', index: 0), front(MatterKind.licence));
      expect(c('Licence', index: 9), back(MatterKind.licence));
      expect(
        c('Acknowledgements', index: 1),
        front(MatterKind.acknowledgements),
      );
      expect(
        c('Acknowledgements', index: 8),
        back(MatterKind.acknowledgements),
      );
    });
    test('one-title list is front', () {
      expect(c('Licence', index: 0, count: 1), front(MatterKind.licence));
    });
  });

  group('body titles that look like matter', () {
    final cases = <String>[
      'Introduction to the Storm',
      'Chapter 3: The Index Case',
      'Chapter 1',
      'CHAPTER I.',
      'Part II',
      'Section 2: Notes',
      'Contents of the Box',
      'Notes from the Hills',
      'Preface to the Second Edition',
      'Prologue',
      'Epilogue',
      'The Lamp',
      'Book III: Copyright Wars',
      'Index Case',
      'Part 1, Chapter 1',
    ];
    for (final title in cases) {
      test(title, () {
        expect(c(title).isMatter, isFalse, reason: 'classified as ${c(title)}');
        expect(c(title), MatterClass.body);
      });
    }
    test('"01 - Opening Credits": a track number does not make it body', () {
      expect(c('01 - Opening Credits'), front(MatterKind.openingCredits));
    });
    test('"Chapter 1 Notes" is body (numbered)', () {
      expect(c('Chapter 1 Notes'), MatterClass.body);
    });
  });

  group('Project Gutenberg markers', () {
    test('header title in front', () {
      expect(
        c(
          'The Project Gutenberg eBook of Dracula, by Bram Stoker',
          index: 0,
          count: 30,
        ),
        front(MatterKind.gutenberg),
      );
    });
    test('start marker is front wherever it sits', () {
      expect(
        c(
          '*** START OF THE PROJECT GUTENBERG EBOOK DRACULA ***',
          index: 29,
          count: 30,
        ),
        front(MatterKind.gutenberg),
      );
    });
    test('end marker is back wherever it sits', () {
      expect(
        c(
          '*** END OF THE PROJECT GUTENBERG EBOOK DRACULA ***',
          index: 0,
          count: 30,
        ),
        back(MatterKind.gutenberg),
      );
      expect(
        c('End of the Project Gutenberg EBook', index: 0, count: 30),
        back(MatterKind.gutenberg),
      );
    });
    test('full licence is licence, placed by position', () {
      expect(
        c('THE FULL PROJECT GUTENBERG LICENSE', index: 0, count: 30),
        front(MatterKind.licence),
      );
      expect(
        c('THE FULL PROJECT GUTENBERG LICENSE', index: 29, count: 30),
        back(MatterKind.licence),
      );
    });
    test('header or footer without start or end is placed by position', () {
      expect(
        c('Project Gutenberg header', index: 0, count: 29),
        front(MatterKind.gutenberg),
      );
      expect(
        c('Project Gutenberg header', index: 28, count: 29),
        back(MatterKind.gutenberg),
      );
    });
  });

  group('extensible table', () {
    test('a phrase outside the English table is body until merged', () {
      final german = MatterLexicon.fromPhrases({
        'Vorwort': MatterKind.foreword,
      });
      expect(c('Vorwort', lexicon: MatterLexicon.english), MatterClass.body);
      expect(c('Vorwort', lexicon: german), front(MatterKind.foreword));
      expect(
        c('Vorwort', lexicon: MatterLexicon.english.merge(german)),
        front(MatterKind.foreword),
      );
    });
    test('entries of the merged table win', () {
      final override = MatterLexicon.fromPhrases({
        'preface': MatterKind.foreword,
      });
      expect(
        c('Preface', lexicon: MatterLexicon.english.merge(override)),
        front(MatterKind.foreword),
      );
      expect(c('Preface'), front(MatterKind.preface));
    });
    test(
      'phrases are folded: case, punctuation and noise words do not matter',
      () {
        final t = MatterLexicon.fromPhrases({
          '  THE  Table-of-Contents! ': MatterKind.contents,
        });
        expect(c('table of contents', lexicon: t), front(MatterKind.contents));
      },
    );
  });

  group('list entry point', () {
    test('classifies each title with its index and the list length', () {
      final titles = [
        'Title page',
        'Contents',
        'Chapter 1',
        'Chapter 2',
        'Notes',
      ].map(normaliseChapterTitle).toList();
      expect(classifyMatterAll(titles), [
        front(MatterKind.titlePage),
        front(MatterKind.contents),
        MatterClass.body,
        MatterClass.body,
        back(MatterKind.notes),
      ]);
    });
    test('empty list', () {
      expect(classifyMatterAll(const []), isEmpty);
    });
  });

  group('hostile and degenerate input', () {
    test('empty and noise-only titles are body', () {
      for (final t in ['', '   ', 'the', 'A an the', '***', '—']) {
        expect(c(t), MatterClass.body, reason: t);
      }
    });
    test('a very long title is bounded and deterministic', () {
      final long = 'Notes ${'chapter ' * 5000} Index';
      final a = c(long);
      expect(a, c(long));
      expect(a, MatterClass.body);
    });
    test('a long run of Gutenberg words stays linear and does not throw', () {
      final long = 'project gutenberg ' * 3000;
      expect(() => c(long, index: 2999, count: 3000), returnsNormally);
    });
    test('odd positions never throw', () {
      expect(() => c('License', index: -5, count: 0), returnsNormally);
      expect(() => c('License', index: 500, count: 3), returnsNormally);
      expect(c('License', index: -5, count: 0), front(MatterKind.licence));
    });
    test('the same input gives the same answer', () {
      expect(c('Preface', index: 3), c('Preface', index: 3));
    });
  }, tags: 'security');

  group('fixtures', () {
    for (final name in chapterMatchingFixtureNames()) {
      test(
        '$name: marked front and back matter agrees with the classifier',
        () {
          final fixture = loadChapterMatchingFixture(name);
          final text = (fixture['text'] as List?)?.cast<Map<String, Object?>>();
          final audio = (fixture['audio'] as List?)
              ?.cast<Map<String, Object?>>();
          if (text != null) {
            final titles = [for (final t in text) t['title']! as String];
            final classes = [
              for (var i = 0; i < titles.length; i++)
                classifyMatter(
                  normaliseChapterTitle(titles[i]),
                  index: i,
                  count: titles.length,
                ),
            ];
            for (var i = 0; i < text.length; i++) {
              final kind = text[i]['kind'];
              final isMatter = kind == 'front' || kind == 'back';
              expect(
                classes[i].isMatter,
                isMatter,
                reason: '${text[i]['title']} marked $kind',
              );
              if (kind == 'front') {
                expect(
                  classes[i].placement,
                  MatterPlacement.front,
                  reason: titles[i],
                );
              }
              if (kind == 'back') {
                expect(
                  classes[i].placement,
                  MatterPlacement.back,
                  reason: titles[i],
                );
              }
            }
          }
          if (audio != null) {
            for (var i = 0; i < audio.length; i++) {
              final a = audio[i];
              if (a['kind'] == 'credits') {
                final titles = [for (final x in audio) x['title']! as String];
                final cl = classifyMatter(
                  normaliseChapterTitle(a['title']! as String),
                  index: i,
                  count: titles.length,
                );
                expect(cl.isMatter, isTrue, reason: a['title'] as String);
              }
            }
          }
        },
      );
    }
  });
}
