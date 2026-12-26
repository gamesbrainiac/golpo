// Builds fixture dependency trees for the audit tests and the quality-gates scenario. Nothing here reads the
// real repository: a tree is a temporary directory with a pubspec.lock, pub cache, package-lock.json files,
// build.gradle.kts files and a Gradle module cache written from the description given.
import { mkdirSync, mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';

export const MIT_TEXT = `MIT License

Copyright (c) 2024 Someone

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND.
`;
export const BSD3_TEXT = `Copyright 2024 The Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided
that the following conditions are met:
    * Redistributions of source code must retain the above copyright notice.
    * Redistributions in binary form must reproduce the above copyright notice.
    * Neither the name of the Authors nor the names of its contributors may be used to endorse or promote products.
`;
export const GPL_TEXT = `GNU GENERAL PUBLIC LICENSE
Version 3, 29 June 2007

Everyone is permitted to copy and distribute verbatim copies of this license document.
`;
export const MPL_TEXT = `Mozilla Public License Version 2.0
==================================

1. Definitions. ... "Secondary License" means either the GNU General Public License, Version 2.0,
the GNU Lesser General Public License, Version 2.1, the GNU Affero General Public License, Version 3.0.
`;
export const GIBBERISH_TEXT = 'All rights reserved by the author. Ask before use.\n';

const write = (file, content) => {
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, content);
};

/**
 * A fixture tree. `dart`: [{name, version, licenceFiles: {fileName: text} | null, source?}],
 * `npm`: {dir: [{name, version, license?, dev?, nodeModulesLicense?}]},
 * `gradle`: [{coordinate: 'g:a:v', config?, pomLicence?}], `vendored`: [{name, text}].
 * Returns { root, pubCache, gradleHome }.
 */
export function makeTree({ dart = [], npm = {}, gradle = [], vendored = [] } = {}) {
  const base = mkdtempSync(join(tmpdir(), 'golpo-audit-'));
  const root = join(base, 'repo');
  const pubCache = join(base, 'pub-cache');
  const gradleHome = join(base, 'gradle-home');
  mkdirSync(root, { recursive: true });
  if (dart.length) {
    let lock = 'packages:\n';
    for (const d of dart) {
      lock += `  ${d.name}:\n    dependency: "${d.dependency ?? 'direct main'}"\n    description:\n      name: ${d.name}\n      url: "https://pub.dev"\n    source: ${d.source ?? 'hosted'}\n    version: "${d.version}"\n`;
      if (d.licenceFiles) {
        for (const [f, text] of Object.entries(d.licenceFiles)) write(join(pubCache, 'hosted/pub.dev', `${d.name}-${d.version}`, f), text);
      } else if (d.licenceFiles === null) {
        write(join(pubCache, 'hosted/pub.dev', `${d.name}-${d.version}`, 'README.md'), 'no licence here\n');
      }
    }
    write(join(root, 'pubspec.lock'), lock);
  }
  for (const [dir, pkgs] of Object.entries(npm)) {
    const packages = { '': { name: dir, version: '1.0.0' } };
    for (const p of pkgs) {
      packages[`node_modules/${p.name}`] = {
        version: p.version,
        ...(p.license !== undefined ? { license: p.license } : {}),
        ...(p.dev ? { dev: true } : {}),
      };
      if (p.nodeModulesLicense) write(join(root, dir, 'node_modules', p.name, 'package.json'), JSON.stringify({ name: p.name, license: p.nodeModulesLicense }));
    }
    write(join(root, dir, 'package-lock.json'), JSON.stringify({ name: dir, lockfileVersion: 3, packages }, null, 2));
  }
  if (gradle.length) {
    const lines = gradle.map((g) => `    ${g.config ?? 'implementation'}("${g.coordinate}")`);
    write(join(root, 'app/android/app/build.gradle.kts'), `dependencies {\n${lines.join('\n')}\n}\n`);
    for (const g of gradle) {
      const [group, artifact, version] = g.coordinate.split(':');
      if (g.pomLicence !== undefined) {
        const licences = g.pomLicence ? `<licenses><license><name>${g.pomLicence}</name></license></licenses>` : '';
        write(join(gradleHome, 'caches/modules-2/files-2.1', group, artifact, version, 'abc123', `${artifact}-${version}.pom`), `<project>${licences}</project>`);
      }
    }
  }
  for (const v of vendored) write(join(root, 'native', v.name, 'LICENSE'), v.text);
  return { root, pubCache, gradleHome };
}
