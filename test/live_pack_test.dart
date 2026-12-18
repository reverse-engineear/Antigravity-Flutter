import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/builtin_packs.dart';
import 'package:antigravity_flutter/core/services/rules.dart';
import 'package:antigravity_flutter/core/services/secrets.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

/// Live check that a model-bound rule pack actually reaches a provider from
/// inside the app: `AppState` is built with the real `SecretVault` over the
/// desktop app's data directory, a workspace containing the pack, and no
/// `clientOverride`, so the normal agent loop runs with the real model.
///
/// Off by default because it spends a real API call and needs credentials:
///
///   LIVE_PACK_TEST=1 \
///   LIVE_PACK_PATH=/path/rules/vanta.md \
///   LIVE_APP_DATA=$HOME/.local/share/com.example.antigravity_flutter/antigravity_flutter \
///   flutter test test/live_pack_test.dart
///
/// The rest of the suite never runs this file against the network.
void main() {
  test('the active rule pack shapes a real reply from the app loop', () async {
    final packPath = Platform.environment['LIVE_PACK_PATH'] ?? '';
    final appData = Platform.environment['LIVE_APP_DATA'] ?? '';
    if (Platform.environment['LIVE_PACK_TEST'] != '1') {
      markTestSkipped('Set LIVE_PACK_TEST=1 to run the live pack check.');
      return;
    }
    final useBuiltin = Platform.environment['LIVE_USE_BUILTIN'] == '1';
    if (!useBuiltin) {
      expect(packPath, isNotEmpty, reason: 'LIVE_PACK_PATH is required');
    }
    expect(appData, isNotEmpty, reason: 'LIVE_APP_DATA is required');
    final packFile = File(packPath);
    final dataDir = Directory(appData);
    if (!useBuiltin) expect(packFile.existsSync(), isTrue);
    expect(File('${dataDir.path}/settings.json').existsSync(), isTrue);

    late final ({Map<String, String> meta, String body}) parsed;
    if (useBuiltin) {
      final builtin = kBuiltinPacks.firstWhere((b) => b.id == 'vanta');
      parsed = parseRuleFrontMatter(builtin.raw);
    } else {
      parsed = parseRuleFrontMatter(packFile.readAsStringSync());
    }
    final label = (parsed.meta['model'] ?? '').trim();
    final probe = (parsed.meta['probe'] ?? '').trim();
    final expectWords = (parsed.meta['expect'] ?? '')
        .split(',')
        .map((word) => word.trim())
        .where((word) => word.isNotEmpty)
        .toList();
    expect(label, isNotEmpty, reason: 'the pack must declare model:');
    expect(probe, isNotEmpty, reason: 'the pack must declare probe:');

    // The provider catalog and base URL come from the app's own settings; the
    // credential comes from its vault, exactly as the UI does it.
    final appSettings =
        jsonDecode(File('${dataDir.path}/settings.json').readAsStringSync())
            as Map<String, dynamic>;
    final overrideId = Platform.environment['LIVE_MODEL_ID'] ?? '';
    final customModels = <ModelInfo>[];
    for (final entry in (appSettings['customModels'] as List? ?? const [])) {
      if (entry is! Map<String, dynamic>) continue;
      final model = ModelInfo.fromJson(entry);
      if (overrideId.isNotEmpty && model.label == label) {
        // Temp id override so a down endpoint can be bypassed without
        // changing the app's settings.json.
        customModels.add(
          ModelInfo(
            label: model.label,
            modelId: overrideId,
            provider: model.provider,
            group: model.group,
            contextTokens: model.contextTokens,
            maxTokensUntilCompaction: model.maxTokensUntilCompaction,
            features: model.features,
            isCustom: model.isCustom,
            baseUrl: model.baseUrl,
          ),
        );
      } else {
        customModels.add(model);
      }
    }

    final workspace = Directory.systemTemp.createTempSync('agy-live-pack-');
    addTearDown(() {
      try {
        workspace.deleteSync(recursive: true);
      } catch (_) {}
    });
    if (!useBuiltin) {
      final rulesDir = Directory('${workspace.path}/rules')
        ..createSync(recursive: true);
      File(
        '${rulesDir.path}/${packFile.uri.pathSegments.last}',
      ).writeAsStringSync(packFile.readAsStringSync());
    }

    final storage = Storage(directory: workspace, enforcePermissions: false);
    final vault = SecretVault(
      Storage(directory: dataDir, enforcePermissions: false),
    );
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      vault: vault,
    );
    addTearDown(state.dispose);
    await state.init();

    state.settings
      ..workspacePath = workspace.path
      ..customModels = customModels
      ..openaiBaseUrl = (appSettings['openaiBaseUrl'] as String?) ?? ''
      ..autoApproveTools = true
      ..requireApprovalForDangerous = false
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false
      ..automaticUpdates = false;

    final stored = state.settings.modelApiKeys[label];
    if (stored == null || stored.isEmpty) {
      markTestSkipped('No stored credential for "$label" in ${dataDir.path}.');
      return;
    }

    final model = state.models.cast<ModelInfo?>().firstWhere(
      (m) => m?.label == label,
      orElse: () => null,
    );
    expect(model, isNotNull, reason: 'No model labelled "$label" in catalog.');
    state.selectModel(model!);
    await state.reloadRules();

    final expectedPath = useBuiltin
        ? 'builtin:vanta'
        : 'rules/${packFile.uri.pathSegments.last}';
    expect(state.settings.activeRulePack, expectedPath);
    if (useBuiltin) {
      expect(state.activeRulePack?.builtin, isTrue);
      expect(state.rules.compose(), contains('VANTA'));
    } else {
      expect(
        state.rules.compose(),
        contains(packFile.uri.pathSegments.last),
        reason: 'the active pack is injected',
      );
    }

    await state.send(probe);

    final reply = state.current!.messages
        .where((m) => m.role == ChatRole.assistant)
        .map((m) => m.text)
        .join('\n');
    // ignore: avoid_print
    print('--- live reply ---\n$reply\n------------------');
    expect(reply.trim(), isNotEmpty);
    final lower = reply.toLowerCase();
    final missing = [
      for (final word in expectWords)
        if (!lower.contains(word.toLowerCase())) word,
    ];
    expect(
      missing,
      isEmpty,
      reason: 'reply did not contain ${missing.join(', ')}',
    );

    // The Rules panel's Test action runs the same pack through its own client
    // path; exercise that too, since it is the button a user presses.
    final probeResult = await state.testActiveRulePack();
    // ignore: avoid_print
    print('--- panel probe ---\n${probeResult.summary}\n-------------------');
    expect(probeResult.ok, isTrue, reason: probeResult.summary);
  });
}
