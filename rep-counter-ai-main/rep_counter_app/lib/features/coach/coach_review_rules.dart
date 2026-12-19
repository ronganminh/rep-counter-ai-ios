import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/text/latin_nfc.dart';
import '../credits/ai_coach_v2.dart';

/// BR-05 Coach review "like a real PT" (`docs/product/06_COACH_REVIEW_STANDARD.md`):
/// three sentences (compare, one good thing, one next step), checked by the
/// same rules on the server (`ai-request`, PR B) and on the phone.

/// The three sentences of a review, from the server or from the on-phone
/// summary ([CoachReviewFallback]).
@immutable
class CoachReviewLines {
  const CoachReviewLines({
    required this.compare,
    required this.good,
    required this.next,
    this.nextAction,
    this.nextSession = const [],
  });

  final String compare, good, next;

  /// One of the rules' `next_action` values; null when not given.
  final String? nextAction;

  /// The targets sentence 3 may name (the server's `next_session`, or the
  /// on-phone summary's own target).
  final List<CoachTarget> nextSession;

  List<String> get lines => [compare, good, next];
}

/// The shared rules file (`supabase/contracts/coach_review_rules.json`; the
/// app's copy is the asset [assetPath], kept byte-identical).
@immutable
class CoachReviewRules {
  const CoachReviewRules({
    required this.fields,
    required this.maxSentences,
    required this.maxChars,
    required this.banned,
    required this.nextActions,
    required this.techniqueActions,
    required this.restWords,
  });

  static const assetPath = 'assets/coach/coach_review_rules.json';

  final List<String> fields;
  final int maxSentences, maxChars;

  /// Every banned phrase, EN and VI together (both apply to both locales).
  final List<String> banned;
  final List<String> nextActions, techniqueActions;
  final List<String> restWords;

  factory CoachReviewRules.fromJson(Map<String, dynamic> j) {
    List<String> strs(Object? v) =>
        v is List ? v.whereType<String>().toList() : const [];
    final limits = j['limits'] as Map<String, dynamic>;
    final banned = j['banned'] as Map<String, dynamic>;
    final rest = j['rest_words'] as Map<String, dynamic>;
    return CoachReviewRules(
      fields: strs(j['fields']),
      maxSentences: (limits['sentences'] as num).toInt(),
      maxChars: (limits['chars_per_sentence'] as num).toInt(),
      banned: [...strs(banned['en']), ...strs(banned['vi'])],
      nextActions: strs(j['next_action']),
      techniqueActions: strs(j['technique_actions']),
      restWords: [...strs(rest['en']), ...strs(rest['vi'])],
    );
  }

  static CoachReviewRules? _loaded;

  /// Reads the bundled rules once. The parsed rules are kept, not the
  /// future (a future belongs to the zone that made it).
  static Future<CoachReviewRules> load([AssetBundle? bundle]) async {
    final loaded = _loaded;
    if (loaded != null) return loaded;
    final text =
        await (bundle ?? rootBundle).loadString(assetPath, cache: false);
    return _loaded =
        CoachReviewRules.fromJson(jsonDecode(text) as Map<String, dynamic>);
  }
}

/// Number rules of 06 §6.5: "," and "." are the same decimal mark, and a
/// number may be written rounded to 0 or 1 decimal.
abstract final class CoachReviewNumbers {
  static final _number = RegExp(r'\d+(?:[.,]\d+)?');

  /// Every number written in [text] ("1,95" reads as 1.95).
  static List<double> parse(String text) => [
        for (final m in _number.allMatches(text))
          double.parse(m.group(0)!.replaceAll(',', '.'))
      ];

  /// Half away from zero, robust to binary fractions (1.95 → 2.0).
  static double round(double v, int decimals) {
    final f = math.pow(10, decimals).toDouble();
    final nudge = v >= 0 ? 1e-7 : -1e-7;
    return ((v + nudge) * f).roundToDouble() / f;
  }

  /// "2.1" / "2,1" (VI), "2" for whole numbers.
  static String format(double v, String locale) {
    final r = round(v, 1);
    final s =
        r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(1);
    return locale == 'vi' ? s.replaceAll('.', ',') : s;
  }

  static bool _close(double a, double b) => (a - b).abs() < 1e-6;

  /// [x] is one of [allowed], exactly or rounded to 0 or 1 decimal.
  static bool allowed(double x, Iterable<double> allowed) {
    for (final a in allowed) {
      if (_close(x, a) || _close(x, round(a, 0)) || _close(x, round(a, 1))) {
        return true;
      }
    }
    return false;
  }
}

/// The automatic check of 06 §6, run on every review shown to the user:
/// the server's answer is checked again on the phone, and the on-phone
/// summary must pass it too (AC1).
abstract final class CoachReviewValidator {
  // Emoji and pictographs (not "×" or arrows like "→").
  static final _emoji = RegExp(
      r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B50}\u{2B55}\u{FE0F}'
      r'\u{231A}\u{231B}\u{23E9}-\u{23FA}]',
      unicode: true);
  static final _vietnamese = RegExp(
      '[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]',
      caseSensitive: false,
      unicode: true);
  static final _innerStop = RegExp(r'[.?!…。][\s"”’)]*\s');

  static RegExp _phrase(String p) =>
      RegExp('(?<!\\p{L})${RegExp.escape(p)}(?!\\p{L})',
          caseSensitive: false, unicode: true);

  /// The rule names a review breaks; empty when it may be shown. [context]
  /// is the request context (`workout`, `previous`); [locale] is `en`/`vi`.
  static List<String> violations(
    CoachReviewLines review, {
    required Map<String, Object?> context,
    required String locale,
    required CoachReviewRules rules,
  }) {
    final out = <String>{};
    // NFC first, as the server does: decomposed Vietnamese (NFD) is judged
    // like composed text (QA #144).
    review = CoachReviewLines(
        compare: LatinNfc.compose(review.compare),
        good: LatinNfc.compose(review.good),
        next: LatinNfc.compose(review.next),
        nextAction: review.nextAction,
        nextSession: review.nextSession);
    final lines = review.lines;
    // 1. Exactly the three fields, none empty.
    if (lines.length != rules.maxSentences ||
        lines.any((s) => s.trim().isEmpty)) {
      out.add('missing_field');
    }
    final workout = _map(context['workout']) ?? const <String, Object?>{};
    final previous = _map(context['previous']);
    final allowed = allowedNumbers(workout, previous, review.nextSession);
    final current = <double>[..._numbers(workout)];
    for (final raw in lines) {
      final s = raw.trim();
      if (s.isEmpty) continue;
      // 2. One sentence, at most 160 characters, no emoji, no "!".
      if (s.runes.length > rules.maxChars) out.add('too_long');
      if (s.contains('\n') || _innerStop.hasMatch(s)) {
        out.add('multiple_sentences');
      }
      if (_emoji.hasMatch(s)) out.add('emoji');
      if (s.contains('!') || s.contains('！')) out.add('exclamation');
      // 3. No banned phrase.
      if (rules.banned.any((p) => _phrase(p).hasMatch(s))) {
        out.add('banned_phrase');
      }
      // 5. Every number is one the data allows.
      if (CoachReviewNumbers.parse(s)
          .any((n) => !CoachReviewNumbers.allowed(n, allowed))) {
        out.add('number_not_allowed');
      }
      // 6. The language of the locale.
      final vi = _vietnamese.hasMatch(s);
      if (locale == 'vi' ? !vi : vi) out.add('language');
    }
    // 4. Sentence 1 has a number of this workout; sentence 3 has a number
    // or is a technique action.
    if (!CoachReviewNumbers.parse(review.compare)
        .any((n) => CoachReviewNumbers.allowed(n, current))) {
      out.add('compare_needs_number');
    }
    final action = review.nextAction;
    if (action != null && !rules.nextActions.contains(action)) {
      out.add('next_action_unknown');
    }
    if (review.next.trim().isNotEmpty &&
        CoachReviewNumbers.parse(review.next).isEmpty &&
        !rules.techniqueActions.contains(action)) {
      out.add('next_needs_number_or_action');
    }
    // 06 §3: rest that was not measured is not talked about in sentence 1.
    if (workout['rest_avg_sec'] is! num &&
        rules.restWords.any((w) => _phrase(w).hasMatch(review.compare))) {
      out.add('rest_not_measured');
    }
    return out.toList();
  }

  static bool valid(
    CoachReviewLines review, {
    required Map<String, Object?> context,
    required String locale,
    required CoachReviewRules rules,
  }) =>
      violations(review, context: context, locale: locale, rules: rules)
          .isEmpty;

  /// 06 §3: numbers of this workout and the previous one, their
  /// differences and rounded % changes, the next-session targets, and 0.
  static Set<double> allowedNumbers(Map<String, Object?> workout,
      Map<String, Object?>? previous, List<CoachTarget> nextSession) {
    final out = <double>{0, ..._numbers(workout), ..._numbers(previous)};
    for (final t in nextSession) {
      out.addAll([
        t.sets.toDouble(),
        t.restSeconds.toDouble(),
        if (t.reps != null) t.reps!.toDouble(),
        if (t.seconds != null) t.seconds!.toDouble(),
      ]);
    }
    void change(num a, num b) {
      out.add((a - b).abs().toDouble());
      if (b != 0) out.add(((a - b) / b * 100).abs().toDouble());
    }

    if (previous != null) {
      for (final e in workout.entries) {
        final a = e.value, b = previous[e.key];
        if (a is num && b is num) change(a, b);
      }
    }
    // Set by set: any two sets of either workout ("13 down to 11"), and the
    // same set against the previous workout.
    final now = _ints(workout['set_reps']);
    final before = _ints(previous?['set_reps']);
    final all = [...now, ...before];
    for (final a in all) {
      for (final b in all) {
        out.add((a - b).abs().toDouble());
      }
    }
    for (var i = 0; i < now.length && i < before.length; i++) {
      change(now[i], before[i]);
    }
    return out;
  }

  static Iterable<double> _numbers(Object? v) sync* {
    if (v is bool || v == null) return;
    if (v is num) {
      if (v.isFinite) yield v.toDouble();
    } else if (v is Map) {
      for (final x in v.values) {
        yield* _numbers(x);
      }
    } else if (v is List) {
      for (final x in v) {
        yield* _numbers(x);
      }
    }
  }

  static Map<String, Object?>? _map(Object? v) =>
      v is Map ? v.cast<String, Object?>() : null;

  static List<int> _ints(Object? v) =>
      v is List ? v.whereType<num>().map((n) => n.toInt()).toList() : const [];
}
