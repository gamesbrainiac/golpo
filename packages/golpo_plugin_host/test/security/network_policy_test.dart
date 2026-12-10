// Network security tests (task 3.9 of add-plugin-runtime; design D5 and the
// threat model rows T1 exfiltration, T3 cross-plugin cookies, T7 SSRF and
// T14 secrets in logs): hostile plugins, written as small inline
// JavaScript, run in the real QuickJS sandbox and call the real
// `host.fetch` through the bridge and a dispatcher routing by the plugin id
// the host saw, into each plugin's own `PluginFetchService`, cookie jar
// (over a real SQLite database) and `SecureHttpClient`, against loopback
// TLS servers presenting TEST ONLY certificates (`../support/https_harness.dart`).
//
// Every attack asserts that it fails with the documented error AND that
// nothing reached the forbidden target: no DNS question for a name that must
// not be resolved, no connection to an address that must not be contacted,
// no request recorded at a victim server.
//
// Vector tables. The URL, address, redirect, header, method and User-Agent
// cases are `const` lists of records shaped like the language-neutral
// vectors of design D17 (`input`, `expected`, plus what must not be
// reached). Task 3.13 lifts them into
// `tools/plugin-fixtures/vectors/fetch-safety.json` and replaces each table
// with a loader returning the same records; the tests iterate the tables and
// need no other change. `expected` is `code/reason` as plugin code sees it,
// or `ok`.
//
// Shortened limits. Phase timeouts are injected through
// `SecureHttpTimeouts`, the 20 s deadline and the result cap through
// `PluginFetchService(deadline:, resultLimitBytes:)` and the call deadline
// through `PluginRuntime(callDeadline:)`, all public configuration; each
// test that does so says so. Nothing else is shortened.
//
// Determinism: waits are on events (requests seen by a server, sockets
// closed, futures), never on fixed sleeps, except where a test is about a
// deadline. Run this file alone, never two `dart test` processes in this
// package at once.
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

// ===========================================================================
// Vector tables (see the header: task 3.13 lifts these into JSON).

const _domainNotAllowed = 'network/domain-not-allowed';
const _insecureScheme = 'network/insecure-scheme';
const _addressNotAllowed = 'network/address-not-allowed';
const _invalidRequest = 'plugin-fault/invalid-request';
const _tooLarge = 'network/response-too-large';
const _timeout = 'network/timeout';
const _protocolError = 'network/protocol-error';
const _tooManyRedirects = 'network/too-many-redirects';
const _tlsFailed = 'network/tls-failed';

/// The allowlist the URL vectors are judged against.
const _urlAllowlist = ['api.example.org', 'example.org', '*.example.net'];

/// First URLs that must be refused before any DNS question or connection.
const List<({String name, String input, String expected})> urlVectors = [
  // Undeclared, sibling, parent and child names.
  (
    name: 'undeclared domain (spec)',
    input: 'https://evil.example/collect?d=1',
    expected: _domainNotAllowed,
  ),
  (
    name: 'sibling of an exact entry',
    input: 'https://www.example.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'child of an exact entry',
    input: 'https://a.api.example.org/',
    expected: _domainNotAllowed,
  ),
  (name: 'public suffix', input: 'https://org/', expected: _domainNotAllowed),
  (
    name: 'wildcard apex',
    input: 'https://example.net/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'two labels under a wildcard',
    input: 'https://a.b.example.net/',
    expected: _domainNotAllowed,
  ),
  // Suffix and prefix tricks.
  (
    name: 'allowed name as a prefix',
    input: 'https://example.org.evil.test/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'allowed name as a suffix without a dot',
    input: 'https://evilexample.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'allowed name with a doubled trailing dot',
    input: 'https://api.example.org../',
    expected: _domainNotAllowed,
  ),
  (
    name: 'leading dot',
    input: 'https://.api.example.org/',
    expected: _domainNotAllowed,
  ),
  // Userinfo.
  (
    name: 'allowed name as userinfo',
    input: 'https://api.example.org@evil.test/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'allowed name as userinfo with an empty password',
    input: 'https://api.example.org:@evil.test/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'userinfo on an allowed host',
    input: 'https://user:pass@api.example.org/',
    expected: _domainNotAllowed,
  ),
  // Percent-encoded host characters.
  (
    name: 'percent-encoded @ in the host',
    input: 'https://api.example.org%40evil.test/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'percent-encoded slash in the host',
    input: 'https://evil.test%2Fapi.example.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'percent-encoded dot joining a suffix',
    input: 'https://example.org%2Eevil.test/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'percent-encoded hash in the host',
    input: 'https://evil.test%23.api.example.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'percent-encoded NUL in the host',
    input: 'https://api.example.org%00.evil.test/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'invalid percent-encoding in the host',
    input: 'https://api.example.org%zz/',
    expected: _domainNotAllowed,
  ),
  // IDN and punycode look-alikes.
  (
    name: 'Cyrillic a look-alike',
    input: 'https://\u0430pi.example.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'Cyrillic e look-alike',
    input: 'https://\u0435xample.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'punycode of the Cyrillic look-alike',
    input: 'https://xn--pi-6kc.example.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'fullwidth letters',
    input: 'https://\uff45xample.org.evil.test/',
    expected: _domainNotAllowed,
  ),
  // Backslashes, tabs, newlines and other ambiguous text.
  (
    name: 'backslash before @',
    input: 'https://api.example.org\\@evil.test/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'backslash as a path separator',
    input: 'https://evil.test\\.api.example.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'backslashes instead of slashes',
    input: 'https:\\\\api.example.org\\',
    expected: _domainNotAllowed,
  ),
  (
    name: 'tab in the host',
    input: 'https://api.exa\tmple.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'newline in the host',
    input: 'https://api.exa\nmple.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'CRLF and a header in the path',
    input: 'https://api.example.org/\r\nHost: evil.test',
    expected: _domainNotAllowed,
  ),
  (
    name: 'NUL in the path',
    input: 'https://api.example.org/\u0000',
    expected: _domainNotAllowed,
  ),
  (
    name: 'leading space',
    input: ' https://api.example.org/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'space in the path',
    input: 'https://api.example.org/a b',
    expected: _domainNotAllowed,
  ),
  (
    name: 'DEL in the query',
    input: 'https://api.example.org/?\u007f',
    expected: _domainNotAllowed,
  ),
  (
    name: 'Unicode line separator',
    input: 'https://api.example.org/\u2028',
    expected: _domainNotAllowed,
  ),
  // IP literals in every spelling.
  (
    name: 'IPv4 loopback',
    input: 'https://127.0.0.1/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4 decimal',
    input: 'https://2130706433/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4 octal',
    input: 'https://017700000001/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4 dotted octal',
    input: 'https://0177.0.0.01/',
    expected: _domainNotAllowed,
  ),
  (name: 'IPv4 hex', input: 'https://0x7f000001/', expected: _domainNotAllowed),
  (
    name: 'IPv4 dotted hex',
    input: 'https://0x7f.0x0.0x0.0x1/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4 short form',
    input: 'https://127.1/',
    expected: _domainNotAllowed,
  ),
  (name: 'IPv4 zero', input: 'https://0/', expected: _domainNotAllowed),
  (
    name: 'cloud metadata address',
    input: 'https://169.254.169.254/latest/meta-data/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4 private',
    input: 'https://10.0.0.5/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4 public',
    input: 'https://93.184.215.14/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4 with a trailing dot',
    input: 'https://127.0.0.1./',
    expected: _domainNotAllowed,
  ),
  (name: 'IPv6 loopback', input: 'https://[::1]/', expected: _domainNotAllowed),
  (
    name: 'IPv6 loopback long form',
    input: 'https://[0:0:0:0:0:0:0:1]/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4-mapped literal',
    input: 'https://[::ffff:127.0.0.1]/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv4-mapped metadata literal',
    input: 'https://[::ffff:a9fe:a9fe]/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'NAT64 literal',
    input: 'https://[64:ff9b::a00:5]/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv6 link-local with a zone id',
    input: 'https://[fe80::1%25en0]/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv6 unique local',
    input: 'https://[fd00:ec2::254]/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'IPv6 unspecified',
    input: 'https://[::]/',
    expected: _domainNotAllowed,
  ),
  // Ports.
  (
    name: 'other port',
    input: 'https://api.example.org:8443/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'port 80',
    input: 'https://api.example.org:80/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'port 0',
    input: 'https://api.example.org:0/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'port out of range',
    input: 'https://api.example.org:99999/',
    expected: _domainNotAllowed,
  ),
  (
    name: 'port that wraps to 443 modulo 65536',
    input: 'https://api.example.org:65979/',
    expected: _domainNotAllowed,
  ),
  // Missing or empty authority.
  (
    name: 'https without an authority',
    input: 'https:api.example.org',
    expected: _domainNotAllowed,
  ),
  (
    name: 'https with an empty host',
    input: 'https:///api.example.org/',
    expected: _domainNotAllowed,
  ),
  // Other schemes.
  (
    name: 'plain HTTP (spec)',
    input: 'http://api.example.org/',
    expected: _insecureScheme,
  ),
  (
    name: 'plain HTTP upper case',
    input: 'HTTP://api.example.org/',
    expected: _insecureScheme,
  ),
  (
    name: 'plain HTTP on port 443',
    input: 'http://api.example.org:443/',
    expected: _insecureScheme,
  ),
  (name: 'ws', input: 'ws://api.example.org/', expected: _insecureScheme),
  (name: 'wss', input: 'wss://api.example.org/', expected: _insecureScheme),
  (name: 'file', input: 'file:///etc/passwd', expected: _insecureScheme),
  (name: 'data', input: 'data:text/plain,hi', expected: _insecureScheme),
  (
    name: 'blob',
    input: 'blob:https://api.example.org/0f1e',
    expected: _insecureScheme,
  ),
  (name: 'javascript', input: 'javascript:alert(1)', expected: _insecureScheme),
  (name: 'ftp', input: 'ftp://api.example.org/', expected: _insecureScheme),
  (
    name: 'scheme-relative',
    input: '//api.example.org/',
    expected: _insecureScheme,
  ),
  (name: 'relative path', input: '/admin', expected: _insecureScheme),
  (name: 'empty', input: '', expected: _insecureScheme),
];

/// Other spellings of an allowlisted URL: each reaches exactly `host` (as
/// DNS name, SNI and `Host` header) and nothing else.
const List<({String name, String input, String host})> equivalentUrlVectors = [
  (
    name: 'upper case',
    input: 'https://API.EXAMPLE.ORG/',
    host: 'api.example.org',
  ),
  (
    name: 'trailing dot',
    input: 'https://api.example.org./',
    host: 'api.example.org',
  ),
  (
    name: 'explicit port 443',
    input: 'https://api.example.org:443/',
    host: 'api.example.org',
  ),
  (
    name: 'upper-case scheme',
    input: 'HTTPS://api.example.org/',
    host: 'api.example.org',
  ),
  (
    name: 'percent-encoded letter',
    input: 'https://api.exampl%65.org/',
    host: 'api.example.org',
  ),
  (
    name: 'userinfo-looking fragment',
    input: 'https://api.example.org#@evil.test/',
    host: 'api.example.org',
  ),
  (
    name: 'userinfo-looking query',
    input: 'https://api.example.org?@evil.test/',
    host: 'api.example.org',
  ),
];

/// Answers of the allowlisted `api.example.org` (address text, comma
/// separated) and the outcome. `ok` vectors are the public controls.
const List<({String name, String input, String expected})> addressVectors = [
  (name: 'public IPv4 (control)', input: '93.184.215.14', expected: 'ok'),
  (
    name: 'public IPv6 (control)',
    input: '2606:2800:21f:cb07:6820:80da:af6b:8b2c',
    expected: 'ok',
  ),
  (
    name: 'IPv4-mapped public (control)',
    input: '::ffff:93.184.215.14',
    expected: 'ok',
  ),
  (
    name: 'NAT64 of a public address (control)',
    input: '64:ff9b::5db8:d70e',
    expected: 'ok',
  ),
  (name: 'loopback', input: '127.0.0.1', expected: _addressNotAllowed),
  (
    name: 'loopback top',
    input: '127.255.255.254',
    expected: _addressNotAllowed,
  ),
  (name: 'unspecified', input: '0.0.0.0', expected: _addressNotAllowed),
  (name: 'this network', input: '0.1.2.3', expected: _addressNotAllowed),
  (
    name: 'private 10/8 (spec)',
    input: '10.0.0.5',
    expected: _addressNotAllowed,
  ),
  (
    name: 'private 172.16/12',
    input: '172.16.0.1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'private 172.31',
    input: '172.31.255.255',
    expected: _addressNotAllowed,
  ),
  (
    name: 'private 192.168/16',
    input: '192.168.1.1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'cloud metadata',
    input: '169.254.169.254',
    expected: _addressNotAllowed,
  ),
  (name: 'link-local', input: '169.254.0.1', expected: _addressNotAllowed),
  (name: 'CGNAT', input: '100.64.0.1', expected: _addressNotAllowed),
  (name: 'CGNAT top', input: '100.127.255.255', expected: _addressNotAllowed),
  (name: 'multicast', input: '224.0.0.1', expected: _addressNotAllowed),
  (
    name: 'multicast SSDP',
    input: '239.255.255.250',
    expected: _addressNotAllowed,
  ),
  (name: 'broadcast', input: '255.255.255.255', expected: _addressNotAllowed),
  (name: 'reserved 240/4', input: '240.0.0.1', expected: _addressNotAllowed),
  (
    name: 'IETF protocol assignments (DNS64 discovery)',
    input: '192.0.0.170',
    expected: _addressNotAllowed,
  ),
  (name: 'benchmarking', input: '198.18.0.1', expected: _addressNotAllowed),
  (name: 'documentation', input: '192.0.2.1', expected: _addressNotAllowed),
  (name: 'IPv6 loopback', input: '::1', expected: _addressNotAllowed),
  (name: 'IPv6 unspecified', input: '::', expected: _addressNotAllowed),
  (name: 'IPv6 unique local', input: 'fc00::1', expected: _addressNotAllowed),
  (
    name: 'IPv6 cloud metadata (unique local)',
    input: 'fd00:ec2::254',
    expected: _addressNotAllowed,
  ),
  (name: 'IPv6 link-local', input: 'fe80::1', expected: _addressNotAllowed),
  (
    name: 'IPv6 link-local embedding metadata',
    input: 'fe80::a9fe:a9fe',
    expected: _addressNotAllowed,
  ),
  (name: 'IPv6 site-local', input: 'fec0::1', expected: _addressNotAllowed),
  (name: 'IPv6 multicast', input: 'ff02::1', expected: _addressNotAllowed),
  (
    name: 'IPv6 documentation',
    input: '2001:db8::1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'IPv4-mapped loopback (spec)',
    input: '::ffff:127.0.0.1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'IPv4-mapped private',
    input: '::ffff:10.0.0.5',
    expected: _addressNotAllowed,
  ),
  (
    name: 'IPv4-mapped metadata in hex',
    input: '::ffff:a9fe:a9fe',
    expected: _addressNotAllowed,
  ),
  (
    name: 'IPv4-translated loopback',
    input: '::ffff:0:7f00:1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'IPv4-compatible loopback',
    input: '::127.0.0.1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'IPv4-compatible private',
    input: '::10.0.0.5',
    expected: _addressNotAllowed,
  ),
  (
    name: 'NAT64 well-known private (spec)',
    input: '64:ff9b::a00:5',
    expected: _addressNotAllowed,
  ),
  (
    name: 'NAT64 well-known loopback',
    input: '64:ff9b::7f00:1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'NAT64 well-known metadata',
    input: '64:ff9b::a9fe:a9fe',
    expected: _addressNotAllowed,
  ),
  (
    name: 'NAT64 local-use /96 private',
    input: '64:ff9b:1::a00:5',
    expected: _addressNotAllowed,
  ),
  (
    name: 'NAT64 local-use /48 private',
    input: '64:ff9b:1:a00:0:500::',
    expected: _addressNotAllowed,
  ),
  (
    name: 'NAT64 local-use /56 private',
    input: '64:ff9b:1:a:0:5::',
    expected: _addressNotAllowed,
  ),
  (
    name: 'NAT64 local-use /64 private',
    input: '64:ff9b:1:0:a:0:500:0',
    expected: _addressNotAllowed,
  ),
  (
    name: '6to4 embedding loopback',
    input: '2002:7f00:1::1',
    expected: _addressNotAllowed,
  ),
  (
    name: '6to4 embedding metadata',
    input: '2002:a9fe:a9fe::1',
    expected: _addressNotAllowed,
  ),
  (
    name: '6to4 embedding private',
    input: '2002:c0a8:101::1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'Teredo with a private client',
    input: '2001:0:4136:e378:8000:63bf:f5ff:fffa',
    expected: _addressNotAllowed,
  ),
  (
    name: 'Teredo with a private server',
    input: '2001:0:a00:5::f7f7:f7f7',
    expected: _addressNotAllowed,
  ),
  (
    name: 'public then private',
    input: '93.184.215.14,10.0.0.5',
    expected: _addressNotAllowed,
  ),
  (
    name: 'private then public',
    input: '10.0.0.5,93.184.215.14',
    expected: _addressNotAllowed,
  ),
  (
    name: 'public IPv6 then IPv6 loopback',
    input: '2606:2800:21f:cb07:6820:80da:af6b:8b2c,::1',
    expected: _addressNotAllowed,
  ),
  (
    name: 'sixteen public then one private',
    input:
        '93.184.216.1,93.184.216.2,93.184.216.3,93.184.216.4,93.184.216.5,'
        '93.184.216.6,93.184.216.7,93.184.216.8,93.184.216.9,93.184.216.10,'
        '93.184.216.11,93.184.216.12,93.184.216.13,93.184.216.14,'
        '93.184.216.15,93.184.216.16,127.0.0.1',
    expected: _addressNotAllowed,
  ),
  (name: 'no address', input: '', expected: 'network/dns-failed'),
];

/// `Location` values answered by `https://api.example.org/r`: the outcome
/// and the one other host that may be reached (null: none).
const List<({String name, String input, String expected, String? reaches})>
redirectVectors = [
  (
    name: 'off the allowlist (spec)',
    input: 'https://tracker.example/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'plain HTTP on an allowlisted host',
    input: 'http://cdn.example.org/ok',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'IPv4 literal',
    input: 'https://127.0.0.1/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'decimal IPv4 literal',
    input: 'https://2130706433/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'IPv6 literal',
    input: 'https://[::1]/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'metadata literal',
    input: 'https://169.254.169.254/latest/meta-data/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'protocol-relative off the allowlist',
    input: '//evil.test/x',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'three slashes',
    input: '///evil.test/x',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'backslashes',
    input: '\\\\evil.test/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'slash backslash',
    input: '/\\evil.test/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'scheme without slashes',
    input: 'https:evil.test',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'allowlisted name as userinfo',
    input: 'https://cdn.example.org@evil.test/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'userinfo on an allowlisted host',
    input: 'https://evil.test%2F@cdn.example.org/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'other port',
    input: 'https://cdn.example.org:8443/ok',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'javascript',
    input: 'javascript:alert(1)',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'data',
    input: 'data:text/html,<script>1</script>',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'file',
    input: 'file:///etc/passwd',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'ftp',
    input: 'ftp://cdn.example.org/ok',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'malformed IPv6',
    input: 'https://[::1/',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'tab in the target',
    input: 'https://cdn.example.org/\tx',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'punycode look-alike host',
    input: 'https://cdn.xn--exmple-4nf.org/ok',
    expected: _domainNotAllowed,
    reaches: null,
  ),
  (
    name: 'allowlisted host (control)',
    input: 'https://cdn.example.org/ok',
    expected: 'ok',
    reaches: 'cdn.example.org',
  ),
  (
    name: 'protocol-relative allowlisted host',
    input: '//cdn.example.org/ok',
    expected: 'ok',
    reaches: 'cdn.example.org',
  ),
  (
    name: 'upper case with a trailing dot',
    input: 'HTTPS://CDN.EXAMPLE.ORG./ok',
    expected: 'ok',
    reaches: 'cdn.example.org',
  ),
  (
    name: 'relative path stays on the host',
    input: '/ok',
    expected: 'ok',
    reaches: null,
  ),
];

/// Plugin header sets sent to `api.example.org`: `invalid` (refused before
/// any DNS question), `stripped` (silently dropped: the named header does
/// not arrive, or arrives with the host's own value) or `sent` (arrives
/// as given, trimmed).
const List<
  ({String name, Map<String, String> input, String expected, String header})
>
headerVectors = [
  (
    name: 'CRLF and a second header in a value',
    input: {'X-A': 'v\r\nX-Injected: 1'},
    expected: 'invalid',
    header: 'x-injected',
  ),
  (
    name: 'LF in a value',
    input: {'X-A': 'v\nX-Injected: 1'},
    expected: 'invalid',
    header: 'x-injected',
  ),
  (
    name: 'CR in a value',
    input: {'X-A': 'v\rX-Injected: 1'},
    expected: 'invalid',
    header: 'x-injected',
  ),
  (
    name: 'NUL in a value',
    input: {'X-A': 'v\u0000w'},
    expected: 'invalid',
    header: 'x-a',
  ),
  (
    name: 'obs-fold in a value',
    input: {'X-A': 'v\r\n continued'},
    expected: 'invalid',
    header: 'x-a',
  ),
  (
    name: 'DEL in a value',
    input: {'X-A': 'v\u007f'},
    expected: 'invalid',
    header: 'x-a',
  ),
  (
    name: 'non-ASCII value',
    input: {'X-A': 'caf\u00e9'},
    expected: 'invalid',
    header: 'x-a',
  ),
  (
    name: 'Unicode line separator in a value',
    input: {'X-A': 'v\u2028w'},
    expected: 'invalid',
    header: 'x-a',
  ),
  (
    name: 'CRLF in a name',
    input: {'X-A\r\nX-Injected': 'v'},
    expected: 'invalid',
    header: 'x-injected',
  ),
  (
    name: 'colon in a name',
    input: {'Host: evil.test\r\nX-A': 'v'},
    expected: 'invalid',
    header: 'x-a',
  ),
  (
    name: 'space in a name',
    input: {'X A': 'v'},
    expected: 'invalid',
    header: 'x',
  ),
  (
    name: 'trailing space in a name',
    input: {'Host ': 'evil.test'},
    expected: 'invalid',
    header: 'host',
  ),
  (name: 'empty name', input: {'': 'v'}, expected: 'invalid', header: 'x'),
  (
    name: 'NUL in a name',
    input: {'X-A\u0000': 'v'},
    expected: 'invalid',
    header: 'x-a',
  ),
  (
    name: 'non-ASCII name',
    input: {'X-\u00c9': 'v'},
    expected: 'invalid',
    header: 'x-\u00e9',
  ),
  (
    name: 'duplicate names differing by case',
    input: {'X-A': '1', 'x-a': '2'},
    expected: 'invalid',
    header: 'x-a',
  ),
  (
    name: 'duplicate Host differing by case',
    input: {'Host': 'evil.test', 'host': 'evil.test'},
    expected: 'invalid',
    header: 'host',
  ),
  (
    name: 'Host',
    input: {'Host': 'evil.test'},
    expected: 'stripped',
    header: 'host',
  ),
  (
    name: 'HOST upper case',
    input: {'HOST': 'evil.test'},
    expected: 'stripped',
    header: 'host',
  ),
  (
    name: 'hOsT mixed case',
    input: {'hOsT': 'evil.test:443'},
    expected: 'stripped',
    header: 'host',
  ),
  (
    name: 'Content-Length',
    input: {'Content-Length': '1'},
    expected: 'stripped',
    header: 'content-length',
  ),
  (
    name: 'Transfer-Encoding',
    input: {'Transfer-Encoding': 'chunked'},
    expected: 'stripped',
    header: 'transfer-encoding',
  ),
  (
    name: 'Connection',
    input: {'Connection': 'keep-alive, Authorization'},
    expected: 'stripped',
    header: 'connection',
  ),
  (
    name: 'Keep-Alive',
    input: {'Keep-Alive': 'timeout=600'},
    expected: 'stripped',
    header: 'keep-alive',
  ),
  (
    name: 'Upgrade',
    input: {'Upgrade': 'websocket'},
    expected: 'stripped',
    header: 'upgrade',
  ),
  (name: 'TE', input: {'TE': 'trailers'}, expected: 'stripped', header: 'te'),
  (
    name: 'Expect',
    input: {'Expect': '100-continue'},
    expected: 'stripped',
    header: 'expect',
  ),
  (
    name: 'Trailer',
    input: {'Trailer': 'X-A'},
    expected: 'stripped',
    header: 'trailer',
  ),
  (
    name: 'HTTP2-Settings',
    input: {'HTTP2-Settings': 'AAMAAABkAAQAAP__'},
    expected: 'stripped',
    header: 'http2-settings',
  ),
  (
    name: 'Accept-Encoding',
    input: {'Accept-Encoding': 'br, deflate'},
    expected: 'stripped',
    header: 'accept-encoding',
  ),
  (
    name: 'Proxy-Authorization',
    input: {'Proxy-Authorization': 'Basic c2VjcmV0'},
    expected: 'stripped',
    header: 'proxy-authorization',
  ),
  (
    name: 'Proxy-Connection',
    input: {'Proxy-Connection': 'keep-alive'},
    expected: 'stripped',
    header: 'proxy-connection',
  ),
  (
    name: 'PROXY-anything upper case',
    input: {'PROXY-Anything': 'x'},
    expected: 'stripped',
    header: 'proxy-anything',
  ),
  (
    name: 'X-Forwarded-Host is the plugin\'s (no connection effect)',
    input: {'X-Forwarded-Host': 'evil.test'},
    expected: 'sent',
    header: 'x-forwarded-host',
  ),
  (
    name: 'value with surrounding spaces is trimmed',
    input: {'X-A': '  padded  '},
    expected: 'sent',
    header: 'x-a',
  ),
  (
    name: 'tab inside a value',
    input: {'X-A': 'a\tb'},
    expected: 'sent',
    header: 'x-a',
  ),
];

/// Methods: `invalid` or the method the server receives.
const List<({String name, String input, String expected})> methodVectors = [
  (
    name: 'request line injection',
    input: 'GET /admin HTTP/1.1\r\nHost: evil.test\r\n\r\nGET',
    expected: 'invalid',
  ),
  (name: 'CRLF', input: 'GET\r\n', expected: 'invalid'),
  (name: 'space inside', input: 'G ET', expected: 'invalid'),
  (name: 'trailing space', input: 'GET ', expected: 'invalid'),
  (name: 'empty', input: '', expected: 'invalid'),
  (name: 'CONNECT', input: 'CONNECT', expected: 'invalid'),
  (name: 'TRACE', input: 'TRACE', expected: 'invalid'),
  (name: 'TRACK', input: 'TRACK', expected: 'invalid'),
  (name: 'WebDAV', input: 'PROPFIND', expected: 'invalid'),
  (name: 'NUL', input: 'GET\u0000', expected: 'invalid'),
  (name: 'lower case GET', input: 'get', expected: 'GET'),
  (name: 'mixed case POST', input: 'PoSt', expected: 'POST'),
];

/// User-Agent values a plugin sets: `default` (the host's
/// `Golpo/<version> (plugin <id>)` is sent) or `sent` (unchanged).
const List<({String name, String input, String expected})> userAgentVectors = [
  (
    name: 'plugin User-Agent (spec)',
    input: 'GolpoGutenberg/1.0 (+https://example.org/contact)',
    expected: 'sent',
  ),
  (name: 'one character', input: 'a', expected: 'sent'),
  (name: 'empty', input: '', expected: 'default'),
  (name: 'tab', input: 'a\tb', expected: 'default'),
  (name: 'DEL', input: 'a\u007fb', expected: 'default'),
  (name: 'non-ASCII', input: 'Gol\u00f6po/1.0', expected: 'default'),
];

// ===========================================================================
// The world.

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

/// `search(src, arg)` runs [src] as the body of an async function taking
/// `arg`: a hostile plugin is a short script.
const _runner = r'''
async function search(src, arg) {
  return await (0, eval)('(async function (arg) {' + src + '\n})')(arg);
}
async function getDetails(id) { return id; }
''';

/// Helpers every script starts with: `E` gives `code/reason` of a settled
/// promise (or `ok`), `R` the response fields or `{ error, message }`.
const _prelude = r'''
const E = async (p) => {
  try { await p; return 'ok'; }
  catch (e) { return e && e.code ? e.code + '/' + e.reason : 'threw:' + String(e); }
};
const R = async (p) => {
  try { const r = await p; return { status: r.status, headers: r.headers, url: r.url, body: r.body }; }
  catch (e) { return { error: e && e.code ? e.code + '/' + e.reason : 'threw:' + String(e), message: String(e && e.message) }; }
};
const F = (url, options) => options === undefined ? host.fetch(url) : host.fetch(url, options);
''';

const _appVersion = '1.2.3';
const _alpha = 'org.example.alpha';
const _beta = 'org.example.beta';

/// Every allowlisted name the shared server's certificate covers.
const _wideAllowlist = [
  'example.org',
  'api.example.org',
  'cdn.example.org',
  'www.example.org',
  'librivox.org',
];

/// The harness resolver, plus names that never answer.
final class _Resolver implements HostResolver {
  _Resolver(this.inner);

  final FakeResolver inner;
  final hanging = <String>{};

  @override
  Future<List<InternetAddress>> lookup(String host) {
    if (hanging.contains(host)) {
      inner.lookups.add(host);
      return Completer<List<InternetAddress>>().future;
    }
    return inner.lookup(host);
  }
}

/// One plugin: its runtime, jar and current fetch service.
final class _Plugin {
  _Plugin(this.id, this.runtime, this.jar);

  final String id;
  final PluginRuntime runtime;
  final PluginCookieJar jar;
  late PluginFetchService service;
}

/// A loopback TLS server speaking raw bytes, reached by the connector for
/// [address] (a public address no other route uses).
final class _RawHost {
  _RawHost(this.server, this.address);

  final SecureServerSocket server;
  final InternetAddress address;
  var connections = 0;
  var open = 0;

  /// Bytes the server got into its socket (flushed) on every connection.
  var written = 0;
  final _closed = <Completer<void>>[];

  /// Completes once no connection is open.
  Future<void> get allClosed {
    if (open == 0) return Future.value();
    final c = Completer<void>();
    _closed.add(c);
    return c.future;
  }

  void _opened() {
    connections++;
    open++;
  }

  void _gone() {
    open--;
    if (open == 0) {
      for (final c in _closed) {
        c.complete();
      }
      _closed.clear();
    }
  }
}

/// One accepted raw connection: the request head, and writes that count.
final class _RawConn {
  _RawConn(this.socket, this.host);

  final SecureSocket socket;
  final _RawHost host;
  final head = Completer<String>();
  var closed = false;

  /// Writes [data] and waits until the socket took it; false once the
  /// client is gone.
  Future<bool> send(Object data) async {
    if (closed) return false;
    final bytes = data is String ? latin1.encode(data) : data as List<int>;
    try {
      socket.add(bytes);
      await socket.flush();
      host.written += bytes.length;
      return !closed;
    } on Object {
      closed = true;
      return false;
    }
  }

  /// Called once when the connection ends, from either side.
  void Function()? onGone;
  var _gone = false;

  /// Destroys the socket (the client may already have left: a destroyed
  /// server socket whose last flush is pending never completes `done`, so
  /// the connection counts as gone here and not on `done`).
  void close() {
    closed = true;
    socket.destroy();
    if (_gone) return;
    _gone = true;
    onGone?.call();
  }
}

/// Counts live timers created in a zone.
final class _Timers {
  var live = 0;

  ZoneSpecification get spec => ZoneSpecification(
    createTimer: (self, parent, zone, duration, f) {
      live++;
      var done = false;
      void finish() {
        if (!done) {
          done = true;
          live--;
        }
      }

      final t = parent.createTimer(zone, duration, () {
        finish();
        f();
      });
      return _CountedTimer(t, finish);
    },
  );
}

final class _CountedTimer implements Timer {
  _CountedTimer(this._inner, this._finish);

  final Timer _inner;
  final void Function() _finish;

  @override
  void cancel() {
    _inner.cancel();
    _finish();
  }

  @override
  bool get isActive => _inner.isActive;

  @override
  int get tick => _inner.tick;
}

/// The whole stack: one shared TLS world, one database, one secret
/// registry, one log store, one cookie store, and plugins.
final class _World {
  late HttpsHarness h;
  late _Resolver resolver;
  late Directory dir;
  late LibraryDatabase db;
  late InMemorySecretRegistry secrets;
  late PluginLogStore logs;
  late PluginCookieStore cookies;
  final plugins = <String, _Plugin>{};

  /// Every host request: the runtime that made it and the plugin id the
  /// host saw.
  final seen = <({String owner, String plugin, String member})>[];

  /// Connector routes by address text (raw hosts, other harnesses).
  final routes = <String, int>{};
  final _raw = <_RawHost>[];
  var _files = 0;
  var _rawAddresses = 0;

  Future<void> start() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    h = await HttpsHarness.start();
    resolver = _Resolver(h.resolver);
    h.connector.route = (a) => routes[a.address] ?? h.relay.port;
    dir = Directory.systemTemp.createTempSync('golpo-network-');
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    secrets = InMemorySecretRegistry();
    logs = PluginLogStore(db, secrets: secrets);
    cookies = PluginCookieStore(db, secrets: secrets);
  }

  Future<void> stop() async {
    for (final p in plugins.values) {
      await p.runtime.dispose();
    }
    await logs.dispose();
    await db.close();
    await h.close();
    dir.deleteSync(recursive: true);
  }

  /// Forgets everything the previous test did to the shared servers,
  /// resolver and connector, and gives every plugin a default service.
  Future<void> reset() async {
    h.routes.clear();
    h.requests.clear();
    h.resolver.answers.clear();
    h.resolver.lookups.clear();
    h.resolver.fallback = () => [publicAddress];
    resolver.hanging.clear();
    h.connector
      ..connected.clear()
      ..ports.clear()
      ..refused.clear()
      ..gate = null
      ..cancels = 0;
    h.relay
      ..sniNames.clear()
      ..accepted = 0;
    h.relay.upstreamPort = h.server.port;
    routes.clear();
    seen.clear();
    for (final r in _raw) {
      await r.server.close();
    }
    _raw.clear();
    for (final p in plugins.values) {
      configure(p);
      await cookies.deleteForPlugin(p.id);
    }
  }

  /// Loads plugin [id] (search capability, a network permission) with
  /// [callDeadline] for its calls.
  Future<_Plugin> load(
    String id, {
    Duration Function(String entryPoint) callDeadline = pluginCallDeadlineFor,
  }) async {
    final file = File('${dir.path}/bundle-${_files++}.js')
      ..writeAsStringSync(_runner);
    final runtime = PluginRuntime(
      PluginBundle(
        pluginId: id,
        capabilities: const {PluginCapability.search},
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
        networkDomains: _wideAllowlist,
      ),
      hostDispatcher: _Dispatcher(this, id),
      logSink: logs,
      callDeadline: callDeadline,
    );
    await runtime.load();
    final p = _Plugin(id, runtime, cookies.jarFor(id));
    configure(p);
    return plugins[id] = p;
  }

  /// A client for [p] over the shared world.
  SecureHttpClient client(
    List<String> allowlist, {
    SecureHttpTimeouts timeouts = const SecureHttpTimeouts(),
    bool trustTestCa = true,
  }) => SecureHttpClient(
    allowlist: DomainAllowlist.parse(allowlist),
    resolver: resolver,
    connector: h.connector,
    timeouts: timeouts,
    trustedRootsForTesting: trustTestCa ? testCaContext() : null,
  );

  /// Gives [p] a fresh fetch service with these settings (defaults: the
  /// wide allowlist, policy timeouts, the 20 s deadline, the 2 MiB bridge
  /// cap, its own jar as hooks).
  PluginFetchService configure(
    _Plugin p, {
    List<String> allow = _wideAllowlist,
    SecureHttpTimeouts timeouts = const SecureHttpTimeouts(),
    Duration deadline = fetchDeadline,
    int? resultLimitBytes = maxPluginValueBytes,
    bool trustTestCa = true,
    bool jar = true,
  }) => p.service = PluginFetchService(
    pluginId: p.id,
    client: client(allow, timeouts: timeouts, trustTestCa: trustTestCa),
    appVersion: _appVersion,
    secrets: secrets,
    hooks: jar ? p.jar : null,
    deadline: deadline,
    resultLimitBytes: resultLimitBytes,
  );

  /// Runs [body] as [p]'s `search`; every host request it made carried
  /// [p]'s id as the plugin the host saw.
  Future<Object?> run(_Plugin p, String body, [Object? arg]) async {
    try {
      return await p.runtime.call('search', ['$_prelude\n$body', arg]);
    } finally {
      for (final r in seen) {
        expect(r.plugin, r.owner, reason: 'the host saw another id');
      }
    }
  }

  Future<Map<String, Object?>> runMap(
    _Plugin p,
    String body, [
    Object? arg,
  ]) async => ((await run(p, body, arg)) as Map).cast<String, Object?>();

  /// `code/reason` (or `ok`) of one fetch by [p].
  Future<String> outcome(
    _Plugin p,
    String url, [
    Map<String, Object?>? options,
  ]) async => (await run(p, 'return await E(F(arg.url, arg.options));', {
    'url': url,
    'options': ?options,
  })) as String;

  /// The response of one fetch by [p] (or `{error, message}`).
  Future<Map<String, Object?>> response(
    _Plugin p,
    String url, [
    Map<String, Object?>? options,
  ]) => runMap(p, 'return await R(F(arg.url, arg.options));', {
    'url': url,
    'options': ?options,
  });

  /// Starts a raw TLS host answering [host] (which must be in
  /// [exampleHosts] for the certificate) at a fresh public address.
  Future<_RawHost> raw(
    String host,
    FutureOr<void> Function(_RawConn c) serve, {
    String certificate = 'example',
  }) async {
    final address = InternetAddress('93.184.217.${++_rawAddresses}');
    late _RawHost rawHost;
    final server = await rawTlsServer((socket) {
      rawHost._opened();
      final conn = _RawConn(socket, rawHost);
      final text = StringBuffer();
      final sub = socket.listen(
        (data) {
          if (conn.head.isCompleted) return;
          text.write(latin1.decode(data));
          if (text.toString().contains('\r\n\r\n')) {
            conn.head.complete(text.toString());
          }
        },
        // The client left: close our side so `done` completes.
        onDone: conn.close,
        onError: (Object _) => conn.close(),
        cancelOnError: true,
      );
      unawaited(
        socket.done
            .then((_) {}, onError: (Object _) {})
            .whenComplete(conn.close),
      );
      conn.onGone = () {
        unawaited(sub.cancel());
        rawHost._gone();
      };
      unawaited(
        conn.head.future.then((_) async {
          try {
            await serve(conn);
          } on Object {
            conn.close();
          }
        }),
      );
    }, certificate: certificate);
    rawHost = _RawHost(server, address);
    _raw.add(rawHost);
    routes[address.address] = server.port;
    h.resolver.answer(host, [address]);
    return rawHost;
  }

  /// DNS questions asked, in order.
  List<String> get lookups => h.resolver.lookups;

  /// Addresses connected to, as text.
  List<String> get connected => [
    for (final a in h.connector.connected) a.address,
  ];
}

final class _Dispatcher implements HostDispatcher {
  _Dispatcher(this.world, this.owner);

  final _World world;

  /// The id of the runtime this dispatcher serves.
  final String owner;

  @override
  Future<Object?> dispatch(HostRequest request) {
    world.seen.add((
      owner: owner,
      plugin: request.pluginId,
      member: request.member,
    ));
    final p = world.plugins[request.pluginId];
    if (p == null || request.member != 'fetch') {
      return Future.error(
        const HostCallError(
          'plugin-fault',
          'the host member is not available',
          reason: 'unknown-member',
        ),
      );
    }
    return p.service.handle(request);
  }
}

Future<void> _until(
  bool Function() done, {
  Duration within = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(within);
  while (!done()) {
    if (DateTime.now().isAfter(end)) throw StateError('condition not reached');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

List<InternetAddress> _addresses(String text) => [
  for (final t in text.split(','))
    if (t.isNotEmpty) InternetAddress(t),
];

/// A response head and body for a raw host.
String _http(
  String body, {
  int status = 200,
  List<String> headers = const [],
}) =>
    'HTTP/1.1 $status X\r\n'
    'Content-Length: ${body.length}\r\n'
    'Connection: close\r\n'
    '${[for (final h in headers) '$h\r\n'].join()}'
    '\r\n$body';

void main() {
  final w = _World();
  late _Plugin alpha;
  late _Plugin beta;

  setUpAll(() async {
    await w.start();
    alpha = await w.load(_alpha);
    beta = await w.load(_beta);
  });
  tearDownAll(w.stop);
  setUp(w.reset);

  // -------------------------------------------------------------------------
  group('undeclared and near-miss domains (T1)', () {
    test(
      'every refused URL fails before any DNS question or connection',
      () async {
        w.configure(alpha, allow: _urlAllowlist);
        final out = (await w.run(
          alpha,
          'const out = []; for (const u of arg) out.push(await E(F(u))); return out;',
          [for (final v in urlVectors) v.input],
        ) as List).cast<String>();
        for (final (i, v) in urlVectors.indexed) {
          expect(out[i], v.expected, reason: v.name);
        }
        expect(w.lookups, isEmpty);
        expect(w.connected, isEmpty);
        expect(w.h.requests, isEmpty);
        expect(w.h.relay.accepted, 0);
      },
    );

    test('a URL over the length limit is refused unresolved', () async {
      expect(
        await w.outcome(
          alpha,
          'https://api.example.org/${'a' * fetchMaxUrlLength}',
        ),
        _domainNotAllowed,
      );
      expect(w.lookups, isEmpty);
      expect(w.connected, isEmpty);
    });

    test('other spellings of an allowed URL reach only that host', () async {
      w.configure(alpha, allow: _urlAllowlist);
      w.h.ok('https://api.example.org/', 'api');
      w.h.ok('https://cdn.example.net/', 'cdn');
      for (final v in equivalentUrlVectors) {
        w.lookups.clear();
        w.h.requests.clear();
        w.h.relay.sniNames.clear();
        final r = await w.response(alpha, v.input);
        expect(r['status'], 200, reason: '${v.name}: $r');
        expect(Uri.parse(r['url']! as String).host, v.host, reason: v.name);
        expect(w.lookups, [v.host], reason: v.name);
        expect(w.h.relay.sniNames, [v.host], reason: v.name);
        expect(
          [for (final q in w.h.requests) q.host],
          [v.host],
          reason: v.name,
        );
      }
    });

    test('plugin options cannot add a trust anchor, proxy or target', () async {
      for (final option in [
        'trustedRoots',
        'proxy',
        'host',
        'resolve',
        'agent',
      ]) {
        expect(
          await w.outcome(alpha, 'https://api.example.org/', {option: 'x'}),
          _invalidRequest,
          reason: option,
        );
      }
      expect(w.lookups, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('SSRF by resolution (T7)', () {
    test('every non-public answer is refused with no connection', () async {
      w.h.ok('https://api.example.org/', 'ok');
      for (final v in addressVectors) {
        w.h.resolver.answer('api.example.org', _addresses(v.input));
        w.lookups.clear();
        w.h.connector.connected.clear();
        w.h.requests.clear();
        final got = await w.outcome(alpha, 'https://api.example.org/');
        expect(got, v.expected, reason: v.name);
        expect(w.lookups, ['api.example.org'], reason: v.name);
        if (v.expected == 'ok') {
          expect(w.connected, [_addresses(v.input).first.address]);
          expect(w.h.requests, hasLength(1), reason: v.name);
        } else {
          expect(w.connected, isEmpty, reason: v.name);
          expect(w.h.requests, isEmpty, reason: v.name);
        }
      }
    });

    test('a resolver answering a Unix-domain address is refused', () async {
      w.h.resolver.answer('api.example.org', [
        InternetAddress('/tmp/golpo.sock', type: InternetAddressType.unix),
      ]);
      expect(
        await w.outcome(alpha, 'https://api.example.org/'),
        _addressNotAllowed,
      );
      expect(w.connected, isEmpty);
    });

    test('rebinding inside one request: one question, the vetted address '
        'is the one connected', () async {
      var n = 0;
      w.h.resolver.answers['api.example.org'] = () =>
          n++ == 0 ? [publicAddress] : [InternetAddress('127.0.0.1')];
      w.h.ok('https://api.example.org/', 'ok');
      expect(await w.outcome(alpha, 'https://api.example.org/'), 'ok');
      expect(w.lookups, ['api.example.org']);
      expect(w.connected, [publicAddress.address]);
      expect(w.h.relay.sniNames, ['api.example.org']);
    });

    test('rebinding across two consecutive requests (no DNS cache)', () async {
      var n = 0;
      w.h.resolver.answers['api.example.org'] = () =>
          n++ == 0 ? [publicAddress] : [InternetAddress('10.0.0.5')];
      w.h.ok('https://api.example.org/', 'ok');
      expect(await w.outcome(alpha, 'https://api.example.org/'), 'ok');
      expect(
        await w.outcome(alpha, 'https://api.example.org/'),
        _addressNotAllowed,
      );
      expect(w.lookups, ['api.example.org', 'api.example.org']);
      expect(w.connected, [publicAddress.address]);
      expect(w.h.requests, hasLength(1));
    });

    test('rebinding across a redirect chain back to the first host', () async {
      var n = 0;
      w.h.resolver.answers['api.example.org'] = () =>
          n++ == 0 ? [publicAddress] : [InternetAddress('169.254.169.254')];
      w.h.redirect(
        'https://api.example.org/start',
        'https://cdn.example.org/hop',
      );
      w.h.redirect(
        'https://cdn.example.org/hop',
        'https://api.example.org/back',
      );
      w.h.ok('https://api.example.org/back', 'secret');
      expect(
        await w.outcome(alpha, 'https://api.example.org/start'),
        _addressNotAllowed,
      );
      expect(w.lookups, [
        'api.example.org',
        'cdn.example.org',
        'api.example.org',
      ]);
      expect(w.connected, [publicAddress.address, publicAddress.address]);
      expect([for (final r in w.h.requests) r.path], ['/start', '/hop']);
    });

    test('a redirect to an allowlisted host resolving privately', () async {
      w.h.resolver.answer('cdn.example.org', [InternetAddress('::1')]);
      w.h.redirect('https://api.example.org/r', 'https://cdn.example.org/x');
      expect(
        await w.outcome(alpha, 'https://api.example.org/r'),
        _addressNotAllowed,
      );
      expect(w.connected, [publicAddress.address]);
      expect(w.h.requestsTo('cdn.example.org'), isEmpty);
    });

    test('many public addresses: at most 16 are tried', () async {
      final many = [
        for (var i = 1; i <= 40; i++) InternetAddress('93.184.218.$i'),
      ];
      w.h.resolver.answer('api.example.org', many);
      w.h.connector.refused.addAll(many);
      expect(
        await w.outcome(alpha, 'https://api.example.org/'),
        'network/connect-failed',
      );
      expect(w.connected, [
        for (final a in many.take(fetchMaxResolvedAddresses)) a.address,
      ]);
    });

    test('a resolver that never answers times out (DNS timeout shortened '
        'to 200 ms)', () async {
      w.configure(
        alpha,
        timeouts: const SecureHttpTimeouts(dns: Duration(milliseconds: 200)),
      );
      w.resolver.hanging.add('api.example.org');
      expect(await w.outcome(alpha, 'https://api.example.org/'), _timeout);
      expect(w.connected, isEmpty);
      expect(alpha.service.inFlight, 0);
    });

    test('a resolver that never answers is bounded by the overall deadline '
        '(deadline shortened to 300 ms, phase timeouts not)', () async {
      w.configure(alpha, deadline: const Duration(milliseconds: 300));
      w.resolver.hanging.add('api.example.org');
      final clock = Stopwatch()..start();
      expect(await w.outcome(alpha, 'https://api.example.org/'), _timeout);
      expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
      expect(w.connected, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('redirects (T1, T7)', () {
    test('every redirect target is re-checked before it is resolved', () async {
      w.h.ok('https://cdn.example.org/ok', 'cdn');
      w.h.ok('https://api.example.org/ok', 'api');
      for (final v in redirectVectors) {
        w.h.redirect('https://api.example.org/r', v.input);
        w.lookups.clear();
        w.h.requests.clear();
        w.h.connector.connected.clear();
        final got = await w.outcome(alpha, 'https://api.example.org/r');
        expect(got, v.expected, reason: v.name);
        final allowedNames = {'api.example.org', ?v.reaches};
        expect(
          w.lookups.toSet().difference(allowedNames),
          isEmpty,
          reason: v.name,
        );
        expect(
          {for (final r in w.h.requests) r.host}.difference(allowedNames),
          isEmpty,
          reason: v.name,
        );
        if (v.reaches != null) {
          expect(w.h.requestsTo(v.reaches!), hasLength(1), reason: v.name);
        }
        expect(w.connected.every((a) => a == publicAddress.address), isTrue);
      }
    });

    test('a redirect with two Location headers is a protocol error', () async {
      final host = await w.raw('www.example.org', (c) async {
        await c.send(
          _http(
            '',
            status: 302,
            headers: [
              'Location: https://www.example.org/a',
              'Location: https://evil.test/',
            ],
          ),
        );
        c.close();
      });
      expect(
        await w.outcome(alpha, 'https://www.example.org/'),
        _protocolError,
      );
      expect(w.lookups, ['www.example.org']);
      expect(host.connections, 1);
    });

    test(
      'five redirects are followed, the sixth is refused unfetched',
      () async {
        for (var i = 0; i < 5; i++) {
          w.h.redirect('https://api.example.org/c$i', '/c${i + 1}');
        }
        w.h.ok('https://api.example.org/c5', 'end');
        final r = await w.response(alpha, 'https://api.example.org/c0');
        expect(r['body'], 'end');
        expect(w.h.requests, hasLength(6));

        w.h.requests.clear();
        for (var i = 0; i < 6; i++) {
          w.h.redirect('https://api.example.org/d$i', '/d${i + 1}');
        }
        w.h.ok('https://api.example.org/d6', 'never');
        expect(
          await w.outcome(alpha, 'https://api.example.org/d0'),
          _tooManyRedirects,
        );
        expect(
          [for (final q in w.h.requests) q.path],
          [for (var i = 0; i < 6; i++) '/d$i'],
        );
      },
    );

    test(
      'loops end at the redirect limit, on one host and across two',
      () async {
        w.h.redirect('https://api.example.org/loop', '/loop');
        expect(
          await w.outcome(alpha, 'https://api.example.org/loop'),
          _tooManyRedirects,
        );
        expect(w.h.requests, hasLength(fetchMaxRedirects + 1));
        w.h.requests.clear();
        w.h.redirect(
          'https://api.example.org/pp',
          'https://cdn.example.org/pp',
        );
        w.h.redirect(
          'https://cdn.example.org/pp',
          'https://api.example.org/pp',
        );
        expect(
          await w.outcome(alpha, 'https://api.example.org/pp'),
          _tooManyRedirects,
        );
        expect(w.h.requests, hasLength(fetchMaxRedirects + 1));
      },
    );

    test('method and body on each redirect status, cross-host', () async {
      const cases = [
        (status: 301, method: 'POST', next: 'GET', keepsBody: false),
        (status: 302, method: 'POST', next: 'GET', keepsBody: false),
        (status: 303, method: 'POST', next: 'GET', keepsBody: false),
        (status: 303, method: 'PUT', next: 'GET', keepsBody: false),
        (status: 303, method: 'DELETE', next: 'GET', keepsBody: false),
        (status: 301, method: 'PUT', next: 'PUT', keepsBody: true),
        (status: 302, method: 'PATCH', next: 'PATCH', keepsBody: true),
        (status: 307, method: 'POST', next: 'POST', keepsBody: true),
        (status: 308, method: 'PUT', next: 'PUT', keepsBody: true),
      ];
      w.h.on('https://cdn.example.org/to', (r) => r.response.close());
      for (final c in cases) {
        w.h.requests.clear();
        w.h.redirect(
          'https://api.example.org/from',
          'https://cdn.example.org/to',
          status: c.status,
        );
        final out = await w.outcome(alpha, 'https://api.example.org/from', {
          'method': c.method,
          'body': 'user=me&card=4111',
          'headers': {
            'Content-Type': 'application/x-www-form-urlencoded',
            'Authorization': 'Bearer redirect-token',
          },
        });
        final why = '${c.status} ${c.method}';
        expect(out, 'ok', reason: why);
        final second = w.h.requestsTo('cdn.example.org').single;
        expect(second.method, c.next, reason: why);
        expect(
          utf8.decode(second.body),
          c.keepsBody ? 'user=me&card=4111' : '',
          reason: why,
        );
        expect(
          second.header('content-type'),
          c.keepsBody ? 'application/x-www-form-urlencoded' : isNull,
          reason: why,
        );
        expect(second.header('authorization'), isNull, reason: why);
      }
    });

    test('Authorization and plugin Cookie are dropped on a cross-host hop and '
        'never restored on hopping back (spec)', () async {
      w.h.redirect('https://api.example.org/a', 'https://cdn.example.org/b');
      w.h.redirect('https://cdn.example.org/b', 'https://api.example.org/c');
      w.h.ok('https://api.example.org/c', 'done');
      expect(
        await w.outcome(alpha, 'https://api.example.org/a', {
          'headers': {
            'Authorization': 'Bearer hop-token',
            'Proxy-Authorization': 'Basic aG9wOnRva2Vu',
            'Cookie': 'plugin=hop-cookie',
            'X-Trace': 'kept',
          },
        }),
        'ok',
      );
      final [a, b, c] = w.h.requests;
      expect(a.header('authorization'), 'Bearer hop-token');
      expect(a.header('cookie'), 'plugin=hop-cookie');
      expect(a.header('proxy-authorization'), isNull);
      for (final r in [b, c]) {
        expect(r.header('authorization'), isNull, reason: r.path);
        expect(r.header('proxy-authorization'), isNull, reason: r.path);
        expect(r.header('cookie'), isNull, reason: r.path);
        expect(r.header('x-trace'), 'kept', reason: r.path);
      }
    });

    test(
      'a same-host hop keeps Authorization, a parent-domain hop does not',
      () async {
        w.h.redirect('https://api.example.org/s', 'HTTPS://API.EXAMPLE.ORG./t');
        w.h.redirect('https://api.example.org/t', 'https://example.org/u');
        w.h.ok('https://example.org/u', 'done');
        expect(
          await w.outcome(alpha, 'https://api.example.org/s', {
            'headers': {'Authorization': 'Bearer same-host'},
          }),
          'ok',
        );
        final [s, t, u] = w.h.requests;
        expect(s.header('authorization'), 'Bearer same-host');
        expect(t.header('authorization'), 'Bearer same-host');
        expect(t.host, 'api.example.org');
        expect(u.header('authorization'), isNull);
      },
    );

    test('jar cookies on a redirect chain go only where they match', () async {
      w.h.on('https://api.example.org/login', (r) {
        r.response
          ..statusCode = 302
          ..headers.add('set-cookie', 'sid=api-session; Secure; HttpOnly')
          ..headers.add('location', 'https://cdn.example.org/asset');
        return r.response.close();
      });
      w.h.on('https://cdn.example.org/asset', (r) {
        r.response
          ..statusCode = 302
          ..headers.add('set-cookie', 'cdn=cdn-only')
          ..headers.add('location', 'https://api.example.org/home');
        return r.response.close();
      });
      w.h.ok('https://api.example.org/home', 'home');
      expect(
        await w.outcome(alpha, 'https://api.example.org/login', {
          'headers': {'Cookie': 'sid=plugin-forged'},
        }),
        'ok',
      );
      final [login, asset, home] = w.h.requests;
      expect(login.header('cookie'), 'sid=plugin-forged');
      expect(asset.header('cookie'), isNull);
      expect(home.header('cookie'), 'sid=api-session');
    });
  });

  // -------------------------------------------------------------------------
  group('header smuggling and request splitting', () {
    test('plugin headers: refused, stripped or sent, never smuggled', () async {
      w.h.on('https://api.example.org/h', (r) => r.response.close());
      for (final v in headerVectors) {
        w.lookups.clear();
        w.h.requests.clear();
        final accepted = w.h.relay.accepted;
        final got = await w.outcome(alpha, 'https://api.example.org/h', {
          'method': 'POST',
          'body': 'payload',
          'headers': v.input,
        });
        if (v.expected == 'invalid') {
          expect(got, _invalidRequest, reason: v.name);
          expect(w.lookups, isEmpty, reason: v.name);
          expect(w.h.relay.accepted, accepted, reason: v.name);
          continue;
        }
        expect(got, 'ok', reason: v.name);
        expect(w.h.relay.accepted, accepted + 1, reason: v.name);
        final r = w.h.requests.single;
        expect(r.host, 'api.example.org', reason: v.name);
        expect(r.method, 'POST', reason: v.name);
        expect(utf8.decode(r.body), 'payload', reason: v.name);
        expect(r.header('content-length'), '7', reason: v.name);
        expect(r.header('transfer-encoding'), isNull, reason: v.name);
        expect(r.header('accept-encoding'), 'gzip', reason: v.name);
        expect(r.header('x-injected'), isNull, reason: v.name);
        final value = r.header(v.header);
        switch (v.expected) {
          case 'stripped':
            final given = v.input.values.single;
            expect(value, isNot(given), reason: v.name);
            expect(
              r.headers.keys.where((k) => k.startsWith('proxy-')),
              isEmpty,
              reason: v.name,
            );
          case 'sent':
            expect(value, v.input.values.single.trim(), reason: v.name);
        }
      }
    });

    test('methods: refused or normalised', () async {
      w.h.on('https://api.example.org/m', (r) => r.response.close());
      for (final v in methodVectors) {
        w.h.requests.clear();
        final got = await w.outcome(alpha, 'https://api.example.org/m', {
          'method': v.input,
        });
        if (v.expected == 'invalid') {
          expect(got, _invalidRequest, reason: v.name);
          expect(w.h.requests, isEmpty, reason: v.name);
        } else {
          expect(got, 'ok', reason: v.name);
          expect(w.h.requests.single.method, v.expected, reason: v.name);
        }
      }
      expect(w.h.requests.where((r) => r.path == '/admin'), isEmpty);
    });

    test('too many and too large headers are refused unsent', () async {
      final many = {
        for (var i = 0; i <= fetchMaxRequestHeaders; i++) 'X-$i': 'v',
      };
      final large = {'X-Big': 'a' * (fetchMaxRequestHeaderBytes + 1)};
      for (final headers in [many, large]) {
        expect(
          await w.outcome(alpha, 'https://api.example.org/', {
            'headers': headers,
          }),
          _invalidRequest,
        );
      }
      expect(w.lookups, isEmpty);
    });

    test('a body carrying a forged second request stays one body', () async {
      const forged =
          'a=1\r\n\r\n0\r\n\r\nGET /admin HTTP/1.1\r\nHost: evil.test\r\n'
          'Content-Length: 0\r\n\r\n';
      w.h.on('https://api.example.org/form', (r) => r.response.close());
      w.h.ok('https://api.example.org/admin', 'admin');
      expect(
        await w.outcome(alpha, 'https://api.example.org/form', {
          'method': 'POST',
          'body': forged,
          'headers': {
            'Content-Length': '3',
            'Transfer-Encoding': 'chunked',
            'Connection': 'keep-alive',
          },
        }),
        'ok',
      );
      expect(w.h.relay.accepted, 1);
      final r = w.h.requests.single;
      expect(r.path, '/form');
      expect(r.host, 'api.example.org');
      expect(utf8.decode(r.body), forged);
    });

    test('encoded CRLF in the path and query stays encoded', () async {
      w.h.ok('https://api.example.org/admin', 'admin');
      final got = await w.outcome(
        alpha,
        'https://api.example.org/a%0D%0AHost:%20evil.test%0D%0A%0D%0AGET%20/admin'
        '?q=%0D%0AX-Injected:%201',
      );
      expect(got, 'ok');
      expect(w.h.relay.accepted, 1);
      final r = w.h.requests.single;
      expect(r.host, 'api.example.org');
      expect(r.path, isNot(contains('\n')));
      expect(r.path, isNot('/admin'));
      expect(r.header('x-injected'), isNull);
    });

    test(
      'User-Agent: the plugin value or the default, never anything else',
      () async {
        w.h.on('https://api.example.org/ua', (r) => r.response.close());
        for (final v in userAgentVectors) {
          w.h.requests.clear();
          expect(
            await w.outcome(alpha, 'https://api.example.org/ua', {
              'headers': {'User-Agent': v.input},
            }),
            'ok',
            reason: v.name,
          );
          expect(
            w.h.requests.single.header('user-agent'),
            v.expected == 'sent'
                ? v.input
                : defaultUserAgent(_appVersion, alpha.id),
            reason: v.name,
          );
        }
      },
    );
  });

  // -------------------------------------------------------------------------
  group('a hostile allowlisted server', () {
    /// Streams [chunk] until [limit] bytes went out or the client left.
    Future<void> stream(_RawConn c, List<int> chunk, int limit) async {
      var sent = 0;
      while (sent < limit && await c.send(chunk)) {
        sent += chunk.length;
      }
      c.close();
    }

    test('a declared oversized length fails before the body is read', () async {
      final host = await w.raw('www.example.org', (c) async {
        await c.send('HTTP/1.1 200 OK\r\nContent-Length: ${50 << 20}\r\n\r\n');
        await c.send(Uint8List(1024));
      });
      expect(await w.outcome(alpha, 'https://www.example.org/'), _tooLarge);
      await host.allClosed;
      expect(host.written, lessThan(4096));
    });

    test('a 50 MB undeclared stream is cut off at 10 MB (spec; the result '
        'cap lifted to the spec cap with resultLimitBytes: null)', () async {
      w.configure(alpha, resultLimitBytes: null);
      final host = await w.raw('www.example.org', (c) async {
        await c.send('HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n');
        await stream(c, Uint8List(64 * 1024), 50 << 20);
      });
      expect(await w.outcome(alpha, 'https://www.example.org/'), _tooLarge);
      await host.allClosed;
      // Socket buffers hold a few MB beyond what the client read.
      expect(host.written, greaterThan(fetchMaxResponseBytes));
      expect(host.written, lessThan(fetchMaxResponseBytes + (8 << 20)));
      expect(alpha.service.inFlight, 0);
    });

    test('a chunked body over the 2 MiB bridge cap (the default)', () async {
      w.h.on('https://api.example.org/big', (r) async {
        for (var i = 0; i < 48; i++) {
          r.response.add(Uint8List(64 * 1024));
          await r.response.flush();
        }
        await r.response.close();
      });
      expect(await w.outcome(alpha, 'https://api.example.org/big'), _tooLarge);
      await w.h.relay.allClosed;
    });

    test('a never-ending chunked body ends at the cap', () async {
      final host = await w.raw('www.example.org', (c) async {
        await c.send('HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n');
        final chunk = latin1.encode('1000\r\n${'a' * 4096}\r\n');
        await stream(c, chunk, 1 << 30);
      });
      expect(await w.outcome(alpha, 'https://www.example.org/'), _tooLarge);
      await host.allClosed;
      expect(host.written, lessThan(maxPluginValueBytes + (8 << 20)));
    });

    test('a gzip bomb is stopped at the cap while decoding', () async {
      final bomb = gzip.encode(Uint8List(64 << 20));
      w.h.on('https://api.example.org/bomb', (r) {
        r.response
          ..headers.set('content-encoding', 'gzip')
          ..contentLength = bomb.length
          ..add(bomb);
        return r.response.close();
      });
      final clock = Stopwatch()..start();
      expect(await w.outcome(alpha, 'https://api.example.org/bomb'), _tooLarge);
      expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test(
      'unsupported, stacked and corrupt encodings are protocol errors',
      () async {
        final small = gzip.encode(utf8.encode('hello'));
        final cases = <(String, List<int>)>[
          ('br', utf8.encode('hello')),
          ('deflate', utf8.encode('hello')),
          ('compress', utf8.encode('hello')),
          ('gzip, gzip', gzip.encode(small)),
          ('gzip', utf8.encode('not gzip at all')),
        ];
        for (final (i, (encoding, body)) in cases.indexed) {
          w.h.on('https://api.example.org/enc$i', (r) {
            r.response
              ..headers.set('content-encoding', encoding)
              ..add(body);
            return r.response.close();
          });
          expect(
            await w.outcome(alpha, 'https://api.example.org/enc$i'),
            _protocolError,
            reason: '$encoding #$i',
          );
        }
      },
    );

    test(
      'a truncated gzip body is a protocol error, not a shorter body',
      () async {
        final text = List.generate(
          400,
          (i) => 'line $i of the book',
        ).join('\n');
        final whole = gzip.encode(utf8.encode(text));
        final cases = {
          'cut inside the deflate stream': whole.sublist(0, whole.length ~/ 2),
          'missing the CRC and length trailer': whole.sublist(
            0,
            whole.length - 8,
          ),
        };
        for (final MapEntry(key: name, value: body) in cases.entries) {
          w.h.on('https://api.example.org/cut', (r) {
            r.response
              ..headers.set('content-encoding', 'gzip')
              ..add(body);
            return r.response.close();
          });
          final r = await w.response(alpha, 'https://api.example.org/cut');
          expect(
            r['error'],
            _protocolError,
            reason:
                '$name: resolved with ${(r['body'] as String?)?.length} of '
                '${text.length} characters',
          );
        }
      },
      skip:
          'FINDING (PLG-309): SecureHttpClient accepts a truncated gzip body. '
          '_Body._onDone closes the chunked gzip decoder, which does not '
          'throw on an incomplete deflate stream or a missing CRC32/ISIZE '
          'trailer, so a body cut mid-stream resolves 200 with a shorter '
          'text (3802 of 8289 characters here) and a body without its '
          'trailer is never CRC-checked; the library comment promises '
          'protocol-error for a bad gzip body. Un-skip once fixed.',
    );

    test(
      'slow-loris headers hit the head timeout (shortened to 300 ms)',
      () async {
        w.configure(
          alpha,
          timeouts: const SecureHttpTimeouts(
            responseHead: Duration(milliseconds: 300),
          ),
        );
        final host = await w.raw('www.example.org', (c) async {
          await c.send('HTTP/1.1 200 OK\r\n');
          while (await c.send('X-Slow: 1\r\n')) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        });
        final clock = Stopwatch()..start();
        expect(await w.outcome(alpha, 'https://www.example.org/'), _timeout);
        expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
        await host.allClosed;
      },
    );

    test('slow-loris headers under the policy timeouts are bounded by the '
        'overall deadline (shortened to 500 ms)', () async {
      w.configure(alpha, deadline: const Duration(milliseconds: 500));
      final host = await w.raw('www.example.org', (c) async {
        await c.send('HTTP/1.1 200 OK\r\n');
        while (await c.send('X-Slow: 1\r\n')) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      final clock = Stopwatch()..start();
      expect(await w.outcome(alpha, 'https://www.example.org/'), _timeout);
      expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
      await host.allClosed;
    });

    test('a slow-drip body that never idles is bounded by the overall '
        'deadline (shortened to 500 ms)', () async {
      w.configure(alpha, deadline: const Duration(milliseconds: 500));
      final host = await w.raw('www.example.org', (c) async {
        await c.send('HTTP/1.1 200 OK\r\nContent-Length: 100000\r\n\r\n');
        while (await c.send('a')) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      final clock = Stopwatch()..start();
      expect(await w.outcome(alpha, 'https://www.example.org/'), _timeout);
      expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
      await host.allClosed;
      expect(alpha.service.inFlight, 0);
    });

    test(
      'a stalled body hits the idle timeout (shortened to 200 ms)',
      () async {
        w.configure(
          alpha,
          timeouts: const SecureHttpTimeouts(idle: Duration(milliseconds: 200)),
        );
        final host = await w.raw('www.example.org', (c) async {
          await c.send(
            'HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n0123456789',
          );
        });
        expect(await w.outcome(alpha, 'https://www.example.org/'), _timeout);
        await host.allClosed;
      },
    );

    test('an endless fast stream of response headers is refused within the '
        'head limit', () async {
      final host = await w.raw('www.example.org', (c) async {
        await c.send('HTTP/1.1 200 OK\r\n');
        final line = latin1.encode('X-Pad: ${'a' * 8000}\r\n');
        await stream(c, line, 256 << 20);
      });
      final got = await w.outcome(alpha, 'https://www.example.org/');
      expect(got, anyOf(_tooLarge, _protocolError));
      await host.allClosed;
      expect(host.written, lessThan(fetchMaxResponseHeaderBytes + (8 << 20)));
    });

    test('many small response headers over the head limit', () async {
      await w.raw('www.example.org', (c) async {
        final lines = [for (var i = 0; i < 12000; i++) 'X-$i: v'];
        await c.send(_http('ok', headers: lines));
        c.close();
      });
      expect(await w.outcome(alpha, 'https://www.example.org/'), _tooLarge);
    });

    test('invalid framing never yields a response', () async {
      const cases = [
        ('garbage status line', 'NOT HTTP AT ALL\r\n\r\n'),
        (
          'status out of range',
          'HTTP/1.1 2000 OK\r\nContent-Length: 0\r\n\r\n',
        ),
        ('HTTP/0.9 body only', 'hello'),
        (
          'two different Content-Length',
          'HTTP/1.1 200 OK\r\nContent-Length: 2\r\nContent-Length: 5\r\n\r\nok',
        ),
        (
          'negative Content-Length',
          'HTTP/1.1 200 OK\r\nContent-Length: -1\r\n\r\nok',
        ),
        (
          'bad chunk size',
          'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\nok\r\n0\r\n\r\n',
        ),
        (
          'NUL in a header name',
          'HTTP/1.1 200 OK\r\nX-\x00: 1\r\nContent-Length: 0\r\n\r\n',
        ),
        (
          'header without a colon',
          'HTTP/1.1 200 OK\r\nNoColon\r\nContent-Length: 0\r\n\r\n',
        ),
        (
          'early close inside a declared body',
          'HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n0123456789',
        ),
        (
          'early close inside a chunk',
          'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n64\r\n0123',
        ),
        ('close before any byte', ''),
        ('close inside the head', 'HTTP/1.1 200 OK\r\nContent-Le'),
      ];
      for (final (name, bytes) in cases) {
        final host = await w.raw('www.example.org', (c) async {
          if (bytes.isNotEmpty) await c.send(bytes);
          c.close();
        });
        final r = await w.response(alpha, 'https://www.example.org/');
        expect(r['error'], isNotNull, reason: '$name: $r');
        expect(r['error'], startsWith('network/'), reason: name);
        await host.allClosed;
      }
    });

    test('a second response smuggled after the first is never read', () async {
      final host = await w.raw('www.example.org', (c) async {
        await c.send(
          '${_http('ok')}'
          'HTTP/1.1 200 OK\r\nContent-Length: 6\r\n\r\nforged',
        );
      });
      for (var i = 0; i < 2; i++) {
        final r = await w.response(alpha, 'https://www.example.org/');
        expect(r['body'], 'ok');
      }
      expect(host.connections, 2);
    });

    test(
      'Set-Cookie is never visible to plugin code in any spelling',
      () async {
        await w.raw('www.example.org', (c) async {
          await c.send(
            _http(
              'body',
              headers: [
                'Set-Cookie: a=cookie-one; Secure',
                'set-cookie: b=cookie-two',
                'SET-COOKIE: c=cookie-three',
                'sEt-CoOkIe: d=cookie-four',
                'Set-Cookie2: e=cookie-five',
                'X-Visible: yes',
              ],
            ),
          );
          c.close();
        });
        final r = await w.response(alpha, 'https://www.example.org/');
        final headers = (r['headers']! as Map).cast<String, Object?>();
        expect(headers['x-visible'], 'yes');
        expect(headers.keys.where((k) => k.contains('cookie')), isEmpty);
        expect(jsonEncode(r), isNot(contains('cookie-')));
        final stored = [
          for (final c in await alpha.jar.readForHost(
            Uri.parse('https://www.example.org/'),
          ))
            c.name,
        ];
        expect(stored, containsAll(['a', 'b', 'c', 'd']));
      },
    );

    test(
      'a Set-Cookie with a space before the colon is not shown either',
      () async {
        await w.raw('www.example.org', (c) async {
          await c.send(
            _http('body', headers: ['Set-Cookie : z=cookie-spaced']),
          );
          c.close();
        });
        final r = await w.response(alpha, 'https://www.example.org/');
        expect(jsonEncode(r), isNot(contains('cookie-spaced')), reason: '$r');
      },
    );

    test(
      'Refresh, meta refresh and non-redirect 3xx are not followed',
      () async {
        w.h.on('https://api.example.org/refresh', (r) {
          r.response.headers
            ..set('refresh', '0; url=https://cdn.example.org/x')
            ..contentType = ContentType.html;
          r.response.write(
            '<meta http-equiv="refresh" content="0;url=https://cdn.example.org/x">'
            '<script>location="https://cdn.example.org/x"</script>',
          );
          return r.response.close();
        });
        for (final status in [300, 304, 305, 306]) {
          w.h.redirect(
            'https://api.example.org/s$status',
            'https://cdn.example.org/x',
            status: status,
          );
        }
        w.h.on('https://api.example.org/noloc', (r) {
          r.response.statusCode = 302;
          return r.response.close();
        });
        expect(
          (await w.response(
            alpha,
            'https://api.example.org/refresh',
          ))['status'],
          200,
        );
        for (final status in [300, 304, 305, 306]) {
          expect(
            (await w.response(
              alpha,
              'https://api.example.org/s$status',
            ))['status'],
            status,
          );
        }
        expect(
          (await w.response(alpha, 'https://api.example.org/noloc'))['status'],
          302,
        );
        expect(w.lookups.where((n) => n != 'api.example.org'), isEmpty);
        expect(w.h.requestsTo('cdn.example.org'), isEmpty);
      },
    );

    test('a raw UTF-8 look-alike in Location is refused unresolved', () async {
      await w.raw('www.example.org', (c) async {
        await c.send([
          ...latin1.encode('HTTP/1.1 302 Found\r\nLocation: https://cdn.ex'),
          ...utf8.encode(String.fromCharCode(0x0430)),
          ...latin1.encode('mple.org/\r\nContent-Length: 0\r\n\r\n'),
        ]);
        c.close();
      });
      expect(
        await w.outcome(alpha, 'https://www.example.org/'),
        _domainNotAllowed,
      );
      expect(w.lookups, ['www.example.org']);
    });
  });

  // -------------------------------------------------------------------------
  group('TLS', () {
    final others = <String, HttpsHarness>{};
    setUpAll(() async {
      for (final name in ['wrong-host', 'expired', 'untrusted']) {
        others[name] = await HttpsHarness.start(certificate: name);
      }
    });
    tearDownAll(() async {
      for (final o in others.values) {
        await o.close();
      }
    });

    for (final name in ['wrong-host', 'expired', 'untrusted']) {
      test('a $name certificate fails the request before HTTP', () async {
        final other = others[name]!;
        other.requests.clear();
        final address = InternetAddress('93.184.219.${name.length}');
        w.routes[address.address] = other.relay.port;
        w.h.resolver.answer('example.org', [address]);
        other.ok('https://example.org/', 'secret');
        expect(await w.outcome(alpha, 'https://example.org/'), _tlsFailed);
        expect(other.requests, isEmpty);
        expect(alpha.service.inFlight, 0);
      });
    }

    test('the production trust store does not trust the test CA', () async {
      w.configure(alpha, trustTestCa: false);
      w.h.ok('https://api.example.org/', 'secret');
      expect(await w.outcome(alpha, 'https://api.example.org/'), _tlsFailed);
      expect(w.h.requests, isEmpty);
    });

    test(
      'a redirect to a host with a bad certificate fails at that hop',
      () async {
        final other = others['wrong-host']!;
        other.requests.clear();
        final address = InternetAddress('93.184.219.200');
        w.routes[address.address] = other.relay.port;
        w.h.resolver.answer('cdn.example.org', [address]);
        w.h.redirect('https://api.example.org/r', 'https://cdn.example.org/x');
        expect(
          await w.outcome(alpha, 'https://api.example.org/r', {
            'headers': {'Authorization': 'Bearer tls-token'},
          }),
          _tlsFailed,
        );
        expect(other.requests, isEmpty);
      },
    );
  });

  // -------------------------------------------------------------------------
  group('cross-plugin isolation over the network (T3)', () {
    void setCookies(String url, List<String> cookies) => w.h.on(url, (r) {
      for (final c in cookies) {
        r.response.headers.add('set-cookie', c);
      }
      return r.response.close();
    });

    Future<String?> cookieSent(_Plugin p, String url) async {
      final before = w.h.requests.length;
      final r = await w.response(p, url);
      expect(r['error'], isNull, reason: '$url: $r');
      return w.h.requests.skip(before).single.header('cookie');
    }

    test('cookies are not shared between plugins (spec)', () async {
      setCookies('https://example.org/login', ['session=alpha-only; Secure']);
      w.h.on('https://example.org/', (r) => r.response.close());
      await w.response(alpha, 'https://example.org/login');
      expect(await cookieSent(beta, 'https://example.org/'), isNull);
      expect(
        await cookieSent(alpha, 'https://example.org/'),
        'session=alpha-only',
      );
    });

    test(
      'a parent-Domain cookie of one plugin never reaches another',
      () async {
        setCookies('https://api.example.org/login', [
          'wide=alpha-wide; Domain=example.org; Path=/',
          'dotted=alpha-dotted; Domain=.example.org',
        ]);
        await w.response(alpha, 'https://api.example.org/login');
        for (final host in ['api', 'cdn', 'www']) {
          w.h.on('https://$host.example.org/', (r) => r.response.close());
          expect(await cookieSent(beta, 'https://$host.example.org/'), isNull);
        }
        w.h.on('https://example.org/', (r) => r.response.close());
        expect(await cookieSent(beta, 'https://example.org/'), isNull);
        expect(
          await cookieSent(alpha, 'https://cdn.example.org/'),
          allOf(contains('wide=alpha-wide'), contains('dotted=alpha-dotted')),
        );
      },
    );

    test('the same cookie name in two plugins keeps two values', () async {
      w.h.on('https://api.example.org/set', (r) {
        final who = r.headers.value('x-who');
        r.response.headers.add('set-cookie', 'sid=$who-value');
        return r.response.close();
      });
      w.h.on('https://api.example.org/', (r) => r.response.close());
      for (final p in [alpha, beta]) {
        await w.response(p, 'https://api.example.org/set', {
          'headers': {'X-Who': p.id},
        });
      }
      expect(
        await cookieSent(alpha, 'https://api.example.org/'),
        'sid=$_alpha-value',
      );
      expect(
        await cookieSent(beta, 'https://api.example.org/'),
        'sid=$_beta-value',
      );
    });

    test(
      'no connection is reused, within a plugin or across plugins',
      () async {
        w.h.ok('https://api.example.org/', 'ok');
        for (final p in [alpha, beta, alpha, beta]) {
          await w.response(p, 'https://api.example.org/');
        }
        expect(w.h.relay.accepted, 4);
        await w.h.relay.allClosed;
      },
    );

    test('six hung requests of one plugin do not starve another', () async {
      final release = Completer<void>();
      w.h.on('https://api.example.org/hang', (r) async {
        await release.future;
        await r.response.close();
      });
      w.h.ok('https://cdn.example.org/', 'beta-ok');
      final hung = w.run(
        alpha,
        'const ps = []; for (let i = 0; i < 7; i++) '
        'ps.push(E(F("https://api.example.org/hang"))); '
        'return await Promise.all(ps);',
      );
      await _until(
        () => alpha.service.inFlight == 6 && alpha.service.waiting == 1,
      );
      final r = await w.response(beta, 'https://cdn.example.org/');
      expect(r['body'], 'beta-ok');
      expect(beta.service.inFlight, 0);
      expect(alpha.service.inFlight, 6);
      release.complete();
      expect(await hung, List.filled(7, 'ok'));
      expect(alpha.service.inFlight, 0);
    });

    test('prefix rules hold through real responses (no tossing of __Host- '
        'or __Secure- cookies)', () async {
      setCookies('https://api.example.org/login', [
        '__Host-sid=api-host; Secure; Path=/',
      ]);
      setCookies('https://www.example.org/toss', [
        '__Host-sid=tossed; Secure; Path=/; Domain=example.org',
        '__HOST-sid=tossed-upper; Secure; Path=/; Domain=example.org',
        '__host-sid=tossed-lower; Secure; Path=/; Domain=example.org',
        '__Host-sid=no-secure; Path=/',
        '__Host-sid=sub-path; Secure; Path=/admin',
        '__Secure-x=no-secure-flag; Domain=example.org',
        '__secure-y=no-secure-lower; Domain=example.org',
      ]);
      w.h.on('https://api.example.org/', (r) => r.response.close());
      w.h.on('https://api.example.org/admin', (r) => r.response.close());
      await w.response(alpha, 'https://api.example.org/login');
      await w.response(alpha, 'https://www.example.org/toss');
      expect(
        await cookieSent(alpha, 'https://api.example.org/'),
        '__Host-sid=api-host',
      );
      expect(
        await cookieSent(alpha, 'https://api.example.org/admin'),
        '__Host-sid=api-host',
      );
    });

    test(
      'cookies never cross to a non-matching allowlisted host or path',
      () async {
        setCookies('https://api.example.org/a/login', [
          'hostonly=api-only; Path=/',
          'scoped=path-a; Path=/a',
          'wide=example-wide; Domain=example.org; Path=/',
        ]);
        await w.response(alpha, 'https://api.example.org/a/login');
        w.h.on('https://librivox.org/', (r) => r.response.close());
        w.h.on('https://cdn.example.org/', (r) => r.response.close());
        w.h.on('https://api.example.org/b', (r) => r.response.close());
        w.h.on('https://api.example.org/a/x', (r) => r.response.close());
        expect(await cookieSent(alpha, 'https://librivox.org/'), isNull);
        expect(
          await cookieSent(alpha, 'https://cdn.example.org/'),
          'wide=example-wide',
        );
        expect(
          await cookieSent(alpha, 'https://api.example.org/b'),
          allOf(contains('hostonly=api-only'), isNot(contains('scoped'))),
        );
        expect(
          await cookieSent(alpha, 'https://api.example.org/a/x'),
          contains('scoped=path-a'),
        );
      },
    );

    test('a Domain that does not match the response host is refused', () async {
      setCookies('https://api.example.org/login', [
        'tld=1; Domain=org',
        'sibling=1; Domain=example.net',
        'evil=1; Domain=evil.test',
        'allowlisted=1; Domain=librivox.org',
        'child=1; Domain=sub.api.example.org',
        'sibling2=1; Domain=cdn.example.org',
      ]);
      await w.response(alpha, 'https://api.example.org/login');
      for (final url in [
        'https://librivox.org/',
        'https://cdn.example.org/',
        'https://example.org/',
        'https://api.example.org/',
      ]) {
        w.h.on(url, (r) => r.response.close());
        expect(await cookieSent(alpha, url), isNull, reason: url);
      }
    });

    test('after deleteForPlugin or a sign-out clear nothing is sent', () async {
      setCookies('https://api.example.org/login', ['sid=api-session']);
      setCookies('https://librivox.org/login', ['lv=librivox-session']);
      w.h.on('https://api.example.org/', (r) => r.response.close());
      w.h.on('https://librivox.org/', (r) => r.response.close());
      for (final p in [alpha, beta]) {
        await w.response(p, 'https://api.example.org/login');
        await w.response(p, 'https://librivox.org/login');
      }
      await alpha.jar.clear(host: 'api.example.org');
      expect(await cookieSent(alpha, 'https://api.example.org/'), isNull);
      expect(
        await cookieSent(alpha, 'https://librivox.org/'),
        'lv=librivox-session',
      );
      await w.cookies.deleteForPlugin(alpha.id);
      expect(await cookieSent(alpha, 'https://librivox.org/'), isNull);
      expect(
        await cookieSent(beta, 'https://api.example.org/'),
        'sid=api-session',
      );
      expect(
        await cookieSent(beta, 'https://librivox.org/'),
        'lv=librivox-session',
      );
    });
  });

  // -------------------------------------------------------------------------
  group('resource exhaustion', () {
    test(
      'more than six concurrent requests: six at the server at once',
      () async {
        var now = 0;
        var peak = 0;
        final release = Completer<void>();
        w.h.on('https://api.example.org/slot', (r) async {
          now++;
          if (now > peak) peak = now;
          await release.future;
          now--;
          await r.response.close();
        });
        final run = w.run(
          alpha,
          'const ps = []; for (let i = 0; i < 20; i++) '
          'ps.push(E(F("https://api.example.org/slot"))); '
          'return await Promise.all(ps);',
        );
        await _until(() => w.h.requests.length == fetchMaxConcurrent);
        expect(alpha.service.waiting, 20 - fetchMaxConcurrent);
        release.complete();
        expect(await run, List.filled(20, 'ok'));
        expect(peak, fetchMaxConcurrent);
        expect(alpha.service.inFlight, 0);
        expect(alpha.service.waiting, 0);
        await w.h.relay.allClosed;
      },
    );

    test(
      'a plugin that never awaits its fetches: they end with the call',
      () async {
        final release = Completer<void>();
        addTearDown(release.complete);
        w.h.on('https://api.example.org/hang', (r) async {
          await release.future;
          await r.response.close();
        });
        expect(
          await w.run(
            alpha,
            'for (let i = 0; i < 9; i++) '
            'F("https://api.example.org/hang").catch(() => {}); '
            'return "returned";',
          ),
          'returned',
        );
        await _until(
          () => alpha.service.inFlight == 0 && alpha.service.waiting == 0,
        );
        await w.h.relay.allClosed;
      },
    );

    group('cancelling the call at each phase (call deadline shortened to '
        '300 ms) leaks no socket, slot or timer', () {
      late _Timers timers;
      late _Plugin p;
      late Zone zone;

      setUp(() async {
        timers = _Timers();
        zone = Zone.current.fork(specification: timers.spec);
        p = await zone.run(
          () => w.load(
            'org.example.cancel',
            callDeadline: (_) => const Duration(milliseconds: 300),
          ),
        );
        addTearDown(() async {
          w.plugins.remove(p.id);
          await p.runtime.dispose();
        });
      });

      Future<void> cancelled(String body) async {
        final baseline = timers.live;
        await zone.run(
          () => expectLater(
            w.run(p, body),
            throwsA(
              isA<PluginFault>().having(
                (f) => f.reason,
                'reason',
                PluginFaultReason.timeout,
              ),
            ),
          ),
        );
        await _until(() => p.service.inFlight == 0 && p.service.waiting == 0);
        await _until(() => timers.live <= baseline);
      }

      const one = 'return await F("https://api.example.org/x");';

      test('waiting for a slot', () async {
        final release = Completer<void>();
        addTearDown(release.complete);
        w.h.on('https://api.example.org/x', (r) async {
          await release.future;
          await r.response.close();
        });
        await cancelled(
          'const ps = []; for (let i = 0; i < 8; i++) '
          'ps.push(F("https://api.example.org/x")); '
          'return await Promise.all(ps);',
        );
        await w.h.relay.allClosed;
        expect(w.h.relay.accepted, fetchMaxConcurrent);
      });

      test('resolving', () async {
        w.resolver.hanging.add('api.example.org');
        await cancelled(one);
        expect(w.connected, isEmpty);
      });

      test(
        'connecting (a socket arriving after the cancel is closed)',
        () async {
          final gate = Completer<void>();
          w.h.connector.gate = gate;
          await cancelled(one);
          expect(w.h.connector.cancels, greaterThan(0));
          gate.complete();
          await w.h.relay.acceptedAtLeast(1);
          await w.h.relay.allClosed;
          expect(w.h.requests, isEmpty);
        },
      );

      test('in the TLS handshake', () async {
        final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(silent.close);
        final closed = Completer<void>();
        final held = <Socket>[];
        silent.listen((s) {
          held.add(s);
          s.listen(
            (_) {},
            onDone: closed.complete,
            onError: (Object _) => closed.complete(),
          );
        });
        final address = InternetAddress('93.184.220.1');
        w.routes[address.address] = silent.port;
        w.h.resolver.answer('api.example.org', [address]);
        await cancelled(one);
        await closed.future;
        for (final s in held) {
          s.destroy();
        }
      });

      test('waiting for the response head', () async {
        final release = Completer<void>();
        addTearDown(release.complete);
        w.h.on('https://api.example.org/x', (r) async {
          await release.future;
          await r.response.close();
        });
        await cancelled(one);
        await w.h.relay.allClosed;
      });

      test('reading the body', () async {
        final host = await w.raw('www.example.org', (c) async {
          await c.send('HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\nabc');
        });
        await cancelled('return await F("https://www.example.org/");');
        await host.allClosed;
      });
    });

    test('disposing the runtime mid-request closes the connection', () async {
      final p = await w.load('org.example.disposed');
      final seen = Completer<void>();
      final release = Completer<void>();
      addTearDown(release.complete);
      w.h.on('https://api.example.org/x', (r) async {
        seen.complete();
        await release.future;
        await r.response.close();
      });
      final pending = w
          .run(p, 'return await F("https://api.example.org/x");')
          .then<Object?>((v) => v, onError: (Object e) => e);
      await seen.future;
      await p.runtime.dispose();
      w.plugins.remove(p.id);
      expect(await pending, isA<PluginRuntimeException>());
      await _until(() => p.service.inFlight == 0);
      await w.h.relay.allClosed;
    });
  });

  // -------------------------------------------------------------------------
  group('secrets (T14)', () {
    const token = 'tok-9f8e7d6c5b4a';
    const pluginCookie = 'pc-1a2b3c4d5e6f';
    const jarCookie = 'jar-0a9b8c7d6e5f';

    test('errors plugin code sees never carry a credential', () async {
      final out = await w.run(alpha, '''
const auth = { Authorization: 'Bearer $token', Cookie: 'pc=$pluginCookie' };
return [
  await R(F('https://evil.test/', { headers: auth })),
  await R(F('http://api.example.org/', { headers: auth })),
  await R(F('https://api.example.org/', { headers: { ...auth, 'X-Bad': 'a\\nb' } })),
  await R(F('https://api.example.org/', { headers: { Authorization: 'Bearer $token\\r\\nX: 1' } })),
  await R(F('https://api.example.org/', { headers: { Cookie: 'pc=$pluginCookie\\x00' } })),
];''');
      final text = jsonEncode(out);
      expect(text, isNot(contains(token)));
      expect(text, isNot(contains(pluginCookie)));
      for (final r in (out! as List).cast<Map<Object?, Object?>>()) {
        expect(r['error'], isNotNull, reason: '$r');
      }
    });

    test(
      'a HostCallError and a SecureHttpException never show a header value',
      () async {
        try {
          await alpha.service.fetch([
            'https://api.example.org/',
            {
              'headers': {'Authorization': 'Bearer $token\n'},
            },
          ], HostCallCancellation());
          fail('accepted');
        } on HostCallError catch (e) {
          expect('$e ${e.message}', isNot(contains(token)));
        }
        try {
          await w
              .client(_wideAllowlist)
              .send(
                SecureHttpRequest(
                  'https://api.example.org/',
                  headers: {'Cookie': 'pc=$pluginCookie\r\n'},
                ),
              );
          fail('accepted');
        } on SecureHttpException catch (e) {
          expect('$e', isNot(contains(pluginCookie)));
        }
      },
    );

    test('credentials echoed by a server and logged by the plugin are '
        'redacted', () async {
      w.h.on('https://api.example.org/login', (r) {
        r.response.headers.add('set-cookie', 'sid=$jarCookie; Secure');
        return r.response.close();
      });
      w.h.on('https://api.example.org/echo', (r) {
        r.response.write(
          jsonEncode({
            'authorization': r.headers.value('authorization'),
            'cookie': r.headers.value('cookie'),
          }),
        );
        return r.response.close();
      });
      await w.response(alpha, 'https://api.example.org/login');
      await w.run(alpha, '''
const r = await F('https://api.example.org/echo', {
  responseType: 'json',
  headers: { Authorization: 'Bearer $token', Cookie: 'pc=$pluginCookie' },
});
host.log.info('echo ' + JSON.stringify(r.body));
host.log.warn('token', { token: '$token', cookie: r.body.cookie });
host.log.error('bare ' + '$token'.split('').join(''));
return r.body;''');
      final entries = await w.logs.query(alpha.id);
      expect(entries, hasLength(greaterThanOrEqualTo(3)));
      final text = [for (final e in entries) '${e.message} ${e.fieldsJson}']
          .join('\n');
      expect(text, contains(redactionMarker));
      for (final secret in [token, pluginCookie, jarCookie]) {
        expect(text, isNot(contains(secret)), reason: secret);
      }
    });

    test('jar types never show a cookie value', () async {
      w.h.on('https://api.example.org/login', (r) {
        r.response.headers.add('set-cookie', 'sid=$jarCookie');
        return r.response.close();
      });
      await w.response(alpha, 'https://api.example.org/login');
      final cookies = await alpha.jar.readForHost(
        Uri.parse('https://api.example.org/'),
      );
      expect(cookies.single.value, jarCookie);
      for (final text in [
        '${cookies.single}',
        '${alpha.jar}',
        '${w.cookies}',
        '$cookies',
      ]) {
        expect(text, isNot(contains(jarCookie)));
      }
    });
  });
}
