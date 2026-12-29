// The fields of a candidate (MET-401).
import { describe, expect, it } from 'vitest';
import { plainText } from '../src/plain-text.js';
import { coverUrl, durationSeconds, languageTag, readRecord, releaseDate, series } from '../src/record.js';
import { book, session } from './support.js';

describe('a record', () => {
  it('gives every field of a recorded book', async () => {
    const found = await (await session()).lookup({ title: 'A Princess of Mars', authors: ['Edgar Rice Burroughs'] });
    const { coverUrl: cover, ...rest } = found.find((c) => c.id === 'B0048F5X8C');
    expect(cover).toMatch(/^https:\/\/m\.media-amazon\.com\/images\/I\/invented-\d+\.jpg$/);
    expect(rest).toEqual({
      id: 'B0048F5X8C',
      title: 'A Princess of Mars',
      authors: ['Edgar Rice Burroughs'],
      narrators: ['William Dufris'],
      availability: 'free',
      confidence: expect.closeTo(0.95, 12),
      durationSeconds: 441 * 60,
      description: expect.stringMatching(/^Invented text \d+\.\n\nIt stands where the publisher's text was\.$/),
      publisher: 'Blackstone Publishing',
      releaseDate: '2010-10-22',
      language: 'en',
      series: { name: 'Barsoom', position: 1 },
    });
  });

  it('leaves out what the service does not know', async () => {
    const [c] = await (await session()).byTitle('Synthetic Sparse Record');
    expect(Object.keys(c).sort()).toEqual(['authors', 'availability', 'confidence', 'id', 'title']);
  });

  it('drops ratings, ids of people and people who only have a role', () => {
    const record = readRecord(
      book(1, {
        rating: '4.9',
        ratings: { value: '4.9' },
        authors: [{ asin: 'B00G0WYW92', name: 'A. Writer' }, { name: 'B. Person - translator' }, { name: 'C. Person — Other' }, { name: 'A. Writer' }],
        narrators: [{ name: 'D. Reader' }, { name: 'E. Reader - Introduction' }, { name: '' }, 7],
      }),
    )!;
    expect(record.authors).toEqual(['A. Writer']);
    expect(record.details.narrators).toEqual(['D. Reader', 'E. Reader']);
    expect(JSON.stringify(record)).not.toMatch(/4\.9|B00G0WYW92/);
    expect(readRecord(book(1, { authors: [{ name: 'B. Person - editor' }] }))!.authors).toEqual(['B. Person']);
    expect(readRecord(book(1, { authors: [{ name: 'Jean-Paul Sartre' }] }))!.authors).toEqual(['Jean-Paul Sartre']);
  });

  it('falls back to the short description', () => {
    expect(readRecord(book(1, { summary: '<p> </p>', description: 'Short &amp; plain' }))!.details.description).toBe('Short & plain');
  });

  it.each([null, 5, [], {}, { asin: 'short', title: 'T' }, { asin: 'B000000001' }])('is nothing for %j', (raw) => {
    expect(readRecord(raw)).toBeUndefined();
  });
});

describe('fields', () => {
  it('reads the day of a release date', () => {
    expect(releaseDate('2021-05-04T00:00:00.000Z')).toBe('2021-05-04');
    expect(releaseDate('2021-05-04')).toBe('2021-05-04');
    for (const bad of ['', '2200-01-01T00:00:00.000Z', '2021-13-04T00:00:00.000Z', 'soon', 5, null]) expect(releaseDate(bad)).toBeUndefined();
  });

  it('reads names of languages', () => {
    expect(languageTag('English')).toBe('en');
    expect(languageTag('mandarin_chinese')).toBe('zh');
    for (const bad of ['klingon', 'constructor', '', undefined]) expect(languageTag(bad)).toBeUndefined();
  });

  it('takes covers only from the picture host of the manifest', () => {
    expect(coverUrl('https://m.media-amazon.com/images/I/x.jpg')).toBe('https://m.media-amazon.com/images/I/x.jpg');
    for (const bad of ['http://m.media-amazon.com/x.jpg', 'https://m.media-amazon.com.example.org/x.jpg', 'https://example.org/x.jpg', 'https://m.media-amazon.com/a b.jpg', '', null]) {
      expect(coverUrl(bad)).toBeUndefined();
    }
  });

  it('reads a series with a single number', () => {
    expect(series({ asin: 'B007D0J4H0', name: 'Barsoom', position: '1' })).toEqual({ name: 'Barsoom', position: 1 });
    expect(series({ name: 'S', position: '2.5' })).toEqual({ name: 'S', position: 2.5 });
    for (const position of ['1-3', '', 'one', '-1', '999999', undefined, null]) expect(series({ name: 'S', position })).toEqual({ name: 'S' });
    for (const bad of [undefined, null, {}, { name: ' ' }, 'S']) expect(series(bad)).toBeUndefined();
  });

  it('gives the length in seconds', () => {
    expect(durationSeconds(441)).toBe(26460);
    for (const bad of [0, -1, Number.NaN, 1e9, '441', undefined]) expect(durationSeconds(bad)).toBeUndefined();
  });
});

describe('plain text', () => {
  it.each([
    ['<p>One <i>two</i></p> <p>Three<br />four</p>', 'One two\n\nThree\nfour'],
    ['<ul><li>a</li><li>b</li></ul>', '• a\n• b'],
    ['Plain, with 1 < 2 and 3 > 2.', 'Plain, with 1 < 2 and 3 > 2.'],
    ['&lt;b&gt; stays text, &quot;so&quot; &#8217; &#x2019; &amp;amp; &unknown; &constructor;', '<b> stays text, "so" ’ ’ &amp; &unknown; &constructor;'],
    ['a&#0;b&#55296;c&#9999999;d', 'a b c d'],
    ['<!-- x --><a href="https://shop.example.org/?a=1&amp;b=2">word</a>', 'word'],
  ])('%s', (html, expected) => {
    expect(plainText(html, 1000)).toBe(expected);
  });

  it('is cut to its limit and stays quick on broken HTML', () => {
    expect(Array.from(plainText('😀'.repeat(50), 10)!)).toHaveLength(10);
    const start = Date.now();
    for (const piece of ['<', '<p ', '&#', '\n ', '<a <b ']) plainText(piece.repeat(20_000), 10_000);
    expect(Date.now() - start).toBeLessThan(2000);
    for (const bad of [undefined, null, 5, '', '<p></p>']) expect(plainText(bad, 10)).toBeUndefined();
  });
});
