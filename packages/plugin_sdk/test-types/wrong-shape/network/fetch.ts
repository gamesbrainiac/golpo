// host.fetch is granted; its options and its answer must be used as the API document says.
const API = 'https://api.example.org/v1';

export async function options(): Promise<void> {
  // @wrong: No overload matches this call
  await host.fetch(API, { methd: 'GET' });
  // @wrong: No overload matches this call
  await host.fetch(API, { method: 'TRACE' });
  // @wrong: No overload matches this call
  await host.fetch(API, { method: 'CONNECT' });
  // @wrong: No overload matches this call
  await host.fetch(API, { method: 'FETCH' });
  // @wrong: No overload matches this call
  await host.fetch(API, { method: 5 });
  // @wrong: No overload matches this call
  await host.fetch(API, { headers: { 'X-Count': 1 } });
  // @wrong: No overload matches this call
  await host.fetch(API, { headers: ['Accept: text/plain'] });
  // @wrong: No overload matches this call
  await host.fetch(API, { body: { text: 'hi' } });
  // @wrong: No overload matches this call
  await host.fetch(API, { body: { base64: 12 } });
  // @wrong: No overload matches this call
  await host.fetch(API, { body: 12 });
  // @wrong: No overload matches this call
  await host.fetch(API, { responseType: 'blob' });
  // @wrong: No overload matches this call
  await host.fetch(API, { responseType: 'arraybuffer' });
  // @wrong: No overload matches this call
  await host.fetch(API, { timeout: 5000 });
  // @wrong: No overload matches this call
  await host.fetch(API, { credentials: 'include' });
  // @wrong: No overload matches this call
  await host.fetch(API, { redirect: 'manual' });
}

export async function arguments_(): Promise<void> {
  // @wrong: not assignable to parameter of type 'string'
  await host.fetch(new Date());
  // @wrong: 'number' is not assignable to parameter of type 'string'
  await host.fetch(42);
  // @wrong: Expected 1-2 arguments, but got 0
  await host.fetch();
  // @wrong: Expected 1-2 arguments, but got 3
  await host.fetch(API, {}, {});
  // @wrong: No overload matches this call
  await host.fetch(API, 'GET');
  // @wrong: '{ url: string; }' is not assignable to parameter of type 'string'
  await host.fetch({ url: API });
}

export async function answer(): Promise<void> {
  const res = await host.fetch(API);
  // @wrong: Property 'ok' does not exist
  void res.ok;
  // @wrong: Property 'json' does not exist
  await res.json();
  // @wrong: Property 'text' does not exist
  await res.text();
  // @wrong: This expression is not callable
  res.headers.get('content-type');
  // @wrong: Property 'foo' does not exist
  void res.body.foo;
  // @wrong: read-only property
  res.status = 200;
  // @wrong: only permits reading
  res.headers['x-injected'] = '1';
  // @wrong: read-only property
  res.body = '';
  // @wrong: not assignable to type 'number'
  const length: number = res.headers['content-length'];
  // @wrong: not assignable to type 'string'
  const parsed: string = (await host.fetch(API, { responseType: 'json' })).body;
  // @wrong: not assignable to type '{ id: string; }'
  const typed: { id: string } = (await host.fetch(API, { responseType: 'json' })).body;
  // @wrong: not assignable to type 'number'
  const bytes: number = (await host.fetch(API, { responseType: 'bytes' })).body;
  void length;
  void parsed;
  void typed;
  void bytes;
}

export async function stillNotGranted(): Promise<void> {
  // @wrong: permissions.secureStorage
  await host.secureStorage.get('accessToken');
  // @wrong: account capability
  await host.auth.openSignIn({ url: 'https://login.example.org/' });
}
