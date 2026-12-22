/// Pair scoring for chapter matching (add-companion-texts D8, step 3): how
/// well one audio chapter title agrees with one text chapter title.
library;

import 'matter.dart';
import 'normalise.dart';
import 'title_lexicon.dart';

// ---- Weights (design D8 step 3 unless marked "chosen") ----------------------

/// Exact normalised title (design: 1.0).
const double kExactTitleScore = 1.0;

/// Equal ordinal on the finest level (design: 0.9).
const double kOrdinalAgreeScore = 0.9;

/// Token Jaccard similarity of the names is scaled by this (design: 0.7).
const double kNameJaccardWeight = 0.7;

/// Subtracted from an ordinal agreement when both titles carry a name and
/// the two names share no token ("Chapter 5: The Storm" against "Chapter 5:
/// The Garden"). Chosen; the result 0.75 stays above [kUncertainBelow].
const double kNameDisagreePenalty = 0.15;

/// Equal names (any score for the numbers) but different ordinals, as in a
/// renumbered edition. Chosen; below [kUncertainBelow], so always flagged.
const double kRenumberedScore = 0.6;

/// No evidence either way: one title has no name or no number to compare
/// ("Chapter 5" against "The Garden"). Chosen; low, so such a match is
/// uncertain, and at most [kOrderOnlyCeiling] so it never counts as title
/// evidence for the order-only fallback.
const double kNeutralScore = 0.2;

/// Two front or back matter chapters of the same kind with different names
/// ("Introduction" against "Introduction by the Reader"). Chosen.
const double kMatterKindScore = 0.8;

/// A matter title against a body title that starts with the matter name
/// ("Preface" against "Preface to the Second Edition"; the matter classifier
/// misses the second). Chosen; uncertain.
const double kMatterPrefixScore = 0.6;

/// Score given to a pair chosen purely by order (confident). Chosen.
const double kOrderOnlyScore = 0.75;

/// A match scoring below this is uncertain (design: 0.7).
const double kUncertainBelow = 0.7;

/// The order-only fallback applies only when no body pair scores above this
/// (design: 0.3).
const double kOrderOnlyCeiling = 0.3;

/// What a pair score is based on.
enum PairEvidence {
  /// Titles share nothing and cannot be told apart by numbers.
  none,

  /// Ordinals contradict each other (strong evidence against).
  conflict,

  /// Nothing to compare ([kNeutralScore]).
  neutral,

  /// Names overlap or are equal; numbers missing on at least one side.
  name,

  /// Same ordinal.
  ordinal,

  /// Same normalised title.
  exact,

  /// Front or back matter chapters agreeing.
  matter,
}

/// One scored pair. A [score] of 0 means the pair must not be matched.
class PairScore {
  /// Creates a pair score.
  const PairScore(this.score, this.evidence);

  /// The score in [0, 1].
  final double score;

  /// What the score is based on.
  final PairEvidence evidence;

  /// Whether the two chapters may be matched at all.
  bool get allowed => score > 0;
}

/// A chapter title prepared once for scoring.
class ScoredTitle {
  /// Creates a prepared title.
  ScoredTitle(this.title, this.matter)
    : names = title.nameTokens.toSet(),
      ordinals = [
        for (final o in title.ordinals)
          if (o.kind != OrdinalKind.track) o,
      ];

  /// The normalised title.
  final NormalisedTitle title;

  /// Front or back matter classification.
  final MatterClass matter;

  /// The set of name tokens.
  final Set<String> names;

  /// The ordinals that say something about the chapter number (not the
  /// "track" or "file" number of an audio file).
  final List<TitleOrdinal> ordinals;

  /// The finest numbering level, if any.
  TitleOrdinal? get finest => ordinals.isEmpty ? null : ordinals.last;
}

const _none = PairScore(0, PairEvidence.none);
const _conflict = PairScore(0, PairEvidence.conflict);
const _neutral = PairScore(kNeutralScore, PairEvidence.neutral);

/// Scores the pair ([audio], [text]) in [0, 1]; see the constants above for
/// every weight.
///
/// - Front or back matter pairs only with matter of the same kind (or, as a
///   weak case, a body title that starts with the matter name).
/// - Otherwise the finest ordinals must agree: same kind (a bare number fits
///   any kind) and value, and every other level present on both sides too.
///   Contradicting numbers score 0 unless the names are equal (renumbered
///   edition, [kRenumberedScore]).
/// - Without two comparable numbers the names decide: equal 1.0, shared
///   tokens `0.7 × Jaccard`, disjoint 0, and when a name or a number is
///   missing on one side the neutral score.
PairScore scorePair(ScoredTitle audio, ScoredTitle text) {
  if (audio.matter.isMatter || text.matter.isMatter) {
    return _scoreMatter(audio, text);
  }
  final a = audio.finest;
  final t = text.finest;
  final sameName =
      audio.names.isNotEmpty &&
      audio.title.name == text.title.name &&
      text.names.isNotEmpty;
  if (!audio.title.isEmpty && audio.title.text == text.title.text) {
    return const PairScore(kExactTitleScore, PairEvidence.exact);
  }
  if (a != null && t != null) {
    if (!_ordinalsAgree(audio, text)) {
      return sameName
          ? const PairScore(kRenumberedScore, PairEvidence.name)
          : _conflict;
    }
    final disjoint =
        audio.names.isNotEmpty &&
        text.names.isNotEmpty &&
        !audio.names.any(text.names.contains);
    return PairScore(
      disjoint ? kOrdinalAgreeScore - kNameDisagreePenalty : kOrdinalAgreeScore,
      PairEvidence.ordinal,
    );
  }
  if (audio.names.isEmpty || text.names.isEmpty) return _neutral;
  if (sameName) {
    return const PairScore(kExactTitleScore, PairEvidence.exact);
  }
  final j = _jaccard(audio.names, text.names);
  if (j == 0) return _none;
  return PairScore(kNameJaccardWeight * j, PairEvidence.name);
}

bool _ordinalsAgree(ScoredTitle audio, ScoredTitle text) {
  final a = audio.finest!;
  final t = text.finest!;
  final kindsFit =
      a.kind == t.kind ||
      a.kind == OrdinalKind.bare ||
      t.kind == OrdinalKind.bare;
  if (!kindsFit || a.value != t.value) return false;
  // Coarser levels ("Part 2") must agree where both titles name them.
  for (final o in audio.ordinals) {
    if (o.kind == OrdinalKind.bare) continue;
    final other = text.title.ordinalOf(o.kind);
    if (other != null && other.value != o.value) return false;
  }
  return true;
}

PairScore _scoreMatter(ScoredTitle audio, ScoredTitle text) {
  final am = audio.matter;
  final tm = text.matter;
  if (am.isMatter && tm.isMatter) {
    if (am.kind != tm.kind) return _none;
    if (audio.title.name == text.title.name) {
      return const PairScore(kExactTitleScore, PairEvidence.matter);
    }
    final j = _jaccard(audio.names, text.names);
    final byName = kNameJaccardWeight * j;
    return PairScore(
      byName > kMatterKindScore ? byName : kMatterKindScore,
      PairEvidence.matter,
    );
  }
  final matter = am.isMatter ? audio : text;
  final body = am.isMatter ? text : audio;
  final m = matter.title.nameTokens;
  final b = body.title.nameTokens;
  if (m.isNotEmpty && b.length > m.length && body.ordinals.isEmpty) {
    var prefix = true;
    for (var i = 0; i < m.length; i++) {
      if (b[i] != m[i]) {
        prefix = false;
        break;
      }
    }
    if (prefix) return const PairScore(kMatterPrefixScore, PairEvidence.matter);
  }
  return _none;
}

double _jaccard(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  var common = 0;
  for (final x in a) {
    if (b.contains(x)) common++;
  }
  return common / (a.length + b.length - common);
}
