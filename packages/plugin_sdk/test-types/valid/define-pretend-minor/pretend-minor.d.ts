// TEST ONLY: a pretend API 1.1 with one host member and one optional entry point, added by module
// augmentation the way the SDK itself will add a real minor. Nothing of this is in the shipped types.
import '@golpoaudio/plugin-sdk';

declare module '@golpoaudio/plugin-sdk/host' {
  interface ApiMinorsUpTo {
    readonly '1.1': '1.0' | '1.1';
  }
  interface HostMembersSince {
    readonly '1.1': { readonly pretendClipboard: { read(): Promise<string> } };
  }
}

declare module '@golpoaudio/plugin-sdk/entry-points' {
  interface OptionalEntryPointsSince {
    readonly '1.1': { onPretendResume(): Promise<void> };
  }
}
