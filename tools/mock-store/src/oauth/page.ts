import { escapeHtml } from '../http/html.ts';

/** Colours are custom properties so a test can check the contrast of every pair in light and dark. */
export const PAGE_CSS = `
:root {
  color-scheme: light dark;
  --bg: #ffffff;
  --text: #1a1a1a;
  --muted: #4a4a4a;
  --surface: #f3f4f6;
  --border: #6b6b6b;
  --accent: #0b4f9c;
  --on-accent: #ffffff;
  --focus: #b45309;
  --danger: #a30018;
  --danger-bg: #fdecee;
  --badge-bg: #fff4cc;
  --badge-text: #4d3800;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #121212;
    --text: #ececec;
    --muted: #bdbdbd;
    --surface: #1e1e1e;
    --border: #9a9a9a;
    --accent: #8ab4f8;
    --on-accent: #0b1a2e;
    --focus: #ffb74d;
    --danger: #ffb4ab;
    --danger-bg: #3b1114;
    --badge-bg: #3d3000;
    --badge-text: #ffe082;
  }
}
* { box-sizing: border-box; }
html { font-size: 100%; }
body {
  margin: 0;
  background: var(--bg);
  color: var(--text);
  font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  font-size: 1rem;
  line-height: 1.5;
  overflow-wrap: anywhere;
}
main { max-width: 28rem; margin: 0 auto; padding: 1rem; }
h1 { font-size: 1.5rem; line-height: 1.25; margin: 0.5rem 0 1rem; }
p { margin: 0 0 1rem; }
.badge {
  display: inline-block;
  padding: 0.25rem 0.75rem;
  border-radius: 0.25rem;
  background: var(--badge-bg);
  color: var(--badge-text);
  font-size: 0.875rem;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
}
.note { color: var(--muted); font-size: 0.9375rem; }
.field { margin: 0 0 1rem; }
label { display: block; margin: 0 0 0.25rem; font-weight: 600; }
.input {
  display: block;
  width: 100%;
  min-height: 3.75rem;
  padding: 0.5rem 0.75rem;
  border: 0.125rem solid var(--border);
  border-radius: 0.375rem;
  background: var(--bg);
  color: var(--text);
  font: inherit;
}
.input[aria-invalid="true"] { border-color: var(--danger); }
.alert {
  margin: 0 0 1rem;
  padding: 0.75rem;
  border: 0.125rem solid var(--danger);
  border-radius: 0.375rem;
  background: var(--danger-bg);
  color: var(--danger);
  font-weight: 600;
}
.button {
  display: block;
  width: 100%;
  min-height: 3.75rem;
  margin: 0 0 0.75rem;
  padding: 0.5rem 1rem;
  border: 0.125rem solid var(--accent);
  border-radius: 0.375rem;
  font: inherit;
  font-weight: 700;
  cursor: pointer;
}
.button.primary { background: var(--accent); color: var(--on-accent); }
.button.secondary { background: var(--bg); color: var(--accent); }
.input:focus-visible, .button:focus-visible {
  outline: 0.25rem solid var(--focus);
  outline-offset: 0.125rem;
}
`;

export const STORE_NAME = 'Golpo Test Store';

export interface PageContext {
  /** Per-response nonce that the CSP allows for the one inline style element. */
  nonce: string;
}

function shell(ctx: PageContext, title: string, body: string): string {
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<meta name="referrer" content="no-referrer">
<title>${escapeHtml(title)}</title>
<style nonce="${escapeHtml(ctx.nonce)}">${PAGE_CSS}</style>
</head>
<body>
<main>
<p class="badge">Test store</p>
${body}
</main>
</body>
</html>
`;
}

export interface SignInView {
  /** Form action: the validated request parameters as a query string (already encoded). */
  action: string;
  formToken: string;
  /** Shown above the fields and tied to them with aria-describedby; undefined for a first visit. */
  error?: string;
  /** Re-shown after a failed attempt; the password never is. */
  username?: string;
}

export function signInPage(ctx: PageContext, view: SignInView): string {
  const described = view.error === undefined ? '' : ' aria-describedby="form-error" aria-invalid="true"';
  const alert = view.error === undefined ? '' : `<p id="form-error" class="alert" role="alert">${escapeHtml(view.error)}</p>\n`;
  return shell(
    ctx,
    `Sign in - ${STORE_NAME}`,
    `<h1>Sign in to ${escapeHtml(STORE_NAME)}</h1>
<p class="note">This is a test store used to try out Golpo. It is not a real store and no money or real account is involved.</p>
${alert}<form method="post" action="${escapeHtml(view.action)}">
<div class="field">
<label for="username">Username</label>
<input class="input" id="username" name="username" type="text" autocomplete="username" autocapitalize="none" autocorrect="off" spellcheck="false" required maxlength="256" value="${escapeHtml(view.username ?? '')}"${described}>
</div>
<div class="field">
<label for="password">Password</label>
<input class="input" id="password" name="password" type="password" autocomplete="current-password" required maxlength="256"${described}>
</div>
<input type="hidden" name="form_token" value="${escapeHtml(view.formToken)}">
<button class="button primary" type="submit">Sign in</button>
<button class="button secondary" type="submit" name="cancel" value="1" formnovalidate>Cancel</button>
</form>`,
  );
}

/** Shown when the request cannot be trusted enough to redirect (unknown client, bad redirect address). */
export function requestErrorPage(ctx: PageContext, message: string): string {
  return shell(
    ctx,
    `Sign-in request error - ${STORE_NAME}`,
    `<h1>This sign-in request cannot be completed</h1>
<p class="alert" role="alert">${escapeHtml(message)}</p>
<p class="note">Close this page and start the sign-in again from the app.</p>`,
  );
}
