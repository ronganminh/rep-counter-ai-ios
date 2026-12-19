import 'latin_nfc_table.dart';

/// Unicode canonical composition (NFC) for Latin letters: English and
/// Vietnamese, the app's two languages. Dart has no built-in normalizer, and
/// an AI model may send Vietnamese decomposed (NFD: "e" + U+0302 + U+0301
/// instead of "ế"), which the review rules would not match (QA #144). Text
/// outside the table is returned as it is.
abstract final class LatinNfc {
  static final Map<int, Map<int, int>> _compose = () {
    final m = <int, Map<int, int>>{};
    for (var i = 0; i < latinNfcPairs.length; i += 3) {
      (m[latinNfcPairs[i]] ??= {})[latinNfcPairs[i + 1]] = latinNfcPairs[i + 2];
    }
    return m;
  }();

  static final Map<int, List<int>> _decompose = () {
    final m = <int, List<int>>{};
    for (var i = 0; i < latinNfcPairs.length; i += 3) {
      m[latinNfcPairs[i + 2]] = [latinNfcPairs[i], latinNfcPairs[i + 1]];
    }
    return m;
  }();

  static int _ccc(int r) => latinNfcCombiningClass[r] ?? 0;

  static void _decomposeInto(int r, List<int> out) {
    final d = _decompose[r];
    if (d == null) {
      out.add(r);
      return;
    }
    _decomposeInto(d[0], out);
    out.add(d[1]);
  }

  /// [s] in NFC (for Latin letters).
  static String compose(String s) {
    // Fast path: nothing to compose or reorder.
    if (!s.runes.any((r) => _ccc(r) != 0)) return s;
    // 1. Full canonical decomposition.
    final d = <int>[];
    for (final r in s.runes) {
      _decomposeInto(r, d);
    }
    // 2. Canonical order: marks in each run sorted by class (stable).
    var i = 0;
    while (i < d.length) {
      if (_ccc(d[i]) == 0) {
        i++;
        continue;
      }
      var j = i;
      while (j < d.length && _ccc(d[j]) != 0) {
        j++;
      }
      final run = d.sublist(i, j);
      final sorted = [
        for (var k = 0; k < run.length; k++) (k, run[k]),
      ]..sort((a, b) {
          final c = _ccc(a.$2).compareTo(_ccc(b.$2));
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
      for (var k = 0; k < run.length; k++) {
        d[i + k] = sorted[k].$2;
      }
      i = j;
    }
    // 3. Canonical composition.
    final out = <int>[];
    var starter = -1;
    var lastCcc = 0;
    for (final r in d) {
      final c = _ccc(r);
      if (starter >= 0) {
        final composed = _compose[out[starter]]?[r];
        final blocked =
            out.length - 1 != starter && (lastCcc == 0 || lastCcc >= c);
        if (composed != null && !blocked) {
          out[starter] = composed;
          continue;
        }
      }
      if (c == 0) {
        starter = out.length;
        lastCcc = 0;
      } else {
        lastCcc = c;
      }
      out.add(r);
    }
    return String.fromCharCodes(out);
  }
}
