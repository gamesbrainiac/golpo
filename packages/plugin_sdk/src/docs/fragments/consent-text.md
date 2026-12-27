The user reads a plain-language line for each capability and permission before installing, and on the plugin's detail screen. You cannot change these lines. They are written in the app, not in your manifest.

| Manifest | The user reads |
| --- | --- |
| `search` | "Search its catalogue" |
| `source` | "Source: find and download audiobooks" |
| `account` | "Sign in to your account and use credits with your confirmation" |
| `metadata` | "Metadata: look up book details such as covers and descriptions" |
| `progress-sync` | "Progress sync: save your listening progress with its service" |
| `texts` | "Texts: find and download ebooks to read alongside audiobooks" |
| `permissions.network` with entries | "Connects to these websites", then every entry, in manifest order. A wildcard entry also shows "Any subdomain of" and its domain. |
| `permissions.network` with `"*"` | A warning, "Can contact any website", with "This plugin isn't limited to a list of websites. It can send what you type into it to any site." With secret settings or secure storage the second sentence says "what you type into it, including keys you enter,". Named entries are still listed. |
| `permissions.network` empty | "This plugin can't connect to any website." |
| `permissions.secureStorage` is `true` | "Stores sign-in tokens securely on this device" |
| `permissions.signIn` | "Signs in at" and each sign-in domain |

The user always sees every domain in full. Declare only the domains the plugin needs, and use `"*"` only when you cannot know them in advance.
