// host.auth is granted by the account capability.
import type { SignInCookie, SignInResult } from '@golpoaudio/plugin-sdk';

function query(params: Record<string, string>): string {
  return Object.keys(params)
    .map((k) => encodeURIComponent(k) + '=' + encodeURIComponent(params[k] ?? ''))
    .join('&');
}

export async function signIn(state: string, challenge: string): Promise<string> {
  const redirect: string = host.auth.callbackUrl;
  const result: SignInResult = await host.auth.openSignIn({
    url:
      'https://login.example.org/authorize?' +
      query({
        client_id: 'golpo',
        redirect_uri: redirect,
        state,
        code_challenge: challenge,
        code_challenge_method: 'S256',
      }),
  });
  const returned = result.callbackUrl.split('?')[1] ?? '';
  if (!returned.includes('state=' + state)) {
    throw new host.PluginError('auth-required', 'Sign-in was interrupted');
  }
  return returned;
}

export async function signInWithCookies(): Promise<SignInCookie[]> {
  const login = 'https://login.example.org/';
  const a = await host.auth.openSignIn({ url: login, captureCookies: ['sid', 'csrf'] });
  const b = await host.auth.openSignIn({ url: login, captureCookies: [] });
  const c = await host.auth.openSignIn({ url: login, captureCookies: null });
  const d = await host.auth.openSignIn({ url: login, captureCookies: undefined });
  const names: readonly string[] = ['sid'];
  const e = await host.auth.openSignIn({ url: login, captureCookies: names });
  const total = a.cookies.length + b.cookies.length + c.cookies.length + d.cookies.length + e.cookies.length;
  host.log.info('captured', { count: total });
  const cookie = a.cookies[0];
  return cookie === undefined ? [] : [cookie, { name: cookie.name, value: cookie.value, domain: cookie.domain }];
}

export async function cancelled(): Promise<boolean> {
  try {
    await host.auth.openSignIn({ url: 'https://login.example.org/' });
    return false;
  } catch (e) {
    if (e instanceof host.PluginError && e.code === 'auth-required' && e.reason === 'cancelled') return true;
    if (e instanceof host.PluginError && e.code === 'rate-limited' && e.reason === 'sign-in-busy') {
      throw host.PluginError('rate-limited', 'Another sign-in is open', {
        retryAfterSeconds: e.retryAfterSeconds,
      });
    }
    throw e;
  }
}
