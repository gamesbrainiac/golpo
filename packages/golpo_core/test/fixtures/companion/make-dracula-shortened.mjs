// Writes dracula-shortened.epub, the stand-in for the EPUB that Project Gutenberg serves for ebook 345 in the
// companion text journey (add-companion-texts 5.2; app/integration_test/companion_text_journey_test.dart).
//
//   node packages/golpo_core/test/fixtures/companion/make-dracula-shortened.mjs [OUTPUT_FILE]
//
// It is NOT a recording: nothing was downloaded for it. Real are the book's structure (title page, contents, 27
// chapters, closing note, licence section) and its chapter headings, typed in from the novel's own table of contents
// (Bram Stoker, 1897, public domain). The text is not the novel's: each chapter holds PARAGRAPHS made-up paragraphs that
// begin with their own place ("Chapter II, paragraph 3."), so a test can say where the reader is. The file layout (one XHTML file per
// chapter, an EPUB 3 navigation document and an NCX) follows the usual Gutenberg EPUB and was not compared with one.
import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { crc32 } from 'node:zlib';

const PARAGRAPHS = 10;

const HARKER = 'JONATHAN HARKER’S JOURNAL';
const SEWARD = 'DR. SEWARD’S DIARY';
const MURRAY = 'MINA MURRAY’S JOURNAL';
const MINA = 'MINA HARKER’S JOURNAL';
/** The headings under "CHAPTER I" to "CHAPTER XXVII". */
export const HEADINGS = [
  HARKER, HARKER, HARKER, HARKER, 'LETTERS—LUCY AND MINA', MURRAY, 'CUTTING FROM “THE DAILYGRAPH,” 8 AUGUST', MURRAY, MURRAY,
  MURRAY, 'LUCY WESTENRA’S DIARY', SEWARD, SEWARD, MINA, SEWARD, SEWARD, SEWARD, SEWARD, HARKER, HARKER, SEWARD, HARKER, SEWARD,
  'DR. SEWARD’S PHONOGRAPH DIARY, SPOKEN BY VAN HELSING', SEWARD, SEWARD, MINA,
];

const ROMAN = [[10, 'X'], [9, 'IX'], [5, 'V'], [4, 'IV'], [1, 'I']];
const roman = (n) => {
  let out = '';
  for (const [value, digits] of ROMAN) for (; n >= value; n -= value) out += digits;
  return out;
};

const FILLER =
  'This paragraph stands in for the novel in the tests of Golpo. It is written for them and is about as long as a paragraph '
  + 'of a journal, so that a chapter fills more than one page and the reader has to scroll while the narrator goes on. '
  + 'Whoever wants the story itself will find it, free of charge, where this file only pretends to come from.';

const page = (title, body) => `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en"><head><title>${title}</title></head>
<body>
${body}
</body></html>
`;

const chapters = HEADINGS.map((heading, i) => {
  const number = roman(i + 1);
  const paragraphs = Array.from({ length: PARAGRAPHS }, (_, p) => `<p>Chapter ${number}, paragraph ${p + 1}. ${FILLER}</p>`);
  return {
    file: `chapter-${String(i + 1).padStart(2, '0')}.xhtml`,
    title: `CHAPTER ${number} ${heading}`,
    body: `<h2>CHAPTER ${number}<br/>${heading}</h2>\n${paragraphs.join('\n')}`,
  };
});

const sections = [
  {
    file: 'title.xhtml',
    title: 'DRACULA',
    body: '<h1>DRACULA</h1>\n<p>by Bram Stoker</p>\n<p>A shortened copy made by a script for the tests of Golpo. It has the '
      + 'chapters and headings of the novel and made-up text. It does not come from Project Gutenberg.</p>',
  },
  {
    file: 'contents.xhtml',
    title: 'CONTENTS',
    body: `<h2>CONTENTS</h2>\n<ul>\n${chapters.map((c) => `<li><a href="${c.file}">${c.title}</a></li>`).join('\n')}\n</ul>`,
  },
  ...chapters,
  { file: 'note.xhtml', title: 'NOTE', body: '<h2>NOTE</h2>\n<p>The closing note of the novel stands here.</p>' },
  {
    file: 'license.xhtml',
    title: 'THE FULL PROJECT GUTENBERG LICENSE',
    body: '<h2>THE FULL PROJECT GUTENBERG LICENSE</h2>\n<p>A file of Project Gutenberg has its licence here. This is not one.</p>',
  },
];

const item = (s, i) => `<item id="s${i}" href="${s.file}" media-type="application/xhtml+xml"/>`;
const entries = [
  ['mimetype', 'application/epub+zip'],
  ['META-INF/container.xml', `<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>
`],
  ['OEBPS/content.opf', `<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:identifier id="id">golpo-test-dracula-shortened</dc:identifier>
<dc:title>Dracula</dc:title>
<dc:creator>Bram Stoker</dc:creator>
<dc:language>en</dc:language>
<dc:description>Shortened copy made by a script for the tests of Golpo; not a Project Gutenberg file.</dc:description>
</metadata>
<manifest>
<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
<item id="nav" href="toc.xhtml" media-type="application/xhtml+xml" properties="nav"/>
${sections.map(item).join('\n')}
</manifest>
<spine toc="ncx">
${sections.map((_, i) => `<itemref idref="s${i}"/>`).join('\n')}
</spine>
</package>
`],
  ['OEBPS/toc.ncx', `<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
<head><meta name="dtb:uid" content="golpo-test-dracula-shortened"/></head>
<docTitle><text>Dracula</text></docTitle>
<navMap>
${sections.map((s, i) => `<navPoint id="n${i}" playOrder="${i + 1}"><navLabel><text>${s.title}</text></navLabel><content src="${s.file}"/></navPoint>`).join('\n')}
</navMap>
</ncx>
`],
  ['OEBPS/toc.xhtml', page('Contents', `<nav xmlns:epub="http://www.idpf.org/2007/ops" epub:type="toc"><ol>
${sections.map((s) => `<li><a href="${s.file}">${s.title}</a></li>`).join('\n')}
</ol></nav>`)],
  ...sections.map((s) => [`OEBPS/${s.file}`, page(s.title, s.body)]),
];

/** A ZIP of stored entries with a fixed date, so the same script always writes the same bytes. */
export function draculaShortened() {
  const files = [];
  const central = [];
  let offset = 0;
  for (const [name, content] of entries) {
    const path = Buffer.from(name);
    const data = Buffer.from(content);
    // Version 2.0, no flags, stored, 1980-01-01 00:00.
    const common = Buffer.alloc(26);
    common.writeUInt16LE(20, 0);
    common.writeUInt16LE(0x21, 8);
    common.writeUInt32LE(crc32(data), 10);
    common.writeUInt32LE(data.length, 14);
    common.writeUInt32LE(data.length, 18);
    common.writeUInt16LE(path.length, 22);
    const local = Buffer.concat([Buffer.from('PK\x03\x04', 'latin1'), common, path, data]);
    const rest = Buffer.alloc(14);
    rest.writeUInt32LE(offset, 10);
    central.push(Buffer.concat([Buffer.from('PK\x01\x02\x14\x00', 'latin1'), common, rest, path]));
    files.push(local);
    offset += local.length;
  }
  const directory = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.write('PK\x05\x06', 0, 'latin1');
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(directory.length, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...files, directory, end]);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  writeFileSync(process.argv[2] ?? join(dirname(fileURLToPath(import.meta.url)), 'dracula-shortened.epub'), draculaShortened());
}
