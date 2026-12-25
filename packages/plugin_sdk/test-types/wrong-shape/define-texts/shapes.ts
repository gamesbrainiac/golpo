// Wrong shapes and wrong use of the `texts` entry points.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { BookItem, DownloadDescriptor, TextDownloadDescriptor, TextItem, TextSearchPage } from '@golpoaudio/plugin-sdk';

const declaration = { apiVersion: '1.0', capabilities: ['texts'] } as const;
const ok = {
  async searchTexts(): Promise<TextSearchPage> {
    return { items: [] };
  },
  async getTextDownload(_id: string, format: 'epub' | 'mobi' | 'txt'): Promise<TextDownloadDescriptor> {
    return { file: { url: 'https://books.example.org/t' }, format };
  },
};

// A format outside epub, mobi and txt.
export const badFormat = definePlugin(declaration, {
  ...ok,
  // @wrong: 'format' are incompatible
  async searchTexts() {
    return { items: [{ id: 't', title: 'T', authors: [], formats: [{ format: 'pdf' as const }] }] };
  },
});

// A missing required field.
export const noFormats = definePlugin(declaration, {
  ...ok,
  // @wrong: 'formats' is missing
  async searchTexts() {
    return { items: [{ id: 't', title: 'T', authors: [] }] };
  },
});

// The size is a number, not a string.
export const sizeString: TextSearchPage = {
  items: [
    {
      id: 't',
      title: 'T',
      authors: [],
      // @wrong: Type 'string' is not assignable to type 'Optional<number>'
      formats: [{ format: 'txt', sizeBytes: '1000' }],
    },
  ],
};

// A misspelt key is caught where the result type is annotated.
export const misspelt: TextItem = {
  id: 't',
  title: 'T',
  authors: [],
  formats: [{ format: 'epub' }],
  // @wrong: 'langauge' does not exist
  langauge: 'en',
};

export const misspeltOffer: TextItem['formats'] = [
  // @wrong: 'size' does not exist
  { format: 'epub', size: 3 },
];

// A text download has one `file`, not `files`.
export const files: TextDownloadDescriptor = {
  // @wrong: 'files' does not exist
  files: [{ url: 'https://books.example.org/t' }],
  format: 'txt',
};

// A text download file with a string size.
export const fileSize: TextDownloadDescriptor = {
  // @wrong: Type 'string' is not assignable to type 'Optional<number>'
  file: { url: 'https://books.example.org/t', sizeBytes: 'big' },
  format: 'txt',
};

// The audiobook results are not text results.
export const audiobookItem = definePlugin(declaration, {
  ...ok,
  // @wrong: 'formats' is missing
  async searchTexts() {
    const item: BookItem = { id: 'b', title: 'B', authors: ['A'], availability: 'free' };
    return { items: [item] };
  },
});

export const audiobookDescriptor = definePlugin(declaration, {
  ...ok,
  // @wrong: missing the following properties from type 'TextDownloadDescriptor'
  async getTextDownload() {
    const descriptor: DownloadDescriptor = { files: [{ url: 'https://books.example.org/b.mp3', sizeBytes: 1, mimeType: 'audio/mpeg' }] };
    return descriptor;
  },
});

// A text item has no price or availability.
export const priced: TextItem = {
  id: 't',
  title: 'T',
  authors: [],
  formats: [{ format: 'txt' }],
  // @wrong: Type 'string' is not assignable to type 'null | undefined'
  availability: 'free',
};

// Wrong use of the arguments.
export const wrongArguments = definePlugin(declaration, {
  ...ok,
  async searchTexts(query, page) {
    // @wrong: Type 'string' is not assignable to type 'number'
    const n: number = query.text;
    // @wrong: Property 'narrator' does not exist
    void query.narrator;
    // @wrong: Type 'PageToken' is not assignable to type 'string'
    const p: string = page;
    void n;
    void p;
    return { items: [] };
  },
  async getTextDownload(id, format) {
    // @wrong: not assignable to type '"epub" | "pdf"'
    const f: 'epub' | 'pdf' = format;
    // @wrong: Property 'toFixed' does not exist
    id.toFixed();
    void f;
    return { file: { url: 'https://books.example.org/t' }, format };
  },
});
