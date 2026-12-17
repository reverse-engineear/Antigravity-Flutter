/// Deterministic tool-call ordering and duplicate suppression.
///
/// The model stream is retried at the transport layer, but a provider can still
/// repeat a call id inside one assistant message (a resumed SSE stream, a
/// gateway that replays). Executing the same id twice would double a write or
/// a command. Calls keep their arrival order; a repeated id is dropped, because
/// two tool results for one id are invalid in every provider protocol.
library;

import '../models/models.dart';

class OrderedToolCalls {
  /// Calls to execute, in the order the model emitted them.
  final List<ToolCallRecord> unique;

  /// Later calls whose id already appeared. Dropped rather than executed.
  final List<ToolCallRecord> duplicates;

  const OrderedToolCalls(this.unique, this.duplicates);

  bool get isEmpty => unique.isEmpty;
}

OrderedToolCalls orderToolCalls(Iterable<ToolCallRecord> calls) {
  final unique = <ToolCallRecord>[];
  final duplicates = <ToolCallRecord>[];
  final seen = <String>{};
  for (final call in calls) {
    final id = call.id.trim();
    if (id.isEmpty || !seen.contains(id)) {
      if (id.isNotEmpty) seen.add(id);
      unique.add(call);
    } else {
      duplicates.add(call);
    }
  }
  return OrderedToolCalls(unique, duplicates);
}
