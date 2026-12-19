import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../credits/ai_coach_v2.dart';
import '../credits/credits_controller.dart';

/// AI Coach · PT ảo UI (design handoff 2026-11-25, screens AC-01…AC-04,
/// `docs/design/v2-final-c/aicoach/AI_COACH_PT_HANDOFF.md`). Everything here
/// sits behind `ENABLE_AI_COACH_V2` ([AiCoachV2.enabled], off by default,
/// on in staging): with the flag off no screen, card or row of this folder
/// is shown and the app is unchanged.

/// D-29 AI credit costs (owner-confirmed 2026-11-25). Strings take the
/// amount as `{credits}` so it can change; the server's ledger decides what
/// is actually charged (`ai-request`).
abstract final class CoachCost {
  /// Coach's pick on Home: free once a day.
  static const dailyPick = 0;

  /// "New suggestion" on Home.
  static const newSuggestion = 1;

  /// Coach review after a workout.
  static const review = 1;

  /// Each chat message.
  static const chatMessage = 1;

  /// Pain / injury safety reply (D-34).
  static const safetyReply = 0;

  /// Next-week suggestion in My plan. The server charges 1 (L-D45 (3));
  /// QA-22 / DN-3 = B.
  static const weekPlan = 1;
}

/// D-32 minimum data before the coach is asked.
abstract final class CoachMinimum {
  /// Saved workouts before the daily pick.
  static const pickWorkouts = 3;

  /// Days of history before a next-week suggestion.
  static const weekHistoryDays = 14;
}

/// The AI Coach consent (AC-03a): asked once, before the first coach
/// request; "Not now" never blocks training. Same key as the v2 chat
/// consent ([AiCoachV2.consentKey]), so agreeing once covers every coach
/// screen.
class CoachConsentStore {
  const CoachConsentStore();

  Future<bool> given() async {
    try {
      return (await SharedPreferences.getInstance())
              .getBool(AiCoachV2.consentKey) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> give() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AiCoachV2.consentKey, true);
    await _dropStale(prefs);
  }

  Future<void> withdraw() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AiCoachV2.consentKey);
    await _dropStale(prefs);
  }

  static Future<void> _dropStale(SharedPreferences prefs) async {
    for (final key in AiCoachV2.staleConsentKeys) {
      await prefs.remove(key);
    }
  }
}

/// Settings › AI & privacy "Daily pick" switch (L-D68). With AI Coach on,
/// Home asks the server's free `daily_pick` at most once a day; turning this
/// off stops that automatic request (the rest of the coach keeps working).
/// On by default; stored on this phone only. Read it with [enabled] before
/// sending `daily_pick`.
abstract final class CoachDailyPickSetting {
  /// SharedPreferences bool; absent means on.
  static const key = 'ai_daily_pick_enabled';

  /// Whether the automatic daily pick may be sent. False when the
  /// preference cannot be read, so nothing is sent by mistake.
  static Future<bool> enabled() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(key) ?? true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setEnabled(bool on) async =>
      (await SharedPreferences.getInstance()).setBool(key, on);
}

/// Whether the AI Coach UI can show here: the flag is on and AI credits
/// are configured (accounts + backend).
abstract final class CoachGate {
  static bool available(BuildContext context,
          {bool enabled = AiCoachV2.enabled}) =>
      enabled && CreditsScope.maybeOf(context) != null;
}
