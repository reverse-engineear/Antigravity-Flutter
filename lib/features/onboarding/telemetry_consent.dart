import 'package:flutter/material.dart';

import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../help/privacy_dialog.dart';

/// First-run telemetry choice, shown after onboarding when no answer is stored.
/// This build sends no telemetry; the screen makes that explicit instead of
/// implying data is collected.
class TelemetryConsentScreen extends StatelessWidget {
  final AppState state;
  const TelemetryConsentScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => _body(context),
    );
  }

  Widget _body(BuildContext context) {
    return Scaffold(
      backgroundColor: AgColors.canvas,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: AgColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AgColors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.privacy_tip_outlined,
                  size: 28,
                  color: AgColors.accent,
                ),
                const SizedBox(height: 14),
                Text(
                  'Diagnostics and privacy',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AgColors.text,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'This build sends no telemetry, analytics or crash uploads. '
                  'Nothing leaves your machine unless you configure a model '
                  'provider, open a page, or explicitly share a support bundle.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AgColors.textDim,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'You can still record a standing preference for future '
                  'opt-in diagnostics. You can change or review it at any time '
                  'in Settings, and read the full policy below.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: AgColors.textFaint,
                  ),
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => showPrivacyPolicyDialog(context),
                      child: const Text('Privacy policy'),
                    ),
                    TextButton(
                      onPressed: () => state.setTelemetryConsent(false),
                      child: const Text('No thanks'),
                    ),
                    FilledButton(
                      onPressed: () => state.setTelemetryConsent(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AgColors.accent,
                      ),
                      child: const Text('Allow diagnostics'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
