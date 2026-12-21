import 'package:flutter/material.dart';

import '../../core/services/locale.dart';
import '../../core/state/app_state.dart';
import 'hub_ui.dart';

/// Live output-token throughput readout shown in the title bar.
class TokenSpeedBadge extends StatelessWidget {
  final AppState state;

  /// When true the badge drops its own card chrome so a surrounding toolbar
  /// provides the pill background.
  final bool embedded;

  const TokenSpeedBadge({
    super.key,
    required this.state,
    this.embedded = false,
  });

  static String formatSpeed(double speed) {
    if (!speed.isFinite || speed <= 0) return '0.0';
    if (speed >= 100) return speed.round().toString();
    if (speed >= 10) return speed.toStringAsFixed(0);
    return speed.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    final speed = state.tokensPerSecond;
    final label = formatSpeed(speed);
    final active = state.streaming;
    return Semantics(
      label: l10n.tokenSpeedSemantics(label),
      child: Tooltip(
        message: active
            ? l10n.tokenSpeedLiveTooltip(label)
            : l10n.tokenSpeedLastTooltip(label),
        child: Container(
          key: const ValueKey('token-speed-badge'),
          height: 30,
          padding: EdgeInsets.symmetric(horizontal: embedded ? 4 : 8),
          decoration: embedded
              ? null
              : BoxDecoration(
                  color: HubColors.card,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: HubColors.border),
                ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.tokenSpeedReading(label),
                style: hubText(
                  15.5,
                  color: active ? HubColors.accent : HubColors.textBody,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
