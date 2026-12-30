import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, describe, it } from 'node:test';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { audit, checkListed, generate, refusalReason, EntitlementError } from '../entitlements.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const REAL = join(here, '../../..');
const dirs = [];
after(() => dirs.forEach((d) => rmSync(d, { recursive: true, force: true })));

const plistXml = (obj) => {
  const v = (x) => (Array.isArray(x) ? `<array>${x.map(v).join('')}</array>` : x === true ? '<true/>' : typeof x === 'object' ? `<dict>${Object.entries(x).map(([k, y]) => `<key>${k}</key>${v(y)}`).join('')}</dict>` : `<string>${x}</string>`);
  return `<?xml version="1.0" encoding="UTF-8"?><plist version="1.0">${v(obj)}</plist>`;
};
/** A made-up app/ios folder: files is { 'Runner/Info.plist': object, 'Runner/Runner.entitlements': object, 'Runner.xcodeproj/project.pbxproj': text }. */
function fake(files) {
  const root = mkdtempSync(join(tmpdir(), 'golpo-ent-'));
  dirs.push(root);
  for (const [name, content] of Object.entries(files)) {
    const path = join(root, 'app/ios', name);
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, typeof content === 'string' ? content : plistXml(content));
  }
  return root;
}
const base = { 'Runner/Info.plist': { UIBackgroundModes: ['audio'] } };

describe('the real app/ios', () => {
  it('declares no entitlement a free Apple ID lacks, and the list is what the files say', () => {
    const fragment = generate(REAL);
    assert.deepEqual(fragment.entitlements, []);
    assert.deepEqual(checkListed(fragment, REAL), []);
    assert.ok(audit(REAL).capabilities.some((c) => c.what.startsWith('background mode audio')));
  });
  it('lists the local network text for the AI server only, no Bonjour, no remote push, no CarPlay', () => {
    const r = audit(REAL);
    assert.deepEqual(r.findings, []);
    assert.match(r.privacy.NSLocalNetworkUsageDescription, /AI server on your home network/);
  });
});

describe('made-up files', () => {
  it('no entitlements file gives an empty list', () => {
    assert.deepEqual(generate(fake(base)), { entitlements: [], privacy: {} });
  });
  it('lists entitlements of the app and an extension, sorted, without the implicit ones', () => {
    const root = fake({
      ...base,
      'Runner/Runner.entitlements': { 'com.apple.security.application-groups': ['group.x'], 'application-identifier': 'x' },
      'Ext/Ext.entitlements': { 'keychain-access-groups': ['$(AppIdentifierPrefix)x'] },
    });
    assert.deepEqual(generate(root).entitlements, ['com.apple.security.application-groups', 'keychain-access-groups']);
  });
  it('reads usage descriptions into the privacy part', () => {
    const root = fake({ 'Runner/Info.plist': { NSMicrophoneUsageDescription: 'Records.' } });
    assert.deepEqual(generate(root).privacy, { NSMicrophoneUsageDescription: 'Records.' });
  });
  it('fails on an entitlement a free Apple ID cannot grant', () => {
    const root = fake({ ...base, 'Runner/Runner.entitlements': { 'aps-environment': 'production' } });
    assert.throws(() => generate(root), (e) => e instanceof EntitlementError && /aps-environment/.test(e.message) && /free Apple ID/.test(e.message));
  });
  it('passes it when named with a reason, and not with an empty one', () => {
    const root = fake({ ...base, 'Runner/Runner.entitlements': { 'aps-environment': 'production' } });
    assert.deepEqual(generate(root, { allow: { 'aps-environment': 'only the store edition signs it' } }).entitlements, ['aps-environment']);
    assert.throws(() => generate(root, { allow: { 'aps-environment': ' ' } }), /needs a reason/);
  });
  it('fails on an unknown developer entitlement and accepts a personal-team one', () => {
    assert.equal(refusalReason('com.apple.developer.something-new') !== null, true);
    assert.equal(refusalReason('com.apple.security.application-groups'), null);
  });
  it('fails on remote push and on a search in the local network in Info.plist', () => {
    assert.throws(() => generate(fake({ 'Runner/Info.plist': { UIBackgroundModes: ['audio', 'remote-notification'] } })), /remote-notification/);
    assert.throws(() => generate(fake({ 'Runner/Info.plist': { NSBonjourServices: ['_googlecast._tcp'] } })), /local network/);
    assert.deepEqual(generate(fake({ 'Runner/Info.plist': { NSLocalNetworkUsageDescription: 'x' } })).privacy, { NSLocalNetworkUsageDescription: 'x' });
  });
  it('fails on a project that names a missing entitlements file or switches a capability on', () => {
    assert.throws(() => generate(fake({ ...base, 'Runner.xcodeproj/project.pbxproj': 'CODE_SIGN_ENTITLEMENTS = Runner/Gone.entitlements;' })), /does not exist/);
    assert.throws(() => generate(fake({ ...base, 'Runner.xcodeproj/project.pbxproj': 'com.apple.Push = { enabled = 1; };' })), /com\.apple\.Push/);
  });
  it('checkListed fails when the list and the files differ, both ways', () => {
    const root = fake({ ...base, 'Runner/Runner.entitlements': { 'keychain-access-groups': ['a'] }, 'Runner/Info.plist': { NSCameraUsageDescription: 'Photos.' } });
    assert.deepEqual(checkListed({ entitlements: ['keychain-access-groups'], privacy: { NSCameraUsageDescription: 'Photos.' } }, root), []);
    assert.match(checkListed({ entitlements: [], privacy: { NSCameraUsageDescription: 'Photos.' } }, root).join('\n'), /keychain-access-groups is declared/);
    assert.match(checkListed({ entitlements: ['keychain-access-groups', 'com.apple.security.application-groups'], privacy: { NSCameraUsageDescription: 'Photos.' } }, root).join('\n'), /application-groups is listed/);
    assert.match(checkListed({ entitlements: ['keychain-access-groups'], privacy: {} }, root).join('\n'), /NSCameraUsageDescription is in an Info.plist/);
    assert.match(checkListed({ entitlements: ['keychain-access-groups'], privacy: { NSCameraUsageDescription: 'Other', NSMicrophoneUsageDescription: 'm' } }, root).join('\n'), /described differently[\s\S]*listed but in no Info.plist/);
  });
  it('a damaged entitlements file is an error naming the file', () => {
    assert.throws(() => generate(fake({ ...base, 'Runner/Runner.entitlements': 'not a plist' })), /Runner\.entitlements/);
  });
});

describe('the command', () => {
  const run = (...args) => spawnSync(process.execPath, [join(here, '../entitlements.mjs'), ...args], { encoding: 'utf8' });
  it('prints the fragment of the real files and checks a file against them', () => {
    const out = run('--root', REAL);
    assert.equal(out.status, 0);
    const fragment = JSON.parse(out.stdout);
    // no entitlement at all; the privacy part is what the Info.plist files declare, and the AltStore base lists exactly that
    assert.deepEqual(fragment.entitlements, []);
    assert.deepEqual(Object.keys(fragment.privacy), ['NSLocalNetworkUsageDescription', 'NSSpeechRecognitionUsageDescription']);
    assert.deepEqual(fragment, JSON.parse(readFileSync(join(here, '../altstore/base.json'), 'utf8')).apps[0].appPermissions);
    const root = fake({ ...base, 'Runner/Runner.entitlements': { 'keychain-access-groups': ['a'] } });
    const file = join(root, 'listed.json');
    writeFileSync(file, JSON.stringify(fragment));
    const bad = run('--check', file, '--root', root);
    assert.equal(bad.status, 1);
    assert.match(bad.stderr, /keychain-access-groups/);
    assert.equal(run('--bogus').status, 2);
  });
});
