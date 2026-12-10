"use strict";
// TEST ONLY sample bundle, packed by the plugin SDK (REF-109).
(function () {
  globalThis.search = async function (query, page) {
    return { items: [], nextPage: null };
  };
})();
