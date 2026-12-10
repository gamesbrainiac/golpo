// host.secureStorage is granted: its values are strings only.
export async function wrong(): Promise<void> {
  // @wrong: not assignable to parameter of type 'string'
  await host.secureStorage.set('count', 1);
  // @wrong: not assignable to parameter of type 'string'
  await host.secureStorage.set('session', { token: 'x' });
  // @wrong: not assignable to parameter of type 'string'
  await host.secureStorage.set('flag', null);
  // @wrong: Expected 2 arguments, but got 1
  await host.secureStorage.set('only-key');
  // @wrong: not assignable to parameter of type 'string'
  await host.secureStorage.get(1);
  // @wrong: Expected 1 arguments, but got 0
  await host.secureStorage.remove();
  // @wrong: Property 'keys' does not exist
  await host.secureStorage.keys();
  // @wrong: Property 'clear' does not exist
  await host.secureStorage.clear();
  // @wrong: read-only property
  host.secureStorage = host.secureStorage;
}

export async function results(): Promise<void> {
  // @wrong: 'string | null' is not assignable to type 'string'
  const token: string = await host.secureStorage.get('accessToken');
  // @wrong: not assignable to type 'string'
  const written: string = await host.secureStorage.set('a', 'b');
  void token;
  void written;
}

export async function stillNotGranted(): Promise<void> {
  // @wrong: network domain
  await host.fetch('https://api.example.org/v1');
  // @wrong: account capability
  host.auth.callbackUrl.length;
}
