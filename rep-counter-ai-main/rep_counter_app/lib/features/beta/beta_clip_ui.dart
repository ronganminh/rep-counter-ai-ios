import 'package:flutter/material.dart';

import '../../core/i18n/l10n.dart';
import '../../theme/app_colors.dart';
import '../workout/data/workout_record.dart';
import 'beta_clip.dart';
import 'beta_feedback.dart';
import 'beta_upload.dart';

/// Consent for beta session videos (L-D72), shown from the result screen or
/// from Settings, never before the first rep. Two buttons of the same size
/// and style: saying no is as easy as saying yes, and changes nothing in
/// training. Pops the saved answer.
class BetaClipConsentPage extends StatelessWidget {
  const BetaClipConsentPage(
      {super.key,
      this.consent = const BetaClipConsent(),
      this.onAccepted = requestBetaUploadNotifications});

  final BetaClipConsent consent;

  /// Asks for notification permission (tests pass a no-op).
  final Future<void> Function() onAccepted;

  Future<void> _answer(BuildContext context, BetaClipConsentState s) async {
    await consent.write(s);
    // Upload progress and the sent / not sent notice are notifications.
    if (s == BetaClipConsentState.accepted) await onAccepted();
    if (context.mounted) Navigator.of(context).pop(s);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget para(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(text, style: const TextStyle(fontSize: 16, height: 1.45)),
        );
    final buttonStyle = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      foregroundColor: AppColors.text,
      side: const BorderSide(color: AppColors.borderStrong),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.betaClipSettingsTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Text(l.betaClipConsentTitle,
                style:
                    const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            para(l.betaClipConsentRecord),
            para(l.betaClipConsentFace),
            para(l.betaClipConsentUse),
            para(l.betaClipConsentDelete),
            para(l.betaClipConsentNo),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('beta-clip-accept'),
              style: buttonStyle,
              onPressed: () => _answer(context, BetaClipConsentState.accepted),
              child: Text(l.betaClipConsentAccept),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const Key('beta-clip-decline'),
              style: buttonStyle,
              onPressed: () => _answer(context, BetaClipConsentState.declined),
              child: Text(l.betaClipConsentDecline),
            ),
          ],
        ),
      ),
    );
  }
}

typedef BetaEnqueue = Future<BetaQueueResult> Function(BetaClipFile clip,
    {required WorkoutRecord record,
    required int userReps,
    String? cameraAngle});

Future<BetaQueueResult> _appEnqueue(BetaClipFile clip,
        {required WorkoutRecord record,
        required int userReps,
        String? cameraAngle}) =>
    BetaUploader.instance?.enqueue(clip,
        record: record, userReps: userReps, cameraAngle: cameraAngle) ??
    Future.value(BetaQueueResult.notSignedIn);

/// Result screen, beta video builds only: queue the recorded workout, invite
/// the tester to opt in, or say why nothing was recorded.
class BetaClipResultCard extends StatefulWidget {
  const BetaClipResultCard({
    super.key,
    required this.record,
    this.clip,
    this.skipped,
    this.consent = const BetaClipConsent(),
    this.enqueue = _appEnqueue,
    this.store = const BetaUploadStore(),
  });

  final WorkoutRecord record;
  final BetaClipFile? clip;
  final BetaClipSkip? skipped;
  final BetaClipConsent consent;
  final BetaEnqueue enqueue;
  final BetaUploadStore store;

  @override
  State<BetaClipResultCard> createState() => _BetaClipResultCardState();
}

class _BetaClipResultCardState extends State<BetaClipResultCard> {
  late final Future<BetaClipConsentState> _consent = widget.consent.read();
  late final Future<bool> _nearlyFull = widget.store.nearlyFull();
  late final Future<bool> _wifiCharging = widget.store.wifiAndCharging();
  bool _queued = false;
  bool _hideOffer = false;

  @override
  void dispose() {
    // Not queued: the video goes when the tester leaves the screen.
    if (!_queued) widget.clip?.delete();
    super.dispose();
  }

  Future<String?> _submit(BetaFeedbackEntry e) async {
    final l = context.l10n;
    final r = await widget.enqueue(widget.clip!,
        record: widget.record,
        userReps: e.userReps,
        cameraAngle: e.cameraAngle);
    switch (r) {
      case BetaQueueResult.queued:
        if (mounted) setState(() => _queued = true);
        return (await _wifiCharging) ? l.betaClipQueuedWifi : l.betaClipQueued;
      case BetaQueueResult.notSignedIn:
        return l.betaClipNotSignedIn;
      case BetaQueueResult.failed:
        throw BetaFeedbackKeepOpen(l.betaClipFailed);
    }
  }

  Widget _note(Key key, String text) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(text,
            key: key,
            style: const TextStyle(fontSize: 12, color: AppColors.text3)),
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final clip = widget.clip;
    if (clip != null) {
      if (_queued) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _card(
            key: const Key('beta-clip-send-card'),
            title: l.betaClipSendTitle,
            body: l.betaClipSendBody(
                (clip.duration.inSeconds / 60).ceil().clamp(1, 999)),
            button: FilledButton.tonal(
              key: const Key('beta-clip-send'),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => BetaFeedbackSheet(
                    record: widget.record,
                    submit: _submit,
                    sendLabel: l.betaClipSendButton),
              ),
              child: Text(l.betaClipSendButton),
            ),
          ),
          if (clip.fpsDrop)
            _note(const Key('beta-clip-fps-drop'), l.betaClipFpsDropNote),
          if (clip.stoppedLowDisk)
            _note(const Key('beta-clip-low-disk-stop'), l.betaClipLowDiskStop),
          FutureBuilder<bool>(
            future: _nearlyFull,
            builder: (_, s) => s.data == true
                ? _note(
                    const Key('beta-clip-nearly-full'), l.betaClipNearlyFull)
                : const SizedBox.shrink(),
          ),
        ],
      );
    }
    if (widget.skipped == BetaClipSkip.lowDisk) {
      return _note(const Key('beta-clip-low-disk'), l.betaClipLowDisk);
    }
    if (_hideOffer) return const SizedBox.shrink();
    return FutureBuilder<BetaClipConsentState>(
      future: _consent,
      builder: (context, snap) {
        if (snap.data != BetaClipConsentState.unset) {
          return const SizedBox.shrink();
        }
        return _card(
          key: const Key('beta-clip-offer'),
          title: l.betaClipOfferTitle,
          body: l.betaClipOfferBody,
          button: OutlinedButton(
            key: const Key('beta-clip-learn'),
            onPressed: () async {
              await Navigator.of(context).push<BetaClipConsentState>(
                  MaterialPageRoute(
                      builder: (_) =>
                          BetaClipConsentPage(consent: widget.consent)));
              if (mounted) setState(() => _hideOffer = true);
            },
            child: Text(l.betaClipOfferButton),
          ),
        );
      },
    );
  }

  Widget _card(
          {required Key key,
          required String title,
          required String body,
          required Widget button}) =>
      Container(
        key: key,
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(body, style: const TextStyle(color: AppColors.text2)),
            const SizedBox(height: 12),
            button,
          ],
        ),
      );
}

/// Settings › Beta videos: consent, Wi-Fi + charging, queue status, delete.
class BetaClipSettingsSection extends StatefulWidget {
  const BetaClipSettingsSection({
    super.key,
    this.consent = const BetaClipConsent(),
    this.store = const BetaUploadStore(),
    this.uploader,
  });

  final BetaClipConsent consent;
  final BetaUploadStore store;

  /// Defaults to [BetaUploader.instance].
  final BetaUploader? uploader;

  @override
  State<BetaClipSettingsSection> createState() =>
      _BetaClipSettingsSectionState();
}

class _BetaClipSettingsSectionState extends State<BetaClipSettingsSection> {
  BetaClipConsentState? _state;
  bool? _wifiCharging;
  bool _deleting = false;
  late final BetaUploader? _uploader = widget.uploader ?? BetaUploader.instance;

  @override
  void initState() {
    super.initState();
    widget.consent.read().then((s) {
      if (mounted) setState(() => _state = s);
    });
    widget.store.wifiAndCharging().then((v) {
      if (mounted) setState(() => _wifiCharging = v);
    });
    _uploader?.refreshStatus();
    _uploader?.kick();
  }

  Future<void> _toggle(bool on) async {
    if (on && _state == BetaClipConsentState.unset) {
      final s = await Navigator.of(context).push<BetaClipConsentState>(
          MaterialPageRoute(
              builder: (_) => BetaClipConsentPage(consent: widget.consent)));
      if (mounted && s != null) setState(() => _state = s);
      return;
    }
    final s =
        on ? BetaClipConsentState.accepted : BetaClipConsentState.declined;
    await widget.consent.write(s);
    if (mounted) setState(() => _state = s);
  }

  Future<void> _setWifiCharging(bool v) async {
    await widget.store.setWifiAndCharging(v);
    if (mounted) setState(() => _wifiCharging = v);
    _uploader?.kick();
  }

  Future<void> _delete() async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _deleting = true);
    final ok = await (_uploader?.deleteAll() ?? Future.value(false));
    if (!mounted) return;
    setState(() => _deleting = false);
    messenger?.showSnackBar(SnackBar(
        content: Text(ok ? l.betaClipDeleted : l.betaClipDeleteFailed)));
  }

  String? _statusText(BetaUploadStatus s) {
    final l = context.l10n;
    if (s.full) return l.betaClipFull;
    if (s.nearlyFull) return l.betaClipNearlyFull;
    if (s.pending == 0) return null;
    if (s.uploading) return l.betaClipSettingsUploading(s.pending);
    if (s.lastError == 'daily_limit') return l.betaClipDailyLimit;
    return l.betaClipSettingsPending(s.pending);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final status = _uploader?.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('beta-clip-switch'),
          title: Text(l.betaClipSettingsRecord),
          value: _state == BetaClipConsentState.accepted,
          onChanged: _state == null ? null : _toggle,
        ),
        SwitchListTile(
          key: const Key('beta-clip-wifi-charging'),
          title: Text(l.betaClipSettingsWifiCharging),
          value: _wifiCharging ?? true,
          onChanged: _wifiCharging == null ? null : _setWifiCharging,
        ),
        if (status != null)
          ValueListenableBuilder<BetaUploadStatus>(
            valueListenable: status,
            builder: (_, s, __) {
              final t = _statusText(s);
              return t == null
                  ? const SizedBox.shrink()
                  : ListTile(
                      key: const Key('beta-clip-status'),
                      dense: true,
                      title: Text(t,
                          style: const TextStyle(color: AppColors.text2)),
                    );
            },
          ),
        if (_uploader != null)
          ListTile(
            key: const Key('beta-videos-open'),
            title: Text(l.betaVideosOpen),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => BetaVideosPage(uploader: _uploader))),
          ),
        ListTile(
          key: const Key('beta-clip-delete'),
          title: Text(l.betaClipSettingsDelete),
          trailing: _deleting
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.delete_outline),
          onTap: _deleting ? null : _delete,
        ),
      ],
    );
  }
}

/// Settings › Beta videos › list: each queued or sent workout with its state,
/// progress and actions (try again, cancel, delete).
class BetaVideosPage extends StatefulWidget {
  const BetaVideosPage({super.key, required this.uploader});
  final BetaUploader uploader;

  @override
  State<BetaVideosPage> createState() => _BetaVideosPageState();
}

class _BetaVideosPageState extends State<BetaVideosPage> {
  bool? _wifiCharging;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    widget.uploader.store.wifiAndCharging().then((v) {
      if (mounted) setState(() => _wifiCharging = v);
    });
    widget.uploader.refreshStatus();
    widget.uploader.kick();
  }

  Future<void> _run(String id, Future<Object?> Function() f) async {
    setState(() => _busy.add(id));
    final r = await f();
    if (!mounted) return;
    setState(() => _busy.remove(id));
    if (r == false) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.l10n.betaClipDeleteFailed)));
    }
  }

  String _state(BetaUploadJob j, BetaUploadStatus s) {
    final l = context.l10n;
    switch (j.state) {
      case BetaJobState.sent:
        return l.betaVideosSent;
      case BetaJobState.uploading:
        // Every part is on the server; `complete` runs when the app runs.
        if (j.parts > 0 && j.done.length >= j.parts) return l.betaVideosFinish;
        return l.betaVideosUploading(
            ((s.progress[j.sessionId] ?? 0) * 100).floor());
      case BetaJobState.error:
        return switch (j.lastError) {
          'daily_limit' => l.betaClipDailyLimit,
          'storage_full' => l.betaClipFull,
          _ => l.betaVideosError,
        };
      case BetaJobState.waiting:
        return (_wifiCharging ?? true)
            ? l.betaVideosWaiting
            : l.betaVideosWaitingAny;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final u = widget.uploader;
    return Scaffold(
      appBar: AppBar(title: Text(l.betaClipSettingsTitle)),
      body: ValueListenableBuilder<BetaUploadStatus>(
        valueListenable: u.status,
        builder: (context, s, _) {
          final jobs = s.jobs.reversed.toList();
          if (jobs.isEmpty) {
            return Center(
                child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(l.betaVideosEmpty,
                        key: const Key('beta-videos-empty'),
                        textAlign: TextAlign.center)));
          }
          return ListView(
            children: [
              ListTile(
                key: const Key('beta-videos-note'),
                dense: true,
                title: Text(l.betaVideosBackgroundNote,
                    style: const TextStyle(color: AppColors.text2)),
              ),
              if (s.nearlyFull || s.full)
                ListTile(
                    title: Text(s.full ? l.betaClipFull : l.betaClipNearlyFull,
                        style: const TextStyle(color: AppColors.text2))),
              for (final j in jobs) _row(j, s),
            ],
          );
        },
      ),
    );
  }

  Widget _row(BetaUploadJob j, BetaUploadStatus s) {
    final l = context.l10n;
    final id = j.sessionId;
    final busy = _busy.contains(id);
    final loc = MaterialLocalizations.of(context);
    final when =
        '${loc.formatMediumDate(j.createdAt)} ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(j.createdAt))}';
    final mb = (j.bytes / (1024 * 1024)).toStringAsFixed(0);
    return Column(
      key: Key('beta-video-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          title: Text('$when · $mb MB'),
          subtitle: Text(_state(j, s), key: Key('beta-video-state-$id')),
        ),
        if (j.state == BetaJobState.uploading)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(value: s.progress[id] ?? 0),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            children: [
              if (j.state == BetaJobState.error)
                TextButton(
                  key: Key('beta-video-retry-$id'),
                  onPressed: busy
                      ? null
                      : () => _run(id,
                          () => widget.uploader.retry(id).then((_) => true)),
                  child: Text(l.betaVideosRetry),
                ),
              if (j.state != BetaJobState.sent)
                TextButton(
                  key: Key('beta-video-cancel-$id'),
                  onPressed: busy
                      ? null
                      : () => _run(id, () => widget.uploader.cancel(id)),
                  child: Text(l.betaVideosCancel),
                )
              else
                TextButton(
                  key: Key('beta-video-delete-$id'),
                  onPressed: busy
                      ? null
                      : () => _run(id, () => widget.uploader.delete(id)),
                  child: Text(l.betaVideosDelete),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}
