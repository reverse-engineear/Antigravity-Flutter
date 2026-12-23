import 'dart:io';

typedef OutputPathOpener = Future<String> Function(String path);
typedef OutputUrlOpener = Future<String> Function(String url);

/// Linkification and opening behaviour for file paths and URLs shown in chat
/// output. File links use a private `antigravity-file:` scheme so Windows
/// backslashes and spaces survive markdown parsing.
class OutputLinks {
  OutputLinks._();

  static OutputPathOpener? openPathOverride;
  static OutputUrlOpener? openUrlOverride;

  static const String fileScheme = 'antigravity-file:';

  static final RegExp _token = RegExp(
    r'(\[[^\]]*\]\([^)]+\))' // existing markdown link/image
    r'|(https?://[^\s<>()\[\]{}"`]+)' // bare URL
    r'|((?:[A-Za-z]:[\\/]|\\\\)[^\s`"<>|]+)' // absolute Windows / UNC path
    r'|((?:\.{1,2}[\\/]|(?:[\w.-]+[\\/])+)[\w.-]+\.[A-Za-z0-9]{1,10})', // relative path
  );

  static final RegExp _fullUrl = RegExp(
    r'^https?://\S+$',
    caseSensitive: false,
  );
  static final RegExp _fullPath = RegExp(
    r'^(?:[A-Za-z]:[\\/]|\\\\|\/|\.{1,2}[\\/]|[^\s:]+[\\/])[^\n]*$',
  );
  static final RegExp _codeSpan = RegExp(r'(`+)([^`\n]*?)\1');

  static const Set<String> _binaryExtensions = {
    'apk',
    'aab',
    'exe',
    'dll',
    'msi',
    'so',
    'dylib',
    'bin',
    'zip',
    '7z',
    'rar',
    'tar',
    'gz',
    'tgz',
    'bz2',
    'xz',
    'jar',
    'class',
    'dex',
    'iso',
    'img',
    'pdf',
    'mp3',
    'wav',
    'ogg',
    'flac',
    'mp4',
    'mov',
    'avi',
    'mkv',
    'webm',
    'ttf',
    'otf',
    'woff',
    'woff2',
    'db',
    'sqlite',
    'keystore',
    'jks',
    'p12',
  };

  static const Set<String> _imageExtensions = {
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'bmp',
    'ico',
  };

  static bool isExternalUrl(String value) {
    final link = value.trim().toLowerCase();
    return link.startsWith('http://') ||
        link.startsWith('https://') ||
        link.startsWith('mailto:');
  }

  static bool isAbsolutePath(String path) {
    final clean = path.trim();
    return RegExp(r'^[A-Za-z]:[\\/]').hasMatch(clean) ||
        clean.startsWith(r'\\') ||
        clean.startsWith('/');
  }

  static String resolvePath(String raw, String workspace) {
    final clean = raw.trim();
    if (clean.isEmpty) return clean;
    if (isAbsolutePath(clean)) return clean;
    final root = workspace.trim().replaceAll(RegExp(r'[\\/]+$'), '');
    if (root.isEmpty) return clean;
    final separator = Platform.isWindows ? r'\' : '/';
    final relative = clean.replaceAll(RegExp(r'^[\\/]+'), '');
    return '$root$separator${relative.replaceAll(RegExp(r'[\\/]+'), separator)}';
  }

  static String fileHref(String path) =>
      '$fileScheme${Uri.encodeComponent(path.trim())}';

  static String? pathFromHref(String href) {
    final clean = href.trim();
    if (clean.startsWith(fileScheme)) {
      return Uri.decodeComponent(clean.substring(fileScheme.length));
    }
    if (clean.startsWith('file://')) {
      try {
        final uri = Uri.parse(clean);
        if (uri.path.isNotEmpty) {
          var path = uri.toFilePath();
          if (Platform.isWindows && path.startsWith('/')) {
            path = path.substring(1);
          }
          return path;
        }
      } catch (_) {}
    }
    return null;
  }

  static String _extension(String path) {
    final clean = path.trim().replaceAll('\\', '/');
    final name = clean.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  /// Text/code/markdown/image files open in the right-side file viewer; binary
  /// outputs (APKs, archives, executables) are revealed in Explorer instead.
  static bool canPreviewInPanel(String path) {
    final file = File(path);
    if (!file.existsSync()) return false;
    final ext = _extension(path);
    if (_binaryExtensions.contains(ext)) return false;
    if (!_imageExtensions.contains(ext)) {
      try {
        if (file.lengthSync() > 5 * 1024 * 1024) return false;
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  static String _escapeLabel(String value) {
    return value.replaceAllMapped(
      RegExp(r'([\\`*_{}\[\]()#+\-.!])'),
      (match) => '\\${match[1]}',
    );
  }

  static String _markdownLink(String target, String label, {bool url = false}) {
    final href = url ? target : fileHref(target);
    return '[${_escapeLabel(label)}]($href)';
  }

  static String _trimTrailingPunctuation(String token, List<String> out) {
    var value = token;
    while (value.isNotEmpty) {
      final last = value[value.length - 1];
      if ('.,;:!?'.contains(last)) {
        out.insert(0, last);
        value = value.substring(0, value.length - 1);
        continue;
      }
      if (last == ')') {
        final opens = ')'.allMatches(value).length;
        final closes = '('.allMatches(value).length;
        if (opens > closes) {
          out.insert(0, last);
          value = value.substring(0, value.length - 1);
          continue;
        }
      }
      break;
    }
    return value;
  }

  static String _linkifyPlain(String segment) {
    return segment.replaceAllMapped(_token, (match) {
      final existing = match.group(1);
      if (existing != null) return existing;
      final raw = match.group(0)!;
      final trailing = <String>[];
      final clean = _trimTrailingPunctuation(raw, trailing);
      if (clean.isEmpty) return raw;
      final suffix = trailing.join();
      if (match.group(2) != null) {
        return '${_markdownLink(clean, clean, url: true)}$suffix';
      }
      return '${_markdownLink(clean, clean)}$suffix';
    });
  }

  static String _linkifyLine(String line) {
    final buffer = StringBuffer();
    var cursor = 0;
    for (final match in _codeSpan.allMatches(line)) {
      buffer.write(_linkifyPlain(line.substring(cursor, match.start)));
      final code = match.group(2) ?? '';
      final trimmed = code.trim();
      if (_fullUrl.hasMatch(trimmed)) {
        buffer.write(_markdownLink(trimmed, trimmed, url: true));
      } else if (_fullPath.hasMatch(trimmed) && !trimmed.contains('\n')) {
        buffer.write(_markdownLink(trimmed, trimmed));
      } else {
        buffer.write(match.group(0)!);
      }
      cursor = match.end;
    }
    buffer.write(_linkifyPlain(line.substring(cursor)));
    return buffer.toString();
  }

  /// Converts bare URLs and local file paths (including inline-code paths)
  /// outside fenced code blocks into clickable markdown links while leaving
  /// ordinary code spans/commands untouched.
  static String linkifyMarkdownOutput(String text, {String workspace = ''}) {
    final lines = text.split('\n');
    final out = <String>[];
    var fenceChar = '';
    for (final line in lines) {
      final trimmed = line.trimLeft();
      final match = RegExp(r'^(`{3,}|~{3,})').firstMatch(trimmed);
      if (match != null) {
        final char = match.group(1)![0];
        if (fenceChar.isEmpty) {
          fenceChar = char;
        } else if (fenceChar == char) {
          fenceChar = '';
        }
        out.add(line);
        continue;
      }
      if (fenceChar.isNotEmpty) {
        out.add(line);
        continue;
      }
      out.add(_linkifyLine(line));
    }
    return out.join('\n');
  }

  static Future<String> openUrl(String url) async {
    final override = openUrlOverride;
    if (override != null) return override(url);
    final target = url.trim();
    if (!isExternalUrl(target)) return 'Unsupported link: $target';
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', [
          '/c',
          'start',
          '',
          target,
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isMacOS) {
        await Process.start('open', [target], mode: ProcessStartMode.detached);
      } else {
        await Process.start('xdg-open', [
          target,
        ], mode: ProcessStartMode.detached);
      }
      return '';
    } catch (error) {
      return 'Could not open link: $error';
    }
  }

  /// Opens a folder. Kept compatible with the existing diagnostics helper.
  static Future<String> openFolder(String path) async {
    final override = openPathOverride;
    if (override != null) return override(path);
    final target = path.trim();
    if (target.isEmpty) return 'Path is empty.';
    try {
      if (Platform.isMacOS) {
        await Process.start('open', [target], mode: ProcessStartMode.detached);
      } else if (Platform.isWindows) {
        await Process.start('explorer', [
          target.replaceAll('/', r'\'),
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

  /// Reveals a file in the platform file manager (Explorer selects the file).
  static Future<String> revealInFileManager(String path) async {
    final override = openPathOverride;
    if (override != null) return override(path);
    final target = path.trim();
    if (target.isEmpty) return 'Path is empty.';
    try {
      if (Platform.isWindows) {
        final windowsPath = target.replaceAll('/', r'\');
        await Process.start('explorer', [
          '/select,$windowsPath',
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isMacOS) {
        await Process.start('open', [
          '-R',
          target,
        ], mode: ProcessStartMode.detached);
      } else {
        final dir = File(target).parent.path;
        await Process.start('xdg-open', [dir], mode: ProcessStartMode.detached);
      }
      return '';
    } catch (error) {
      return 'Could not reveal $target: $error';
    }
  }
}
