/// The companies of the AI settings (add-book-summaries task 5.1).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  test('every company has a fixed HTTPS address, found again by it', () {
    for (final company in AiCompany.all) {
      final address = company.address;
      expect(address.base.scheme, 'https', reason: company.id);
      expect(address.isLiteral, isFalse);
      expect(AiCompany.forAddress(address), same(company));
      expect(AiCompany.byId(company.id), same(company));
    }
    expect(
      AiCompany.forAddress(AiServerAddress.parse('https://ai.example/v1')),
      isNull,
    );
    expect(AiCompany.forAddress(null), isNull);
    expect(
      {for (final company in AiCompany.all) company.address.origin}.length,
      AiCompany.all.length,
    );
  });

  test('the models that cannot chat are left out of the list', () {
    expect(
      AiCompany.openAi.chatModels([
        'gpt-5-mini',
        'text-embedding-3-small',
        'whisper-1',
        'tts-1',
        'dall-e-3',
        'gpt-4o-transcribe',
        'omni-moderation-latest',
        'gpt-image-1',
        'gpt-4o',
      ]),
      ['gpt-5-mini', 'gpt-4o'],
    );
    expect(
      AiCompany.gemini.chatModels([
        'models/gemini-2.5-flash',
        'gemini-2.5-flash',
        'models/gemini-embedding-001',
        'models/imagen-4.0-generate-001',
        'gemini-2.5-flash-preview-tts',
      ]),
      ['gemini-2.5-flash'],
    );
    expect(
      AiCompany.groq.chatModels([
        'llama-3.3-70b-versatile',
        'whisper-large-v3',
        'playai-tts',
        'meta-llama/llama-guard-4-12b',
        'openai/gpt-oss-20b',
      ]),
      ['llama-3.3-70b-versatile', 'openai/gpt-oss-20b'],
    );
  });

  test('every company speaks the OpenAI-compatible protocol today', () {
    for (final company in AiCompany.all) {
      expect(company.protocol, AiCompanyProtocol.openAiCompatible);
    }
  });
}
