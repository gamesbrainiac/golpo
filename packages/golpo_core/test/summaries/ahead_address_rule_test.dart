// To which server text may be sent ahead of time (add-book-summaries D11).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  for (final (address, may) in [
    ('https://ai.example/v1', true),
    ('https://192.168.1.20:11434/v1', true),
    ('https://nas.local/v1', true),
    ('http://127.0.0.1:11434/v1', true),
    ('http://127.8.9.1/v1', true),
    ('http://[::1]:11434/v1', true),
    ('http://localhost:11434/v1', true),
    ('http://LOCALHOST:11434/v1', true),
    ('http://192.168.1.20:11434/v1', false),
    ('http://10.0.0.2/v1', false),
    ('http://[fe80::1]/v1', false),
    ('http://[fd00::1]/v1', false),
    ('http://nas.local/v1', false),
    ('http://ai.example/v1', false),
    ('http://127.example/v1', false),
    ('http://localhost.example/v1', false),
  ]) {
    test('$address: $may', () {
      expect(mayPrepareAhead(AiServerAddress.parse(address)), may);
    });
  }
}
