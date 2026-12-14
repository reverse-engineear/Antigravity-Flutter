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

  TokenUsage({this.input = 0, this.output = 0, this.cached = 0, this.calls = 0});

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
    final cachedRate = price.cachedInput >= 0 ? price.cachedInput : price.input * 0.25;
    return (input / 1000000) * price.input +
        (output / 1000000) * price.output +
        (cached / 1000000) * cachedRate;
  }

  String get label {
    String compact(int n) =>
        n >= 1000000 ? '${(n / 1000000).toStringAsFixed(1)}M' : n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}k' : '$n';
    return '${compact(input)} in · ${compact(output)} out';
  }

  String costLabel(String modelId) => '\$${cost(modelId).toStringAsFixed(4)}';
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
