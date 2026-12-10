Golpo shows the trust level wherever it names a plugin.

- **Plugin list and detail screen.** A first-party plugin carries the badge "Golpo" and the text "Made and signed by Golpo." Every other plugin carries the badge "Unverified" and the text "Golpo can't confirm who made this plugin. Only use it if you trust its author." A screen reader says "first-party plugin" or "unverified plugin".
- **Install.** The consent screen shows the badge, the signer's key fingerprint and every permission. For an unverified plugin it also shows a danger-coloured warning, "Unverified plugin — Golpo cannot confirm who made this". The Install button stays disabled until the user ticks "I understand the risk". For an unverified plugin with the `account` capability the screen adds "This plugin will ask for your store password and can use your credits. Only install it if you trust its author." A manifest-link install of an unsigned plugin gets the same warning, in every build flavour.
- **Sign-in.** The host shows a sign-in warning before every sign-in sheet of an unverified plugin: its own sheet titled "Unverified plugin". It says that Golpo has not verified the plugin and that the plugin will see the account the user signs in to. The user must choose "Continue to sign in", which can be tapped only after 600 milliseconds. There is no "do not show again". First-party plugins are never warned.

What this means for your plugin:

- The warnings belong to the host. No argument, setting or manifest field suppresses them, and your code cannot detect them. If the user cancels, `openSignIn` rejects with `auth-required` reason `cancelled`, as when the user closes the sheet.
- The sandbox, the limits and the permission rules are the same for both levels. A first-party plugin gets no extra permission.
- An unverified plugin that is signed has its key pinned. A later update must be signed by the pinned key or by a valid rotation of it. An unsigned package never replaces a signed plugin.
- In the store flavour of the app, only the plugins bundled with the app can be installed. An unverified plugin can be installed only in the open flavour.
