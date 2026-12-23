import 'dart:io';

import 'package:antigravity_flutter/core/services/output_links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('linkifies bare URLs and file paths outside code blocks', () {
    const markdown =
        'Local files:\n'
        '- G:\\AndroidStudioProjects\\GitToken\\dist\\GitToken-1.12-v13.apk\n'
        '- task_app/index.html\n'
        'Download: https://example.com/file.apk?x=1.\n';
    final out = OutputLinks.linkifyMarkdownOutput(markdown);
    expect(
      out,
      contains(
        OutputLinks.fileHref(
          r'G:\AndroidStudioProjects\GitToken\dist\GitToken-1.12-v13.apk',
        ),
      ),
    );
    expect(out, contains(OutputLinks.fileHref('task_app/index.html')));
    expect(out, contains('](https://example.com/file.apk?x=1).'));
  });

  test('linkifies inline code paths but leaves commands and fences alone', () {
    const markdown =
        '- **`task_app/index.html`** - page\n'
        '- run `node --check task_app/app.js`\n'
        '```\n'
        'G:\\secret\\not-a-link.txt\n'
        'https://example.com/in-code\n'
        '```\n'
        '- [Docs](https://example.com/docs)\n';
    final out = OutputLinks.linkifyMarkdownOutput(markdown);
    expect(out, contains(OutputLinks.fileHref('task_app/index.html')));
    expect(out, contains('`node --check task_app/app.js`'));
    expect(
      out,
      isNot(contains(OutputLinks.fileHref(r'G:\secret\not-a-link.txt'))),
    );
    expect(out, contains('G:\\secret\\not-a-link.txt'));
    expect(out, contains('[Docs](https://example.com/docs)'));
  });

  test(
    'file href round trips and relative paths resolve against workspace',
    () {
      const path =
          r'G:\AndroidStudioProjects\GitToken\dist\GitToken-1.12-v13.apk';
      final href = OutputLinks.fileHref(path);
      expect(OutputLinks.pathFromHref(href), path);
      expect(
        OutputLinks.resolvePath(r'task_app\index.html', r'G:\work\repo'),
        r'G:\work\repo\task_app\index.html',
      );
      expect(
        OutputLinks.resolvePath(r'D:\other\file.txt', r'G:\work\repo'),
        r'D:\other\file.txt',
      );
    },
  );

  test('binary outputs reveal instead of opening in the text viewer', () {
    final dir = Directory.systemTemp.createTempSync('agy-links-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final apk = File('${dir.path}/GitToken.apk')..writeAsBytesSync([1, 2, 3]);
    final html = File('${dir.path}/index.html')
      ..writeAsStringSync('<h1>Hi</h1>');
    expect(OutputLinks.canPreviewInPanel(apk.path), isFalse);
    expect(OutputLinks.canPreviewInPanel(html.path), isTrue);
  });

  test('external link openers can be overridden for tests', () async {
    String? openedUrl;
    String? revealedPath;
    OutputLinks.openUrlOverride = (url) async {
      openedUrl = url;
      return '';
    };
    OutputLinks.openPathOverride = (path) async {
      revealedPath = path;
      return '';
    };
    addTearDown(() {
      OutputLinks.openUrlOverride = null;
      OutputLinks.openPathOverride = null;
    });
    await OutputLinks.openUrl('https://example.com');
    await OutputLinks.revealInFileManager(r'G:\x\app.apk');
    expect(openedUrl, 'https://example.com');
    expect(revealedPath, r'G:\x\app.apk');
  });
}
