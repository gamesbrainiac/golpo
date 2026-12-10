// host.auth is granted (the account capability); use it as the API document says.
export async function openSignIn(): Promise<void> {
  // @wrong: not assignable to parameter of type 'SignInOptions'
  await host.auth.openSignIn('https://login.example.org/');
  // @wrong: Expected 1 arguments, but got 0
  await host.auth.openSignIn();
  // @wrong: Expected 1 arguments, but got 2
  await host.auth.openSignIn({ url: 'https://login.example.org/' }, {});
  // @wrong: 'uri' does not exist
  await host.auth.openSignIn({ uri: 'https://login.example.org/' });
  // @wrong: not assignable to type 'string'
  await host.auth.openSignIn({ url: 42 });
  // @wrong: not assignable to type
  await host.auth.openSignIn({ url: 'https://login.example.org/', captureCookies: 'sid' });
  // @wrong: not assignable to type 'string'
  await host.auth.openSignIn({ url: 'https://login.example.org/', captureCookies: [1] });
  // @wrong: 'captureCookie' does not exist
  await host.auth.openSignIn({ url: 'https://login.example.org/', captureCookie: ['sid'] });
  // @wrong: 'redirectUrl' does not exist
  await host.auth.openSignIn({ url: 'https://login.example.org/', redirectUrl: host.auth.callbackUrl });
}

export async function result(): Promise<void> {
  const r = await host.auth.openSignIn({ url: 'https://login.example.org/' });
  // @wrong: Property 'code' does not exist
  void r.code;
  // @wrong: Property 'path' does not exist
  void r.cookies[0]?.path;
  // @wrong: read-only property
  r.callbackUrl = '';
  // @wrong: Property 'push' does not exist
  r.cookies.push({ name: 'a', value: 'b', domain: 'c' });
  // @wrong: not assignable to type 'number'
  const count: number = r.callbackUrl;
  void count;
}

export function callbackUrl(): void {
  // @wrong: This expression is not callable
  host.auth.callbackUrl();
  // @wrong: read-only property
  host.auth.callbackUrl = 'golpo-plugin://callback/other';
  // @wrong: not assignable to type 'number'
  const wrong: number = host.auth.callbackUrl;
  void wrong;
}

export async function notInThisApi(): Promise<void> {
  // @wrong: Property 'signOut' does not exist
  await host.auth.signOut();
  // @wrong: Property 'getToken' does not exist
  await host.auth.getToken();
  // @wrong: read-only property
  host.auth = host.auth;
}

export async function stillNotGranted(): Promise<void> {
  // @wrong: network domain
  await host.fetch('https://api.example.org/v1/token');
  // @wrong: permissions.secureStorage
  await host.secureStorage.set('accessToken', 'x');
}
