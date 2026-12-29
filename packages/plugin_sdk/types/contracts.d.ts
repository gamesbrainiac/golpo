// The data shapes a plugin's entry points return, host API 1.0 and later (host-api-v1.md section 4).
//
// The host validates every result (`packages/golpo_core/lib/src/plugins/contracts/`): an invalid
// required field rejects the whole result with `plugin-fault` reason `invalid-output` (or
// `invalid-descriptor` for a download descriptor), an invalid optional field is dropped and logged.
// The bounds are in the doc comments and are not expressible as types, so these types catch the wrong
// shape, not an out-of-range value. A required field must not be missing or `null`; an optional field
// may be left out, `undefined` or `null` (`null` counts as absent). Unknown fields are ignored by the
// host, but an object literal with one is a compile error here, to catch a misspelt name.
//
// This file is the data half of the entry-point types: `types/entry-points.d.ts` takes the
// arguments, the entry-point signatures and the capability gating, and uses these as results.
//
// Strings are display text: the host removes control, bidi and format characters and turns tabs and
// line breaks into spaces. Ids are opaque, 1 to 256 characters, and must not change when cleaned.

/** A value that may be left out: absent, `undefined` or `null` all mean "not given". */
export type Optional<T> = T | null | undefined;

// ---------------------------------------------------------------------------
// Search (4.1, 4.2).

/**
 * What a title costs the user: `owned`, `free`, or an exact number of credits (an integer from 1 to
 * 1000). A price in money is not supported: an object with a `price` key drops the item.
 */
export type Availability = 'owned' | 'free' | { readonly credits: number };

/** One title in a search result; also the base of details and metadata candidates. */
export interface BookItem {
  /** Opaque, 1 to 256 characters. A duplicate id in one result drops the later item. */
  id: string;
  /** Display text, at most 300 code points (`titleMaxLength`). */
  title: string;
  /** At most 20 names (`maxPeople`) of at most 200 code points (`personNameMaxLength`); names beyond 20 are cut. */
  authors: readonly string[];
  /** The names of the narrators, with the limits of `authors`. */
  narrators?: Optional<readonly string[]>;
  /** An integer from 0 to 31536000 (`maxDurationSeconds`). */
  durationSeconds?: Optional<number>;
  /** HTTPS, printable ASCII, at most 2048 characters, no user info, default port. */
  coverUrl?: Optional<string>;
  /** What the title costs the user. */
  availability: Availability;
  /**
   * Since API 1.4. Your own short tags for the title, such as `M4B` or `MP3`, shown beside the app's badges. At most 3
   * (`maxItemTags`) of at most 16 code points (`itemTagMaxLength`), one line of plain text each. A bad tag is dropped,
   * never cut, and the item stays: an empty or longer one, a repeat (ignoring case), one that reads like a badge of the
   * app (`Play`, `Owned`, `In library`, `In your library`, `Free`, `Free text`, anything with `credit`), and one that
   * names a price or a currency. The app drops the whole list when the manifest declares an earlier `apiVersion`.
   */
  tags?: Optional<readonly string[]>;
}

/** What `search` resolves to. At most 100 valid items are kept. */
export interface SearchPage {
  /** The titles of this page. */
  items: readonly BookItem[];
  /** An opaque token of 1 to 512 characters (`pageTokenMaxLength`) for the next page; leave it out on the last page. */
  nextPage?: Optional<string>;
}

// ---------------------------------------------------------------------------
// Details and metadata (4.3, 4.4).

/** The series of a title. */
export interface Series {
  /** Display text, at most 200 code points. */
  name: string;
  /** A number from 0 to 100000. */
  position?: Optional<number>;
}

/** A chapter. A list with more than 1000 chapters, or with one bad chapter, is dropped as a whole. */
export interface Chapter {
  /** Display text, at most 300 code points. */
  title: string;
  /** An integer from 0 to 31536000. */
  durationSeconds?: Optional<number>;
}

/** How a title can be obtained: `free`, or `credit` (the user confirms the cost the item's `availability` reports). */
export type AcquireMethod = 'free' | 'credit';

/**
 * What `getDetails` resolves to: the item, with an `id` equal to the requested id (else the whole
 * result is rejected with `id-mismatch`), and these optional fields. An invalid optional field is
 * dropped alone; the plugin is not faulted.
 */
export interface BookDetails extends BookItem {
  /** At most 10000 code points. */
  description?: Optional<string>;
  /** At most 200 code points. */
  publisher?: Optional<string>;
  /** `YYYY`, `YYYY-MM` or `YYYY-MM-DD`. */
  releaseDate?: Optional<string>;
  /** A canonical BCP 47 tag of at most 35 characters. */
  language?: Optional<string>;
  /** The series the title belongs to. */
  series?: Optional<Series>;
  /** The chapters, at most 1000 (`maxChapters`). */
  chapters?: Optional<readonly Chapter[]>;
  /**
   * The address of an audio sample: `https`, at most 2048 characters, printable ASCII, no user info, default
   * port, and a host that matches `permissions.network` (a host outside it drops the field).
   */
  sampleUrl?: Optional<string>;
  /** The total size of the download in bytes: an exact integer from 0 to 9007199254740991. */
  sizeBytes?: Optional<number>;
  /** At most 16 entries are read; `credit` shows the confirm-and-acquire flow. */
  acquireMethods?: Optional<readonly AcquireMethod[]>;
}

/** One candidate of `lookupMetadata`: an item with the details fields and a confidence. At most 10 are kept, sorted by `confidence`. */
export interface MetadataCandidate extends BookDetails {
  /** A number from 0 to 1. */
  confidence: number;
}

// ---------------------------------------------------------------------------
// Account and acquire (4.5, 4.7).

/**
 * What `getAccount` resolves to (and `signIn` may). With `signedIn: false` the other fields are
 * ignored. Report `creditBalance` in every signed-in answer, from live account data, as an integer
 * number of credits: the host compares it with what the user confirmed and suspends the plugin on a drop
 * it cannot explain.
 */
export interface AccountSummary {
  /** Whether the user has a session. With `false` the other fields are ignored. */
  signedIn: boolean;
  /** Display text, at most 200 code points. */
  displayName?: Optional<string>;
  /** An integer, 0 or more. */
  creditBalance?: Optional<number>;
  /** An integer, 0 or more. */
  ownedCount?: Optional<number>;
}

/** What `acquire` resolves to. The cost and the balance cannot be reported here. */
export interface AcquireResult {
  /** `owned` when the title is now the user's, `pending` when the store has not finished yet. */
  status: 'owned' | 'pending';
}

// ---------------------------------------------------------------------------
// Progress (4.6).

/** One reading position. */
export interface ProgressEntry {
  /** An opaque id, distinct within one call. */
  bookId: string;
  /** A finite number from 0 to 31536000. */
  positionSeconds: number;
  /** Whether the user finished the book. */
  finished: boolean;
  /** RFC 3339 with `Z` or an offset, at most 40 characters, year 1000 to 2999, at most one day ahead of the host clock. */
  updatedAt: string;
}

/** What `pushProgress` resolves to: an integer from 0 up to the number of entries pushed. */
export interface PushProgressResult {
  /** How many of the pushed entries the store accepted. */
  accepted: number;
}

// ---------------------------------------------------------------------------
// Download descriptors (4.8, 4.10).

/** The content key schemes: `aes-128-ctr` (16-byte key, 16-byte IV), `aes-256-ctr` (32, 16), `aes-256-gcm` (32, 12, 16-byte tag). Case-sensitive. */
export type ContentKeyScheme = 'aes-128-ctr' | 'aes-256-ctr' | 'aes-256-gcm';

/** The fields every content key has. Key and IVs are standard base64 (RFC 4648, with padding) of exactly the scheme's length, and are registered as secrets. */
export interface ContentKeyBase {
  /** The cipher scheme. */
  scheme: ContentKeyScheme;
  /** The key, standard base64 of the scheme's key length. */
  key: string;
}

/**
 * How the files are encrypted. Either one IV for all files (`iv`), or every file carries its own `iv` and
 * `perFile` is `true` (and `iv` is left out here). An unknown scheme fails with `unsupported-cipher`.
 */
export type ContentKey =
  | (ContentKeyBase & { iv: string; perFile?: false | null | undefined })
  | (ContentKeyBase & { perFile: true; iv?: null | undefined });

/** Request headers the host sends for a file. At most 16; names are tokens of at most 64 characters, unique ignoring case, values visible ASCII of at most 4096 characters; host-owned and `proxy-*` names are refused. */
export interface DescriptorHeaders {
  readonly [name: string]: string;
}

/** One file of an audio download. */
export interface DownloadFile {
  /** HTTPS, on `permissions.network`; no two files share a URL. */
  url: string;
  /** An integer from 1 to 68719476736 (17 or more with `aes-256-gcm`); all files together stay within the maximum. */
  sizeBytes: number;
  /** `type/subtype`, lower case, at most 255 characters. */
  mimeType: string;
  /** Exactly 64 lower-case hex digits: the SHA-256 of the file as served. */
  sha256?: Optional<string>;
  /** Request headers the host sends for this file. */
  headers?: Optional<DescriptorHeaders>;
  /** Base64 of the cipher's IV length; only when the content key has `perFile: true`. */
  iv?: Optional<string>;
}

/**
 * What `getDownload` resolves to. All or nothing: any problem (except `chapters`, which is dropped
 * alone) rejects the descriptor with `plugin-fault` reason `invalid-descriptor`.
 */
export interface DownloadDescriptor {
  /** 1 to 1000 files. */
  files: readonly DownloadFile[];
  /** The chapters of the download, at most 1000 (`maxChapters`). */
  chapters?: Optional<readonly Chapter[]>;
  /** How the files are encrypted; leave it out for plain files. */
  contentKey?: Optional<ContentKey>;
  /** RFC 3339: when the descriptor needs a refresh. Within 60 seconds of a transfer start the host calls `getDownload` again first. */
  expiresAt?: Optional<string>;
}

// ---------------------------------------------------------------------------
// Texts (4.9, 4.10).

/**
 * The text formats, always lower case: `epub` (an EPUB book), `mobi` (a Kindle file) and `txt` (plain text). Any
 * other value is refused: in a `formats` entry the entry is removed, in a descriptor the whole descriptor is rejected.
 */
export type TextFormat = 'epub' | 'mobi' | 'txt';

/**
 * One format a text is offered in. A repeated format is removed (the first entry stays); at most 16 entries
 * (`maxTextFormatEntries`) are read, and an entry that is not valid is removed while the item is kept.
 */
export interface TextFormatOffer {
  /** The format on offer. */
  format: TextFormat;
  /** The size of the file in bytes, a non-negative integer. A value that is not one is ignored (the size is unknown) and the entry is kept. */
  sizeBytes?: Optional<number>;
  /** Display text, at most 100 characters (`textFormatLabelMaxLength`), such as "EPUB with images". An invalid label is dropped and the entry is kept. */
  label?: Optional<string>;
}

/**
 * One text of `searchTexts`. It has no price or credit cost: `availability` and `price` must not be given (any
 * non-null value drops the item). An item without a valid `id`, `title`, `authors` or `formats` is dropped; unknown fields are ignored.
 */
export interface TextItem {
  /** Opaque, 1 to 256 characters; it is passed back as the `id` of `getTextDownload`. The ids of one page are distinct. */
  id: string;
  /** Display text, at most 300 code points (`titleMaxLength`). */
  title: string;
  /** At most 20 names (`maxPeople`) of at most 200 code points (`personNameMaxLength`). The list may be empty. */
  authors: readonly string[];
  /** A BCP 47 tag; the host keeps it in canonical case. A tag that is not valid is dropped and the item is kept. */
  language?: Optional<string>;
  /** The formats the text is offered in. At least one valid entry is needed, else the item is dropped. */
  formats: readonly TextFormatOffer[];
  /** Must not be given: a text has no availability. A non-null value drops the item (`unsupported-availability`). */
  availability?: null | undefined;
  /** Must not be given: a text has no price. A non-null value drops the item (`unsupported-availability`). */
  price?: null | undefined;
}

/** What `searchTexts` resolves to. At most 100 items are kept (`maxTextSearchItems`); the rest are cut and the result is not a fault. */
export interface TextSearchPage {
  /** The texts of this page, at most 100 (`maxTextSearchItems`). */
  items: readonly TextItem[];
  /** An opaque token of 1 to 512 characters (`pageTokenMaxLength`) for the next page; leave it out on the last page. The host keeps no paging state. */
  nextPage?: Optional<string>;
}

/** The one file of a text download. */
export interface TextDownloadFile {
  /** HTTPS, on a host of `permissions.network`; the host refuses any other URL and rejects the descriptor. */
  url: string;
  /** An integer from 1 to 104857600 (100 MiB, `maxTextDownloadBytes`) when given; another value rejects the descriptor. */
  sizeBytes?: Optional<number>;
  /** Exactly 64 hex digits, kept in lower case: the SHA-256 of the file as served. */
  sha256?: Optional<string>;
  /** Request headers the host sends for the file, under the same rules as the headers of `getDownload`; a forbidden header rejects the descriptor (`forbidden-header`). */
  headers?: Optional<DescriptorHeaders>;
}

/**
 * What `getTextDownload` resolves to. `format` must equal the requested format. A `contentKey` at any
 * non-null value rejects the descriptor. Every problem rejects the whole descriptor: the call fails with
 * `plugin-fault` reason `invalid-descriptor`, and the plugin never sees that code.
 */
export interface TextDownloadDescriptor {
  /** The file to download: exactly one. A `files` list is refused. */
  file: TextDownloadFile;
  /** The format of the file; it must equal the requested one (else the descriptor is rejected as `format-mismatch`). */
  format: TextFormat;
  /** RFC 3339; a past date is accepted. Within 60 seconds of a transfer start the host calls `getTextDownload` again first. */
  expiresAt?: Optional<string>;
  /** Must not be given: a text download is never encrypted. Any non-null value rejects the descriptor (`content-key-not-allowed`); null counts as absent. */
  contentKey?: null | undefined;
}
