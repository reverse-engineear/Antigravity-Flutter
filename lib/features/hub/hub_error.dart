import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/services/diagnostics.dart';
import 'hub_ui.dart';

/// Copy the scrubbed diagnostics block and confirm it with a snack bar.
Future<void> copyDiagnostics(
  BuildContext context,
  ActionableError error, {
  String? contextLabel,
}) async {
  await Clipboard.setData(
    ClipboardData(
      text: error.clipboardText(appVersion: kAppVersion, context: contextLabel),
    ),
  );
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Diagnostics copied to the clipboard.')),
  );
}

/// Open the app data folder (crash reports, settings, journals) in the file
/// manager. A failure is reported instead of swallowed.
Future<void> openLogsFolder(BuildContext context, String path) async {
  final problem = await openInFileManager(path);
  if (!context.mounted) return;
  if (problem.isEmpty) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
}

/// Inline error card: cause, next step, copyable details and an "Open logs"
/// action. Used in the transcript and the browser panel, so an error never
/// appears as a bare red string.
class HubErrorCard extends StatefulWidget {
  final ActionableError error;
  final String logsPath;
  final String? contextLabel;
  final VoidCallback? onRetry;
  final bool compact;

  const HubErrorCard({
    super.key,
    required this.error,
    this.logsPath = '',
    this.contextLabel,
    this.onRetry,
    this.compact = false,
  });

  @override
  State<HubErrorCard> createState() => _HubErrorCardState();
}

class _HubErrorCardState extends State<HubErrorCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final error = widget.error;
    final padding = widget.compact
        ? const EdgeInsets.fromLTRB(10, 8, 10, 8)
        : const EdgeInsets.fromLTRB(14, 12, 14, 12);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: HubColors.red.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: HubColors.red.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 15, color: HubColors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  error.cause,
                  style: hubText(
                    widget.compact ? 12 : 13,
                    color: HubColors.text,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            'Next: ${error.nextStep}',
            style: hubText(
              widget.compact ? 11 : 12,
              color: HubColors.textDim,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Action(
                label: _open ? 'Hide details' : 'Details',
                onTap: () => setState(() => _open = !_open),
              ),
              _Action(
                label: 'Copy diagnostics',
                icon: Icons.content_copy,
                onTap: () => copyDiagnostics(
                  context,
                  error,
                  contextLabel: widget.contextLabel,
                ),
              ),
              _Action(
                label: 'Open logs',
                icon: Icons.folder_open,
                onTap: () => openLogsFolder(context, widget.logsPath),
              ),
              if (widget.onRetry != null)
                _Action(
                  label: 'Retry',
                  icon: Icons.refresh,
                  onTap: widget.onRetry!,
                ),
            ],
          ),
          if (_open) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 220),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: HubColors.input,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: HubColors.border),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  error.detail,
                  style: TextStyle(
                    fontFamily: 'Liberation Mono',
                    fontSize: 11,
                    height: 1.45,
                    color: HubColors.textBody,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  const _Action({required this.label, this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: HubColors.textBody,
        backgroundColor: HubColors.cardHi,
        minimumSize: const Size(0, 24),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: hubText(11),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: HubColors.textDim),
            const SizedBox(width: 4),
          ],
          Text(label),
        ],
      ),
    );
  }
}

/// Dialog wrapper for errors raised from settings or shell actions, which have
/// no inline card to land in.
Future<void> showErrorDialog(
  BuildContext context,
  ActionableError error, {
  String logsPath = '',
  String? contextLabel,
  String title = 'Something went wrong',
  VoidCallback? onRetry,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => HubDialog(
      title: title,
      width: 480,
      children: [
        HubErrorCard(
          error: error,
          logsPath: logsPath,
          contextLabel: contextLabel,
          onRetry: onRetry,
        ),
      ],
      actions: [
        HubPrimaryButton(
          label: 'Close',
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
}
