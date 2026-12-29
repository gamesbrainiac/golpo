---
title: Manifest reference
targets: "1.4"
---

# Manifest reference

> This page is generated from `packages/plugin_sdk/schema/manifest.schema.json` by `npm run docs:gen:manifest`. Do not edit it by hand: change the source and run the command again.

The `manifest.json` of a plugin package. A JSON `null` counts as absent for every optional member. Members this version does not know are ignored. This page lists every member of the manifest, one table for each object. Limits come from `policy/limits.json`, the file that the app and this SDK share. `golpo-plugin validate` applies the same rules and reports each failure with an error code from the [error reference](errors.md).

The schema is `schema/manifest.schema.json` in the SDK package. It is JSON Schema 2020-12. A shared test runs the manifest test vectors through it and through the validator, so the two cannot differ except in the rules listed under "Rules the schema cannot check".

## Top-level members

The members of `manifest.json` itself.

| Field | Type | Required | Limits and rules | Description |
| --- | --- | --- | --- | --- |
| `id` | string | yes | 3 to 100 characters; matches `^(?!.*\.setting$)[a-z][a-z0-9]*(-[a-z0-9]+)*(\.[a-z0-9]+(-[a-z0-9]+)*)+$` | The reverse-DNS name that identifies the plugin, such as `org.example.catalog`. Use lowercase letters, digits and single hyphens in dot-separated segments. Use at least two segments. The last segment must not be `setting`, because secret-setting names in the keychain would overlap. Never change it between versions. |
| `name` | string | yes | at most 40 characters; matches `^(?=[\s\S]*\S)[^\u0000-\u001f\u007f-\u009f]+$` | The name the app shows for the plugin. It must not be blank and must not contain control characters. |
| `version` | string | yes | matches `^(0\|[1-9]\d*)\.(0\|[1-9]\d*)\.(0\|[1-9]\d*)(?:-((?:0\|[1-9]\d*\|\d*[a-zA-Z-][0-9a-zA-Z-]*)(?:\.(?:0\|[1-9]\d*\|\d*[a-zA-Z-][0-9a-zA-Z-]*))*))?(?:\+([0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*))?$` | The version of the plugin, as a semantic version such as `1.2.0`. Each number must fit in a signed 64-bit integer, which the schema cannot check. |
| `author` | object | yes | none | Who wrote the plugin. |
| `description` | string | yes | at most 300 characters; matches `^[^\u0000-\u0009\u000b\u000c\u000e-\u001f\u007f-\u009f]*$` | A short text that tells the user what the plugin does. It may be empty. Line breaks are allowed, other control characters are not. |
| `apiVersion` | string | yes | matches `^(0\|[1-9]\d*)\.(0\|[1-9]\d*)$` | The host API version the plugin targets, as `major.minor`, such as `1.0`. The host runs a plugin only when it has the same major version and at least the same minor version. |
| `capabilities` | array of string | yes | at least 1 item; items are unique; each item is one of `search`, `source`, `account`, `metadata`, `progress-sync`, `texts` | What the plugin can do. Each capability needs the entry points that the host API lists for it. List each capability once. The `texts` capability needs `searchTexts` and `getTextDownload`: it finds ebooks and plain texts and describes one file to download, and the plugin never writes files. |
| `permissions` | object | yes | none | What the plugin asks the user to allow. |
| `settings` | array of object | no | at most 30 items; `null` counts as absent | The settings the user can change for this plugin. Keys must be unique. A missing list means no settings. |
| `bundle` | object | yes | none | The plugin code, a single JavaScript file in the package. |
| `icon` | object | no | `null` counts as absent | The optional icon file in the package. |
| `keyId` | string | no | `null` counts as absent | The identifier of the key that signs the package. The package check, not the manifest check, verifies it. |

## `author`

The object `author` has these members.

| Field | Type | Required | Limits and rules | Description |
| --- | --- | --- | --- | --- |
| `author.name` | string | yes | at most 100 characters; matches `^(?=[\s\S]*\S)[^\u0000-\u001f\u007f-\u009f]+$` | The author's name. It must not be blank and must not contain control characters. |
| `author.url` | string | no | `null` counts as absent | A web page of the author. The host does not check its form. |

## `permissions`

The object `permissions` has these members.

| Field | Type | Required | Limits and rules | Description |
| --- | --- | --- | --- | --- |
| `permissions.network` | array of string | yes | at most 64 items | The host names the plugin may reach. Each entry is an exact host or a single-level wildcard such as `*.example.org`. Since API 1.3 the entry `*` means any public website. An empty list means no network access. The schema does not check the entry grammar. |
| `permissions.signIn` | array of string | no | at most 64 items; `null` counts as absent | The hosts where the user may type the store's password. Each entry is one exact host that a network entry matches. Required, and not empty, with the `account` capability. Absent without it. |
| `permissions.secureStorage` | boolean | yes | none | Whether the plugin may use `host.secureStorage`. It must be `true` with the `account` capability. |

## `settings[]`

Each item of `settings` is an object with these members. The table names each field with its path.

| Field | Type | Required | Limits and rules | Description |
| --- | --- | --- | --- | --- |
| `settings[].key` | string | yes | at most 40 characters; matches `^[A-Za-z][A-Za-z0-9_]*$` | The name the plugin reads the setting by. Start with a letter, then use letters, digits and underscores. |
| `settings[].label` | string | yes | at most 40 characters; matches `^(?=[\s\S]*\S)[^\u0000-\u001f\u007f-\u009f]+$` | The text the app shows for the setting. It must not be blank and must not contain control characters. |
| `settings[].type` | string | yes | one of `string`, `boolean`, `enum`, `integer`, `secret` | The kind of value. A `secret` holds a key the user types, such as a provider API key; it needs `apiVersion` 1.1 or later and the default `""`. A password the user signs in with uses sign-in, so there is no `password` type. |
| `settings[].default` | any value | yes | when `type` is `string`: at most 500 characters; when `type` is `secret`: must be `""`; when `type` is `integer`: -9007199254740991 to 9007199254740991 | The value before the user changes it. Its form must match `type`. For `enum` it must be one of the option values, which the schema cannot check. |
| `settings[].options` | array of object | when `type` is `enum` | when `type` is `enum`: 1 to 50 items; each item is described under its own heading | The choices of an `enum` setting. Required, and not empty, for that type. The other types ignore it. |

## `settings[].options[]`

Each item of `options` is an object with these members. The table names each field with its path.

| Field | Type | Required | Limits and rules | Description |
| --- | --- | --- | --- | --- |
| `settings[].options[].value` | string | yes | 1 to 100 characters | The text stored when the user picks the choice. Values must be unique within the setting. |
| `settings[].options[].label` | string | yes | at most 40 characters; matches `^(?=[\s\S]*\S)[^\u0000-\u001f\u007f-\u009f]+$` | The text the app shows for the choice. It must not be blank and must not contain control characters. |

## `bundle`

The object `bundle` has these members.

| Field | Type | Required | Limits and rules | Description |
| --- | --- | --- | --- | --- |
| `bundle.file` | string | yes | none | The path of the file inside the package. |
| `bundle.sha256` | string | yes | none | The SHA-256 hash of the file, as lowercase hexadecimal. The package check compares it, the manifest check does not. |

## `icon`

The object `icon` has these members.

| Field | Type | Required | Limits and rules | Description |
| --- | --- | --- | --- | --- |
| `icon.file` | string | yes | none | The path of the file inside the package. |
| `icon.sha256` | string | yes | none | The SHA-256 hash of the file, as lowercase hexadecimal. The package check compares it, the manifest check does not. |

## Rules across members

These rules look at more than one member of the manifest.

- A plugin with the `account` capability must set `permissions.secureStorage` to `true`.
- A plugin with the `account` capability must list at least one sign-in host. A plugin without it must not declare `permissions.signIn`, not even an empty list.

## Rules the schema cannot check

The validator enforces these rules, and a schema cannot express them. The shared test vectors cover each one.

- The grammar of a `permissions.network` entry: public suffixes, IP addresses, schemes, ports, escapes and duplicates after normalisation. See [Limits, permissions and trust levels](limits.md).
- That the entry `*` of `permissions.network` needs `apiVersion` `1.3` or later.
- That each `permissions.signIn` entry is one exact host, that a `permissions.network` entry matches it, and that no entry repeats.
- That setting keys are unique, that option values are unique within a setting, and that the default of an `enum` setting is one of its option values.
- That each number of `version` fits in a signed 64-bit integer.
- That an `integer` default is written without a fraction or exponent.
- The strict reading of the file: size, UTF-8 without a byte order mark, no duplicate keys and bounded depth.
- The hash of each file: the package check compares it, the manifest check does not.
