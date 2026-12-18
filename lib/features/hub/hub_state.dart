import 'package:flutter/material.dart';

import 'hub_ui.dart';

/// One visual language for the "nothing here yet", "still working" and "this
/// failed" moments inside the hub.
///
/// Panels used to say these things as a lonely centred sentence, which made a
/// loading state look identical to an empty one and hid the next action. This
/// widget always pairs an icon (or spinner) with a title, an optional
/// explanation and an optional action, so a panel can be scanned at a glance.
class HubStateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Show a spinner instead of [icon] and treat the copy as work in progress.
  final bool loading;

  /// Tint the icon red and the title with the error colour.
  final bool error;

  /// Tighter spacing for a side panel or a card.
  final bool compact;

  const HubStateView({
    super.key,
    required this.icon,
    required this.title,
    this.message = '',
    this.actionLabel,
    this.onAction,
    this.loading = false,
    this.error = false,
    this.compact = false,
  });

  /// The common loading shape: "Reading the workspace…".
  const HubStateView.loading({
    super.key,
    required this.title,
    this.message = '',
    this.compact = false,
  }) : icon = Icons.hourglass_empty,
       actionLabel = null,
       onAction = null,
       loading = true,
       error = false;

  @override
  Widget build(BuildContext context) {
    final tint = error ? HubColors.red : HubColors.textDim;
    final titleColor = error ? HubColors.red : HubColors.textBody;
    final iconSize = compact ? 20.0 : 28.0;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(compact ? 14 : 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: compact ? 280 : 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading)
                SizedBox(
                  width: iconSize,
                  height: iconSize,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: HubColors.accent,
                  ),
                )
              else
                Icon(icon, size: iconSize, color: tint),
              SizedBox(height: compact ? 8 : 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: hubText(
                  compact ? 12.5 : 14,
                  color: titleColor,
                  weight: FontWeight.w500,
                ),
              ),
              if (message.trim().isNotEmpty) ...[
                SizedBox(height: compact ? 4 : 6),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: hubText(
                    compact ? 11.5 : 12.5,
                    color: HubColors.textDim,
                    height: 1.5,
                  ),
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                SizedBox(height: compact ? 10 : 14),
                HubGhostButton(label: actionLabel!, onTap: onAction),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
