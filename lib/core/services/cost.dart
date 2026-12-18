/// Token and cost accounting for a conversation. Prices are per million tokens
/// and are deliberately editable because the shipped app gets them from the
/// model catalog rather than hard-coding them in the UI.
class ModelPrice {
  final double input;
  final double output;
  final double cachedInput;
  const ModelPrice(this.input, this.output, {this.cachedInput = -1});
}

const Map<String, ModelPrice> kModelPrices = {
  'gemini-3-pro': ModelPrice(1.25, 10),
  'gemini-3-flash': ModelPrice(0.30, 2.50),
  'gemini-2.5-pro': ModelPrice(1.25, 10),
  'gemini-2.5-flash': ModelPrice(0.30, 2.50),
  'claude-opus': ModelPrice(15, 75),
  'claude-sonnet': ModelPrice(3, 15),
  'gpt-5': ModelPrice(1.25, 10),
  'gpt-5-mini': ModelPrice(0.25, 2),
};

ModelPrice priceFor(String modelId) {
  final id = modelId.toLowerCase();
  for (final entry in kModelPrices.entries) {
    if (id.contains(entry.key)) return entry.value;
  }
  return const ModelPrice(1, 4);
}

class TokenUsage {
  int input;
  int output;
  int cached;
  int calls;

  TokenUsage({
    this.input = 0,
    this.output = 0,
    this.cached = 0,
    this.calls = 0,
  });

  void add({int input = 0, int output = 0, int cached = 0}) {
    this.input += input;
    this.output += output;
    this.cached += cached;
    calls++;
  }

  int get total => input + output;

  Map<String, dynamic> toJson() => {
    'input': input,
    'output': output,
    'cached': cached,
    'calls': calls,
  };

  factory TokenUsage.fromJson(Map<String, dynamic>? json) => TokenUsage(
    input: (json?['input'] as num?)?.toInt() ?? 0,
    output: (json?['output'] as num?)?.toInt() ?? 0,
    cached: (json?['cached'] as num?)?.toInt() ?? 0,
    calls: (json?['calls'] as num?)?.toInt() ?? 0,
  );

  void reset() {
    input = 0;
    output = 0;
    cached = 0;
    calls = 0;
  }

  double cost(String modelId) {
    final price = priceFor(modelId);
    final cachedRate = price.cachedInput >= 0
        ? price.cachedInput
        : price.input * 0.25;
    return (input / 1000000) * price.input +
        (output / 1000000) * price.output +
        (cached / 1000000) * cachedRate;
  }

  String get label {
    String compact(int n) => n >= 1000000
        ? '${(n / 1000000).toStringAsFixed(1)}M'
        : n >= 1000
        ? '${(n / 1000).toStringAsFixed(1)}k'
        : '$n';
    return '${compact(input)} in · ${compact(output)} out';
  }

  String costLabel(String modelId) => '\$${cost(modelId).toStringAsFixed(4)}';
}

/// Hard ceilings on model spend, configured in Settings > Models. A zero means
/// that ceiling is unlimited, which is the default: an agent that silently
/// stops mid-task is worse than one that reports the cost.
class BudgetLimits {
  /// Provider-reported tokens since the app started.
  final int sessionTokens;

  /// Estimated dollars since the app started, using [kModelPrices].
  final double sessionCost;

  /// Pre-flight estimate for one model request.
  final int turnTokens;

  const BudgetLimits({
    this.sessionTokens = 0,
    this.sessionCost = 0,
    this.turnTokens = 0,
  });

  bool get isEmpty => sessionTokens == 0 && sessionCost == 0 && turnTokens == 0;

  Map<String, dynamic> toJson() => {
    'sessionTokens': sessionTokens,
    'sessionCost': sessionCost,
    'turnTokens': turnTokens,
  };

  factory BudgetLimits.fromJson(Map<String, dynamic>? json) => BudgetLimits(
    sessionTokens: (json?['sessionTokens'] as num?)?.toInt() ?? 0,
    sessionCost: (json?['sessionCost'] as num?)?.toDouble() ?? 0,
    turnTokens: (json?['turnTokens'] as num?)?.toInt() ?? 0,
  );
}

/// Why a run has to stop before spending more.
class BudgetStop {
  final String reason;
  final String hint;

  const BudgetStop(this.reason, this.hint);

  @override
  String toString() => reason;
}

String _compactTokens(int n) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(1)}M'
    : n >= 1000
    ? '${(n / 1000).toStringAsFixed(1)}k'
    : '$n';

/// Returns a stop reason when the next request would exceed a configured
/// ceiling. Checked *before* the call: a token budget that only reacts to
/// reported usage has already paid for the overshoot.
BudgetStop? evaluateBudget({
  required BudgetLimits limits,
  required int sessionTokens,
  required double sessionCost,
  required int estimatedTurnTokens,
}) {
  if (limits.sessionTokens > 0 && sessionTokens >= limits.sessionTokens) {
    return BudgetStop(
      'Session token budget reached: ${_compactTokens(sessionTokens)} used '
          'of ${_compactTokens(limits.sessionTokens)}.',
      'Raise the session budget in Settings > Models, or start a new session.',
    );
  }
  if (limits.sessionCost > 0 && sessionCost >= limits.sessionCost) {
    return BudgetStop(
      'Session cost budget reached: \$${sessionCost.toStringAsFixed(2)} of '
          '\$${limits.sessionCost.toStringAsFixed(2)}.',
      'Raise the cost budget in Settings > Models, or start a new session.',
    );
  }
  if (limits.turnTokens > 0 && estimatedTurnTokens > limits.turnTokens) {
    return BudgetStop(
      'This request is estimated at ${_compactTokens(estimatedTurnTokens)} '
          'tokens, above the per-turn budget of '
          '${_compactTokens(limits.turnTokens)}.',
      'Compact the conversation, trim large tool output, or raise the '
          'per-turn budget in Settings > Models.',
    );
  }
  return null;
}

/// Dollars for one provider report, using the editable catalog prices.
double costOf({
  required String modelId,
  required int input,
  required int output,
  required int cached,
}) {
  final price = priceFor(modelId);
  final cachedRate = price.cachedInput >= 0
      ? price.cachedInput
      : price.input * 0.25;
  return (input / 1000000) * price.input +
      (output / 1000000) * price.output +
      (cached / 1000000) * cachedRate;
}

/// Rough tokenizer used for the live context meter. Four characters per token
/// is the usual English approximation; code is denser, so the meter is labeled
/// as an estimate in the UI.
int estimateTokens(String text) {
  if (text.isEmpty) return 0;
  return (text.length / 4).ceil();
}

double contextFraction(int used, int limit) {
  if (limit <= 0) return 0;
  return (used / limit).clamp(0.0, 1.0);
}

/// A pre-limit warning: the session is at or above [BudgetAlert.warnAt] of a
/// configured ceiling but has not necessarily stopped yet.
class BudgetAlert {
  /// `sessionTokens` or `sessionCost`.
  final String kind;
  final double fraction;
  final String message;

  const BudgetAlert({
    required this.kind,
    required this.fraction,
    required this.message,
  });

  bool get reached => fraction >= 1.0;

  /// `warn` at the threshold, `reached` at or past the ceiling.
  String get tier => reached ? 'reached' : 'warn';
}

/// Checks the soft thresholds (default 80%) for the session token and cost
/// budgets. Zero means unlimited and never alerts.
List<BudgetAlert> evaluateBudgetAlerts({
  required BudgetLimits limits,
  required int sessionTokens,
  required double sessionCost,
  double warnAt = 0.8,
}) {
  final alerts = <BudgetAlert>[];
  if (limits.sessionTokens > 0) {
    final fraction = sessionTokens / limits.sessionTokens;
    if (fraction >= warnAt) {
      alerts.add(
        BudgetAlert(
          kind: 'sessionTokens',
          fraction: fraction,
          message:
              'Session token budget at ${(fraction * 100).round()}%: '
              '${_compactTokens(sessionTokens)} of '
              '${_compactTokens(limits.sessionTokens)} used.',
        ),
      );
    }
  }
  if (limits.sessionCost > 0) {
    final fraction = sessionCost / limits.sessionCost;
    if (fraction >= warnAt) {
      alerts.add(
        BudgetAlert(
          kind: 'sessionCost',
          fraction: fraction,
          message:
              'Session cost budget at ${(fraction * 100).round()}%: '
              '\$${sessionCost.toStringAsFixed(2)} of '
              '\$${limits.sessionCost.toStringAsFixed(2)} used.',
        ),
      );
    }
  }
  return alerts;
}
