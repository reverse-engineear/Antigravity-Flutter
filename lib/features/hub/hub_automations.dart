import 'package:flutter/material.dart';

import '../../core/state/app_state.dart';
import 'hub_ui.dart';

class HubAutomations extends StatelessWidget {
  final AppState state;

  const HubAutomations({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final items = state.hub.schedules.items;
    return Stack(
      children: [
        Positioned(
          left: 5,
          top: 42,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF141416),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF232326)),
            ),
            child: Text('Automations',
                style: hubText(12.5, color: HubColors.textBody)),
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 34),
                Row(
                  children: [
                    Text('Automations',
                        style: hubText(20, weight: FontWeight.w500)),
                    const Spacer(),
                    _pill(
                      'Create with Prompt',
                      Icons.auto_awesome,
                      () => _create(context, guided: true),
                    ),
                    const SizedBox(width: 8),
                    _pill('New', Icons.add, () => _create(context, guided: false)),
                  ],
                ),
                const SizedBox(height: 96),
                if (items.isEmpty) ...[
                  Text('No automations yet',
                      style: hubText(14, color: HubColors.textBody)),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: Text(
                      "Run a prompt on a schedule, like a morning summary of yesterday's changes. Runs show up here.",
                      style: hubText(12.5,
                          color: HubColors.textDim, height: 1.5),
                    ),
                  ),
                ] else
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        for (final item in items)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding:
                                const EdgeInsets.fromLTRB(16, 14, 12, 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF101012),
                              borderRadius: BorderRadius.circular(10),
                              border:
                                  Border.all(color: const Color(0xFF212124)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title.isEmpty
                                            ? item.prompt
                                            : item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: hubText(13.5),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${item.recurrence} · next ${item.whenLabel}'
                                        '${item.runs > 0 ? ' · ${item.runs} run(s)' : ''}',
                                        style: hubText(12,
                                            color: HubColors.textDim),
                                      ),
                                    ],
                                  ),
                                ),
                                HubIconButton(
                                  icon: Icons.play_arrow,
                                  tooltip: 'Run now',
                                  onTap: () async {
                                    await state.send(item.prompt);
                                  },
                                ),
                                HubIconButton(
                                  icon: Icons.delete_outline,
                                  tooltip: 'Delete',
                                  onTap: () {
                                    items.removeWhere(
                                        (e) => e.id == item.id);
                                    state.automationChanged();
                                  },
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _pill(String label, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1D),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF2B2B2F)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: HubColors.textDim),
              const SizedBox(width: 7),
              Text(label, style: hubText(12.5, color: HubColors.textBody)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _create(BuildContext context, {required bool guided}) async {
    final prompt = TextEditingController();
    final title = TextEditingController();
    String recurrence = 'daily';
    if (guided) {
      prompt.text = 'Guide me through creating an automated task';
      title.text = 'New automation';
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => HubDialog(
          title: 'New automation',
          subtitle:
              'The agent runs this prompt on a schedule and files the result in the inbox.',
          children: [
            TextField(
              controller: title,
              autofocus: true,
              style: hubText(13),
              decoration: _decoration('Title'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: prompt,
              maxLines: 4,
              style: hubText(13),
              decoration: _decoration('Prompt'),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text('Repeat', style: hubText(13, color: HubColors.textBody)),
                const Spacer(),
                HubSegmented<String>(
                  options: const [
                    ('once', 'Once'),
                    ('hourly', 'Hourly'),
                    ('daily', 'Daily'),
                    ('weekly', 'Weekly'),
                  ],
                  value: recurrence,
                  onChanged: (v) => setDialog(() => recurrence = v),
                ),
              ],
            ),
          ],
          actions: [
            HubGhostButton(
              label: 'Cancel',
              onTap: () => Navigator.of(context).pop(false),
            ),
            HubPrimaryButton(
              label: 'Create',
              onTap: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final when = switch (recurrence) {
      'hourly' => DateTime.now().add(const Duration(hours: 1)),
      'daily' => DateTime.now().add(const Duration(days: 1)),
      'weekly' => DateTime.now().add(const Duration(days: 7)),
      _ => DateTime.now().add(const Duration(minutes: 5)),
    };
    state.hub.schedules.add(
      prompt: prompt.text.trim().isEmpty ? title.text : prompt.text.trim(),
      title: title.text.trim(),
      when: when,
      recurrence: recurrence,
    );
    state.automationChanged();
  }

  InputDecoration _decoration(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: hubText(12.5, color: HubColors.textFaint),
        filled: true,
        fillColor: const Color(0xFF141416),
        isDense: true,
        contentPadding: const EdgeInsets.all(12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF2E2E33)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF2E2E33)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: HubColors.accent),
        ),
      );
}
