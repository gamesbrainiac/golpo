/// The typed address and the rule for plain HTTP (add-book-summaries D2).
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/summaries/home_network.dart';
import 'package:test/test.dart';

import '../support/ai_server_rig.dart';

void main() {
  group('the home network', () {
    for (final (address, allowed) in [
      ('127.0.0.1', true),
      ('127.255.255.255', true),
      ('10.0.0.0', true),
      ('10.255.255.255', true),
      ('172.16.0.0', true),
      ('172.31.255.255', true),
      ('192.168.0.0', true),
      ('192.168.255.255', true),
      ('169.254.0.1', true),
      ('169.254.169.254', true), // link-local as D2 says it
      ('::1', true),
      ('fc00::1', true),
      ('fdff:ffff::1', true),
      ('fe80::1', true),
      ('febf::1', true),
      // The neighbours of every range.
      ('126.255.255.255', false),
      ('128.0.0.0', false),
      ('9.255.255.255', false),
      ('11.0.0.0', false),
      ('172.15.255.255', false),
      ('172.32.0.0', false),
      ('192.167.255.255', false),
      ('192.169.0.0', false),
      ('169.253.255.255', false),
      ('169.255.0.0', false),
      ('fbff::1', false),
      ('fe00::1', false),
      ('fe7f::1', false),
      // Local by looks, not by D2.
      ('0.0.0.0', false),
      ('0.0.0.1', false),
      ('100.64.0.1', false),
      ('100.127.255.255', false),
      ('224.0.0.251', false),
      ('255.255.255.255', false),
      ('::', false),
      ('::2', false),
      ('fec0::1', false),
      ('ff02::1', false),
      // Forms that carry an IPv4 address, private or not.
      ('::ffff:127.0.0.1', false),
      ('::ffff:192.168.1.20', false),
      ('::ffff:8.8.8.8', false),
      ('::192.168.1.20', false),
      ('64:ff9b::192.168.1.20', false),
      ('64:ff9b:1::a00:1', false),
      ('2002:c0a8:114::1', false),
      ('8.8.8.8', false),
      ('2606:4700::1111', false),
    ]) {
      test('$address is ${allowed ? 'allowed' : 'refused'}', () {
        expect(
          isHomeNetworkAddress(InternetAddress(address).rawAddress),
          allowed,
        );
        final host = address.contains(':') ? '[$address]' : address;
        AiServerAddress parse(String scheme) =>
            AiServerAddress.parse('$scheme://$host:11434/v1');
        if (allowed) {
          expect(parse('http').isPlainHttp, isTrue);
        } else {
          expect(
            () => parse('http'),
            throwsA(failsWith(AiServerFailure.needsHttps)),
          );
        }
        expect(parse('https').isPlainHttp, isFalse);
      });
    }

    test('bytes of any other length are refused', () {
      expect(isHomeNetworkAddress([]), isFalse);
      expect(isHomeNetworkAddress([127, 0, 0]), isFalse);
    });
  });

  group('not an address', () {
    for (final typed in [
      '',
      'localhost:11434',
      '192.168.1.20:11434/v1',
      'ftp://localhost/v1',
      'file:///etc/passwd',
      'http:localhost',
      'http://',
      'http:///v1',
      // User info, query and fragment, also empty ones.
      'http://user:secret@localhost/v1',
      'http://user@localhost/v1',
      'http://@localhost/v1',
      'http://192.168.1.1@example.org/v1',
      'http://localhost/v1?key=secret',
      'http://localhost/v1?',
      'http://localhost/v1#part',
      'http://localhost/v1#',
      // Other notations of an IPv4 address.
      'http://2130706433/v1',
      'http://017700000001/v1',
      'http://0x7f000001/v1',
      'http://0x7f.0.0.1/v1',
      'http://0X7F.0.0.1/v1',
      'http://0177.0.0.1/v1',
      'http://010.0.0.1/v1',
      'http://127.1/v1',
      'http://127.0.1/v1',
      'http://127.0.0.1./v1',
      'http://127.0.0.0x1/v1',
      'http://1.2.3.4.5/v1',
      'http://256.0.0.1/v1',
      'http://%3127.0.0.1/v1',
      'http://１２７.0.0.1/v1',
      'https://2130706433/v1',
      // A zone belongs to link-local addresses only.
      'http://[fd00::1%25en0]/v1',
      'http://[::1%25lo0]/v1',
      'http://[fe80::1%25]/v1',
      'http://[fe80::1%25en0%0d]/v1',
      'http://[v1.a]/v1',
      'http://[127.0.0.1]/v1',
      // What parsers disagree on.
      r'http://localhost\@example.org/v1',
      'http://local host/v1',
      'http://localhost/v1\r\nX-Header: 1',
      'http://localhost\t/v1',
      'http://bücher.example/v1',
      'http://a..b/v1',
      'http://-a.example/v1',
      'http://localhost:0/v1',
      'http://localhost:65536/v1',
    ]) {
      test('"${typed.replaceAll('\r\n', '<CRLF>')}"', () {
        expect(
          () => AiServerAddress.parse(typed),
          throwsA(failsWith(AiServerFailure.invalidAddress)),
        );
      });
    }

    test('nor is one that is far too long', () {
      expect(
        () => AiServerAddress.parse('http://localhost/${'a' * 3000}'),
        throwsA(failsWith(AiServerFailure.invalidAddress)),
      );
    });
  });

  test('an address keeps its path and loses the slashes at the end', () {
    final address = AiServerAddress.parse(' HTTP://NAS.local:11434/ai/v1// ');
    expect('${address.base}', 'http://nas.local:11434/ai/v1');
    expect(
      '${address.endpoint('chat/completions')}',
      'http://nas.local:11434/ai/v1/chat/completions',
    );
    expect(
      '${AiServerAddress.parse('http://localhost').endpoint('models')}',
      'http://localhost/models',
    );
  });

  test('a link-local address keeps its zone', () {
    for (final typed in ['http://[fe80::1%25en0]/', 'http://[fe80::1%en0]/']) {
      expect(AiServerAddress.parse(typed).host, 'fe80::1%en0');
    }
  });

  test('the text of an address object does not name the address', () {
    expect(
      '${AiServerAddress.parse('http://nas.local')}',
      isNot(contains('nas')),
    );
  });
}
