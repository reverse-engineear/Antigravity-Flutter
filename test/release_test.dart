import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/updates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory dir;
  late File artifact;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-update-');
    artifact = File('${dir.path}/app.tar.gz')
      ..writeAsBytesSync(utf8.encode('release artifact bytes'));
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('sha256 is stable', () {
    expect(
      sha256Hex(utf8.encode('abc')),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });

  test('only HTTPS (or loopback) update URLs are trusted', () {
    expect(isTrustedUpdateUrl('https://example.com/app.json'), isTrue);
    expect(isTrustedUpdateUrl('http://localhost:8080/app.json'), isTrue);
    expect(isTrustedUpdateUrl('http://example.com/app.json'), isFalse);
    expect(isTrustedUpdateUrl('file:///etc/passwd'), isFalse);
    expect(isTrustedUpdateUrl('not a url'), isFalse);
  });

  test('checksum mismatch deletes the downloaded artifact', () async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('.json')) {
        return http.Response(
          jsonEncode({
            'version': '9.9.9',
            'url': 'https://example.com/app.tar.gz',
            'sha256': List.filled(64, '0').join(),
          }),
          200,
        );
      }
      return http.Response.bytes(utf8.encode('tampered'), 200);
    });
    final service = UpdateService(client: client);
    final info = await service.check(
      'https://example.com/latest.json',
      '0.9.0',
    );
    expect(info, isNotNull);
    final target = '${dir.path}/download/app.tar.gz';
    await expectLater(
      service.download(info!, target),
      throwsA(isA<StateError>()),
    );
    expect(File(target).existsSync(), isFalse);
  });

  test('matching checksum accepts the artifact', () async {
    final bytes = utf8.encode('good bytes');
    final client = MockClient((request) async {
      if (request.url.path.endsWith('.json')) {
        return http.Response(
          jsonEncode({
            'version': '9.9.9',
            'url': 'https://example.com/app.tar.gz',
            'sha256': sha256Hex(bytes),
          }),
          200,
        );
      }
      return http.Response.bytes(bytes, 200);
    });
    final service = UpdateService(client: client);
    final info = await service.check(
      'https://example.com/latest.json',
      '0.9.0',
    );
    final path = await service.download(info!, '${dir.path}/d/app.tar.gz');
    expect(File(path).readAsStringSync(), 'good bytes');
  });

  test('verifies a detached RSA signature with openssl', () async {
    var hasOpenssl = false;
    try {
      hasOpenssl = (await Process.run('openssl', ['version'])).exitCode == 0;
    } catch (_) {
      hasOpenssl = false;
    }
    if (!hasOpenssl) return;
    final key = '${dir.path}/key.pem';
    final pub = '${dir.path}/pub.pem';
    final sig = '${dir.path}/sig.bin';
    expect(
      (await Process.run('openssl', ['genrsa', '-out', key, '2048'])).exitCode,
      0,
    );
    expect(
      (await Process.run('openssl', [
        'rsa',
        '-in',
        key,
        '-pubout',
        '-out',
        pub,
      ])).exitCode,
      0,
    );
    expect(
      (await Process.run('openssl', [
        'dgst',
        '-sha256',
        '-sign',
        key,
        '-out',
        sig,
        artifact.path,
      ])).exitCode,
      0,
    );
    final signature = base64Encode(File(sig).readAsBytesSync());
    final service = UpdateService();
    final good = await service.verifyArtifact(
      path: artifact.path,
      expectedSha256: sha256Hex(artifact.readAsBytesSync()),
      signatureBase64: signature,
      publicKeyPem: File(pub).readAsStringSync(),
    );
    expect(good.ok, isTrue, reason: good.summary);

    final tampered = File(artifact.path)..writeAsStringSync('other bytes');
    final bad = await service.verifyArtifact(
      path: tampered.path,
      expectedSha256: sha256Hex(artifact.readAsBytesSync()),
      signatureBase64: signature,
      publicKeyPem: File(pub).readAsStringSync(),
    );
    expect(bad.signatureOk, isFalse);
  });

  test('a signature without a configured key is rejected', () async {
    final service = UpdateService();
    final result = await service.verifyArtifact(
      path: artifact.path,
      expectedSha256: sha256Hex(artifact.readAsBytesSync()),
      signatureBase64: base64Encode(utf8.encode('fake')),
    );
    expect(result.signatureOk, isFalse);
    expect(result.detail, contains('public key'));
  });

  test('version comparison orders releases and prereleases', () {
    expect(compareVersions('0.10.0', '0.9.9'), greaterThan(0));
    expect(compareVersions('1.0.0', '1.0.0'), 0);
    expect(compareVersions('1.0.0-beta', '1.0.0'), lessThan(0));
  });

  test('pubspec and the in-app version string agree', () {
    // The packager reads pubspec.yaml while the updater compares kAppVersion,
    // so a release that bumps one and not the other ships a wrong version.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml has no version');
    expect(match!.group(1), kAppVersion);
  });
}
