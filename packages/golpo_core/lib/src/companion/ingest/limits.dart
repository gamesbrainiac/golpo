/// Limits shared by every stage that handles a companion text file
/// (add-companion-texts design D3 "Format sniffing and limits"; D6 for the
/// text decoding share). Later tasks (the archive guard, the TXT decoder, the
/// image decoder, the ingest pipeline) read their numbers from here so the
/// design's values live in one place.
library;

import '../../../library/import/zip_archive.dart' show ZipImportLimits;

/// The numbers of add-companion-texts design D3 and D6.
abstract final class CompanionTextLimits {
  /// Largest file that can be linked: 100 MiB (104,857,600 bytes; design D3,
  /// the same as the plugin descriptor ceiling). The messages show it in the
  /// app's decimal units, `formatStorageSize(maxFileBytes)`, "104.9 MB". A file
  /// of exactly this size is accepted, one byte more is refused.
  static const maxFileBytes = 100 * 1024 * 1024;

  /// Most entries (files and folders) an EPUB archive may list: 10,000
  /// (design D3, spec "Archive safety for EPUB files").
  static const maxArchiveEntries = 10000;

  /// Largest uncompressed size of one archive entry: 50 MB (design D3).
  static const maxArchiveEntryBytes = 50 * 1024 * 1024;

  /// Largest total uncompressed size of an archive: 400 MB expansion
  /// (design D3).
  static const maxArchiveExpansionBytes = 400 * 1024 * 1024;

  /// Largest uncompressed-to-compressed ratio of an archive entry: 200:1
  /// (design D3).
  static const maxCompressionRatio = 200;

  /// Largest image decoded, in megapixels; larger images are downscaled
  /// (design D3: "image decode capped at 40 megapixels with downscaling").
  static const maxImageMegapixels = 40;

  /// Largest edge of a stored chapter image, in pixels; larger images are
  /// scaled down keeping the aspect ratio, smaller ones are never enlarged
  /// (task 2.5; design D7 says "downscaled" without a number: not a design
  /// number).
  static const maxImageEdge = 1600;

  /// JPEG quality of a stored JPEG chapter image. Not a design number.
  static const imageJpegQuality = 85;

  /// Largest encoded image file read from an EPUB: 20 MiB. Not a design
  /// number; it is under [maxArchiveEntryBytes].
  static const maxImageFileBytes = 20 * 1024 * 1024;

  /// Largest width or height an image header may declare. Not a design
  /// number: it keeps absurd shapes (1 by 40 million) out even when the
  /// pixel count is small.
  static const maxImageDimension = 32768;

  /// Most images stored for one text; later ones are omitted with a
  /// warning. Not a design number.
  static const maxImagesPerText = 1000;

  /// Most bytes of stored images for one text: 150 MiB; later images are
  /// omitted with a warning. Not a design number.
  static const maxImageTotalBytes = 150 * 1024 * 1024;

  /// Wall-clock budget of one parse (design D3: "parse wall-clock 60 s").
  static const parseTimeout = Duration(seconds: 60);

  /// Largest `META-INF/encryption.xml` the DRM check reads: 1 MiB. Not a
  /// design number: a font-obfuscation file lists a handful of fonts (a few
  /// hundred bytes each), so a larger file is hostile or protected, and is
  /// refused rather than read.
  static const maxEncryptionXmlBytes = 1024 * 1024;

  /// Deepest element nesting the `encryption.xml` reader follows. Not a
  /// design number: the real file nests five levels.
  static const maxEncryptionXmlDepth = 16;

  /// Largest container, package, navigation or NCX document the EPUB package
  /// reader parses: 4 MiB. Not a design number: a package document of a book
  /// with thousands of items is a few hundred KiB.
  static const maxEpubXmlBytes = 4 * 1024 * 1024;

  /// Deepest element nesting the EPUB package reader's XML parser follows.
  /// Not a design number: a navigation document nests a few dozen levels at
  /// most.
  static const maxEpubXmlDepth = 128;

  /// Most elements one parsed EPUB package document may hold. Not a design
  /// number.
  static const maxEpubXmlElements = 200000;

  /// Most attributes on one element of a parsed EPUB package document. Not a
  /// design number.
  static const maxEpubXmlAttributes = 64;

  /// Most manifest items a package document may list. Not a design number.
  static const maxEpubManifestItems = 20000;

  /// Most spine items a package document may list. Not a design number: it
  /// equals [maxTextChapters], the most chapters a converted text may have.
  static const maxEpubSpineItems = 5000;

  /// Most entries the reader keeps of a table of contents. Not a design
  /// number.
  static const maxEpubContentsEntries = 5000;

  /// Deepest table of contents nesting kept; deeper entries are kept at this
  /// depth. Not a design number.
  static const maxEpubContentsDepth = 8;

  /// Longest title, in characters, the EPUB package reader keeps; longer
  /// ones are cut. Not a design number.
  static const maxEpubTitleChars = 200;

  /// How many bytes of a content document are read to find its first heading
  /// or title when the table of contents does not name it. Not a design
  /// number.
  static const epubTitleProbeBytes = 16 * 1024;

  /// Largest content (XHTML) document the converter parses: 8 MiB. Not a
  /// design number: a 100,000-word chapter is under 1 MiB of XHTML. A larger
  /// document fails its chapter.
  static const maxXhtmlDocumentBytes = 8 * 1024 * 1024;

  /// Deepest element nesting of a content document. Not a design number.
  static const maxXhtmlDepth = 256;

  /// Most elements one content document may hold. Not a design number.
  static const maxXhtmlElements = 250000;

  /// Most lexical errors and repairs the tolerant parse of a content
  /// document makes before it gives up. Not a design number; it also bounds
  /// the parse time, since each lexical error can cost a scan of the rest of
  /// the document.
  static const maxXmlRecoveryErrors = 100;

  /// Largest content document the tolerant parse is tried on: 2 MiB. Not a
  /// design number.
  static const maxXmlRecoveryChars = 2 * 1024 * 1024;

  /// Most characters of text one converted chapter takes; the rest of the
  /// chapter is cut (and reported). Not a design number: about 700,000
  /// words.
  static const maxXhtmlChapterChars = 4000000;

  /// Most blocks, spans and cells one converted chapter builds; the rest of
  /// the chapter is cut. Equals [maxNodesPerChapter], the cache's bound.
  static const maxXhtmlNodesPerChapter = maxNodesPerChapter;

  /// Deepest inline style and link nesting the converter builds; deeper
  /// markup keeps its text without more wrappers. Not a design number; half
  /// of [maxSpanNesting].
  static const maxXhtmlSpanNesting = 16;

  /// Longest image alternative text kept, in characters. Not a design
  /// number.
  static const maxImageAltChars = 1000;

  /// Longest external link address kept; a longer one becomes plain text.
  /// Not a design number.
  static const maxExternalUrlChars = 2048;

  /// Most blocks of a note body shown in place. Not a design number.
  static const maxNoteBodyBlocks = 8;

  /// Most characters of a note body shown in place; a longer note is
  /// followed as a jump instead. Not a design number.
  static const maxNoteBodyChars = 4000;

  /// Most warnings an EPUB package reader reports. Not a design number.
  static const maxEpubWarnings = 50;

  /// A text file that needs more than this share of replacement characters
  /// to decode is rejected as unreadable: 1 percent (design D6, spec "TXT
  /// decoding").
  static const maxReplacementPercent = 1;

  /// Converted cache size as a percentage of the original file, per format
  /// (task 1.10 space estimate). Not design numbers: the cache is a JSON
  /// block list per chapter, with images extracted and downscaled for an
  /// EPUB or MOBI, so it is about the size of the source; a TXT file gains
  /// JSON structure around every paragraph, so it gets the most room.
  static const epubConvertedPercent = 100;
  static const mobiConvertedPercent = 100;
  static const txtConvertedPercent = 200;

  /// The factor used before the format is known (the largest of the above).
  static const unknownConvertedPercent = txtConvertedPercent;

  /// Free space kept beyond the estimate, so a full device is not left
  /// full by a link: 16 MiB. Not a design number.
  static const spaceMarginBytes = 16 * 1024 * 1024;

  /// Most text rows a `companionTexts` backup section may list. Not a design
  /// number: far above any library, low enough to bound a hostile file.
  static const maxBackupTexts = 20000;

  /// Most audiobooks a `companionTexts` backup section may hold rows for.
  static const maxBackupBooks = 20000;

  /// Most match rows (one per audio chapter) or correction points one book
  /// may hold in a backup section.
  static const maxBackupRowsPerBook = 20000;

  /// Longest string (title, authors, ids) accepted from a backup section.
  static const maxBackupStringLength = 2048;

  /// The free bytes an ingest of a file of [fileBytes] needs when the format
  /// is not yet known (see `textSpaceNeededBytes`).
  static int ingestSpaceEstimateBytes(int fileBytes) =>
      fileBytes +
      (fileBytes * unknownConvertedPercent + 99) ~/ 100 +
      spaceMarginBytes;

  /// Most chapters a converted text may have. Not a design number: a book
  /// with more is hostile or mis-split.
  static const maxTextChapters = 5000;

  /// Most top-level blocks (and list items, table rows) in one cached
  /// chapter. Not a design number.
  static const maxBlocksPerChapter = 100000;

  /// Most blocks, spans and cells in one cached chapter file. Not a design
  /// number.
  static const maxNodesPerChapter = 1000000;

  /// Longest string (a text run, preformatted block, title or URL) in the
  /// cache, in characters. Not a design number.
  static const maxTextStringChars = 1000000;

  /// Largest cache file (manifest or chapter) read or written: 16 MiB. Not a
  /// design number.
  static const maxChapterFileBytes = 16 * 1024 * 1024;

  /// Largest `chapters/words.json` read or written: 16 MiB. A larger file is
  /// treated as absent. Not a design number.
  static const maxWordIndexFileBytes = 16 * 1024 * 1024;

  /// Most blocks, summed over all chapters, the word index records; a book
  /// with more gets no index (and so no estimate). Not a design number.
  static const maxWordIndexBlocks = 1000000;

  /// Deepest block nesting (quotes, lists) in the cache. Not a design number.
  static const maxBlockNesting = 16;

  /// Deepest inline span nesting in the cache. Not a design number.
  static const maxSpanNesting = 32;

  /// Most anchor ids on one block. Not a design number.
  static const maxAnchorsPerBlock = 64;

  /// Most spans in one span list. Not a design number.
  static const maxSpansPerList = 100000;

  /// Most rows of one table. Not a design number.
  static const maxTableRows = 10000;

  /// Most cells in one table row. Not a design number.
  static const maxTableColumns = 100;

  /// Per-block cost limits (task 2.27, security findings TXT-220-1 and
  /// TXT-220-2), enforced by the block normaliser every converter's output
  /// passes through before the cache (`normaliseTextDocument`): an
  /// over-limit block is split into consecutive blocks of its kind, never
  /// truncated. Not design numbers: chosen from the frame time of the real
  /// reader landing on one paragraph on the development Mac (Flutter test
  /// binding; `app/test/features/player/text/paragraph_cost_test.dart`). A
  /// block at all four limits at once lays out in about 28 ms with a screen
  /// reader on, leaving a factor of 3.5 for a slower tablet within 100 ms.
  /// No sample or generated book reaches any of them.
  ///
  /// Most span nodes (runs, breaks, styles, links, nested ones included) in
  /// one block. Before the limits 1,000 spans took 18 ms, 5,000 took 80 ms,
  /// 20,000 took 675 ms and 100,000 took 29 s.
  static const maxSpansPerBlock = 1000;

  /// Most links and note references in one block. With a screen reader on
  /// each is a semantics node whose box is measured on the whole paragraph:
  /// 1,000 links took 121 ms, 5,000 took 2.1 s and 20,000 took 42 s; 100
  /// links cost about 10 ms. A footnoted paragraph has a handful.
  static const maxLinksPerBlock = 100;

  /// Most characters of plain text in one block. Prose lays out in linear
  /// time (50,000 characters took 19 ms, a million 305 ms); a long novel
  /// paragraph is a few thousand characters, and TXT paragraphs are already
  /// split at [txtMaxParagraphChars].
  static const maxCharsPerBlock = 20000;

  /// Longest run of characters with no line-break opportunity in one block:
  /// a "word" the line breaker has to cut by measuring, in time growing with
  /// the square of its length (2,000 characters took 3 ms, 10,000 took
  /// 19 ms, 50,000 took 312 ms and 200,000 took 4.8 s). Longer than any
  /// word or address a book prints in its text.
  static const maxUnbrokenRunChars = 1000;

  /// TXT conversion (task 2.9). None of these are design numbers except the
  /// 80 percent and 5 columns of reflow detection (design D6); the rest are
  /// chosen here. Longest title of a chapter, in characters.
  static const txtMaxTitleChars = 120;

  /// Longest paragraph block before a forced split at a space, in characters.
  static const txtMaxParagraphChars = 10000;

  /// Most line-break rows one paragraph block may hold before a split.
  static const txtMaxRowsPerBlock = 1000;

  /// Share of wrapped lines that must lie within [txtWrapToleranceColumns]
  /// of the same width for the text to count as hard wrapped (design D6).
  static const txtWrapPercent = 80;

  /// The column window of the hard-wrap test (design D6).
  static const txtWrapToleranceColumns = 5;

  /// Fewest wrapped lines needed to call a text hard wrapped.
  static const txtMinWrappedLines = 3;

  /// Longest line (cleaned) that can be a heading.
  static const txtMaxHeadingLineChars = 80;

  /// Score a line needs to be a chapter heading.
  static const txtHeadingThreshold = 6;

  /// Fewest words of text between two headings; closer candidates are a
  /// table of contents or page numbers, not chapters.
  static const txtMinChapterWords = 20;

  /// Fewest headings for a chapter list; fewer gives the single chapter.
  static const txtMinHeadings = 2;

  /// Largest chapter, in characters, before a synthetic section split.
  static const txtMaxSectionChars = 1000000;

  /// Most blocks in one synthetic section.
  static const txtMaxSectionBlocks = 50000;

  /// Title of the single chapter when the caller gives no book title.
  static const txtFallbackTitle = 'Text';

  /// MOBI container reader (task 2.7). None of these are design numbers; the
  /// design (D3) bounds the file at [maxFileBytes] and the parse at
  /// [parseTimeout], and these bound each step inside. The file is always
  /// read with random access, one bounded record at a time, never whole.
  ///
  /// Largest record 0 (PalmDOC, MOBI and EXTH headers) read: 1 MiB. A real
  /// record 0 is a few KiB.
  static const maxMobiHeaderRecordBytes = 1024 * 1024;

  /// Largest compressed text record read: 64 KiB. A real one is at most the
  /// 4096-byte record size plus its trailing entries.
  static const maxMobiTextRecordBytes = 64 * 1024;

  /// Hard ceiling of the uncompressed record size the PalmDOC header may
  /// declare (4096 in every known writer): 32 KiB.
  static const maxMobiRecordSize = 32 * 1024;

  /// Bytes a decompressed text record may run past the declared record size,
  /// for writers that let a record end inside a character.
  static const mobiRecordSlackBytes = 64;

  /// Most decompressed text one book (one MOBI 6 or KF8 part) may hold:
  /// 64 MiB, about 100 times a long novel.
  static const maxMobiTextBytes = 64 * 1024 * 1024;

  /// Largest HUFF or CDIC record read: 256 KiB.
  static const maxMobiHuffRecordBytes = 256 * 1024;

  /// Most HUFF plus CDIC records of a book (real books have a few dozen).
  static const maxMobiHuffRecords = 256;

  /// Most phrases a HUFF/CDIC dictionary may hold.
  static const maxMobiHuffPhrases = 1 << 20;

  /// Largest `bits` value of a CDIC record (phrases per record is at most
  /// `1 << bits`).
  static const maxMobiCdicBits = 16;

  /// Deepest chain of compressed dictionary phrases followed while decoding.
  static const maxMobiHuffDepth = 32;

  /// Most codes decoded (dictionary recursion included) for one text record.
  static const maxMobiHuffCodesPerRecord = 1 << 20;

  /// Most codes decoded for one whole book.
  static const maxMobiHuffCodesPerBook = 1 << 26;

  /// Most bytes of decoded dictionary phrases kept for reuse; past it a
  /// phrase is decoded again each time (still within the code budgets).
  static const maxMobiHuffCacheBytes = 16 * 1024 * 1024;

  /// Most EXTH records read from one header.
  static const maxMobiExthRecords = 1024;

  /// Longest metadata string kept from the EXTH or full name, in bytes.
  static const maxMobiMetadataBytes = 64 * 1024;

  /// Largest image (or other resource) record returned: 16 MiB.
  static const maxMobiResourceBytes = 16 * 1024 * 1024;

  /// Most warnings the MOBI reader reports.
  static const maxMobiWarnings = 50;

  /// MOBI 6 conversion (task 2.8). Not design numbers either: they bound
  /// the markup tokenizer, the table of contents reader and the chapter
  /// split so that hostile markup only ever yields a typed outcome.
  ///
  /// Most markup tokens (tags and text runs) read from one book; past it the
  /// book is converted up to that point and marked cut short.
  static const maxMobiTokens = 16 * 1024 * 1024;

  /// Longest tag read; a `<` whose tag does not end within it is text.
  static const maxMobiTagBytes = 16 * 1024;

  /// Source bytes after which a conversion unit ends at the next point where
  /// no block is open (units are converted one at a time).
  static const mobiSegmentBytes = 256 * 1024;

  /// Source bytes after which a conversion unit ends even inside a block
  /// (only hostile markup keeps a block open this long).
  static const maxMobiSegmentBytes = 1024 * 1024;

  /// Most distinct `filepos` link targets (the anchor table); links past it
  /// are kept as plain text.
  static const maxMobiLinkTargets = 100000;

  /// Most distinct images (`recindex`) referenced.
  static const maxMobiImageReferences = 5000;

  /// Most table of contents entries read (INDX, contents page) and most
  /// page breaks used as chapter boundaries.
  static const maxMobiTocEntries = 5000;

  /// Most INDX data records and CNCX (label) records of the NCX index.
  static const maxMobiIndexRecords = 64;

  /// Bytes after the guide's contents page searched for its links when no
  /// page break ends the page.
  static const maxMobiContentsPageBytes = 1024 * 1024;

  /// Longest chapter title kept, in UTF-16 code units.
  static const maxMobiTitleChars = 200;

  /// KF8 (task 2.24). None of these are design numbers; they bound a
  /// hostile skeleton, fragment or FDST table. Most flows in an FDST record.
  static const maxKf8Flows = 1024;

  /// Most parts (skeleton entries) of a KF8 book.
  static const maxKf8Parts = 10000;

  /// Most fragment entries of a KF8 book.
  static const maxKf8Fragments = 65536;

  /// Most fragments one part may take (each insertion moves the part's
  /// piece list, so this bounds the reassembly cost).
  static const maxKf8FragmentsPerPart = 4096;

  /// A MOBI chapter is split into parts "(2)", "(3)" past these, so each
  /// cached chapter file stays small.
  static const mobiMaxSectionChars = 1000000;
  static const mobiMaxSectionBlocks = 50000;
  static const mobiMaxSectionNodes = 250000;

  /// CSS subset (task 2.23). None of these are design numbers; they bound a
  /// hostile style sheet and the cost of applying it.
  ///
  /// Largest style sheet read: 1 MiB; a larger one is ignored (and reported).
  static const maxStylesheetBytes = 1024 * 1024;

  /// Most style sheet bytes read for one book, `<style>` elements and
  /// `@import`ed sheets included: 4 MiB. Later sheets are ignored.
  static const maxCssBytesPerBook = 4 * 1024 * 1024;

  /// Most rules kept for one book (a rule with a selector list counts once).
  static const maxCssRulesPerBook = 20000;

  /// Most selectors in one rule's list; a rule with more is ignored.
  static const maxCssSelectorsPerRule = 32;

  /// Most compound selectors (parts joined by combinators) in one selector;
  /// a longer selector makes its rule ignored.
  static const maxCssSelectorParts = 8;

  /// Deepest `@import` chain followed.
  static const maxCssImportDepth = 3;

  /// Most `@import` rules followed from one style sheet.
  static const maxCssImportsPerSheet = 8;

  /// Most declarations kept in one rule or `style` attribute.
  static const maxCssDeclarationsPerRule = 64;

  /// Deepest `@media` nesting parsed; deeper blocks are skipped.
  static const maxCssAtRuleDepth = 4;

  /// Most simple selectors (type, class, id) in one selector.
  static const maxCssSimpleSelectors = 16;

  /// Most style sources (`<link>` and `<style>`) one content document
  /// uses; later ones are ignored.
  static const maxCssSourcesPerDocument = 16;

  /// Longest `style` attribute read, in characters.
  static const maxStyleAttributeChars = 4096;

  /// Most selector match steps (candidate rules tried plus ancestors
  /// visited) one chapter may spend; past it the chapter converts with no
  /// styles and a warning.
  static const maxCssMatchSteps = 20000000;

  /// How many CSS pixels one em and one rem are taken to be.
  static const cssEmPixels = 16;

  /// The width, in CSS pixels, 100 percent of a margin or indent is taken
  /// to be.
  static const cssPercentBasePixels = 600;

  /// One indent step, in CSS pixels, and the most steps a block can have.
  static const cssIndentStepPixels = 16;
  static const maxCssIndentSteps = 8;

  /// One vertical spacing step, in CSS pixels, and the most steps.
  static const cssSpacingStepPixels = 8;
  static const maxCssSpacingSteps = 4;

  /// Chapter matching (task 3.2): most characters (code points) of a chapter
  /// title that title normalisation looks at; the rest is ignored. Not a
  /// design number; titles come from untrusted files and plugins.
  static const maxMatchTitleChars = 512;

  /// Most numerals (ordinals) one normalised title records. Not a design
  /// number.
  static const maxMatchTitleOrdinals = 8;

  /// Chapter matching (task 3.7): most chapters per side whose titles are
  /// kept with the stored matches (the rest are ignored, and the matcher's
  /// own limit is far lower). Not a design number.
  static const maxStoredMatchChapters = 5000;

  /// Correction points (task 3.18): most points one audio chapter keeps. A
  /// new point beyond it drops the oldest. Not a design number: a person
  /// marks a handful per chapter; the cap bounds a hostile backup.
  static const maxCorrectionPointsPerChapter = 200;

  /// The very short chapter rule (task 3.19, spec "Estimate boundaries and
  /// fallbacks"): an audio chapter under this many milliseconds (30 s) ...
  static const veryShortChapterMs = 30000;

  /// ... or whose matched text chapter has under this many counted words
  /// shows its start and is never scrolled. Either limit alone triggers the
  /// rule (the spec's "or" read as either-or, the cautious reading).
  static const veryShortChapterWords = 100;

  /// The archive limits above as the zip reader's limits object, so the
  /// shared zip reader enforces the design's numbers (the other fields keep
  /// the reader's defaults).
  static const zipLimits = ZipImportLimits(
    maxEntries: maxArchiveEntries,
    maxEntryBytes: maxArchiveEntryBytes,
    maxTotalBytes: maxArchiveExpansionBytes,
    maxCompressionRatio: maxCompressionRatio,
  );
}
