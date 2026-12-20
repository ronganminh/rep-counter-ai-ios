import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rep_counter_app/core/config/app_config.dart';
import 'package:rep_counter_app/core/i18n/app_strings.dart';
import 'package:rep_counter_app/core/legal/legal_config.dart';

/// Store compliance S-1 / S-2 (docs/qa/STORE_COMPLIANCE_v2.md): the in-app
/// privacy policy and the web pages describe v2 (optional account, sync,
/// friends, AI Coach, account deletion) and no longer the v1 "no accounts,
/// 100 records" wording.

String _privacyText(S s) => [
      s.privacyIntroBody,
      s.privCameraBody,
      s.privWorkoutBody,
      s.privAccountBody,
      s.privSyncBody,
      s.privSocialBody,
      s.privAiBody,
      s.privCoachBody,
      s.privNotifBody,
      s.privRetentionBody,
      s.privDeletionBody,
      s.privSecurityBody,
      s.privNoAdsBody,
      s.privChildrenBody,
      s.privChoicesBody,
      s.privBetaBody,
      s.privChangesBody,
    ].join('\n');

const _web = '../backend/static';

void main() {
  test('account-deletion URL is on the D-14 site, over https', () {
    expect(AppConfig.accountDeletionUrl,
        'https://repcoach-ai.duckdns.org/delete-account.html');
    expect(LegalConfig.accountDeletionUrl, AppConfig.accountDeletionUrl);
  });

  for (final (name, s) in [('en', S.en), ('vi', S.vi)]) {
    test('in-app privacy policy ($name) describes v2 data', () {
      final text = _privacyText(s);
      for (final fact in [
        'Supabase',
        'GroqCloud',
        'Keychain',
        'Keystore',
        'ai-request',
        '90',
        '7',
        LegalConfig.accountDeletionUrl,
      ]) {
        expect(text, contains(fact), reason: 'missing "$fact"');
      }
      // Sign-in providers and the deletion path in the app.
      expect(text, contains('Apple'));
      expect(text, contains('Google'));
      expect(text, contains(name == 'en' ? 'Delete account' : 'Xóa tài khoản'));
      // v1 wording that is now wrong.
      for (final stale in [
        '100',
        'no user-account',
        'không có hệ thống tài khoản',
        'Gemini',
      ]) {
        expect(text, isNot(contains(stale)), reason: 'stale "$stale"');
      }
    });
  }

  test('effective date is the testing program revision (PR C) in both languages',
      () {
    expect(LegalConfig.effectiveDate, '20/12/2026');
    expect(LegalConfig.effectiveDateEn, 'December 20, 2026');
  });

  test('web privacy policy matches the app (v2, bilingual)', () {
    final html = File('$_web/privacy-policy.html').readAsStringSync();
    expect(html, contains(LegalConfig.effectiveDateEn));
    expect(html, contains(LegalConfig.aiConsentVersion));
    for (final fact in [
      'Supabase',
      'GroqCloud',
      'Sign in with Apple',
      'Google Sign-In',
      'ai-request',
      'delete-account.html',
      'id="en"',
      'id="vi"',
    ]) {
      expect(html, contains(fact), reason: 'missing "$fact"');
    }
    expect(html, isNot(contains('has no user-account system')));
    expect(html, isNot(contains('up to the latest 100')));
    expect(html, isNot(contains('Gemini')));
    expect(html.toLowerCase(), isNot(contains('<script')));
  });

  // AI Coach v2 (L-D43): section 8 says what the coach reads and keeps.
  // Anthropic is prepared in docs/implementation/08_AI_COACH_PLAN.md §5(b)
  // and published only when AI_PROVIDER / AI_FALLBACK_PROVIDER use it.
  for (final (name, s, facts) in [
    ('en', S.en, ['4 weeks', '15 turns', 'summary', 'not a human', 'GroqCloud']),
    ('vi', S.vi, ['4 tuần', '15 lượt', 'tóm tắt', 'không phải con người', 'GroqCloud']),
  ]) {
    test('AI Coach v2 section ($name): history, memory, plan; GroqCloud only', () {
      for (final f in facts) {
        expect(s.privCoachBody, contains(f), reason: 'missing "$f"');
      }
      expect(_privacyText(s), isNot(contains('Anthropic')));
      expect(_privacyText(s), isNot(contains('Claude')));
    });
  }

  test('web AI Coach section matches (EN/VI), Anthropic not yet published', () {
    final html = File('$_web/privacy-policy.html').readAsStringSync();
    for (final f in [
      'last 4 weeks',
      'up to the last 15 turns',
      'short summary of earlier chats',
      'not a human',
      '4 tuần gần nhất',
      'tối đa 15 lượt',
      'không phải con người',
    ]) {
      expect(html, contains(f), reason: 'missing "$f"');
    }
    expect(html, isNot(contains('Anthropic')));
    expect(html, isNot(contains('The chat is kept in memory on your phone only')));
  });

  // L-D68: the automatic daily pick (one free request a day when Home
  // opens) and the server's copy of its answer (7 days, deleted with the
  // account).
  for (final (name, s, facts) in [
    ('en', S.en, [
      'at most 1 free request a day',
      'Home',
      "today's target",
      '4 weeks',
      'no video or photos',
      'costs 0 credits',
      '1 credit each',
      'Settings › AI & privacy',
      'deletes it after 7 days and when you delete your account',
    ]),
    ('vi', S.vi, [
      'tối đa 1 yêu cầu miễn phí',
      'Trang chủ',
      'mục tiêu hôm nay',
      '4 tuần',
      'không có video hay ảnh',
      'tốn 0 tín dụng',
      '1 tín dụng mỗi lần',
      'Cài đặt › AI & Quyền riêng tư',
      'bị xoá sau 7 ngày và khi bạn xoá tài khoản',
    ]),
  ]) {
    test('daily pick in the in-app policy ($name)', () {
      for (final f in facts) {
        expect(s.privCoachBody, contains(f), reason: 'missing "$f"');
      }
      expect(s.privRetentionBody, contains(name == 'en' ? 'daily pick' : 'gợi ý hằng ngày'));
      expect(s.privDeletionBody, contains(name == 'en' ? 'daily pick' : 'gợi ý hằng ngày'));
      expect(s.privChoicesBody, contains(name == 'en' ? 'daily pick' : 'gợi ý hằng ngày'));
    });
  }

  test('web policy section 8 and 15 describe the daily pick (EN/VI)', () {
    final html = File('$_web/privacy-policy.html').readAsStringSync();
    for (final f in [
      // §8: automatic request, contents, cost, switch.
      'automatically sends <strong>at most 1 free request a day</strong> when you open Home',
      "today's target from your plan",
      'last 4 weeks (totals and averages)',
      'It contains no video or photos.',
      '<code>daily_pick</code>): 0 credits',
      '<code>week_plan</code>): 1 credit',
      'Settings › AI &amp; privacy',
      // §8 / §15: the server keeps the answer per day, 7 days.
      'The one exception is the daily pick answer',
      'the server stores one daily pick answer per person per day',
      'Each answer is deleted after 7 days, and all of them are deleted when you delete your account.',
      'daily pick answers, XP',
      'current version: v3',
      'tự động gửi <strong>tối đa 1 yêu cầu miễn phí</strong> khi bạn mở Trang chủ',
      'mục tiêu hôm nay trong kế hoạch',
      'Yêu cầu không chứa video hay ảnh.',
      '<code>daily_pick</code>): 0 tín dụng',
      '<code>week_plan</code>): 1 tín dụng',
      'Cài đặt › AI &amp; Quyền riêng tư',
      'Ngoại lệ duy nhất là câu trả lời gợi ý hằng ngày',
      'Mỗi câu trả lời bị xoá sau 7 ngày, và tất cả bị xoá khi bạn xoá tài khoản.',
      'câu trả lời gợi ý hằng ngày, XP',
      'hiện tại: v3',
    ]) {
      expect(html, contains(f), reason: 'missing "$f"');
    }
  });

  // PR C (L-D72): the testing program section (beta videos, "Count wrong?"
  // reports), TestFlight / Google Play internal testing builds only.
  for (final (name, s, title, facts) in [
    ('en', S.en, 'Testing program (TestFlight / Google Play internal testing)', [
      'The versions on the App Store and Google Play do not have this feature',
      'separate consent',
      'tap send',
      'whole workout without sound',
      'face, body and room background',
      'the count you entered (per set where available)',
      'camera angle',
      'device model, OS version, app version and frame-rate measurements',
      'account ID',
      '"Count wrong?" reports',
      'only to improve rep counting',
      'not used to train third-party models',
      'not sold or shared',
      'Cloudflare R2 (a processor acting on our behalf)',
      'private bucket',
      'RepCoach development team',
      'Supabase',
      'deleted automatically after 30 days',
      'Settings › Beta videos',
      'deleted when you delete your account',
      'kept until you delete your account',
      'does not affect your training',
    ]),
    ('vi', S.vi, 'Chương trình thử nghiệm (TestFlight / Google Play Internal testing)', [
      'Bản trên App Store và Google Play không có tính năng này',
      'đồng ý riêng',
      'bấm gửi',
      'video nguyên buổi tập, không có tiếng',
      'khuôn mặt, cơ thể và nền căn phòng',
      'số bạn nhập (theo từng set nếu có)',
      'góc đặt máy',
      'đời máy, phiên bản hệ điều hành, phiên bản app và số đo tốc độ khung hình',
      'ID tài khoản',
      'Báo cáo "Đếm sai?"',
      'chỉ dùng để cải thiện việc đếm rep',
      'không dùng để huấn luyện mô hình của bên thứ ba',
      'không bán và không chia sẻ',
      'Cloudflare R2 (bên xử lý dữ liệu thay mặt chúng tôi)',
      'bucket riêng tư',
      'đội phát triển RepCoach',
      'Supabase',
      'tự động bị xoá sau 30 ngày',
      'Cài đặt › Video beta',
      'bị xoá khi bạn xoá tài khoản',
      'được giữ cho tới khi bạn xoá tài khoản',
      'không ảnh hưởng tới việc tập',
    ]),
  ]) {
    test('testing program in the in-app policy ($name)', () {
      expect(s.privBetaTitle, title);
      for (final f in facts) {
        expect(s.privBetaBody, contains(f), reason: 'missing "$f"');
      }
      expect(s.privCameraBody,
          contains(name == 'en' ? 'opt-in beta videos' : 'video beta tự nguyện'));
      expect(s.privSecurityBody, contains('Cloudflare R2'));
      for (final body in [s.privRetentionBody, s.privDeletionBody]) {
        expect(body.toLowerCase(),
            contains(name == 'en' ? 'beta videos' : 'video beta'));
      }
      expect(s.privChoicesBody,
          contains(name == 'en' ? 'Settings › Beta videos' : 'Cài đặt › Video beta'));
    });
  }

  test('web policy section 20 is the testing program (EN/VI)', () {
    final html = File('$_web/privacy-policy.html').readAsStringSync();
    for (final f in [
      '20. Testing program (TestFlight / Google Play internal testing)',
      '20. Chương trình thử nghiệm (TestFlight / Google Play Internal testing)',
      '21. Changes and contact',
      '21. Thay đổi và liên hệ',
      'Cloudflare R2',
      'deleted automatically after 30 days',
      'tự động bị xoá sau 30 ngày',
    ]) {
      expect(html, contains(f), reason: 'missing "$f"');
    }
  });

  test('web delete-account page lets people request deletion without the app',
      () {
    final html = File('$_web/delete-account.html').readAsStringSync();
    expect(html, contains(LegalConfig.appName));
    expect(html, contains(LegalConfig.developerName));
    expect(html, contains('mailto:${LegalConfig.contactEmail}'));
    expect(html, contains('id="en"'));
    expect(html, contains('id="vi"'));
    expect(html, contains('Delete account'));
    expect(html, contains('Xóa tài khoản'));
    expect(html.toLowerCase(), isNot(contains('<script')));
  });

  test('support page links account deletion and drops the v1 wording', () {
    final html = File('$_web/support.html').readAsStringSync();
    expect(html, contains('/delete-account.html'));
    expect(html, isNot(contains('does not provide user accounts')));
  });
}
