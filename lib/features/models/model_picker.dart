import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

Future<void> showModelPicker(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => ModelPickerDialog(state: state),
  );
}

class ModelPickerDialog extends StatefulWidget {
  final AppState state;

  const ModelPickerDialog({super.key, required this.state});

  @override
  State<ModelPickerDialog> createState() => _ModelPickerDialogState();
}

class _ModelPickerDialogState extends State<ModelPickerDialog> {
  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final groups = <String, List<ModelInfo>>{};
    for (final model in state.models) {
      groups.putIfAbsent(model.group, () => []).add(model);
    }
    final orderedGroups = [
      'Gemini',
      'Claude',
      'OpenAI-compatible',
      'Custom',
      for (final group in groups.keys)
        if (!const [
          'Gemini',
          'Claude',
          'OpenAI-compatible',
          'Custom',
        ].contains(group))
          group,
    ].where(groups.containsKey);

    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AgColors.border),
      ),
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Text(
                    'Model',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    state.selectedModel.modelId,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      color: AgColors.textFaint,
                    ),
                  ),
                  const Spacer(),
                  IconSquareButton(
                    icon: Icons.refresh,
                    tooltip: 'Refresh models from provider',
                    onPressed: state.loadingModels ? null : state.refreshModels,
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (state.loadingModels)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: LinearProgressIndicator(
                          minHeight: 1.5,
                          color: AgColors.accent,
                        ),
                      ),
                    if (state.modelError != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                        child: Text(
                          state.modelError!,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AgColors.red,
                          ),
                        ),
                      ),
                    for (final group in orderedGroups) ...[
                      SectionLabel(group),
                      for (final model in groups[group]!)
                        _ModelRow(
                          model: model,
                          selected: model.label == state.selectedModel.label,
                          onTap: () {
                            state.selectModel(model);
                            Navigator.of(context).pop();
                          },
                          onEdit: model.isCustom
                              ? () => _openCustomModelDialog(
                                    context,
                                    state,
                                    model,
                                  )
                              : null,
                          onDelete: model.isCustom
                              ? () => state.removeCustomModel(model.label)
                              : null,
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            InkWell(
              onTap: () => _openCustomModelDialog(context, state, null),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.add, size: 15, color: AgColors.textDim),
                    const SizedBox(width: 8),
                    const Text(
                      'Add Custom Model',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    const Spacer(),
                    Text(
                      'BYOM',
                      style: TextStyle(
                        fontSize: 9.5,
                        letterSpacing: 0.6,
                        color: AgColors.textFaint.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModelRow extends StatelessWidget {
  final ModelInfo model;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _ModelRow({
    required this.model,
    required this.selected,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => InkWell(
        onTap: onTap,
        child: Container(
          color: hovered ? AgColors.surfaceHi : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(
                model.group == 'Gemini'
                    ? Icons.auto_awesome
                    : model.group == 'Claude'
                        ? Icons.psychology_outlined
                        : Icons.hub_outlined,
                size: 14,
                color: selected ? AgColors.violet : AgColors.textFaint,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      model.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: selected ? AgColors.text : AgColors.textDim,
                      ),
                    ),
                    Text(
                      model.modelId,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: AgColors.textFaint,
                      ),
                    ),
                  ],
                ),
              ),
              if (onEdit != null)
                IconButton(
                  onPressed: onEdit,
                  tooltip: 'Edit model',
                  icon: const Icon(
                    Icons.edit_outlined,
                    size: 13,
                    color: AgColors.textFaint,
                  ),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  padding: EdgeInsets.zero,
                ),
              if (onDelete != null)
                IconButton(
                  onPressed: onDelete,
                  tooltip: 'Remove model',
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 13,
                    color: AgColors.textFaint,
                  ),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  padding: EdgeInsets.zero,
                ),
              if (selected)
                const Icon(Icons.check, size: 15, color: AgColors.accent),
            ],
          ),
        ),
      ),
    );
  }
}

void _openCustomModelDialog(
  BuildContext context,
  AppState state,
  ModelInfo? existing,
) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => CustomModelDialog(state: state, existing: existing),
  );
}

/// Mirrors the standalone IDE's "Add Custom Model" dialog: label, Gemini API
/// model URL, compaction budget and feature flags.
class CustomModelDialog extends StatefulWidget {
  final AppState state;
  final ModelInfo? existing;

  const CustomModelDialog({super.key, required this.state, this.existing});

  @override
  State<CustomModelDialog> createState() => _CustomModelDialogState();
}

class _CustomModelDialogState extends State<CustomModelDialog> {
  late final TextEditingController _label;
  late final TextEditingController _url;
  late final TextEditingController _maxTokens;
  bool _images = true;
  bool _toolCalls = true;
  bool _thinking = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _label = TextEditingController(text: existing?.label ?? '');
    _url = TextEditingController(
      text: existing == null ? '' : 'gemini-api:/models/${existing.modelId}',
    );
    _maxTokens = TextEditingController(
      text:
          existing == null ? '' : existing.maxTokensUntilCompaction.toString(),
    );
    _images = existing?.features.images ?? true;
    _toolCalls = existing?.features.toolCalls ?? true;
    _thinking = existing?.features.thinking ?? true;
  }

  @override
  void dispose() {
    _label.dispose();
    _url.dispose();
    _maxTokens.dispose();
    super.dispose();
  }

  void _save() {
    final label = _label.text.trim();
    final url = _url.text.trim();
    final modelId = ModelInfo.modelIdFromUrl(url);
    final maxTokens = int.tryParse(_maxTokens.text.trim());
    if (label.isEmpty) {
      setState(() => _error = 'A model label is required.');
      return;
    }
    if (modelId == null) {
      setState(
        () => _error =
            'Model URL must use the gemini-api scheme, e.g. gemini-api:/models/gemini-2.5-pro.',
      );
      return;
    }
    if (maxTokens == null || maxTokens <= 0) {
      setState(() => _error = 'Enter a positive max-token budget.');
      return;
    }
    final model = ModelInfo(
      label: label,
      modelId: modelId,
      provider: 'gemini',
      group: 'Custom',
      contextTokens: maxTokens,
      maxTokensUntilCompaction: maxTokens,
      features: ModelFeatures(
        images: _images,
        toolCalls: _toolCalls,
        thinking: _thinking,
      ),
      isCustom: true,
    );
    if (widget.existing != null) {
      widget.state.removeCustomModel(widget.existing!.label);
    }
    widget.state.addCustomModel(model);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 500,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.existing == null
                    ? 'Add Custom Model'
                    : 'Edit Custom Model',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              const _FieldLabel('Model Label'),
              const SizedBox(height: 5),
              TextField(
                controller: _label,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'e.g. "My Custom Gemini Model"',
                ),
              ),
              const SizedBox(height: 14),
              const _FieldLabel(
                'Model URL',
                info:
                    'Model must be available on the Gemini API and use the gemini-api scheme.',
              ),
              const SizedBox(height: 5),
              TextField(
                controller: _url,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'e.g. "gemini-api:/models/gemini-v3-byom"',
                ),
              ),
              const SizedBox(height: 14),
              const _FieldLabel(
                'Max Tokens Until Compaction',
                info:
                    'Recommended: 64,000–256,000 tokens. Actual compaction threshold may differ since max output tokens are subtracted.',
              ),
              const SizedBox(height: 5),
              TextField(
                controller: _maxTokens,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(hintText: 'e.g. 128000'),
              ),
              const SizedBox(height: 16),
              const Text(
                'Features',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              _FeatureCheckbox(
                label: 'Images',
                value: _images,
                onChanged: (value) => setState(() => _images = value),
              ),
              _FeatureCheckbox(
                label: 'Tool Calls',
                value: _toolCalls,
                onChanged: (value) => setState(() => _toolCalls = value),
              ),
              _FeatureCheckbox(
                label: 'Thinking',
                value: _thinking,
                onChanged: (value) => setState(() => _thinking = value),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style: const TextStyle(fontSize: 11.5, color: AgColors.red),
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (widget.existing != null)
                    TextButton(
                      onPressed: () {
                        widget.state.removeCustomModel(widget.existing!.label);
                        Navigator.of(context).pop();
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: AgColors.red,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text(
                        'Delete',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AgColors.textDim,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: AgColors.accent,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  final String? info;

  const _FieldLabel(this.text, {this.info});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(text, style: const TextStyle(fontSize: 12.5)),
        if (info != null)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Tooltip(
              message: info!,
              child: const Icon(
                Icons.info_outline,
                size: 12.5,
                color: AgColors.textFaint,
              ),
            ),
          ),
      ],
    );
  }
}

class _FeatureCheckbox extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _FeatureCheckbox({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: Checkbox(
                value: value,
                onChanged: (v) => onChanged(v ?? false),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                side: const BorderSide(color: AgColors.borderHi),
                activeColor: AgColors.accent,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: AgColors.textDim),
            ),
          ],
        ),
      ),
    );
  }
}
