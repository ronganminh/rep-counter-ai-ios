# TestFlight "What to Test" (staging builds)

Paste the block for the build into App Store Connect › TestFlight › the build ›
**What to Test** (and the Play internal testing release notes). Staging builds
go to **internal** testers only (05_SUPABASE_SETUP.md §TestFlight). Production
builds have none of the beta features below (the release gate requires the flags
off).

## 2.0.0 (22) — EN

```
STAGING build 22. Please test:
1. Beta exercises: Squat, Crunch and Jumping jack now count with the camera (BETA badge). Place the phone as shown and do 2 sets of each. Counts are not final.
2. Count wrong? On the result screen, tap "Count wrong?" and enter how many reps you really did, plus the camera angle if you know it.
3. Beta videos (new, opt-in): on a result screen, "Help improve rep counting" › Learn more explains it. If you allow it, the app records your WHOLE workout in good quality (1080p, no sound). Nothing is sent unless you tap "Send video" and enter your own count. Videos upload in the background on Wi-Fi while the phone is charging (Settings › Beta videos can change that); you can lock the phone. Settings › Beta videos lists each workout (waiting / sending with % / sent / failed) with retry, cancel and delete, and you get a notification when an upload finishes or fails. Only the RepCoach development team watches them, and they are deleted after 30 days. Settings › Beta videos also turns recording off. The video may show your face and your room: choose a spot you are fine with. The app needs 2 GB free to record.
4. If the result says recording slowed rep counting, tell us your phone model (the app switches to 720p next time). If it says the beta video storage is nearly full, tell us too.
Also check: onboarding to first push-up in under 60 s, Coach review (3 sentences), daily pick on Home.
```

## 2.0.0 (22) — VI

```
Bản STAGING build 22. Nhờ bạn thử:
1. Bài beta: Squat, Gập bụng (crunch) và Jumping jack đã đếm bằng camera (nhãn BETA). Đặt máy như hướng dẫn và tập 2 set mỗi bài. Số đếm chưa phải bản cuối.
2. Đếm sai? Ở màn kết quả, bấm "Đếm sai?" và nhập số rep bạn thực sự tập, kèm góc đặt máy nếu biết.
3. Video beta (mới, cần bạn đồng ý): ở màn kết quả, "Giúp cải thiện đếm rep" › Tìm hiểu thêm sẽ giải thích. Nếu bạn cho phép, app quay NGUYÊN BUỔI tập ở chất lượng tốt (1080p, không có tiếng). Không có gì được gửi trừ khi bạn bấm "Gửi video" và nhập số bạn tự đếm. Video tải lên chạy nền khi có Wi-Fi và điện thoại đang sạc (đổi được ở Cài đặt › Video beta); bạn có thể khoá màn hình. Cài đặt › Video beta liệt kê từng buổi (đang chờ / đang gửi kèm % / đã gửi / lỗi) với nút thử lại, huỷ và xoá, và app báo thông báo khi gửi xong hoặc lỗi. Chỉ đội phát triển RepCoach được xem, video tự xoá sau 30 ngày. Cài đặt › Video beta cũng để tắt quay. Video có thể lọt khuôn mặt và căn phòng: hãy chọn chỗ tập bạn thấy thoải mái. Máy cần còn trống 2 GB để quay.
4. Nếu màn kết quả báo việc quay làm chậm đếm rep, hãy cho đội biết đời máy (lần sau app tự quay 720p). Nếu app báo kho video beta gần đầy, cũng báo cho đội.
Kiểm tra thêm: từ onboarding tới rep hít đất đầu tiên dưới 60 giây, Coach review (3 câu), gợi ý hằng ngày ở Trang chủ.
```

## Beta App Description (TestFlight › Test Information, EN, ≤ 4000 characters)

App Store Connect › TestFlight › Test Information › **Beta App Description**.
Needed once external testers are added (Beta App Review reads it).

```
RepCoach AI counts your reps with the phone camera and coaches you through your workouts. Put the phone on the floor or a shelf, start a set, and the app counts push-ups, pull-ups, curls and more on the device, with voice counts and cues. Plans, history, reminders and workout feedback work without an account; an optional account backs up your workouts and adds friends, the weekly leaderboard and AI Coach (an AI system, not a human).

This beta build also lets you try:
- Beta exercises (Squat, Crunch, Jumping jack) marked BETA. Counts are not final.
- "Count wrong?" on the result screen: tell us how many reps you really did.
- Beta videos (opt-in): if you agree on a separate consent screen, the app records your whole workout (1080p, no sound) so we can see where counting goes wrong. A video is sent only when you tap "Send video" for that workout and enter your own count. Uploads run in the background on Wi-Fi while the phone is charging by default. Settings › Beta videos shows each upload (waiting, sending, sent, failed) and lets you retry, cancel or delete it, or switch recording off. The video may show your face, body and room. Videos are stored privately on Cloudflare R2, watched only by the RepCoach development team, used only to improve rep counting, never used to train third-party models, and deleted after 30 days or when you delete them or your account.

Beta videos and "Count wrong?" exist only in TestFlight / Google Play internal testing builds. The App Store and Google Play versions do not have them.

Privacy policy (section 20 covers the testing program): https://repcoach-ai.duckdns.org/privacy-policy.html
```

## Feedback email and review notes for TestFlight Beta App Review

**Feedback email** (Test Information): `ronganminh221@gmail.com`.

**Review notes** (Test Information › Beta App Review Information › Notes; the
owner fills **Sign-in required** with a demo account from
`tool/seed_demo_accounts.py`, see `docs/qa/DEMO_ACCOUNTS.md`; never paste the
password into this repo):

```
Sign-in: use the demo account in the Sign-in Information fields (provided by the developer). Rep counting works without signing in; the account is needed for AI Coach and to send beta videos.

Beta-only features in this build (not in the App Store version, which has them switched off at build time):
1. Beta exercises: Squat, Crunch, Jumping jack (BETA badge) in the exercise list.
2. "Count wrong?" on the result screen after a camera workout: sends exercise, app count, user count, optional camera angle, app version, platform.
3. Beta videos, opt-in: finish any camera workout, then on the result screen tap "Help improve rep counting" › Learn more. A separate consent screen (two equal buttons, Allow / Not now) explains what is recorded (whole workout video, no sound, may show face and room), why (improve rep counting), where (private Cloudflare R2 bucket, development team only) and for how long (30 days). Nothing is recorded before consent and nothing is uploaded until the tester taps "Send video" for a workout. Settings › Beta videos lists uploads with retry / cancel / delete and turns the feature off; deleting the account deletes the videos.
The camera is used only for rep counting unless the tester opts in above. No microphone. No ads, analytics or tracking.
Privacy policy, section 20: https://repcoach-ai.duckdns.org/privacy-policy.html
```

QA checklist for this block: Guideline 5.1.1 (consent before collection,
purpose, retention, deletion in app and with the account), 5.1.2 (no third-party
training, no sale or sharing), TestFlight Beta App Review (the description says
what to test and what is beta-only; the demo account comes from the owner).

## Google Play internal testing release notes (≤ 500 characters each)

Play Console › Testing › Internal testing › release › **Release notes**.

```
<en-US>
Beta build. Try Squat, Crunch and Jumping jack (BETA) and tap "Count wrong?" if a count is off. Opt-in beta videos: if you agree, the app records your whole workout (1080p, no sound; your face may be visible) and sends it only when you tap Send. Uploads run in the background on Wi-Fi + charging, with progress in Settings › Beta videos. Dev team only, deleted after 30 days. Not in the Google Play version.
</en-US>
<vi-VN>
Bản beta. Thử Squat, Gập bụng và Jumping jack (BETA), bấm "Đếm sai?" nếu đếm lệch. Video beta tự nguyện: nếu bạn đồng ý, app quay nguyên buổi (1080p, không tiếng; có thể thấy mặt) và chỉ gửi khi bạn bấm Gửi. Tải lên chạy nền khi có Wi-Fi + đang sạc, xem tiến độ ở Cài đặt › Video beta. Chỉ đội phát triển xem, tự xoá sau 30 ngày. Bản trên Google Play không có tính năng này.
</vi-VN>
```

## Owner real-device checklist additions (build 22)

- [ ] Settings › Beta videos: after recording a real workout, the size shows the real file size (not "0 MB"). The E2E run shows "0 MB" only because its upload server and video file are fakes (QA P2, #157).
