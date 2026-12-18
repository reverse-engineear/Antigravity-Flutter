/// Schema validation and bounded repair for model replies that must be JSON.
///
/// The pipeline relies on several structured replies (requirements, the plan,
/// generated files, repair patches). A model that returns a plausible-looking
/// object with the wrong shape is more dangerous than one that returns prose:
/// the pipeline would silently drop tasks or files. [requestStructured] makes
/// the shape part of the contract, tells the model exactly what was wrong, and
/// gives up after a bounded number of repairs instead of looping.
library;

/// What a field must contain.
enum StructType {
  string,
  number,
  boolean,
  stringList,
  object,
  objectList,

  /// Any JSON value. Used for provider-specific extras.
  anything,
}

class StructField {
  final String name;
  final StructType type;
  final bool required;

  /// For [StructType.string], reject an empty/whitespace value.
  final bool nonEmpty;

  /// For list types, require at least this many items. Zero allows an empty
  /// list (optional fields usually do).
  final int minItems;

  /// Shape of each item for [StructType.object] and [StructType.objectList].
  final StructSchema? item;

  const StructField(
    this.name,
    this.type, {
    this.required = false,
    this.nonEmpty = false,
    this.minItems = 0,
    this.item,
  });
}

/// The shape of one JSON object. Unknown keys are allowed on purpose: a model
/// often adds an explanatory field, and rejecting that would repair perfectly
/// usable output.
class StructSchema {
  final String name;
  final List<StructField> fields;

  const StructSchema(this.name, this.fields);

  /// Validation problems, each naming the path (`tasks[0].files`). An empty
  /// list means the value matches.
  List<String> validate(Object? value) {
    final problems = <String>[];
    if (value is! Map) {
      problems.add('the reply must be a JSON object');
      return problems;
    }
    _validateObject(value, '', problems);
    return problems;
  }

  void _validateObject(Map value, String prefix, List<String> problems) {
    for (final field in fields) {
      final path = prefix.isEmpty ? field.name : '$prefix.${field.name}';
      final has = value.containsKey(field.name) && value[field.name] != null;
      if (!has) {
        if (field.required) problems.add('"$path" is required');
        continue;
      }
      _check(field, value[field.name], path, problems);
    }
  }

  void _check(
    StructField field,
    Object? value,
    String path,
    List<String> problems,
  ) {
    switch (field.type) {
      case StructType.anything:
        return;
      case StructType.string:
        if (value is! String) {
          problems.add('"$path" must be a string');
        } else if (field.nonEmpty && value.trim().isEmpty) {
          problems.add('"$path" must not be empty');
        }
      case StructType.number:
        if (value is! num) problems.add('"$path" must be a number');
      case StructType.boolean:
        if (value is! bool) problems.add('"$path" must be true or false');
      case StructType.stringList:
        if (value is! List) {
          problems.add('"$path" must be a list of strings');
          return;
        }
        if (value.length < field.minItems) {
          problems.add(
            '"$path" must contain at least ${field.minItems} item(s)',
          );
        }
        for (var i = 0; i < value.length; i++) {
          if (value[i] is! String) {
            problems.add('"$path[$i]" must be a string');
          }
        }
      case StructType.object:
        if (value is! Map) {
          problems.add('"$path" must be an object');
          return;
        }
        field.item?._validateObject(value, path, problems);
      case StructType.objectList:
        if (value is! List) {
          problems.add('"$path" must be a list of objects');
          return;
        }
        if (value.length < field.minItems) {
          problems.add(
            '"$path" must contain at least ${field.minItems} item(s)',
          );
        }
        for (var i = 0; i < value.length; i++) {
          final entry = value[i];
          if (entry is! Map) {
            problems.add('"$path[$i]" must be an object');
            continue;
          }
          field.item?._validateObject(entry, '$path[$i]', problems);
        }
    }
  }
}

/// Outcome of one structured request.
class StructuredResult {
  final Map<String, dynamic>? value;

  /// Problems from the final attempt. Empty when [value] is set.
  final List<String> problems;

  /// Number of model calls used, including the first one.
  final int attempts;

  const StructuredResult(this.value, this.problems, this.attempts);

  bool get ok => value != null;

  /// Short form for logs: the first few problems, not a wall of text.
  String get summary {
    if (ok) return 'ok after $attempts attempt(s)';
    final shown = problems.take(4).join('; ');
    return 'failed after $attempts attempt(s): $shown';
  }
}

/// Ask for a JSON object, validate it against [schema] and repair it with
/// feedback.
///
/// [ask] receives the prompt and returns the raw model reply. [parse] extracts
/// the object from a reply (the pipeline passes [extractJsonObject] so both
/// live in one place). Each failed attempt triggers at most one repair prompt
/// naming the exact problems; after [maxRepairs] the request fails instead of
/// spending an unbounded number of model round trips.
Future<StructuredResult> requestStructured({
  required Future<String?> Function(String prompt) ask,
  required String prompt,
  required Map<String, dynamic>? Function(String text) parse,
  StructSchema? schema,
  int maxRepairs = 2,
}) async {
  var attempts = 0;
  var current = prompt;
  var problems = <String>[];
  var replyWasJson = true;
  while (attempts <= maxRepairs) {
    attempts++;
    final reply = await ask(current);
    replyWasJson = true;
    if (reply == null) {
      problems = ['the model returned no reply'];
      replyWasJson = false;
    } else {
      final json = parse(reply);
      if (json == null) {
        problems = ['the reply was not a JSON object'];
        replyWasJson = false;
      } else {
        problems = schema?.validate(json) ?? const [];
        if (problems.isEmpty) {
          return StructuredResult(json, const [], attempts);
        }
      }
    }
    if (attempts > maxRepairs) break;
    current = repairPrompt(prompt, problems, replyWasJson: replyWasJson);
  }
  return StructuredResult(null, problems, attempts);
}

/// The prompt sent after a failed attempt. Repeating the original request
/// matters: a model that only sees "fix it" tends to drop the schema.
String repairPrompt(
  String prompt,
  List<String> problems, {
  bool replyWasJson = true,
}) {
  final buffer = StringBuffer()
    ..writeln(prompt)
    ..writeln()
    ..writeln(
      'Your previous reply was ${replyWasJson ? 'not usable' : 'not JSON'}.',
    );
  if (problems.isEmpty) {
    buffer.writeln('It did not match the required object.');
  } else {
    buffer.writeln('Fix every problem:');
    for (final problem in problems) {
      buffer.writeln('- $problem');
    }
  }
  buffer.writeln(
    'Reply with the complete JSON object only. No prose, no '
    'markdown fences, no partial objects.',
  );
  return buffer.toString();
}
