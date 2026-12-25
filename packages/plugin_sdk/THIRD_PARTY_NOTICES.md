# Third-party notices

`@golpoaudio/plugin-sdk` is MIT licensed (see `LICENSE`). It depends on the packages below, and it ships one
compiled engine that is built from third-party code. This file lists each of them with its version and licence.
The name, version and licence come from each package's own `package.json`. The copyright lines and licence texts
are in each package's `LICENSE` file, which npm installs with the package.

## Runtime dependencies

These are installed with the SDK, as listed in `dependencies` of `package.json` and resolved in `package-lock.json`.

| Package | Version | Licence | Copyright (from its LICENSE file) |
| --- | --- | --- | --- |
| esbuild | 0.28.2 | MIT | Copyright (c) 2020 Evan Wallace |
| @esbuild/aix-ppc64, @esbuild/android-arm, @esbuild/android-arm64, @esbuild/android-x64, @esbuild/darwin-arm64, @esbuild/darwin-x64, @esbuild/freebsd-arm64, @esbuild/freebsd-x64, @esbuild/linux-arm, @esbuild/linux-arm64, @esbuild/linux-ia32, @esbuild/linux-loong64, @esbuild/linux-mips64el, @esbuild/linux-ppc64, @esbuild/linux-riscv64, @esbuild/linux-s390x, @esbuild/linux-x64, @esbuild/netbsd-arm64, @esbuild/netbsd-x64, @esbuild/openbsd-arm64, @esbuild/openbsd-x64, @esbuild/openharmony-arm64, @esbuild/sunos-x64, @esbuild/win32-arm64, @esbuild/win32-ia32, @esbuild/win32-x64 | 0.28.2 | MIT | Copyright (c) 2020 Evan Wallace (platform binaries of esbuild; npm installs only the one for the current platform) |
| markdown-it | 15.0.3 | MIT | Copyright (c) 2014 Vitaly Puzrin, Alex Kocharin |
| argparse | 3.0.4 | PSF-2.0 (Python Software Foundation License Version 2) | Python Software Foundation (the years are in its LICENSE file) |
| entities | 8.1.0 | BSD-2-Clause | Copyright (c) Felix Böhm |
| linkify-it | 6.1.0 | MIT | Copyright (c) 2015 Vitaly Puzrin |
| mdurl | 2.1.0 | MIT | Copyright (c) 2015 Vitaly Puzrin, Alex Kocharin |
| punycode.js | 2.3.1 | MIT | Copyright Mathias Bynens |
| uc.micro | 3.0.0 | MIT | Copyright Mathias Bynens |

`argparse` is licensed under the Python Software Foundation License Version 2 rather than MIT, BSD, ISC or
Apache-2.0. It is a permissive licence that allows redistribution with its notice kept, and it is listed here for that reason.

## Bundled engine

| Component | Version | Licence | Where in this package |
| --- | --- | --- | --- |
| quickjs-ng, the JavaScript engine that the plugin harness runs plugins in (compiled to WebAssembly) | v0.18.0 | MIT | `engine/golpo_qjs.wasm`, with `engine/provenance.json` |

The copyright lines of quickjs-ng are: Copyright (c) 2017-2026 Fabrice Bellard; Copyright (c) 2017-2024 Charlie Gordon;
Copyright (c) 2023-2026 Ben Noordhuis. The shim compiled into the same file is part of this repository and is covered by the SDK licence, MIT.

## Development-only packages

Packages used only to build or test the SDK (listed under `devDependencies`) are not shipped in the package and are not listed here.
