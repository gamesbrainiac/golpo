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

  // golpo-sdk:@golpo/plugin-sdk
  var definePlugin = (plugin) => plugin;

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
  var src_default = definePlugin({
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
