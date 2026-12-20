import 'package:flutter/material.dart';

import '../../core/i18n/l10n.dart';
import '../../theme/app_colors.dart';
import '../workout/data/workout_record.dart';
import 'beta_clip.dart';
import 'beta_feedback.dart';

/// Consent for beta clips (L-D72), shown once from the result screen or from
/// Settings. Two buttons of the same size and style: saying no is as easy as
/// saying yes, and changes nothing in training. Pops the saved answer.
class BetaClipConsentPage extends StatelessWidget {
  const BetaClipConsentPage(
      {super.key, this.consent = const BetaClipConsent()});

  final BetaClipConsent consent;

  Future<void> _answer(BuildContext context, BetaClipConsentState s) async {
    await consent.write(s);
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

/// Result screen, beta clip builds only: send the recorded clip, or invite
/// the tester to opt in, or say why no clip was kept.
class BetaClipResultCard extends StatefulWidget {
  const BetaClipResultCard({
    super.key,
    required this.record,
    this.clip,
    this.skipped,
    this.consent = const BetaClipConsent(),
    this.send = sendBetaClip,
  });

  final WorkoutRecord record;
  final BetaClipFile? clip;
  final BetaClipSkip? skipped;
  final BetaClipConsent consent;
  final Future<BetaClipSendResult> Function(BetaClipFile clip,
      {required int appReps,
      required int userReps,
      String? cameraAngle,
      bool allowMobileData}) send;

  @override
  State<BetaClipResultCard> createState() => _BetaClipResultCardState();
}

class _BetaClipResultCardState extends State<BetaClipResultCard> {
  late final Future<BetaClipConsentState> _consent = widget.consent.read();
  bool _sent = false;
  bool _hideOffer = false;

  @override
  void dispose() {
    // (3) Not sent: the local file goes when the tester leaves the screen.
    if (!_sent) widget.clip?.delete();
    super.dispose();
  }

  Future<String?> _submit(BetaFeedbackEntry e) async {
    final l = context.l10n;
    var r = await widget.send(widget.clip!,
        appReps: e.appReps, userReps: e.userReps, cameraAngle: e.cameraAngle,
        allowMobileData: false);
    if (r == BetaClipSendResult.needsWifi && mounted) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          content: Text(l.betaClipNeedsWifi),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(l.betaClipCancel)),
            TextButton(
                key: const Key('beta-clip-mobile'),
                onPressed: () => Navigator.pop(c, true),
                child: Text(l.betaClipSendMobile)),
          ],
        ),
      );
      if (go != true) throw const BetaFeedbackKeepOpen();
      r = await widget.send(widget.clip!,
          appReps: e.appReps,
          userReps: e.userReps,
          cameraAngle: e.cameraAngle,
          allowMobileData: true);
    }
    switch (r) {
      case BetaClipSendResult.sent:
        if (mounted) setState(() => _sent = true);
        return l.betaClipSent;
      case BetaClipSendResult.tooLarge:
        return l.betaClipTooLarge;
      case BetaClipSendResult.dailyLimit:
        return l.betaClipDailyLimit;
      case BetaClipSendResult.notSignedIn:
        return l.betaClipNotSignedIn;
      case BetaClipSendResult.needsWifi:
      case BetaClipSendResult.failed:
        throw BetaFeedbackKeepOpen(l.betaClipFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final clip = widget.clip;
    if (clip != null) {
      if (_sent) return const SizedBox.shrink();
      return _card(
        key: const Key('beta-clip-send-card'),
        title: l.betaClipSendTitle,
        body: l.betaClipSendBody(clip.duration.inSeconds),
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
      );
    }
    if (widget.skipped == BetaClipSkip.fpsDrop) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(l.betaClipFpsDrop,
            key: const Key('beta-clip-fps-drop'),
            style: const TextStyle(fontSize: 12, color: AppColors.text3)),
      );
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

/// Settings › Beta clips: the consent switch and "Delete my sent clips".
class BetaClipSettingsSection extends StatefulWidget {
  const BetaClipSettingsSection({
    super.key,
    this.consent = const BetaClipConsent(),
    this.deleteAll = deleteMyBetaClips,
  });

  final BetaClipConsent consent;
  final Future<bool> Function() deleteAll;

  @override
  State<BetaClipSettingsSection> createState() =>
      _BetaClipSettingsSectionState();
}

class _BetaClipSettingsSectionState extends State<BetaClipSettingsSection> {
  BetaClipConsentState? _state;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    widget.consent.read().then((s) {
      if (mounted) setState(() => _state = s);
    });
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

  Future<void> _delete() async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _deleting = true);
    final ok = await widget.deleteAll();
    if (!mounted) return;
    setState(() => _deleting = false);
    messenger?.showSnackBar(SnackBar(
        content: Text(ok ? l.betaClipDeleted : l.betaClipDeleteFailed)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('beta-clip-switch'),
          title: Text(l.betaClipSettingsRecord),
          value: _state == BetaClipConsentState.accepted,
          onChanged: _state == null ? null : _toggle,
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
