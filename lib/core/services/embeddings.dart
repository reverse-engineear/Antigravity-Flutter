import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;

import 'workspace_fs.dart';

/// One embedded chunk of a workspace file.
class EmbeddingChunk {
  final int startLine;
  final int endLine;
  final String text;
  final List<double> vector;

  const EmbeddingChunk({
    required this.startLine,
    required this.endLine,
    required this.text,
    required this.vector,
  });

  Map<String, dynamic> toJson() => {
    'startLine': startLine,
    'endLine': endLine,
    'text': text,
    'vector': vector,
  };

  factory EmbeddingChunk.fromJson(Map<String, dynamic> json) => EmbeddingChunk(
    startLine: (json['startLine'] as num?)?.toInt() ?? 0,
    endLine: (json['endLine'] as num?)?.toInt() ?? 0,
    text: '${json['text'] ?? ''}',
    vector: [
      for (final value in (json['vector'] as List? ?? const []))
        (value as num).toDouble(),
    ],
  );
}

class EmbeddingFile {
  final String hash;
  final List<EmbeddingChunk> chunks;

  const EmbeddingFile({required this.hash, required this.chunks});

  Map<String, dynamic> toJson() => {
    'hash': hash,
    'chunks': chunks.map((c) => c.toJson()).toList(),
  };

  factory EmbeddingFile.fromJson(Map<String, dynamic> json) => EmbeddingFile(
    hash: '${json['hash'] ?? ''}',
    chunks: [
      for (final raw in (json['chunks'] as List? ?? const []))
        if (raw is Map) EmbeddingChunk.fromJson(raw.cast<String, dynamic>()),
    ],
  );
}

class SemanticMatch {
  final String path;
  final int startLine;
  final int endLine;
  final String text;
  final double score;

  const SemanticMatch({
    required this.path,
    required this.startLine,
    required this.endLine,
    required this.text,
    required this.score,
  });
}

class EmbeddingRefreshStats {
  final int files;
  final int chunks;
  final int embeddedChunks;
  final int reusedChunks;
  final int removedFiles;

  const EmbeddingRefreshStats({
    required this.files,
    required this.chunks,
    required this.embeddedChunks,
    required this.reusedChunks,
    required this.removedFiles,
  });
}

/// Cosine similarity for equal-length vectors (0 when either is empty).
double cosineSimilarity(List<double> a, List<double> b) {
  final n = math.min(a.length, b.length);
  if (n == 0 || a.length != b.length) return 0;
  var dot = 0.0;
  var na = 0.0;
  var nb = 0.0;
  for (var i = 0; i < n; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / (math.sqrt(na) * math.sqrt(nb));
}

/// Local vector index stored in `<workspace>/.antigravity/embeddings.json`.
/// It never talks to a network itself: the caller supplies an embed function
/// (the OpenAI-compatible client or a test fake). Nothing is read or written
/// unless the caller invokes [refresh]/[search] after explicit opt-in.
class EmbeddingIndex {
  static const String indexPath = '.antigravity/embeddings.json';
  static const Set<String> _skipDirs = {
    '.git',
    'build',
    '.dart_tool',
    'node_modules',
    '.antigravity',
    '.idea',
    '.vscode',
    'dist',
  };
  static const Set<String> _textExtensions = {
    '.dart',
    '.md',
    '.txt',
    '.py',
    '.js',
    '.ts',
    '.tsx',
    '.jsx',
    '.json',
    '.yaml',
    '.yml',
    '.toml',
    '.go',
    '.rs',
    '.java',
    '.kt',
    '.c',
    '.h',
    '.cpp',
    '.cs',
    '.rb',
    '.sh',
    '.html',
    '.css',
    '.xml',
    '.gradle',
    '.swift',
  };

  String model = '';
  final Map<String, EmbeddingFile> files = {};
  bool _loaded = false;

  int get chunkCount =>
      files.values.fold<int>(0, (sum, file) => sum + file.chunks.length);

  bool get isEmpty => files.isEmpty;

  void clear() {
    files.clear();
    model = '';
    _loaded = true;
  }

  Map<String, dynamic> toJson() => {
    'model': model,
    'files': {
      for (final entry in files.entries) entry.key: entry.value.toJson(),
    },
  };

  void loadJson(Map<String, dynamic>? json) {
    files.clear();
    model = '${json?['model'] ?? ''}';
    final rawFiles = json?['files'];
    if (rawFiles is Map) {
      for (final entry in rawFiles.entries) {
        if (entry.value is! Map) continue;
        files[entry.key.toString()] = EmbeddingFile.fromJson(
          (entry.value as Map).cast<String, dynamic>(),
        );
      }
    }
    _loaded = true;
  }

  Future<void> load(WorkspaceFs fs) async {
    if (_loaded) return;
    final read = await fs.read(indexPath);
    if (read.text == null) {
      _loaded = true;
      return;
    }
    try {
      loadJson((jsonDecode(read.text!) as Map).cast<String, dynamic>());
    } catch (_) {
      clear();
    }
  }

  Future<void> save(WorkspaceFs fs) async {
    await fs.write(indexPath, jsonEncode(toJson()));
  }

  static bool _isIndexable(String path) {
    final parts = path.replaceAll('\\', '/').split('/');
    if (parts.any(_skipDirs.contains)) return false;
    final name = parts.last;
    if (name.startsWith('.')) return false;
    final dot = name.lastIndexOf('.');
    if (dot < 0) return false;
    return _textExtensions.contains(name.substring(dot).toLowerCase());
  }

  static List<({int startLine, int endLine, String text})> chunkText(
    String text, {
    int maxChars = 1400,
    int maxLines = 40,
  }) {
    final lines = text.split('\n');
    final chunks = <({int startLine, int endLine, String text})>[];
    var buffer = StringBuffer();
    var start = 1;
    var end = 1;
    var bufferStart = 1;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (buffer.isEmpty) bufferStart = i + 1;
      if (buffer.length + line.length + 1 > maxChars ||
          (i - bufferStart + 1) >= maxLines) {
        final content = buffer.toString().trim();
        if (content.isNotEmpty) {
          chunks.add((startLine: bufferStart, endLine: end, text: content));
        }
        buffer = StringBuffer();
        bufferStart = i + 1;
      }
      buffer.writeln(line);
      start = bufferStart;
      end = i + 1;
    }
    final tail = buffer.toString().trim();
    if (tail.isNotEmpty) {
      chunks.add((startLine: start, endLine: end, text: tail));
    }
    return chunks;
  }

  static String _hash(String text) =>
      crypto.sha256.convert(utf8.encode(text)).toString();

  /// Indexes new/changed text files and drops deleted ones. Unchanged files
  /// reuse their stored vectors, so only changed chunks are embedded.
  Future<EmbeddingRefreshStats> refresh({
    required WorkspaceFs fs,
    required Future<List<List<double>>> Function(List<String> inputs) embed,
    String model = '',
    int maxFiles = 200,
    int maxChunks = 400,
    int batchSize = 16,
    int maxFileBytes = 180 * 1024,
  }) async {
    await load(fs);
    if (model.isNotEmpty && this.model.isNotEmpty && model != this.model) {
      clear();
    }
    if (model.isNotEmpty) this.model = model;
    final all = await fs.files(maxDepth: 8, maxEntries: 1200, limit: 600);
    final candidates = all.where(_isIndexable).take(maxFiles).toList()..sort();
    final keep = <String>{};
    var reused = 0;
    var removed = 0;
    final pending =
        <
          ({
            String path,
            String hash,
            List<({int startLine, int endLine, String text})> chunks,
          })
        >[];
    var chunkTotal = 0;

    for (final path in files.keys.toList()) {
      if (!candidates.contains(path)) {
        files.remove(path);
        removed++;
      }
    }
    for (final path in candidates) {
      final read = await fs.read(path, maxBytes: maxFileBytes);
      final text = read.text;
      if (text == null || text.trim().isEmpty) continue;
      final hash = _hash(text);
      final existing = files[path];
      if (existing != null && existing.hash == hash) {
        keep.add(path);
        reused += existing.chunks.length;
        chunkTotal += existing.chunks.length;
        continue;
      }
      final chunks = chunkText(text);
      pending.add((path: path, hash: hash, chunks: chunks));
      keep.add(path);
      chunkTotal += chunks.length;
    }

    var embedded = 0;
    var total = reused;
    final pendingToEmbed =
        <
          ({
            String path,
            String hash,
            List<({int startLine, int endLine, String text})> chunks,
          })
        >[];
    for (final file in pending) {
      if (total + file.chunks.length > maxChunks) continue;
      pendingToEmbed.add(file);
      total += file.chunks.length;
    }
    for (var i = 0; i < pendingToEmbed.length; i += batchSize) {
      final batch = pendingToEmbed.sublist(
        i,
        i + batchSize > pendingToEmbed.length
            ? pendingToEmbed.length
            : i + batchSize,
      );
      final texts = <String>[];
      for (final file in batch) {
        for (final chunk in file.chunks) {
          texts.add(chunk.text);
        }
      }
      if (texts.isEmpty) continue;
      final vectors = await embed(texts);
      if (vectors.length != texts.length) {
        throw StateError(
          'Embedding provider returned ${vectors.length} vectors for '
          '${texts.length} inputs.',
        );
      }
      var vectorIndex = 0;
      for (final file in batch) {
        final chunks = <EmbeddingChunk>[];
        for (final chunk in file.chunks) {
          final vector = vectors[vectorIndex++];
          if (vector.isEmpty) {
            throw StateError('Embedding provider returned an empty vector.');
          }
          chunks.add(
            EmbeddingChunk(
              startLine: chunk.startLine,
              endLine: chunk.endLine,
              text: chunk.text,
              vector: vector,
            ),
          );
        }
        files[file.path] = EmbeddingFile(hash: file.hash, chunks: chunks);
        embedded += chunks.length;
      }
    }
    return EmbeddingRefreshStats(
      files: files.length,
      chunks: chunkCount,
      embeddedChunks: embedded,
      reusedChunks: reused,
      removedFiles: removed,
    );
  }

  Future<List<SemanticMatch>> search({
    required String query,
    required Future<List<List<double>>> Function(List<String> inputs) embed,
    int limit = 6,
    double minScore = 0.05,
  }) async {
    if (query.trim().isEmpty) return const [];
    final vectors = await embed([query.trim()]);
    if (vectors.isEmpty || vectors.first.isEmpty) return const [];
    final vector = vectors.first;
    final matches = <SemanticMatch>[];
    for (final entry in files.entries) {
      for (final chunk in entry.value.chunks) {
        final score = cosineSimilarity(vector, chunk.vector);
        if (score < minScore) continue;
        matches.add(
          SemanticMatch(
            path: entry.key,
            startLine: chunk.startLine,
            endLine: chunk.endLine,
            text: chunk.text,
            score: score,
          ),
        );
      }
    }
    matches.sort((a, b) => b.score.compareTo(a.score));
    return matches.take(limit).toList();
  }
}

/// Minimal OpenAI-compatible embeddings client (`POST /embeddings`).
class EmbeddingClient {
  final String baseUrl;
  final String apiKey;
  final String model;
  final http.Client _client;

  EmbeddingClient({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Future<List<List<double>>> embed(List<String> inputs) async {
    if (inputs.isEmpty) return const [];
    final url = Uri.parse(
      '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/embeddings',
    );
    final response = await _client
        .post(
          url,
          headers: {
            'content-type': 'application/json',
            if (apiKey.trim().isNotEmpty) 'authorization': 'Bearer $apiKey',
          },
          body: jsonEncode({'model': model, 'input': inputs}),
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode >= 400) {
      throw StateError(
        'Embedding request failed with HTTP ${response.statusCode}: '
        '${response.body.length > 200 ? '${response.body.substring(0, 200)}…' : response.body}',
      );
    }
    final decoded = jsonDecode(response.body);
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) {
      throw StateError('Embedding response has no data list.');
    }
    final ordered = [...data]
      ..sort(
        (a, b) => ((a as Map)['index'] as num? ?? 0).toInt().compareTo(
          ((b as Map)['index'] as num? ?? 0).toInt(),
        ),
      );
    return [
      for (final item in ordered)
        [
          for (final value in ((item as Map)['embedding'] as List? ?? const []))
            (value as num).toDouble(),
        ],
    ];
  }
}
