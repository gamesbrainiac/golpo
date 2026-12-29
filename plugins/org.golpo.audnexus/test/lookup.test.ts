// What is searched, how sure a match is and in which order the candidates come (MET-401).
import { describe, expect, it } from 'vitest';
import { isbn13 } from '../src/isbn.js';
import { searchTexts } from '../src/lookup.js';
import { similarity, withoutEditionNote } from '../src/match.js';
import { answer, book, session, url } from './support.js';

const DRACULA = { title: 'Dracula', authors: ['Bram Stoker'] };

const SAMPLES: [string, string][] = [
  ['Dracula', 'Bram Stoker'],
  ['Pride and Prejudice', 'Jane Austen'],
  ['The Adventures of Sherlock Holmes', 'Arthur Conan Doyle'],
  ['The Wonderful Wizard of Oz', 'L. Frank Baum'],
  ['The Secret Garden', 'Frances Hodgson Burnett'],
  ['Moby Dick', 'Herman Melville'],
  ['A Princess of Mars', 'Edgar Rice Burroughs'],
  ['The Time Machine', 'H. G. Wells'],
  ['Crime and Punishment', 'Fyodor Dostoevsky'],
];

describe('the recorded titles', () => {
  it.each(SAMPLES)('finds %s by %s with narrators and a length', async (title, author) => {
    const s = await session();
    const found = await s.lookup({ title, authors: [author] });
    expect(s.urls()).toEqual([url(`${title} ${author}`)]);
    expect(found.length).toBeGreaterThan(1);
    expect(found.length).toBeLessThanOrEqual(10);
    expect(found[0].confidence).toBeCloseTo(0.95, 12);
    expect(found[0].title.toLowerCase()).toBe(title.toLowerCase());
    for (const c of found) {
      expect(c.confidence).toBeLessThanOrEqual(0.95);
      expect(c.narrators.length).toBeGreaterThan(0);
      expect(c.durationSeconds).toBeGreaterThan(0);
      expect(c.availability).toBe('free');
    }
    const scores = found.map((c) => c.confidence);
    expect(scores).toEqual([...scores].sort((a, b) => b - a));
  });

  it('has the series where the service names one', async () => {
    const series = [];
    for (const [title, author] of SAMPLES) {
      const found = await (await session()).lookup({ title, authors: [author] });
      if (found.some((c) => c.confidence > 0.9 && c.series !== undefined)) series.push(title);
    }
    expect(series).toEqual(['Pride and Prejudice', 'The Adventures of Sherlock Holmes', 'The Wonderful Wizard of Oz', 'A Princess of Mars']);
  });
});

describe('the order', () => {
  it('does not put the first hit first: the new dramatisation of Dracula comes after the readings', async () => {
    const found = await (await session()).lookup(DRACULA);
    const dramatised = found.findIndex((c) => c.id === 'B0H956N76W');
    expect(dramatised).toBeGreaterThan(3);
    expect(found[0]).toMatchObject({ title: 'Dracula', authors: ['Bram Stoker'] });
    expect(new Set(found.map((c) => c.durationSeconds)).size).toBeGreaterThan(5);
  });

  it('puts equal matches with a length before one without, and whole readings before adaptations', async () => {
    const s = await session(
      answer(url('Same Test Author'), 200, {
        json: [book(1, { runtimeLengthMin: 0 }), book(2, { formatType: 'original_recording' }), book(3), book(4, { formatType: 'abridged' }), book(5)],
      }),
    );
    expect((await s.byTitle('Same')).map((c) => c.id)).toEqual(['B000000003', 'B000000005', 'B000000002', 'B000000004', 'B000000001']);
  });

  it('keeps 10 at most and leaves out records without an id or a title and repeated ids', async () => {
    const list = [{ title: 'Same' }, book(1, { title: ' ' }), 'x', null, book(2), book(2), ...Array.from({ length: 12 }, (_, i) => book(i + 3))];
    const found = await (await session(answer(url('Same Test Author'), 200, { json: list }))).byTitle('Same');
    expect(found.map((c) => c.id)).toEqual(Array.from({ length: 10 }, (_, i) => `B${String(i + 2).padStart(9, '0')}`));
  });
});

describe('the confidence', () => {
  it('is 1 only for the record with the ISBN of the query, as ISBN-13 or ISBN-10, and the ISBN is not sent', async () => {
    for (const isbn of ['9781405607797', '978-1-4056-0779-7', '1405607793']) {
      const s = await session();
      const found = await s.lookup({ ...DRACULA, isbn });
      expect(found[0]).toMatchObject({ id: 'B002UZKUAS', confidence: 1, narrators: ['Greg Wise'] });
      expect(found.filter((c) => c.confidence === 1)).toHaveLength(1);
      expect(s.urls()).toEqual([url('Dracula Bram Stoker')]);
    }
  });

  it('takes no notice of an ISBN with a wrong check digit or one that no record has', async () => {
    const plain = await (await session()).lookup(DRACULA);
    for (const isbn of ['9781405607798', '9780141439846']) expect(await (await session()).lookup({ ...DRACULA, isbn })).toEqual(plain);
  });

  it('is 1 for the ASIN of the query', async () => {
    const found = await (await session()).lookup({ ...DRACULA, asin: 'b09jkxrt5v' });
    expect(found[0]).toMatchObject({ id: 'B09JKXRT5V', confidence: 1 });
  });

  it('is low for another title or author, and stays below the exact one for an edition note', async () => {
    const list = [
      book(1),
      book(2, { title: 'Same (Classics Edition)' }),
      book(3, { title: 'Same (Spanish Edition)' }),
      book(4, { title: 'Quite Another Book' }),
      book(5, { authors: [{ name: 'Xyz Qwk' }] }),
      book(6, { title: 'Same', subtitle: 'A Story' }),
    ];
    const s = await session(answer(url('Same Test Author'), 200, { json: list }));
    const by = new Map((await s.byTitle('Same')).map((c) => [c.id, c.confidence]));
    expect(by.get('B000000001')).toBeCloseTo(0.95, 12);
    expect(by.get('B000000006')).toBeCloseTo(0.95, 12);
    expect(by.get('B000000002')).toBeCloseTo(0.95 * (0.7 * 0.95 + 0.3), 12);
    for (const n of [3, 4, 5]) expect(by.get(`B00000000${n}`)).toBeLessThan(0.8);
  });

  it('finds a title that the file writes with its subtitle', async () => {
    const s = await session(answer(url('Same: A Story Test Author'), 200, { json: [book(1, { subtitle: 'A Story' })] }));
    expect((await s.byTitle('Same: A Story'))[0].confidence).toBeCloseTo(0.95, 12);
  });

  it('is below 0.8 without an author', async () => {
    const s = await session(answer(url('Same'), 200, { json: [book(1)] }));
    expect((await s.lookup({ title: 'Same', authors: [] }))[0].confidence).toBeCloseTo(0.95 * 0.7, 12);
  });

  it('compares the longest texts within the time of a call', async () => {
    const long = 'ab cd '.repeat(50).trim();
    const list = Array.from({ length: 10 }, (_, i) => book(i, { title: `x${long}`.slice(0, 300), subtitle: long, authors: Array.from({ length: 20 }, (_, k) => ({ name: `${k} ${'n'.repeat(190)}` })) }));
    const author = 'm'.repeat(200);
    const s = await session(answer(url(`${long} ${author}`), 200, { json: list }));
    expect(await s.lookup({ title: long, authors: [author] })).toHaveLength(10);
  });
});

describe('the searches', () => {
  it('sends the title and the first author, nothing else', async () => {
    const s = await session(answer(url("It's (Same)! Test Author"), 200, { json: [book(1)] }));
    await s.lookup({ title: "It's  (Same)!", authors: ['Test Author', 'Second Author'], isbn: '9781405607797', asin: 'B002UZKUAS' });
    expect(s.urls()).toEqual(['https://api.audnex.us/books/search?q=It%27s%20%28Same%29%21%20Test%20Author&region=us']);
    expect(s.host.calls.filter((c) => c.member === 'fetch').map((c) => c.args[1])).toEqual([{ responseType: 'text' }]);
  });

  it('asks a second time when the first finds nothing, and never a third time', async () => {
    const s = await session();
    expect(await s.lookup({ title: 'zzzqx nosuchbook', authors: ['Nobody Atall'] })).toEqual([]);
    expect(s.urls()).toEqual([url('zzzqx nosuchbook Nobody Atall'), url('zzzqx nosuchbook')]);
  });

  it('uses what the second search finds', async () => {
    const s = await session([...answer(url('Same: A Story (Unabridged) Test Author'), 200, { json: [] }), ...answer(url('Same Test Author'), 200, { json: [book(1)] })]);
    expect(await s.byTitle('Same: A Story (Unabridged)')).toHaveLength(1);
    expect(s.urls()).toHaveLength(2);
  });

  it.each([
    ['Dracula', 'Bram Stoker', ['Dracula Bram Stoker', 'Dracula']],
    ['Dracula', undefined, ['Dracula']],
    ['Dracula (Unabridged)', 'Bram Stoker', ['Dracula (Unabridged) Bram Stoker', 'Dracula Bram Stoker']],
    ['Moby Dick: or the Whale', 'Herman Melville', ['Moby Dick: or the Whale Herman Melville', 'Moby Dick Herman Melville']],
    [': ', '', [':']],
    [' ', ' ', []],
  ])('search texts of %j by %j', (title, author, expected) => {
    expect(searchTexts(title, author)).toEqual(expected);
  });

  it('asks the region of the setting', async () => {
    const s = await session(undefined, 'de');
    const found = await s.lookup(DRACULA);
    expect(s.urls()).toEqual([url('Dracula Bram Stoker', 'de')]);
    expect(found[0]).toMatchObject({ language: 'de' });
  });
});

describe('texts and numbers', () => {
  it('compares without case, accents and punctuation', () => {
    expect(similarity('Drácula!', 'dracula')).toBe(1);
    expect(similarity('abcd', 'abxd')).toBe(0.75);
    expect(similarity('', '')).toBe(1);
    expect(similarity('abc', '')).toBe(0);
    expect(similarity(`${'a'.repeat(250)}b`, 'a'.repeat(250))).toBeLessThan(1);
  });

  it('cuts edition notes, but no other brackets', () => {
    expect(withoutEditionNote('The Time Machine (AmazonClassics Edition)')).toBe('The Time Machine');
    expect(withoutEditionNote('Dracula [Unabridged]')).toBe('Dracula');
    expect(withoutEditionNote('Crime and Punishment [Russian Edition]')).toBe('Crime and Punishment [Russian Edition]');
    expect(withoutEditionNote('Dracula (Part 1)')).toBe('Dracula (Part 1)');
    expect(withoutEditionNote('(Unabridged)')).toBe('(Unabridged)');
  });

  it('checks ISBNs', () => {
    expect(isbn13('978-1-4056-0779-7')).toBe('9781405607797');
    expect(isbn13('080442957x')).toBe('9780804429573');
    for (const bad of [undefined, '', '9781405607798', '1405607794', '123']) expect(isbn13(bad)).toBeUndefined();
  });
});
