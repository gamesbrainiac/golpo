import { definePlugin } from '@golpoaudio/plugin-sdk';

const search = {
  async search() {
    return { items: [] };
  },
  async getDetails(id: string) {
    return { id, title: 'T', authors: [], availability: 'free' as const };
  },
};

// The declaration grants nothing but the project states a network grant.
// @wrong: GolpoHostGrants must say network: false
export const a = definePlugin({ apiVersion: '1.0', capabilities: ['search'] }, search);

// The declaration grants secure storage but the project does not state it.
export const b = definePlugin(
  // @wrong: GolpoHostGrants must say secureStorage: true
  { apiVersion: '1.0', capabilities: ['search'], permissions: { network: ['a.example.org'], secureStorage: true } },
  search,
);

// A declaration that grants account must have sign-in hosts, and one that does not must not have them.
// @wrong: declarationProblem
export const c = definePlugin({ apiVersion: '1.0', capabilities: ['account'], permissions: { network: ['a.example.org'] } }, {
  async signIn() {},
  async signOut() {},
  async getAccount() {
    return { signedIn: false };
  },
  async acquire() {
    return { status: 'owned' };
  },
});

export const d = definePlugin(
  // @wrong: permissions.signIn needs the account capability
  { apiVersion: '1.0', capabilities: ['search'], permissions: { network: ['a.example.org'], signIn: ['a.example.org'] } },
  search,
);

// An empty sign-in list is not a list of hosts.
// @wrong: declarationProblem
export const e = definePlugin({ apiVersion: '1.0', capabilities: ['account'], permissions: { network: ['a.example.org'], signIn: [] } }, {
  async signIn() {},
  async signOut() {},
  async getAccount() {
    return { signedIn: false };
  },
  async acquire() {
    return { status: 'owned' };
  },
});

// An API minor the SDK has no types for, and a capability that does not exist.
// @wrong: Type '"1.7"' is not assignable to type 'keyof ApiMinorsUpTo'
export const f = definePlugin({ apiVersion: '1.7', capabilities: ['search'] }, search);

// @wrong: Type '"download"' is not assignable
export const g = definePlugin({ apiVersion: '1.0', capabilities: ['search', 'download'] }, search);

// A declaration is required.
// @wrong: Expected 2 arguments, but got 1
export const h = definePlugin(search);
