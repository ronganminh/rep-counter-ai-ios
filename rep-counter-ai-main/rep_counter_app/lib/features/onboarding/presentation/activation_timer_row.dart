import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/i18n/l10n.dart';
import '../../../widgets/product_ui.dart';
import '../application/activation_timer.dart';

/// Settings › About, diag only (ON-01 A): the first-install timings saved on
/// this device. Store builds never build this row.
class ActivationTimerRow extends StatelessWidget {
  const ActivationTimerRow({super.key});

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<(ActivationMark, int)>>(
        future: ActivationTimer.read(),
        builder: (context, snap) {
          final record = snap.data ?? const [];
          return SettingsRow(
            key: const Key('settings-activation-timer'),
            icon: LucideIcons.timer,
            title: context.l10n.activationTimerTitle,
            subtitle: record.length <= 1
                ? context.l10n.activationTimerEmpty
                : ActivationTimer.format(record),
          );
        },
      );
}
