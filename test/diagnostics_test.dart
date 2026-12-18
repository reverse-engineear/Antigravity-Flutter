import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/diagnostics.dart';
import 'package:antigravity_flutter/core/services/gateway.dart';
import 'package:antigravity_flutter/features/hub/hub_error.dart';

void main() {
  group('exception classification', () {
    test('socket, TLS and timeout failures point at the network', () {
      final socket = ActionableError.from(
        const SocketException('Connection refused'),
      );
      expect(socket.kind, ErrorKind.network);
      expect(socket.cause, contains('network'));
      expect(socket.nextStep, contains('network'));

      final tls = ActionableError.from(
        const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
      );
      expect(tls.kind, ErrorKind.tls);
      expect(tls.nextStep, contains('certificate'));

      final timeout = ActionableError.from(TimeoutException('slow'));
      expect(timeout.kind, ErrorKind.timeout);
      expect(timeout.nextStep, contains('timeout'));
    });

    test('file errors distinguish permission, disk and missing paths', () {
      final permission = ActionableError.from(
        FileSystemException(
          'open failed',
          '/root/x',
          const OSError('Permission denied', 13),
        ),
      );
      expect(permission.kind, ErrorKind.permission);
      expect(permission.cause, contains('/root/x'));
      expect(permission.nextStep, contains('permissions'));

      final disk = ActionableError.from(
        FileSystemException(
          'write failed',
          '/tmp/x',
          const OSError('No space left on device', 28),
        ),
      );
      expect(disk.kind, ErrorKind.disk);
      expect(disk.nextStep, contains('space'));

      final missing = ActionableError.from(
        FileSystemException(
          'open failed',
          '/tmp/gone',
          const OSError('No such file or directory', 2),
        ),
      );
      expect(missing.kind, ErrorKind.missingTool);
    });

    test('a process failure names the program to install', () {
      final error = ActionableError.from(
        ProcessException('git', const ['status'], 'No such file'),
      );
      expect(error.kind, ErrorKind.missingTool);
      expect(error.cause, contains('git'));
      expect(error.nextStep, contains('Install git'));
    });

    test('a gateway failure keeps its classified next step', () {
      final error = ActionableError.from(
        const GatewayFailure(
          GatewayFailureKind.auth,
          'invalid api key',
          statusCode: 401,
          attempt: 1,
        ),
      );
      expect(error.kind, ErrorKind.auth);
      expect(error.nextStep, contains('Settings > Models'));
    });
  });

  group('message classification', () {
    void check(String message, ErrorKind kind, String nextStep) {
      final error = ActionableError.fromMessage(message);
      expect(error.kind, kind, reason: message);
      expect(error.nextStep, contains(nextStep), reason: message);
    }

    test('provider failure text maps to the same guidance', () {
      check(
        'The model provider is rate limiting requests. Tried 3 time(s).',
        ErrorKind.rateLimit,
        'retry',
      );
      check(
        'The provider rejected the credential (401).',
        ErrorKind.auth,
        'API key',
      );
      check(
        'The conversation is larger than the model context window.',
        ErrorKind.contextOverflow,
        'Compact',
      );
      check(
        'Could not reach the model provider after 4 attempt(s).',
        ErrorKind.network,
        'network',
      );
      check(
        'The model request timed out after 3 attempt(s).',
        ErrorKind.timeout,
        'timeout',
      );
      check(
        'The provider is temporarily unavailable (503).',
        ErrorKind.unavailable,
        'Retry',
      );
      check(
        'The response ended before it was complete.',
        ErrorKind.truncated,
        'continue',
      );
    });

    test('local failures are recognised too', () {
      check(
        'Command failed: bubblewrap: setting up uid map: Permission denied',
        ErrorKind.sandbox,
        'bubblewrap',
      );
      check('write failed: No space left on device', ErrorKind.disk, 'space');
      check('sh: flutter: command not found', ErrorKind.missingTool, 'Install');
      check(
        'denied by policy: permission denied',
        ErrorKind.permission,
        'permissions',
      );
    });

    test('an unrecognised message still gives cause, next step and detail', () {
      final error = ActionableError.fromMessage('Something odd happened');
      expect(error.kind, ErrorKind.unknown);
      expect(error.cause, 'Something odd happened');
      expect(error.nextStep, contains('open the log'));
      expect(error.detail, 'Something odd happened');
    });
  });

  group('copyable detail', () {
    test('secrets are redacted and the block is capped', () {
      final error = ActionableError.fromMessage(
        'request failed',
        detail:
            'Authorization: Bearer sk-abcdefghijklmnopqrstuvwxyz0123456789\n'
            'api key sk-abcdefghijklmnopqrstuvwxyz0123456789',
      );
      expect(error.detail, isNot(contains('sk-abcdefghijklmnopqrstuvwxyz')));
      expect(error.detail, isNotEmpty);

      final long = ActionableError.fromMessage('x', detail: 'a' * 5000);
      expect(long.detail.length, lessThanOrEqualTo(2001));
      expect(long.detail, endsWith('…'));
    });

    test(
      'clipboard text carries version, kind, cause, next step and detail',
      () {
        final error = ActionableError.fromMessage(
          'Could not reach the model provider after 4 attempt(s).',
          context: 'chat',
        );
        final text = error.clipboardText(appVersion: '0.10.0');
        expect(text, contains('Antigravity 0.10.0'));
        expect(text, contains('Context: chat'));
        expect(text, contains('Kind: network'));
        expect(text, contains('Next step:'));
        expect(text, contains('Detail:'));
      },
    );
  });

  test('opening an unknown folder reports instead of throwing', () async {
    final problem = await openInFileManager('');
    expect(problem, contains('not known'));
  });

  group('error card', () {
    testWidgets('shows cause, next step, details and copies diagnostics', (
      tester,
    ) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      const error = ActionableError(
        kind: ErrorKind.network,
        cause: 'Could not reach the model provider.',
        nextStep: 'Check the connection and retry.',
        detail: 'SocketException: Connection refused (port 443)',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: HubErrorCard(
                error: error,
                logsPath: '/tmp/antigravity-logs',
                contextLabel: 'test',
              ),
            ),
          ),
        ),
      );

      expect(find.text('Could not reach the model provider.'), findsOneWidget);
      expect(find.textContaining('Check the connection'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Copy diagnostics'), findsOneWidget);
      expect(find.text('Open logs'), findsOneWidget);
      expect(find.textContaining('SocketException'), findsNothing);

      await tester.tap(find.text('Details'));
      await tester.pump();
      expect(find.textContaining('SocketException'), findsOneWidget);
      expect(find.text('Hide details'), findsOneWidget);

      await tester.tap(find.text('Copy diagnostics'));
      await tester.pump();
      final copy = calls.firstWhere(
        (call) => call.method == 'Clipboard.setData',
      );
      expect(copy.arguments['text'], contains('Kind: network'));
      expect(copy.arguments['text'], contains('Antigravity'));
    });

    testWidgets('compact mode keeps every action', (tester) async {
      const error = ActionableError(
        cause: 'The browser could not start.',
        nextStep: 'Install Chromium and retry.',
        detail: 'exit 133',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: HubErrorCard(error: error, compact: true)),
        ),
      );
      expect(find.text('The browser could not start.'), findsOneWidget);
      expect(find.textContaining('Install Chromium'), findsOneWidget);
      expect(find.text('Copy diagnostics'), findsOneWidget);
      expect(find.text('Open logs'), findsOneWidget);
    });
  });
}
