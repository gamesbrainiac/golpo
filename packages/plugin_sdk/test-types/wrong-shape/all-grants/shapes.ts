// Every grant, so the host members are all there; what is wrong here are the data shapes a plugin
// returns and members that host API 1.0 does not have.
import type {
  AccountSummary,
  AcquireResult,
  BookDetails,
  BookItem,
  DownloadDescriptor,
  MetadataCandidate,
  ProgressEntry,
  SearchPage,
  TextDownloadDescriptor,
  TextItem,
} from '@golpoaudio/plugin-sdk';

const ok: BookItem = { id: 'a', title: 'T', authors: [], availability: 'owned' };

export const items: BookItem[] = [
  // @wrong: 'title' is missing
  { id: 'a', authors: [], availability: 'free' },
  // @wrong: 'id' is missing
  { title: 'T', authors: [], availability: 'free' },
  // @wrong: 'authors' is missing
  { id: 'a', title: 'T', availability: 'free' },
  // @wrong: 'availability' is missing
  { id: 'a', title: 'T', authors: [] },
  // @wrong: not assignable to type 'Availability'
  { id: 'a', title: 'T', authors: [], availability: 'paid' },
  // @wrong: not assignable to type 'Availability'
  { id: 'a', title: 'T', authors: [], availability: 3 },
  // @wrong: 'price' does not exist
  { id: 'a', title: 'T', authors: [], availability: { credits: 1, price: 4.99 } },
  // @wrong: 'price' does not exist
  { id: 'a', title: 'T', authors: [], availability: { price: 4.99 } },
  // @wrong: not assignable to type 'number'
  { id: 'a', title: 'T', authors: [], availability: { credits: '3' } },
  // @wrong: 'string' is not assignable to type 'readonly string[]'
  { id: 'a', title: 'T', authors: 'A. Author', availability: 'free' },
  // @wrong: 'string' is not assignable to type 'Optional<number>'
  { id: 'a', title: 'T', authors: [], availability: 'free', durationSeconds: '3600' },
  // @wrong: not assignable to type 'string'
  { id: 7, title: 'T', authors: [], availability: 'free' },
  // @wrong: 'cover' does not exist
  { id: 'a', title: 'T', authors: [], availability: 'free', cover: 'https://x.example.org/c.jpg' },
];

export const searchPage: SearchPage[] = [
  // @wrong: 'items' is missing
  { nextPage: 'p2' },
  // @wrong: 'number' is not assignable to type 'Optional<string>'
  { items: [ok], nextPage: 2 },
  // @wrong: is missing the following properties
  { items: ok },
  // @wrong: 'next' does not exist
  { items: [ok], next: 'p2' },
];

export const details: BookDetails[] = [
  // @wrong: 'Date' is not assignable to type 'Optional<string>'
  { ...ok, releaseDate: new Date() },
  // @wrong: 'string' is not assignable to type 'Optional<number>'
  { ...ok, sizeBytes: '412000000' },
  // @wrong: 'Date' is not assignable to type 'Optional<string>'
  { ...ok, sampleUrl: new Date() },
  // @wrong: 'true' is not assignable to type 'Optional<number>'
  { ...ok, sizeBytes: true },
  // @wrong: not assignable to type 'AcquireMethod'
  { ...ok, acquireMethods: ['buy'] },
  // @wrong: 'name' is missing
  { ...ok, series: { position: 2 } },
  // @wrong: 'title' is missing
  { ...ok, chapters: [{ durationSeconds: 60 }] },
  // @wrong: 'number' is not assignable to type 'Optional<string>'
  { ...ok, language: 5 },
];

export const candidates: MetadataCandidate[] = [
  // @wrong: 'confidence' is missing
  { ...ok },
  // @wrong: not assignable to type 'number'
  { ...ok, confidence: 'high' },
];

export const accounts: AccountSummary[] = [
  // @wrong: not assignable to type 'boolean'
  { signedIn: 'yes' },
  // @wrong: 'signedIn' is missing
  { displayName: 'A' },
  // @wrong: 'string' is not assignable to type 'Optional<number>'
  { signedIn: true, creditBalance: '3' },
];

export const acquired: AcquireResult[] = [
  // @wrong: not assignable to type
  { status: 'done' },
  // @wrong: 'status' is missing
  {},
  // @wrong: 'cost' does not exist
  { status: 'owned', cost: 1 },
];

export const progress: ProgressEntry[] = [
  // @wrong: not assignable to type 'string'
  { bookId: 'a', positionSeconds: 3, finished: false, updatedAt: new Date() },
  // @wrong: not assignable to type 'number'
  { bookId: 'a', positionSeconds: '3', finished: false, updatedAt: '2026-01-01T00:00:00Z' },
  // @wrong: 'finished' is missing
  { bookId: 'a', positionSeconds: 3, updatedAt: '2026-01-01T00:00:00Z' },
];

export const downloads: DownloadDescriptor[] = [
  // @wrong: 'files' is missing
  { expiresAt: '2030-01-01T00:00:00Z' },
  // @wrong: 'mimeType' is missing
  { files: [{ url: 'https://cdn.example.org/a', sizeBytes: 1 }] },
  // @wrong: not assignable to type 'number'
  { files: [{ url: 'https://cdn.example.org/a', sizeBytes: '1', mimeType: 'audio/mpeg' }] },
  // @wrong: not assignable to type
  { files: [], contentKey: { scheme: 'rot13', key: 'a', iv: 'b' } },
  // @wrong: not assignable to type
  { files: [], contentKey: { scheme: 'aes-256-gcm', key: 'a' } },
  // @wrong: not assignable to type
  { files: [], contentKey: { scheme: 'aes-256-gcm', key: 'a', iv: 'b', perFile: true } },
  // @wrong: not assignable to type
  { files: [], contentKey: { scheme: 'aes-256-ctr', key: 5, iv: 'b' } },
  // @wrong: not assignable to type 'string'
  { files: [{ url: 'https://cdn.example.org/a', sizeBytes: 1, mimeType: 'audio/mpeg', headers: { 'X-N': 1 } }] },
];

export const texts: TextItem[] = [
  // @wrong: not assignable to type 'null | undefined'
  { id: 't', title: 'T', authors: [], formats: [{ format: 'txt' }], availability: 'free' },
  // @wrong: not assignable to type 'TextFormat'
  { id: 't', title: 'T', authors: [], formats: [{ format: 'pdf' }] },
  // @wrong: 'formats' is missing
  { id: 't', title: 'T', authors: [] },
  // @wrong: not assignable to type 'null | undefined'
  { id: 't', title: 'T', authors: [], formats: [{ format: 'epub' }], price: 3 },
];

export const textDownloads: TextDownloadDescriptor[] = [
  // @wrong: 'format' is missing
  { file: { url: 'https://cdn.example.org/t.epub' } },
  // @wrong: not assignable to type 'TextFormat'
  { file: { url: 'https://cdn.example.org/t.pdf' }, format: 'pdf' },
  // @wrong: 'files' does not exist
  { files: [{ url: 'https://cdn.example.org/t.epub' }], format: 'epub' },
  // @wrong: not assignable to type
  { file: { url: 'https://cdn.example.org/t.epub' }, format: 'epub', contentKey: {} },
];

export function notInThisApi(): void {
  // @wrong: Property 'get' does not exist
  void host.fetch.get('https://api.example.org/v1');
  // @wrong: Property 'http' does not exist
  void host.http;
  // @wrong: Property 'timers' does not exist
  void host.timers;
  // @wrong: Property 'getToken' does not exist
  void host.auth.getToken;
  // @wrong: Property 'delete' does not exist
  void host.secureStorage.delete;
}
