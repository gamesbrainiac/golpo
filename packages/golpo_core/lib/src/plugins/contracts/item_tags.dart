/// The tags a plugin puts on an item, such as "M4B" (SRD-424, plugin API 1.4).
///
/// ```text
/// tags?: [string]   at most 3, each at most 16 code points of plain text
/// ```
///
/// A tag is a word of the plugin beside the app's own badges, so it must not
/// pass for one of them and must not name a price. A bad tag is dropped with
/// an issue that says why, never cut; the item always stays. The SDK has the
/// same rules (`packages/plugin_sdk/src/contracts/tags.ts`), held to these by
/// the shared vectors (`tools/plugin-fixtures/vectors/contracts.json`).
library;

import '../versions.dart';
import 'contract_limits.dart';
import 'contract_reader.dart';
import 'contract_result.dart';
import 'contract_text.dart';

/// The first host API minor whose plugins may send tags.
const itemTagsSince = ApiVersion(1, 4);

/// Whether a plugin that declares [declared] may send tags.
bool itemTagsAllowedFor(ApiVersion declared) =>
    declared.major == itemTagsSince.major &&
    declared.compareTo(itemTagsSince) >= 0;

/// The words of the app's own badges (`SearchStrings`), as [_words] gives
/// them. Any tag with the word "credit" or "credits" is refused as well.
const _reserved = {
  'play',
  'owned',
  'in library',
  'in your library',
  'free',
  'free text',
};

const _creditWords = {'credit', 'credits'};

/// Words that name a price or a currency on their own.
const _priceWords = {
  ...{'price', 'prices', 'priced'},
  ...{'dollar', 'dollars', 'euro', 'euros', 'pound', 'pounds', 'cent'},
  ...{'cents', 'yen', 'yuan', 'rupee', 'rupees', 'ruble', 'rubles', 'taka'},
  ...{'franc', 'francs', 'krona', 'kronor', 'krone', 'kroner', 'zloty'},
  ...{'usd', 'eur', 'gbp', 'jpy', 'cny', 'inr', 'bdt', 'cad', 'aud', 'nzd'},
  ...{'chf', 'sek', 'nok', 'dkk', 'pln', 'czk', 'huf', 'rub', 'brl', 'mxn'},
  ...{'krw', 'zar', 'sgd', 'hkd', 'aed'},
};

/// Currency abbreviations that count only beside a digit ("99 kr").
const _priceWordsBesideDigit = {'kr', 'rs', 'zł', 'kč'};

final RegExp _letter = RegExp(r'^\p{L}$', unicode: true);
final RegExp _number = RegExp(r'^\p{N}$', unicode: true);
final RegExp _mark = RegExp(r'^\p{M}$', unicode: true);

final RegExp _digit = RegExp('[0-9]');

/// A bare amount, such as "9.99" or "4,50".
final RegExp _amount = RegExp(r'^[0-9]+[.,][0-9]{2}$');

/// The tags kept from the `tags` field of [r], in the plugin's order.
/// [allowed] is false for a plugin that declares an API below
/// [itemTagsSince]: the field is then dropped as a whole.
List<String> readItemTags(ObjectReader r, {required bool allowed}) {
  if (r.raw('tags') == null) return const [];
  if (!allowed) {
    r.dropField('tags', ContractReason.needsNewerApi);
    return const [];
  }
  final list = r.list('tags');
  if (list == null) return const [];
  final out = <String>[];
  final seen = <String>{};
  for (var i = 0; i < list.length; i++) {
    final (text, problem) = _readTag(list[i], seen);
    if (text == null) {
      r.dropField('tags[$i]', problem!);
      continue;
    }
    if (out.length >= ContractLimits.maxItemTags) {
      r.issues.add(
        ContractIssue(
          kind: ContractIssueKind.truncated,
          path: r.path.isEmpty ? 'tags' : '${r.path}.tags',
          reason: ContractReason.tooMany,
          index: r.index,
        ),
      );
      break;
    }
    seen.add(_fold(text));
    out.add(text);
  }
  return List.unmodifiable(out);
}

(String?, ContractReason?) _readTag(Object? raw, Set<String> seen) {
  if (raw is! String) return (null, ContractReason.wrongType);
  final read = readDisplayText(raw, maxLength: ContractLimits.itemTagMaxLength);
  final text = read.text;
  if (text == null) {
    return (null, read.tooLong ? ContractReason.tooLong : ContractReason.empty);
  }
  final folded = _fold(text);
  if (_namesPrice(folded)) return (null, ContractReason.priceTag);
  if (_isReserved(folded)) return (null, ContractReason.reservedTag);
  if (seen.contains(folded)) return (null, ContractReason.duplicateTag);
  return (text, null);
}

/// [text] in lower case, code point by code point, with full-width ASCII as
/// plain ASCII ("Ｏｗｎｅｄ" is "owned").
String _fold(String text) {
  final out = StringBuffer();
  for (final c in text.runes) {
    final plain = c >= 0xff01 && c <= 0xff5e ? c - 0xfee0 : c;
    final char = String.fromCharCode(plain);
    final lower = char.toLowerCase();
    out.write(lower.runes.length == 1 ? lower : char);
  }
  return out.toString();
}

/// The runs of letters of [folded] (and of digits, when [digits] is set),
/// joined with one space. Combining marks are left out, everything else
/// separates: "✓ Owned!" is "owned".
String _words(String folded, {required bool digits}) {
  final out = StringBuffer();
  var gap = false;
  for (final c in folded.runes) {
    final char = String.fromCharCode(c);
    if (_mark.hasMatch(char)) continue;
    if (_letter.hasMatch(char) || digits && _number.hasMatch(char)) {
      if (gap && out.isNotEmpty) out.write(' ');
      gap = false;
      out.write(char);
    } else {
      gap = true;
    }
  }
  return out.toString();
}

bool _isReserved(String folded) =>
    _reserved.contains(_words(folded, digits: true)) ||
    _words(folded, digits: false).split(' ').any(_creditWords.contains);

bool _namesPrice(String folded) {
  if (folded.runes.any(_isCurrencySign) || _amount.hasMatch(folded)) {
    return true;
  }
  final words = _words(folded, digits: false).split(' ');
  if (words.any(_priceWords.contains)) return true;
  return folded.contains(_digit) && words.any(_priceWordsBesideDigit.contains);
}

/// The Unicode category Sc, written out so that the app and the SDK agree
/// whatever Unicode version their engines know.
bool _isCurrencySign(int c) =>
    c == 0x24 ||
    c >= 0xa2 && c <= 0xa5 ||
    c == 0x58f ||
    c == 0x60b ||
    c == 0x7fe ||
    c == 0x7ff ||
    c == 0x9f2 ||
    c == 0x9f3 ||
    c == 0x9fb ||
    c == 0xaf1 ||
    c == 0xbf9 ||
    c == 0xe3f ||
    c == 0x17db ||
    c >= 0x20a0 && c <= 0x20cf ||
    c == 0xa838 ||
    c == 0xfdfc ||
    c == 0xfe69 ||
    c >= 0xffe0 && c <= 0xffe1 ||
    c >= 0xffe5 && c <= 0xffe6;
