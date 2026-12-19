import 'package:flutter/material.dart';

import '../../core/services/locale.dart';
import '../../core/state/app_state.dart';
import 'hub_ui.dart';

/// Live output-token throughput readout and sparkline shown in the title bar.
class TokenSpeedBadge extends StatelessWidget {
  final AppState state;

  const TokenSpeedBadge({super.key, required this.state});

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
    final color = active ? HubColors.accent : HubColors.textDim;
    return Semantics(
      label: l10n.tokenSpeedSemantics(label),
      child: Tooltip(
        message: active
            ? l10n.tokenSpeedLiveTooltip(label)
            : l10n.tokenSpeedLastTooltip(label),
        child: Container(
          key: const ValueKey('token-speed-badge'),
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: HubColors.card,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: HubColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 44,
                height: 14,
                child: CustomPaint(
                  painter: _TokenSparklinePainter(
                    values: state.tokenSpeedHistory,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                l10n.tokenSpeedReading(label),
                style: hubText(
                  10.5,
                  color: active ? HubColors.accent : HubColors.textDim,
                  weight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TokenSparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  const _TokenSparklinePainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = Paint()
      ..color = color.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    final midY = size.height - 1.5;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), baseline);
    if (values.isEmpty) return;

    final maxValue = values.fold<double>(0, (m, v) => v > m ? v : m);
    final safeMax = maxValue <= 0 ? 1.0 : maxValue;
    double xFor(int i) =>
        values.length == 1 ? size.width : size.width * i / (values.length - 1);
    double yFor(double v) {
      final clamped = (v / safeMax).clamp(0.0, 1.0);
      return size.height - 1.5 - clamped * (size.height - 3);
    }

    final line = Path();
    for (var i = 0; i < values.length; i++) {
      final x = xFor(i);
      final y = yFor(values[i]);
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.14));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final lastX = xFor(values.length - 1);
    final lastY = yFor(values.last);
    canvas.drawCircle(Offset(lastX, lastY), 1.8, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _TokenSparklinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.values != values;
}
