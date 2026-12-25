"use strict";
(() => {
  var __defProp = Object.defineProperty;
  var __export = (target, all) => {
    for (var name in all)
      __defProp(target, name, { get: all[name], enumerable: true });
  };

  // src/index.js
  var src_exports = {};
  __export(src_exports, {
    default: () => src_default
  });

  // golpo-sdk:@golpoaudio/plugin-sdk
  var CAPABILITY_ENTRY_POINTS = Object.freeze({
    search: Object.freeze(["search", "getDetails"]),
    source: Object.freeze(["getDownload"]),
    account: Object.freeze(["signIn", "signOut", "getAccount", "acquire"]),
    metadata: Object.freeze(["lookupMetadata"]),
    "progress-sync": Object.freeze(["pushProgress", "pullProgress"]),
    texts: Object.freeze(["searchTexts", "getTextDownload"])
  });
  var DECLARATION_KEY = /* @__PURE__ */ Symbol.for("golpo.plugin.declaration");
  var API_VERSION = /^(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
  var isRecord = (value) => typeof value === "object" && value !== null && !Array.isArray(value);
  var fail = (message) => {
    throw new TypeError(`definePlugin: ${message}`);
  };
  var isStringList = (value) => Array.isArray(value) && value.every((item) => typeof item === "string");
  function definePlugin(declaration, entries) {
    if (!isRecord(declaration)) {
      return fail("the first argument must be the declaration object ({ apiVersion, capabilities, permissions })");
    }
    if (typeof declaration.apiVersion !== "string" || !API_VERSION.test(declaration.apiVersion)) {
      fail(`apiVersion must be a string like "1.0", got ${JSON.stringify(declaration.apiVersion)}`);
    }
    const capabilities = declaration.capabilities;
    if (!isStringList(capabilities)) {
      return fail("capabilities must be a list of capability names");
    }
    const seen = /* @__PURE__ */ new Set();
    for (const capability of capabilities) {
      if (!Object.prototype.hasOwnProperty.call(CAPABILITY_ENTRY_POINTS, capability)) {
        fail(`unknown capability ${JSON.stringify(capability)}; the capabilities are ${Object.keys(CAPABILITY_ENTRY_POINTS).join(", ")}`);
      }
      if (seen.has(capability)) {
        fail(`capability ${JSON.stringify(capability)} is declared twice`);
      }
      seen.add(capability);
    }
    const permissions = declaration.permissions;
    if (permissions !== void 0 && !isRecord(permissions)) {
      return fail("permissions must be an object");
    }
    const signIn = permissions === void 0 ? void 0 : permissions["signIn"];
    if (seen.has("account")) {
      if (!isStringList(signIn) || signIn.length === 0) {
        fail("the account capability needs permissions.signIn: a non-empty list of sign-in hosts");
      }
    } else if (signIn !== void 0 && signIn !== null) {
      fail("permissions.signIn needs the account capability");
    }
    if (!isRecord(entries)) {
      return fail("the second argument must be an object with the entry points");
    }
    const missing = [];
    for (const capability of capabilities) {
      for (const name of CAPABILITY_ENTRY_POINTS[capability] ?? []) {
        if (typeof entries[name] !== "function") {
          missing.push(`${name} (${capability})`);
        }
      }
    }
    if (missing.length > 0) {
      fail(`missing entry points: ${missing.join(", ")}; each must be an exported async function`);
    }
    if (Object.isExtensible(entries)) {
      Object.defineProperty(entries, DECLARATION_KEY, { value: declaration, enumerable: false, configurable: true, writable: false });
    }
    return entries;
  }

  // src/books.js
  var slug = (text) => String(text).trim().toLowerCase().replace(/[^a-z0-9]+/g, "-");
  function describeBook({ title, author }) {
    return `${title} by ${author}.`;
  }

  // src/index.js
  var CATALOGUE = [
    { id: "dune", title: "Dune", author: "Frank Herbert" },
    { id: "emma", title: "Emma", author: "Jane Austen" }
  ];
  var src_default = definePlugin({ apiVersion: "1.0", capabilities: ["search"], permissions: { network: ["example.org"], secureStorage: false } }, {
    async search(query, page) {
      const text = (query?.text ?? "").toLowerCase();
      const items = CATALOGUE.filter((book) => book.title.toLowerCase().includes(text)).map((book) => ({
        id: book.id,
        title: book.title
      }));
      return { items, nextPage: page ?? null };
    },
    async getDetails(id) {
      const book = CATALOGUE.find((candidate) => candidate.id === id);
      return { id, title: book?.title ?? slug(id), description: book ? describeBook(book) : "Unknown book." };
    }
  });

  // golpo-entry.js
  var entryPoints = /* @__PURE__ */ Object.create(null);
  function addEntryPoint(name, value, origin) {
    if (name in entryPoints) throw new Error("golpo-plugin: entry point " + name + " is exported twice (" + origin + ")");
    if (name in globalThis) throw new Error("golpo-plugin: entry point " + name + " would replace an existing global");
    entryPoints[name] = value;
  }
  for (const name of Object.keys(src_exports)) {
    if (name !== "default") addEntryPoint(name, src_exports[name], "named export");
  }
  var defaultExport = src_default;
  if (defaultExport !== null && typeof defaultExport === "object") {
    for (const name of Object.keys(defaultExport)) addEntryPoint(name, defaultExport[name], "default export");
  }
  for (const name of Object.keys(entryPoints)) {
    Object.defineProperty(globalThis, name, { value: entryPoints[name], writable: true, enumerable: true, configurable: true });
  }
})();
