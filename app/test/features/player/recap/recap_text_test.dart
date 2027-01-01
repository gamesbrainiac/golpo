// Every way a request can end has a plain message with the next step
// (add-book-summaries task 3.5).
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

void main() {
  const story = SummarySubject.storySoFar();

  RecapMessage of(
    Object why, {
    SummarySubject subject = story,
    bool hasText = true,
    bool maybe = false,
    AiCompany? company,
  }) => recapEndedMessage(
    subject,
    RecapEnded(why, mayHideRefusal: maybe, company: company),
    hasText: hasText,
  );

  test('every failure of the server says what to do', () {
    for (final failure in AiServerFailure.values) {
      final message = of(SummaryServerFailed(failure));
      expect(message.text, isNotEmpty, reason: failure.name);
      expect(message.steps, contains(RecapStep.tryAgain), reason: failure.name);
    }
    final gone = of(
      const SummaryServerFailed(AiServerFailure.refused, statusCode: 404),
    );
    expect(gone.text, contains('does not know the model'));
    expect(gone.steps.first, RecapStep.aiSettings);
  });

  test('with a company, no word fits only a server of the user\'s own', () {
    for (final company in AiCompany.all) {
      for (final failure in AiServerFailure.values) {
        final text = of(SummaryServerFailed(failure), company: company).text;
        for (final own in ['OLLAMA_HOST', 'same network', "server's context"]) {
          expect(text, isNot(contains(own)), reason: '${company.id} $failure');
        }
      }
      final cut = of(const SummaryTextCutOff(), company: company);
      expect(cut.text, contains(company.name));
      expect(cut.text, isNot(contains('on the server')));
      expect(cut.steps, contains(RecapStep.aiSettings));
    }
    expect(
      of(
        const AiServerException(AiServerFailure.cannotConnect),
        company: AiCompany.openAi,
      ).text,
      contains('OpenAI'),
    );
  });

  test('the same for the people and places, without a word of a summary', () {
    for (final company in [null, AiCompany.openAi]) {
      for (final why in <Object>[
        for (final failure in AiServerFailure.values)
          SummaryServerFailed(failure),
        const SummaryTextCutOff(),
        const SummaryStorageFailed(),
        const SummaryFailed(),
        const SummaryStopped(),
        const SummaryNeedsConsent(),
      ]) {
        final (:text, :steps) = recapNamesEndedMessage(
          RecapEnded(why, company: company),
          hasText: true,
        );
        expect(text, isNot(contains('this summary')), reason: '$why');
        expect(text, isNot(contains('The summary')), reason: '$why');
        expect(steps, contains(RecapStep.tryAgain), reason: '$why');
        if (company != null && why is SummaryTextCutOff) {
          expect(text, contains(company.name));
          expect(text, isNot(contains('on the server')));
        }
      }
    }
  });

  test('a refusal by Anthropic says which key it takes', () {
    RecapMessage refused(int? status, {AiCompany? by}) => of(
      SummaryServerFailed(AiServerFailure.refused, statusCode: status),
      company: by ?? AiCompany.anthropic,
    );
    expect(refused(400).text, contains('Use a key for one workspace'));
    expect(refused(400).steps, contains(RecapStep.aiSettings));
    for (final status in [null, 404, 413, 529]) {
      expect(refused(status).text, isNot(contains('key')), reason: '$status');
    }
    expect(
      refused(400, by: AiCompany.openAi).text,
      isNot(contains('workspace')),
    );
  });

  test('a refusal of the system leads to its settings', () {
    expect(
      of(const SummaryServerFailed(AiServerFailure.localNetworkRefused))
          .steps
          .first,
      RecapStep.systemSettings,
    );
    final maybe = of(
      const SummaryServerFailed(AiServerFailure.cannotConnect),
      maybe: true,
    );
    expect(maybe.text, contains('may also be keeping Golpo'));
    expect(maybe.steps, contains(RecapStep.systemSettings));
  });

  test('the other endings', () {
    for (final (why, words, step) in <(Object, String, RecapStep)>[
      (const SummaryTextCutOff(), 'context size', RecapStep.aiSettings),
      (const SummaryNeedsConsent(), 'Nothing was sent', RecapStep.tryAgain),
      (const SummaryStorageFailed(), 'could not be saved', RecapStep.tryAgain),
      (const SummaryTooLittleHeard(), 'not heard enough', RecapStep.tryAgain),
      (const SummaryFailed(), 'went wrong', RecapStep.tryAgain),
      (const SummaryStopped(), 'Stopped', RecapStep.tryAgain),
      (const SummaryTextUnreadable(), 'cannot read', RecapStep.tryAgain),
      (const SummaryNeedsText(), 'cannot read', RecapStep.bookDetails),
      (
        const SecureStoreException(SecureStoreFailure.unavailable),
        'Unlock the device',
        RecapStep.tryAgain,
      ),
      (StateError('secret'), 'went wrong', RecapStep.tryAgain),
    ]) {
      final message = of(why);
      expect(message.text, contains(words));
      expect(message.text, isNot(contains('secret')));
      expect(message.steps, contains(step));
    }
    expect(of(const SummaryNeedsText(), hasText: false).text, contains('none'));
  });

  test('nothing heard: why, by the reason the chapters are left out', () {
    RecapMessage left(Map<int, LeftOutReason> why) =>
        of(SummaryNothingHeard(why));
    expect(left({}).text, contains('Listen for a few minutes'));
    expect(left({0: LeftOutReason.uncertainMatch}).steps, [
      RecapStep.chapterMatches,
    ]);
    expect(
      left({0: LeftOutReason.noEstimate}).text,
      contains('to the end of a chapter'),
    );
  });

  test('progress in words', () {
    String words(SummarySubject subject, int done, int total, [int? chapter]) =>
        recapProgressText(
          subject,
          SummaryProgress(done: done, total: total, textChapter: chapter),
        );
    expect(recapProgressText(story, null), 'Getting ready');
    expect(words(story, 1, 5, 7), endsWith(': 2 of 4'));
    expect(words(story, 4, 5), 'Putting the story together');
    final chapter = SummarySubject.chapter(7);
    expect(words(chapter, 0, 1, 7), 'Reading the chapter');
    expect(words(chapter, 1, 4, 7), endsWith('part 2 of 3'));
    expect(words(chapter, 3, 4, 7), 'Putting the parts together');
  });
}
