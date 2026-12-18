/// One error, explained: what happened, what to do next, and a copyable detail
/// block.
///
/// Raw exception strings ("FileSystemException: ... (OS Error: Permission
/// denied, errno = 13)") tell a user nothing actionable. [ActionableError]
/// classifies the failures this app actually produces and pairs each with a
/// concrete next step. The detail is always scrubbed with [Redactor] and capped,
/// because it is copied to the clipboard or pasted into a bug report.
library;

import 'dart:async';
import 'dart:io';

import 'gateway.dart';
import 'redact.dart';

/// Stable classification tags, used by tests and the support bundle.
enum ErrorKind {
  auth,
  rateLimit,
  unavailable,
  server,
  contextOverflow,
  network,
  tls,
  timeout,
  permission,
  disk,
  missingTool,
  sandbox,
  cancelled,
  truncated,
  badRequest,
  data,
  unknown,
}

class ActionableError {
  /// Short, user-facing statement of what happened.
  final String cause;

  /// One concrete thing the user can do.
  final String nextStep;

  /// Scrubbed technical detail, safe to copy or attach.
  final String detail;

  final ErrorKind kind;

  /// Where the failure happened, recorded by the factory so the clipboard
  /// block carries it even when the caller does not pass one.
  final String? contextLabel;

  const ActionableError({
    required this.cause,
    required this.nextStep,
    required this.detail,
    this.kind = ErrorKind.unknown,
    this.contextLabel,
  });

  static final Redactor _redactor = Redactor();
  static const int _maxDetail = 2000;

  static String _clean(Object? value) {
    final text = value?.toString().trim() ?? '';
    final redacted = _redactor.redact(text);
    if (redacted.length <= _maxDetail) return redacted;
    return '${redacted.substring(0, _maxDetail)}…';
  }

  static String _firstLine(String text, [int max = 300]) {
    final line = text.split('\n').first.trim();
    if (line.length <= max) return line;
    return '${line.substring(0, max)}…';
  }

  /// Classify a thrown exception or a service error.
  factory ActionableError.from(Object error, {String? context}) {
    final detail = _clean(error);

    if (error is GatewayFailure) {
      return ActionableError.fromMessage(
        error.userMessage,
        context: context,
        detail: detail,
        kind: _gatewayKind(error.kind),
        attempt: error.attempt,
      );
    }
    if (error is SocketException) {
      return ActionableError(
        kind: ErrorKind.network,
        cause:
            'Could not reach the network endpoint'
            '${context == null ? '' : ' ($context)'}.',
        nextStep:
            'Check the network connection, DNS and the endpoint URL, then '
            'retry.',
        detail: detail,
        contextLabel: context,
      );
    }
    if (error is HandshakeException) {
      return ActionableError(
        kind: ErrorKind.tls,
        cause: 'The TLS handshake failed.',
        nextStep:
            'The endpoint certificate could not be verified. Check the '
            'URL, the system clock and any proxy, then retry.',
        detail: detail,
        contextLabel: context,
      );
    }
    if (error is TimeoutException) {
      return ActionableError(
        kind: ErrorKind.timeout,
        cause:
            'The operation timed out'
            '${context == null ? '' : ' during $context'}.',
        nextStep:
            'Retry; if it keeps timing out, raise the timeout in '
            'Settings > Application.',
        detail: detail,
        contextLabel: context,
      );
    }
    if (error is FileSystemException) {
      final code = error.osError?.errorCode;
      final permission = code == 13 || code == 1; // EACCES, EPERM
      final missing = code == 2; // ENOENT
      final disk = code == 28; // ENOSPC
      final path = error.path == null ? '' : ' (${error.path})';
      return ActionableError(
        kind: disk
            ? ErrorKind.disk
            : permission
            ? ErrorKind.permission
            : missing
            ? ErrorKind.missingTool
            : ErrorKind.unknown,
        cause: disk
            ? 'The disk is full$path.'
            : permission
            ? 'Permission denied$path.'
            : missing
            ? 'A required file is missing$path.'
            : 'A file operation failed$path.',
        nextStep: disk
            ? 'Free some space and retry.'
            : permission
            ? 'Check the file owner and permissions, or choose a writable '
                  'workspace folder.'
            : missing
            ? 'Check the path and the workspace folder, then retry.'
            : 'Open the log folder for the failing operation and retry.',
        detail: detail,
        contextLabel: context,
      );
    }
    if (error is ProcessException) {
      return ActionableError(
        kind: ErrorKind.missingTool,
        cause: 'Could not run ${error.executable}.',
        nextStep:
            'Install ${error.executable} or set its path in Settings, '
            'then retry.',
        detail: detail,
        contextLabel: context,
      );
    }
    if (error is FormatException) {
      return ActionableError(
        kind: ErrorKind.data,
        cause: 'A response or file could not be parsed.',
        nextStep:
            'The data is malformed; retry the operation. If it persists, '
            'copy the details into a bug report.',
        detail: detail,
        contextLabel: context,
      );
    }
    return ActionableError.fromMessage(
      error.toString(),
      context: context,
      detail: detail,
    );
  }

  /// Classify a message that is already text: provider failures, tool output,
  /// command errors and messages restored from a saved transcript.
  factory ActionableError.fromMessage(
    String message, {
    String? context,
    String? detail,
    ErrorKind? kind,
    int attempt = 0,
  }) {
    final raw = message.trim();
    final lower = raw.toLowerCase();
    final clean = _clean(detail ?? raw);
    final summary = _firstLine(raw);

    ErrorKind match(ErrorKind value) => kind ?? value;

    if (lower.contains('rate limit') || lower.contains('too many requests')) {
      return ActionableError(
        kind: match(ErrorKind.rateLimit),
        contextLabel: context,
        cause: 'The provider is rate limiting requests.',
        nextStep:
            'Wait a moment and retry, or switch models in the model '
            'picker.',
        detail: clean,
      );
    }
    if (lower.contains('rejected the credential') ||
        lower.contains('unauthorized') ||
        lower.contains('invalid api key') ||
        lower.contains('401')) {
      return ActionableError(
        kind: match(ErrorKind.auth),
        contextLabel: context,
        cause: 'The provider rejected the credential.',
        nextStep:
            'Re-paste the API key in Settings > Models and test the '
            'connection.',
        detail: clean,
      );
    }
    if (lower.contains('context window') ||
        lower.contains('context length') ||
        lower.contains('too many tokens')) {
      return ActionableError(
        kind: match(ErrorKind.contextOverflow),
        contextLabel: context,
        cause: 'The conversation no longer fits the model context window.',
        nextStep: 'Compact the conversation or start a new one, then resend.',
        detail: clean,
      );
    }
    if (lower.contains('could not reach') ||
        lower.contains('connection refused') ||
        lower.contains('network is unreachable') ||
        lower.contains('name or service not known') ||
        lower.contains('socket')) {
      return ActionableError(
        kind: match(ErrorKind.network),
        contextLabel: context,
        cause:
            'Could not reach the endpoint'
            '${context == null ? '' : ' ($context)'}.',
        nextStep:
            'Check the network connection, DNS and the endpoint URL, then '
            'retry.',
        detail: clean,
      );
    }
    if (lower.contains('timed out') || lower.contains('timeout')) {
      return ActionableError(
        kind: match(ErrorKind.timeout),
        contextLabel: context,
        cause:
            'The operation timed out'
            '${context == null ? '' : ' during $context'}.',
        nextStep:
            'Retry; if it keeps timing out, raise the timeout in '
            'Settings > Application.',
        detail: clean,
      );
    }
    if (lower.contains('sandbox') || lower.contains('bubblewrap')) {
      return ActionableError(
        kind: match(ErrorKind.sandbox),
        contextLabel: context,
        cause: 'The command sandbox could not be set up.',
        nextStep:
            'Install bubblewrap (bwrap), or choose the rlimit or off '
            'sandbox mode in Settings > Application.',
        detail: clean,
      );
    }
    if (lower.contains('permission denied') || lower.contains('eacces')) {
      return ActionableError(
        kind: match(ErrorKind.permission),
        contextLabel: context,
        cause: 'Permission denied.',
        nextStep:
            'Check the file owner and permissions, or choose a writable '
            'workspace folder.',
        detail: clean,
      );
    }
    if (lower.contains('no space left') || lower.contains('enospc')) {
      return ActionableError(
        kind: match(ErrorKind.disk),
        contextLabel: context,
        cause: 'The disk is full.',
        nextStep: 'Free some space and retry.',
        detail: clean,
      );
    }
    if (lower.contains('command not found') ||
        lower.contains('not installed') ||
        lower.contains('no such file or directory')) {
      return ActionableError(
        kind: match(ErrorKind.missingTool),
        contextLabel: context,
        cause: 'A required program or file is missing.',
        nextStep: 'Install the missing tool (or fix the path) and retry.',
        detail: clean,
      );
    }
    if (lower.contains('temporarily unavailable') ||
        lower.contains('overloaded') ||
        lower.contains('503') ||
        lower.contains('502') ||
        lower.contains('504')) {
      return ActionableError(
        kind: match(ErrorKind.unavailable),
        contextLabel: context,
        cause: 'The provider is temporarily unavailable.',
        nextStep: 'Retry in a moment; the app already retried with backoff.',
        detail: clean,
      );
    }
    if (lower.contains('server error') || lower.contains('500')) {
      return ActionableError(
        kind: match(ErrorKind.server),
        contextLabel: context,
        cause: 'The provider returned a server error.',
        nextStep: 'Retry; if it persists, check the provider status page.',
        detail: clean,
      );
    }
    if (lower.contains('rejected the request') ||
        lower.contains('bad request') ||
        lower.contains('400')) {
      return ActionableError(
        kind: match(ErrorKind.badRequest),
        contextLabel: context,
        cause: 'The provider rejected the request.',
        nextStep: 'Check the model name and request settings, then retry.',
        detail: clean,
      );
    }
    if (lower.contains('stopped by the user') ||
        lower.contains('run was stopped')) {
      return ActionableError(
        kind: match(ErrorKind.cancelled),
        contextLabel: context,
        cause: 'The run was stopped.',
        nextStep: 'Send the prompt again when you want to continue.',
        detail: clean,
      );
    }
    if (lower.contains('ended before it was complete') ||
        lower.contains('truncated')) {
      return ActionableError(
        kind: match(ErrorKind.truncated),
        contextLabel: context,
        cause: 'The response ended before it was complete.',
        nextStep: 'Send "continue" to resume from the partial reply.',
        detail: clean,
      );
    }
    return ActionableError(
      kind: match(ErrorKind.unknown),
      contextLabel: context,
      cause: summary.isEmpty ? 'Something went wrong.' : summary,
      nextStep:
          'Copy the details below or open the log folder, then retry. '
          'If it keeps failing, attach the details to a bug report.',
      detail: clean.isEmpty ? 'No further detail was recorded.' : clean,
    );
  }

  static ErrorKind _gatewayKind(GatewayFailureKind kind) => switch (kind) {
    GatewayFailureKind.auth => ErrorKind.auth,
    GatewayFailureKind.rateLimit => ErrorKind.rateLimit,
    GatewayFailureKind.unavailable => ErrorKind.unavailable,
    GatewayFailureKind.serverError => ErrorKind.server,
    GatewayFailureKind.contextOverflow => ErrorKind.contextOverflow,
    GatewayFailureKind.network => ErrorKind.network,
    GatewayFailureKind.timeout => ErrorKind.timeout,
    GatewayFailureKind.cancelled => ErrorKind.cancelled,
    GatewayFailureKind.truncated => ErrorKind.truncated,
    GatewayFailureKind.badRequest => ErrorKind.badRequest,
    GatewayFailureKind.unknown => ErrorKind.unknown,
  };

  /// The text placed on the clipboard by "Copy diagnostics".
  String clipboardText({String? appVersion, String? context}) {
    final buffer = StringBuffer();
    if (appVersion != null && appVersion.trim().isNotEmpty) {
      buffer.writeln('Antigravity $appVersion');
    }
    final label = (context ?? contextLabel)?.trim() ?? '';
    if (label.isNotEmpty) {
      buffer.writeln('Context: $label');
    }
    buffer
      ..writeln('Kind: ${kind.name}')
      ..writeln('Cause: $cause')
      ..writeln('Next step: $nextStep')
      ..writeln('Detail:')
      ..write(detail);
    return buffer.toString();
  }

  @override
  String toString() => 'ActionableError(${kind.name}): $cause';
}

/// Open a folder in the platform file manager so "Open logs" works without a
/// plugin. Returns an error message on failure, or an empty string on success.
Future<String> openInFileManager(String path) async {
  final target = path.trim();
  if (target.isEmpty) return 'The log folder is not known yet.';
  final directory = Directory(target);
  if (!directory.existsSync()) {
    try {
      directory.createSync(recursive: true);
    } catch (error) {
      return 'Could not create $target: $error';
    }
  }
  try {
    if (Platform.isMacOS) {
      await Process.start('open', [target], mode: ProcessStartMode.detached);
    } else if (Platform.isWindows) {
      await Process.start('explorer', [
        target,
      ], mode: ProcessStartMode.detached);
    } else {
      await Process.start('xdg-open', [
        target,
      ], mode: ProcessStartMode.detached);
    }
    return '';
  } catch (error) {
    return 'Could not open $target: $error';
  }
}
