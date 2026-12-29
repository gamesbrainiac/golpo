import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

const _authority = CostAuthority();

AcquisitionDetails _credit(Object? credits, {List<String>? methods}) =>
    AcquisitionDetails(methods: methods ?? const ['credit'], credits: credits);

CostDecision _derive(
  AcquisitionDetails details, {
  AcquisitionAccount account = const AcquisitionAccount.signedIn(balance: 3),
  bool inLibrary = false,
  SearchBadge? badge,
}) => _authority.derive(
  details: details,
  account: account,
  inLibrary: inLibrary,
  searchBadge: badge,
);

void main() {
  group('primary action', () {
    final cases = <String, (CostDecision, Matcher)>{
      'in library plays, even when credits would be due': (
        _derive(_credit(1), inLibrary: true),
        isA<PlayAction>(),
      ),
      'in library beats owned': (
        _derive(
          _credit(1),
          inLibrary: true,
          account: const AcquisitionAccount.signedIn(ownsTitle: true),
        ),
        isA<PlayAction>(),
      ),
      'owned downloads': (
        _derive(
          _credit(1),
          account: const AcquisitionAccount.signedIn(ownsTitle: true),
        ),
        isA<DownloadOwnedAction>(),
      ),
      'owned beats credits and an invalid cost (nothing is spent)': (
        _derive(
          _credit(-1),
          account: const AcquisitionAccount.signedIn(ownsTitle: true),
        ),
        isA<DownloadOwnedAction>(),
      ),
      'free downloads, even signed out': (
        _derive(
          const AcquisitionDetails(methods: ['free']),
          account: const AcquisitionAccount.signedOut(),
        ),
        isA<DownloadFreeAction>(),
      ),
      'free beats credit when both are listed': (
        _derive(_credit(2, methods: const ['credit', 'free'])),
        isA<DownloadFreeAction>(),
      ),
      'credit with enough credits': (
        _derive(_credit(1)),
        isA<UseCreditsAction>().having((a) => a.label, 'label', 'Use 1 credit'),
      ),
      'credit with exact balance': (
        _derive(
          _credit(3),
          account: const AcquisitionAccount.signedIn(balance: 3),
        ),
        isA<UseCreditsAction>().having(
          (a) => a.label,
          'label',
          'Use 3 credits',
        ),
      ),
      'credit with no credits explains': (
        _derive(
          _credit(1),
          account: const AcquisitionAccount.signedIn(balance: 0),
        ),
        isA<NotEnoughCreditsAction>()
            .having((a) => a.label, 'label', 'You have 0 credits')
            .having((a) => a.isButton, 'isButton', false),
      ),
      'credit with a short balance': (
        _derive(
          _credit(2),
          account: const AcquisitionAccount.signedIn(balance: 1),
        ),
        isA<NotEnoughCreditsAction>().having(
          (a) => a.label,
          'label',
          'You have 1 credit',
        ),
      ),
      'credit with unknown balance offers no spend': (
        _derive(_credit(1), account: const AcquisitionAccount.signedIn()),
        isA<BalanceUnknownAction>(),
      ),
      'credit signed out asks to sign in': (
        _derive(_credit(1), account: const AcquisitionAccount.signedOut()),
        isA<SignInAction>(),
      ),
      'credit without an account cannot be paid': (
        _derive(_credit(1), account: const AcquisitionAccount.none()),
        isA<UnavailableAction>().having(
          (a) => a.reason,
          'reason',
          UnavailableReason.noAccount,
        ),
      ),
      'no methods at all': (
        _derive(const AcquisitionDetails()),
        isA<UnavailableAction>().having(
          (a) => a.reason,
          'reason',
          UnavailableReason.noValidMethod,
        ),
      ),
      // A store may leave `credit` out while the account cannot pay with it
      // (the mock store's plugin does: its spec, "No credits left").
      'a credit title without a method, no credits: explains': (
        _derive(
          _credit(1, methods: const []),
          account: const AcquisitionAccount.signedIn(balance: 0),
        ),
        isA<NotEnoughCreditsAction>().having(
          (a) => a.label,
          'label',
          'You have 0 credits',
        ),
      ),
      'a credit title without a method, signed out: asks to sign in': (
        _derive(
          _credit(1, methods: const []),
          account: const AcquisitionAccount.signedOut(),
        ),
        isA<SignInAction>(),
      ),
      for (final (name, account) in [
        ('enough credits', const AcquisitionAccount.signedIn(balance: 1)),
        ('an unknown balance', const AcquisitionAccount.signedIn()),
        ('no account', const AcquisitionAccount.none()),
      ])
        'a credit title without a method, $name: no spend is offered': (
          _derive(_credit(1, methods: const []), account: account),
          isA<UnavailableAction>().having(
            (a) => a.reason,
            'reason',
            UnavailableReason.noValidMethod,
          ),
        ),
      'an invalid cost without a method is not explained by the balance': (
        _derive(
          _credit(-1, methods: const []),
          account: const AcquisitionAccount.signedIn(balance: 0),
        ),
        isA<UnavailableAction>(),
      ),
      'only unknown methods': (
        _derive(const AcquisitionDetails(methods: ['barter', 'purchase'])),
        isA<UnavailableAction>().having(
          (a) => a.reason,
          'reason',
          UnavailableReason.noValidMethod,
        ),
      ),
    };
    cases.forEach((name, c) => test(name, () => expect(c.$1.action, c.$2)));

    test('only the credit action spends', () {
      expect(const UseCreditsAction(1).spends, isTrue);
      for (final a in <PrimaryAction>[
        const PlayAction(),
        const DownloadOwnedAction(),
        const DownloadFreeAction(),
        const SignInAction(),
        const NotEnoughCreditsAction(balance: 0, credits: 1),
        const BalanceUnknownAction(1),
        const UnavailableAction(UnavailableReason.invalidCost),
      ]) {
        expect(a.spends, isFalse, reason: '$a');
      }
    });
  });

  group('credit cost validation', () {
    for (final bad in <Object?>[
      0,
      -1,
      -1000,
      0.0,
      1.5,
      double.nan,
      double.infinity,
      1001,
      1000000000,
      '1',
      null,
      true,
    ]) {
      test('cost $bad is rejected, never free', () {
        final d = _derive(_credit(bad));
        expect(
          d.action,
          isA<UnavailableAction>().having(
            (a) => a.reason,
            'reason',
            UnavailableReason.invalidCost,
          ),
        );
        expect(d.creditCost, isNull);
        expect(d.action, isNot(isA<DownloadFreeAction>()));
        expect(d.action.spends, isFalse);
      });
    }

    test('a whole-number double is a valid cost', () {
      expect(_derive(_credit(2.0)).action, isA<UseCreditsAction>());
    });

    test('the cap itself is valid', () {
      expect(
        _derive(
          _credit(1000),
          account: const AcquisitionAccount.signedIn(balance: 1000),
        ).action,
        isA<UseCreditsAction>(),
      );
    });

    test(
      'an invalid credit cost makes the details unavailable even with free',
      () {
        expect(
          _derive(_credit(0, methods: const ['free', 'credit'])).action,
          isA<UnavailableAction>(),
        );
      },
    );

    test('a stray cost without the credit method is ignored', () {
      final d = _derive(
        const AcquisitionDetails(methods: ['free'], credits: -5),
      );
      expect(d.action, isA<DownloadFreeAction>());
    });
  });

  group('methods and prices', () {
    test('unknown and non-credit methods are ignored and counted', () {
      final d = _derive(
        _credit(1, methods: const ['credit', 'barter', 'purchase']),
      );
      expect(d.action, isA<UseCreditsAction>());
      expect(d.ignoredMethodCount, 2);
    });

    test('purchase alone offers nothing', () {
      final d = _derive(
        const AcquisitionDetails(
          methods: ['purchase'],
          credits: 1,
          hasPrice: true,
        ),
      );
      expect(d.action, isA<UnavailableAction>());
      expect(d.creditCost, isNull);
      expect(d.priceDropped, isTrue);
    });

    test('a price never changes the action', () {
      final withPrice = _derive(
        const AcquisitionDetails(
          methods: ['credit'],
          credits: 1,
          hasPrice: true,
        ),
      );
      expect(withPrice.action, isA<UseCreditsAction>());
      expect(withPrice.priceDropped, isTrue);
    });

    test('acquire method check: only credit may spend, free needs no call', () {
      expect(
        _authority.checkAcquireMethod('credit'),
        AcquireMethodVerdict.credit,
      );
      expect(_authority.checkAcquireMethod('free'), AcquireMethodVerdict.free);
      for (final m in [
        'purchase',
        'barter',
        'subscription',
        'url',
        '',
        'CREDIT',
      ]) {
        expect(
          _authority.checkAcquireMethod(m),
          AcquireMethodVerdict.rejected,
          reason: m,
        );
      }
    });
  });

  group('search versus details', () {
    test('search free, details credit: details win and it is flagged', () {
      final d = _derive(_credit(1), badge: SearchBadge.free);
      expect(d.action, isA<UseCreditsAction>());
      expect(d.contradiction, isNotNull);
      expect(d.contradiction!.searchSaid, SearchBadge.free);
      expect(d.contradiction!.detailsSay, DetailsSay.credit);
      expect(d.contradiction!.detailsCredits, 1);
    });

    test('search credit, details free: details win and it is flagged', () {
      final d = _derive(
        const AcquisitionDetails(methods: ['free']),
        badge: SearchBadge.credit(2),
      );
      expect(d.action, isA<DownloadFreeAction>());
      expect(d.contradiction!.detailsSay, DetailsSay.free);
    });

    test('search owned, account does not own: flagged, no download', () {
      final d = _derive(_credit(1), badge: SearchBadge.owned);
      expect(d.action, isA<UseCreditsAction>());
      expect(d.contradiction!.detailsSay, DetailsSay.credit);
    });

    test(
      'search credits 1, details credits 2: flagged with the details cost',
      () {
        final d = _derive(_credit(2), badge: SearchBadge.credit(1));
        expect(d.contradiction!.detailsCredits, 2);
        expect((d.action as UseCreditsAction).credits, 2);
      },
    );

    test('invalid details never take the cost from the search badge', () {
      final d = _derive(_credit(0), badge: SearchBadge.credit(1));
      expect(d.action, isA<UnavailableAction>());
      expect(d.creditCost, isNull);
      expect(d.contradiction!.detailsSay, DetailsSay.nothing);
    });

    test('agreeing badges raise no contradiction', () {
      expect(
        _derive(_credit(1), badge: SearchBadge.credit(1)).contradiction,
        isNull,
      );
      expect(
        _derive(
          const AcquisitionDetails(methods: ['free']),
          badge: SearchBadge.free,
        ).contradiction,
        isNull,
      );
      expect(
        _derive(
          _credit(1),
          badge: SearchBadge.owned,
          account: const AcquisitionAccount.signedIn(ownsTitle: true),
        ).contradiction,
        isNull,
      );
      expect(_derive(_credit(1)).contradiction, isNull);
    });

    test('the badge never changes the action', () {
      final badges = <SearchBadge?>[
        null,
        SearchBadge.free,
        SearchBadge.owned,
        SearchBadge.play,
        SearchBadge.credit(1),
        SearchBadge.credit(999),
      ];
      final actions = {
        for (final b in badges) _derive(_credit(1), badge: b).action.label,
      };
      expect(actions, {'Use 1 credit'});
    });
  });

  group('no money in any output', () {
    final money = RegExp(
      r'[\$€£¥]|\bUSD\b|\bEUR\b|\bGBP\b|\d\.\d\d|price|buy|purchase',
      caseSensitive: false,
    );
    test('no label or text mentions a price or currency', () {
      final decisions = [
        _derive(
          const AcquisitionDetails(
            methods: ['purchase', 'barter'],
            credits: 1,
            hasPrice: true,
          ),
        ),
        _derive(
          const AcquisitionDetails(
            methods: ['credit', 'purchase'],
            credits: 1,
            hasPrice: true,
          ),
          badge: SearchBadge.free,
        ),
        _derive(
          _credit(1),
          account: const AcquisitionAccount.signedIn(balance: 0),
          badge: SearchBadge.credit(2),
        ),
        _derive(_credit(0)),
        _derive(_credit(1), account: const AcquisitionAccount.signedOut()),
        _derive(_credit(1), account: const AcquisitionAccount.signedIn()),
      ];
      for (final d in decisions) {
        for (final text in d.texts) {
          expect(money.hasMatch(text), isFalse, reason: text);
        }
      }
    });
  });
}
