// Arguments and results of every entry point are checked, one wrong use per entry point. An error in the
// returned value is reported on the entry point's name, because the whole function is what mismatches
// (annotate the return type, `Promise<SearchPage>`, to get it on the offending property and to catch a
// misspelt extra key).
import { definePlugin } from '@golpoaudio/plugin-sdk';

const declaration = {
  apiVersion: '1.0',
  capabilities: ['search', 'source', 'account', 'metadata', 'progress-sync', 'texts'],
  permissions: { network: ['a.example.org'], secureStorage: true, signIn: ['a.example.org'] },
} as const;

const complete = {
  async search() {
    return { items: [] };
  },
  async getDetails(id: string) {
    return { id, title: 'T', authors: [], availability: 'free' as const };
  },
  async getDownload() {
    return { files: [] };
  },
  async signIn() {},
  async signOut() {},
  async getAccount() {
    return { signedIn: false };
  },
  async acquire() {
    return { status: 'owned' as const };
  },
  async lookupMetadata() {
    return [];
  },
  async pushProgress() {
    return { accepted: 0 };
  },
  async pullProgress() {
    return [];
  },
  async searchTexts() {
    return { items: [] };
  },
  async getTextDownload() {
    return { file: { url: 'https://a.example.org/t' }, format: 'epub' as const };
  },
};

export const search = definePlugin(declaration, {
  ...complete,
  // @wrong: Property 'title' is missing
  async search() {
    return { items: [{ id: 'b1', authors: [], availability: 'free' as const }] };
  },
});

export const availability = definePlugin(declaration, {
  ...complete,
  // @wrong: Type 'string' is not assignable to type 'Availability'
  async search() {
    return { items: [{ id: 'b1', title: 'T', authors: [], availability: 'paid' as string }] };
  },
});

export const arguments_ = definePlugin(declaration, {
  ...complete,
  async search(query, page) {
    // @wrong: Type 'string' is not assignable to type 'number'
    const n: number = query.text;
    // @wrong: Type 'PageToken' is not assignable to type 'string'
    const p: string = page;
    void n;
    void p;
    return { items: [] };
  },
});

export const sampleUrl = definePlugin(declaration, {
  ...complete,
  // @wrong: 'sampleUrl' are incompatible
  async getDetails(id) {
    return { id, title: 'T', authors: [], availability: 'free' as const, sampleUrl: 12 };
  },
});

export const sizeBytes = definePlugin(declaration, {
  ...complete,
  // @wrong: 'sizeBytes' are incompatible
  async getDetails(id) {
    return { id, title: 'T', authors: [], availability: 'free' as const, sizeBytes: '12' };
  },
});

export const acquireMethods = definePlugin(declaration, {
  ...complete,
  // @wrong: 'acquireMethods' are incompatible
  async getDetails(id) {
    return { id, title: 'T', authors: [], availability: 'free' as const, acquireMethods: ['cash'] };
  },
});

export const descriptorFile = definePlugin(declaration, {
  ...complete,
  // @wrong: 'mimeType' is
  async getDownload() {
    return { files: [{ url: 'https://a.example.org/1', sizeBytes: 1 }] };
  },
});

export const descriptorSize = definePlugin(declaration, {
  ...complete,
  // @wrong: 'sizeBytes' are incompatible
  async getDownload() {
    return { files: [{ url: 'https://a.example.org/1', sizeBytes: '1', mimeType: 'audio/mpeg' }] };
  },
});

export const contentKeyScheme = definePlugin(declaration, {
  ...complete,
  // @wrong: 'contentKey' are incompatible
  async getDownload() {
    return { files: [], contentKey: { scheme: 'rot13' as string, key: 'a', iv: 'b' } };
  },
});

export const contentKeyShape = definePlugin(declaration, {
  ...complete,
  // @wrong: 'contentKey' are incompatible
  async getDownload() {
    return { files: [], contentKey: { scheme: 'aes-256-ctr' as const, key: 'a', perFile: true as const, iv: 'b' } };
  },
});

export const signedIn = definePlugin(declaration, {
  ...complete,
  // @wrong: 'signedIn' is
  async signIn() {
    return { displayName: 'A' };
  },
});

export const signOutResult = definePlugin(declaration, {
  ...complete,
  // @wrong: Type 'string' is not assignable to type 'void'
  async signOut() {
    return 'done';
  },
});

export const account = definePlugin(declaration, {
  ...complete,
  // @wrong: 'creditBalance' are incompatible
  async getAccount() {
    return { signedIn: true, creditBalance: 'many' };
  },
});

export const acquireStatus = definePlugin(declaration, {
  ...complete,
  // @wrong: 'status' are incompatible
  async acquire() {
    return { status: 'bought' };
  },
});

export const acquireArguments = definePlugin(declaration, {
  ...complete,
  async acquire(id, method, options) {
    void id;
    // @wrong: This comparison appears to be unintentional
    if (method === 'free') return { status: 'owned' as const };
    // @wrong: Property 'token' does not exist
    void options.token;
    // @wrong: Type 'string' is not assignable to type 'number'
    const n: number = options.confirmationToken;
    void n;
    return { status: 'pending' as const };
  },
});

export const metadata = definePlugin(declaration, {
  ...complete,
  // @wrong: 'confidence' is
  async lookupMetadata() {
    return [{ id: 'x', title: 'T', authors: [], availability: 'free' as const }];
  },
});

export const metadataQuery = definePlugin(declaration, {
  ...complete,
  async lookupMetadata(query) {
    // @wrong: Type 'string | undefined' is not assignable to type 'string'
    const asin: string = query.asin;
    void asin;
    return [];
  },
});

export const pushed = definePlugin(declaration, {
  ...complete,
  // @wrong: 'accepted' are incompatible
  async pushProgress() {
    return { accepted: '1' };
  },
});

export const pulled = definePlugin(declaration, {
  ...complete,
  // @wrong: 'finished' is
  async pullProgress() {
    return [{ bookId: 'b', positionSeconds: 1, updatedAt: '2030-01-01T00:00:00Z' }];
  },
});

export const texts = definePlugin(declaration, {
  ...complete,
  // @wrong: 'availability' are incompatible
  async searchTexts() {
    return { items: [{ id: 't', title: 'T', authors: [], formats: [{ format: 'epub' as const }], availability: 'free' as const }] };
  },
});

export const textFormat = definePlugin(declaration, {
  ...complete,
  // @wrong: 'format' are incompatible
  async getTextDownload() {
    return { file: { url: 'https://a.example.org/t' }, format: 'pdf' };
  },
});

export const textKey = definePlugin(declaration, {
  ...complete,
  // @wrong: 'contentKey' are incompatible
  async getTextDownload() {
    return {
      file: { url: 'https://a.example.org/t' },
      format: 'epub' as const,
      contentKey: { scheme: 'aes-256-ctr' as const, key: 'a', iv: 'b' },
    };
  },
});
