import 'dart:convert';

// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------

class ModelFeatures {
  final bool images;
  final bool toolCalls;
  final bool thinking;

  const ModelFeatures({
    this.images = true,
    this.toolCalls = true,
    this.thinking = true,
  });

  Map<String, dynamic> toJson() => {
        'images': images,
        'toolCalls': toolCalls,
        'thinking': thinking,
      };

  factory ModelFeatures.fromJson(Map<String, dynamic>? json) => ModelFeatures(
        images: json?['images'] as bool? ?? true,
        toolCalls: json?['toolCalls'] as bool? ?? true,
        thinking: json?['thinking'] as bool? ?? true,
      );
}

/// A selectable model. Built-in entries use a real provider + API model id.
/// Custom entries mirror the standalone IDE: a label, a `gemini-api:/models/...`
/// URL, a compaction token budget and feature flags.
class ModelInfo {
  final String label;
  final String modelId;
  final String provider; // gemini | openai | custom-openai
  final String group;
  final int contextTokens;
  final int maxTokensUntilCompaction;
  final ModelFeatures features;
  final bool isCustom;
  final String? baseUrl;

  const ModelInfo({
    required this.label,
    required this.modelId,
    required this.provider,
    required this.group,
    this.contextTokens = 256000,
    this.maxTokensUntilCompaction = 128000,
    this.features = const ModelFeatures(),
    this.isCustom = false,
    this.baseUrl,
  });

  /// Parses `gemini-api:/models/<id>` (the scheme the IDE requires) or a bare
  /// model id.
  static String? modelIdFromUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    final match = RegExp(r'^gemini-api:/+models/(.+)$').firstMatch(trimmed);
    if (match != null) return match.group(1)!.trim();
    if (trimmed.contains('://')) return null;
    return trimmed;
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'modelId': modelId,
        'provider': provider,
        'group': group,
        'contextTokens': contextTokens,
        'maxTokensUntilCompaction': maxTokensUntilCompaction,
        'features': features.toJson(),
        'isCustom': isCustom,
        if (baseUrl != null) 'baseUrl': baseUrl,
      };

  factory ModelInfo.fromJson(Map<String, dynamic> json) => ModelInfo(
        label: json['label'] as String? ?? 'Custom model',
        modelId: json['modelId'] as String? ?? '',
        provider: json['provider'] as String? ?? 'gemini',
        group: json['group'] as String? ?? 'Custom',
        contextTokens: (json['contextTokens'] as num?)?.toInt() ?? 256000,
        maxTokensUntilCompaction:
            (json['maxTokensUntilCompaction'] as num?)?.toInt() ?? 128000,
        features: ModelFeatures.fromJson(
          (json['features'] as Map?)?.cast<String, dynamic>(),
        ),
        isCustom: json['isCustom'] as bool? ?? false,
        baseUrl: json['baseUrl'] as String?,
      );

  ModelInfo copyWith({String? label, int? maxTokensUntilCompaction}) =>
      ModelInfo(
        label: label ?? this.label,
        modelId: modelId,
        provider: provider,
        group: group,
        contextTokens: contextTokens,
        maxTokensUntilCompaction:
            maxTokensUntilCompaction ?? this.maxTokensUntilCompaction,
        features: features,
        isCustom: isCustom,
        baseUrl: baseUrl,
      );
}

/// Built-in catalog. Real API ids, so a configured key actually works.
const List<ModelInfo> kBuiltinModels = [
  ModelInfo(
    label: 'Gemini 3 Pro',
    modelId: 'gemini-3-pro-preview',
    provider: 'gemini',
    group: 'Gemini',
    contextTokens: 1000000,
    maxTokensUntilCompaction: 256000,
  ),
  ModelInfo(
    label: 'Gemini 3 Flash',
    modelId: 'gemini-3-flash-preview',
    provider: 'gemini',
    group: 'Gemini',
    contextTokens: 1000000,
    maxTokensUntilCompaction: 256000,
    features: ModelFeatures(thinking: false),
  ),
  ModelInfo(
    label: 'Gemini 2.5 Pro',
    modelId: 'gemini-2.5-pro',
    provider: 'gemini',
    group: 'Gemini',
    contextTokens: 1048576,
    maxTokensUntilCompaction: 256000,
  ),
  ModelInfo(
    label: 'Gemini 2.5 Flash',
    modelId: 'gemini-2.5-flash',
    provider: 'gemini',
    group: 'Gemini',
    contextTokens: 1048576,
    maxTokensUntilCompaction: 128000,
    features: ModelFeatures(thinking: false),
  ),
  ModelInfo(
    label: 'GPT-4o',
    modelId: 'gpt-4o',
    provider: 'openai',
    group: 'OpenAI-compatible',
    contextTokens: 128000,
    maxTokensUntilCompaction: 64000,
  ),
  ModelInfo(
    label: 'GPT-4o mini',
    modelId: 'gpt-4o-mini',
    provider: 'openai',
    group: 'OpenAI-compatible',
    contextTokens: 128000,
    maxTokensUntilCompaction: 64000,
    features: ModelFeatures(thinking: false),
  ),
  ModelInfo(
    label: 'Local model',
    modelId: 'local-model',
    provider: 'openai',
    group: 'OpenAI-compatible',
    baseUrl: 'http://localhost:11434/v1',
    contextTokens: 32000,
    maxTokensUntilCompaction: 16000,
    features: ModelFeatures(images: false, thinking: false),
  ),
];

const Set<String> kKnownModelIds = {
  'gemini-3-pro-preview',
  'gemini-3-flash-preview',
  'gemini-2.5-pro',
  'gemini-2.5-flash',
  'gpt-4o',
  'gpt-4o-mini',
};

// ---------------------------------------------------------------------------
// Tools
// ---------------------------------------------------------------------------

class ToolSpec {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  const ToolSpec(this.name, this.description, this.parameters);

  Map<String, dynamic> toGemini() => {
        'name': name,
        'description': description,
        'parameters': parameters,
      };

  Map<String, dynamic> toOpenAi() => {
        'type': 'function',
        'function': {
          'name': name,
          'description': description,
          'parameters': parameters,
        },
      };
}

/// The parent agent's delegation tool. Only offered while the configured
/// subagent depth limit has not been reached; each child runs its own context
/// window and can itself delegate one level further.
const ToolSpec kSpawnSubagentSpec = ToolSpec(
  'spawn_subagent',
  'Delegate focused work to one or more subagents. Each subagent runs in its '
      'own context window and returns a concise report. A general subagent can '
      'read/write files and run commands; a browser subagent controls a real '
      'Chromium tab (navigate, inspect the page, click, type, screenshot) and is '
      'the only way to interact with a web page. Use this to explore several '
      'parts of a codebase in parallel, to keep bulky investigation out of this '
      'conversation, or to drive the browser. Subagents cannot ask you '
      'questions; give them complete instructions.',
  {
    'type': 'object',
    'properties': {
      'tasks': {
        'type': 'array',
        'description': 'Between 1 and 4 independent tasks to run in parallel.',
        'items': {
          'type': 'object',
          'properties': {
            'title': {
              'type': 'string',
              'description': 'Short label shown in the Agents panel.',
            },
            'prompt': {
              'type': 'string',
              'description':
                  'The complete task, including context and what to report.',
            },
            'kind': {
              'type': 'string',
              'enum': ['general', 'browser'],
              'description':
                  'Use "browser" for anything that needs a web page. Defaults '
                      'to "general".',
            },
          },
          'required': ['prompt'],
        },
      },
    },
    'required': ['tasks'],
  },
);

/// Tools handed to a browser subagent. They drive a real headless Chromium over
/// the Chrome DevTools Protocol, so they see what a user would see.
const List<ToolSpec> kBrowserToolSpecs = [
  ToolSpec(
    'browser_open',
    'Navigate the browser tab to a URL and wait for the page to load.',
    {
      'type': 'object',
      'properties': {
        'url': {'type': 'string', 'description': 'Absolute http(s) URL.'},
      },
      'required': ['url'],
    },
  ),
  ToolSpec(
    'browser_snapshot',
    'Return a text outline of the current page: URL, title, and the DOM tree '
        'with element ids/classes, ARIA labels, visible text and links.',
    {
      'type': 'object',
      'properties': <String, dynamic>{},
    },
  ),
  ToolSpec(
    'browser_click',
    'Click the first element matching a CSS selector (real mouse events).',
    {
      'type': 'object',
      'properties': {
        'selector': {'type': 'string', 'description': 'CSS selector.'},
      },
      'required': ['selector'],
    },
  ),
  ToolSpec(
    'browser_type',
    'Focus the element matching a selector and type text into it.',
    {
      'type': 'object',
      'properties': {
        'selector': {'type': 'string'},
        'text': {'type': 'string'},
        'submit': {
          'type': 'boolean',
          'description': 'Press Enter after typing.',
        },
      },
      'required': ['selector', 'text'],
    },
  ),
  ToolSpec(
    'browser_press',
    'Press a single key in the page (Enter, Tab, Escape, Backspace, ArrowDown, '
        'ArrowUp, ArrowLeft, ArrowRight).',
    {
      'type': 'object',
      'properties': {
        'key': {'type': 'string'},
      },
      'required': ['key'],
    },
  ),
  ToolSpec(
    'browser_eval',
    'Evaluate a JavaScript expression in the page and return the result. Use it '
        'to read data the outline does not expose.',
    {
      'type': 'object',
      'properties': {
        'expression': {'type': 'string'},
      },
      'required': ['expression'],
    },
  ),
  ToolSpec(
    'browser_screenshot',
    'Capture a PNG of the viewport into the workspace artifacts folder and '
        'return its path. Use it to verify visual state.',
    {
      'type': 'object',
      'properties': {
        'label': {'type': 'string', 'description': 'Optional file label.'},
      },
    },
  ),
  ToolSpec(
    'browser_console',
    'Return recent console messages and uncaught page errors.',
    {
      'type': 'object',
      'properties': <String, dynamic>{},
    },
  ),
];

const List<ToolSpec> kToolSpecs = [
  ToolSpec(
    'run_command',
    'Run a shell command in the workspace and return its output.',
    {
      'type': 'object',
      'properties': {
        'CommandLine': {
          'type': 'string',
          'description': 'Shell command to run.',
        },
        'Cwd': {
          'type': 'string',
          'description': 'Working directory, relative to the workspace.',
        },
        'WaitMsBeforeAsync': {
          'type': 'integer',
          'description': 'Timeout in milliseconds.',
        },
      },
      'required': ['CommandLine'],
    },
  ),
  ToolSpec('read_file', 'Read a text file from the workspace.', {
    'type': 'object',
    'properties': {
      'path': {'type': 'string'},
      'start_line': {'type': 'integer'},
      'end_line': {'type': 'integer'},
    },
    'required': ['path'],
  }),
  ToolSpec('write_file', 'Create or overwrite a file with the given content.', {
    'type': 'object',
    'properties': {
      'path': {'type': 'string'},
      'content': {'type': 'string'},
    },
    'required': ['path', 'content'],
  }),
  ToolSpec('edit_file', 'Replace an exact snippet inside an existing file.', {
    'type': 'object',
    'properties': {
      'path': {'type': 'string'},
      'old_text': {'type': 'string'},
      'new_text': {'type': 'string'},
    },
    'required': ['path', 'old_text', 'new_text'],
  }),
  ToolSpec('list_dir', 'List files and directories under a path.', {
    'type': 'object',
    'properties': {
      'path': {'type': 'string'},
    },
    'required': ['path'],
  }),
  ToolSpec(
    'grep',
    'Search file contents in the workspace with a regular expression.',
    {
      'type': 'object',
      'properties': {
        'pattern': {'type': 'string'},
        'path': {'type': 'string'},
      },
      'required': ['pattern'],
    },
  ),
  ToolSpec('web_fetch', 'Fetch a URL and return its text content.', {
    'type': 'object',
    'properties': {
      'url': {'type': 'string'},
    },
    'required': ['url'],
  }),
  ToolSpec(
    'update_tasks',
    'Maintain the visible task list for the current turn. Call it once when '
        'starting a multi-step job, then again as steps finish. Keep 2-8 short '
        'tasks; exactly one may be in_progress at a time.',
    {
      'type': 'object',
      'properties': {
        'tasks': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'title': {'type': 'string'},
              'status': {
                'type': 'string',
                'enum': ['pending', 'in_progress', 'completed'],
              },
            },
            'required': ['title', 'status'],
          },
        },
      },
      'required': ['tasks'],
    },
  ),
];

// ---------------------------------------------------------------------------
// Conversation
// ---------------------------------------------------------------------------

enum ChatRole { user, assistant, tool }

enum ToolStatus { proposed, running, done, denied, failed }

class ToolCallRecord {
  final String id;
  final String name;
  final Map<String, dynamic> args;
  ToolStatus status;
  String? output;
  int? exitCode;
  Duration? duration;
  String? diff;

  ToolCallRecord({
    required this.id,
    required this.name,
    required this.args,
    this.status = ToolStatus.proposed,
    this.output,
    this.exitCode,
    this.duration,
    this.diff,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'args': args,
        'status': status.name,
        'output': output,
        'exitCode': exitCode,
        'durationMs': duration?.inMilliseconds,
        'diff': diff,
      };

  factory ToolCallRecord.fromJson(Map<String, dynamic> json) => ToolCallRecord(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        args: (json['args'] as Map?)?.cast<String, dynamic>() ?? const {},
        status: ToolStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => ToolStatus.done,
        ),
        output: json['output'] as String?,
        exitCode: (json['exitCode'] as num?)?.toInt(),
        duration: json['durationMs'] == null
            ? null
            : Duration(milliseconds: (json['durationMs'] as num).toInt()),
        diff: json['diff'] as String?,
      );

  String get summary {
    switch (name) {
      case 'spawn_subagent':
        final tasks = args['tasks'];
        if (tasks is List) {
          final titles = <String>[];
          for (final task in tasks) {
            if (task is Map) {
              final title = task['title']?.toString();
              final prompt = task['prompt']?.toString() ?? '';
              titles.add(
                (title == null || title.isEmpty)
                    ? (prompt.length > 40
                        ? '${prompt.substring(0, 40)}…'
                        : prompt)
                    : title,
              );
            }
          }
          if (titles.isNotEmpty) return titles.join(' · ');
        }
        return 'subagent';
      case 'run_command':
        return args['CommandLine']?.toString() ?? '';
      case 'read_file':
      case 'write_file':
      case 'edit_file':
      case 'list_dir':
        return args['path']?.toString() ?? '';
      case 'grep':
        return '${args['pattern']} in ${args['path'] ?? '.'}';
      case 'web_fetch':
        return args['url']?.toString() ?? '';
      default:
        if (name.startsWith('mcp__')) {
          final preview = args.isEmpty ? '' : jsonEncode(args);
          return preview.length > 80 ? '${preview.substring(0, 80)}…' : preview;
        }
        return args.toString();
    }
  }
}

enum TaskStatus { pending, inProgress, completed }

class TaskItem {
  final String id;
  String title;
  TaskStatus status;

  TaskItem(
      {required this.id,
      required this.title,
      this.status = TaskStatus.pending});

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'status': status.name,
      };

  factory TaskItem.fromJson(Map<String, dynamic> json) => TaskItem(
        id: json['id'] as String? ?? uniqueId(),
        title: json['title'] as String? ?? '',
        status: TaskStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => TaskStatus.pending,
        ),
      );
}

/// Normalizes the `update_tasks` tool arguments into a bounded list. Invalid
/// entries are skipped rather than failing the whole call, and the status must
/// be one of the three known values.
List<TaskItem> parseTaskList(dynamic raw, {int limit = 12}) {
  if (raw is! List) return const [];
  final tasks = <TaskItem>[];
  for (final entry in raw) {
    if (tasks.length >= limit) break;
    if (entry is! Map) continue;
    final title = entry['title']?.toString().trim() ?? '';
    if (title.isEmpty) continue;
    final status = switch (entry['status']?.toString()) {
      'completed' => TaskStatus.completed,
      'in_progress' => TaskStatus.inProgress,
      _ => TaskStatus.pending,
    };
    tasks.add(TaskItem(id: uniqueId(), title: title, status: status));
  }
  return tasks;
}

/// An image (or other binary) attached to a user turn. Bytes are read from the
/// workspace at request time so conversations stay small; only the path and
/// mime type are persisted.
class Attachment {
  final String path;
  final String name;
  final String mime;

  const Attachment({
    required this.path,
    required this.name,
    this.mime = 'image/png',
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'name': name,
        'mime': mime,
      };

  factory Attachment.fromJson(Map<String, dynamic> json) => Attachment(
        path: json['path'] as String? ?? '',
        name: json['name'] as String? ?? '',
        mime: json['mime'] as String? ?? 'image/png',
      );
}

class ChatMessage {
  final String id;
  final ChatRole role;
  String text;
  String? thinking;
  List<ToolCallRecord> toolCalls;
  final DateTime createdAt;
  final String? modelLabel;
  bool isError;
  final String? toolCallId;
  final String? toolName;
  List<Attachment> attachments;

  ChatMessage({
    required this.id,
    required this.role,
    this.text = '',
    this.thinking,
    this.toolCalls = const [],
    DateTime? createdAt,
    this.modelLabel,
    this.isError = false,
    this.toolCallId,
    this.toolName,
    List<Attachment>? attachments,
  })  : createdAt = createdAt ?? DateTime.now(),
        attachments = attachments ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.name,
        'text': text,
        'thinking': thinking,
        'toolCalls': toolCalls.map((t) => t.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'modelLabel': modelLabel,
        'isError': isError,
        'toolCallId': toolCallId,
        'toolName': toolName,
        'attachments': attachments.map((a) => a.toJson()).toList(),
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String? ?? uniqueId(),
        role: ChatRole.values.firstWhere(
          (r) => r.name == json['role'],
          orElse: () => ChatRole.assistant,
        ),
        text: json['text'] as String? ?? '',
        thinking: json['thinking'] as String?,
        toolCalls: (json['toolCalls'] as List?)
                ?.map(
                  (e) => ToolCallRecord.fromJson(
                      (e as Map).cast<String, dynamic>()),
                )
                .toList() ??
            const [],
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        modelLabel: json['modelLabel'] as String?,
        isError: json['isError'] as bool? ?? false,
        toolCallId: json['toolCallId'] as String?,
        toolName: json['toolName'] as String?,
        attachments: (json['attachments'] as List?)
                ?.map((e) =>
                    Attachment.fromJson((e as Map).cast<String, dynamic>()))
                .toList() ??
            [],
      );
}

class CheckpointFile {
  /// Absolute path on disk at capture time.
  final String path;
  final bool existed;

  /// Full pre-image. `complete` is false when the file was too large or
  /// binary, in which case restore leaves it alone rather than corrupting it.
  final String content;
  final bool complete;

  const CheckpointFile({
    required this.path,
    required this.existed,
    this.content = '',
    this.complete = true,
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'existed': existed,
        'content': content,
        'complete': complete,
      };

  factory CheckpointFile.fromJson(Map<String, dynamic> json) => CheckpointFile(
        path: json['path'] as String? ?? '',
        existed: json['existed'] as bool? ?? false,
        content: json['content'] as String? ?? '',
        complete: json['complete'] as bool? ?? true,
      );
}

/// A restorable point in a conversation. Captured before mutating tool calls
/// so it contains the workspace pre-image plus the message index to rewind to.
class Checkpoint {
  final String id;
  final String label;
  final int messageIndex;
  final DateTime createdAt;
  final List<CheckpointFile> files;

  /// True when the captured batch included a shell command, whose side effects
  /// cannot be attributed to specific paths (a workspace snapshot is used).
  final bool workspaceSnapshot;

  Checkpoint({
    required this.id,
    required this.label,
    required this.messageIndex,
    required this.createdAt,
    List<CheckpointFile>? files,
    this.workspaceSnapshot = false,
  }) : files = files ?? [];

  int get byteSize => files.fold(0, (sum, file) => sum + file.content.length);

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'messageIndex': messageIndex,
        'createdAt': createdAt.toIso8601String(),
        'files': files.map((f) => f.toJson()).toList(),
        'workspaceSnapshot': workspaceSnapshot,
      };

  factory Checkpoint.fromJson(Map<String, dynamic> json) => Checkpoint(
        id: json['id'] as String? ?? uniqueId(),
        label: json['label'] as String? ?? 'Checkpoint',
        messageIndex: (json['messageIndex'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
        files: (json['files'] as List?)
                ?.map(
                  (e) => CheckpointFile.fromJson(
                      (e as Map).cast<String, dynamic>()),
                )
                .toList() ??
            [],
        workspaceSnapshot: json['workspaceSnapshot'] as bool? ?? false,
      );
}

enum ArtifactKind { code, markdown, image, html, json, data, other }

/// A file the agent (or the user, via the editor) produced or touched, shown in
/// the Artifacts panel with a preview. Paths are workspace-relative.
class Artifact {
  final String path;
  final ArtifactKind kind;
  final String title;
  final int bytes;
  final DateTime createdAt;
  final String sourceTool;
  bool pinned;

  Artifact({
    required this.path,
    required this.kind,
    required this.title,
    this.bytes = 0,
    DateTime? createdAt,
    this.sourceTool = '',
    this.pinned = false,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'path': path,
        'kind': kind.name,
        'title': title,
        'bytes': bytes,
        'createdAt': createdAt.toIso8601String(),
        'sourceTool': sourceTool,
        'pinned': pinned,
      };

  factory Artifact.fromJson(Map<String, dynamic> json) => Artifact(
        path: json['path'] as String? ?? '',
        kind: ArtifactKind.values.firstWhere(
          (k) => k.name == json['kind'],
          orElse: () => ArtifactKind.other,
        ),
        title: json['title'] as String? ?? '',
        bytes: (json['bytes'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        sourceTool: json['sourceTool'] as String? ?? '',
        pinned: json['pinned'] as bool? ?? false,
      );

  String get sizeLabel {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class Conversation {
  final String id;
  String title;
  final DateTime createdAt;
  DateTime updatedAt;
  String workspace;
  String modelLabel;
  final List<ChatMessage> messages;
  final List<Checkpoint> checkpoints;
  final List<Artifact> artifacts;
  final List<TaskItem> tasks;

  Conversation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.workspace,
    required this.modelLabel,
    List<ChatMessage>? messages,
    List<Checkpoint>? checkpoints,
    List<Artifact>? artifacts,
    List<TaskItem>? tasks,
  })  : messages = messages ?? [],
        checkpoints = checkpoints ?? [],
        artifacts = artifacts ?? [],
        tasks = tasks ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'workspace': workspace,
        'modelLabel': modelLabel,
        'messages': messages.map((m) => m.toJson()).toList(),
        'checkpoints': checkpoints.map((c) => c.toJson()).toList(),
        'artifacts': artifacts.map((a) => a.toJson()).toList(),
        'tasks': tasks.map((t) => t.toJson()).toList(),
      };

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
        id: json['id'] as String? ?? uniqueId(),
        title: json['title'] as String? ?? 'New conversation',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
            DateTime.now(),
        workspace: json['workspace'] as String? ?? '',
        modelLabel: json['modelLabel'] as String? ?? 'Gemini 3 Pro',
        messages: (json['messages'] as List?)
                ?.map(
                  (e) =>
                      ChatMessage.fromJson((e as Map).cast<String, dynamic>()),
                )
                .toList() ??
            [],
        checkpoints: (json['checkpoints'] as List?)
                ?.map(
                  (e) =>
                      Checkpoint.fromJson((e as Map).cast<String, dynamic>()),
                )
                .toList() ??
            [],
        artifacts: (json['artifacts'] as List?)
                ?.map(
                  (e) => Artifact.fromJson((e as Map).cast<String, dynamic>()),
                )
                .toList() ??
            [],
        tasks: (json['tasks'] as List?)
                ?.map((e) =>
                    TaskItem.fromJson((e as Map).cast<String, dynamic>()))
                .toList() ??
            [],
      );
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// MCP
// ---------------------------------------------------------------------------

/// A configured MCP server. Two transports are supported, matching what most
/// MCP servers ship with:
///
/// * `stdio` — spawn a local process and speak newline-delimited JSON-RPC over
///   stdin/stdout (the `npx -y @modelcontextprotocol/server-filesystem` style).
/// * `http` — streamable HTTP endpoint (POST JSON-RPC, SSE or JSON response).
class McpServerConfig {
  String name;
  String transport; // 'stdio' | 'http'
  String command;
  List<String> args;
  Map<String, String> env;
  String url;
  Map<String, String> headers;
  bool enabled;
  int timeoutMs;

  McpServerConfig({
    required this.name,
    this.transport = 'stdio',
    this.command = '',
    List<String>? args,
    Map<String, String>? env,
    this.url = '',
    Map<String, String>? headers,
    this.enabled = true,
    this.timeoutMs = 30000,
  })  : args = args ?? [],
        env = env ?? {},
        headers = headers ?? {};

  bool get isHttp => transport == 'http';

  bool get isValid =>
      name.trim().isNotEmpty &&
      (isHttp ? url.trim().isNotEmpty : command.trim().isNotEmpty);

  String get signature => [
        name,
        transport,
        command,
        args.join('\u0001'),
        env.entries.map((e) => '${e.key}=${e.value}').join('\u0001'),
        url,
        headers.entries.map((e) => '${e.key}=${e.value}').join('\u0001'),
        enabled.toString(),
        timeoutMs.toString(),
      ].join('\u0002');

  Map<String, dynamic> toJson() => {
        'name': name,
        'transport': transport,
        'command': command,
        'args': args,
        'env': env,
        'url': url,
        'headers': headers,
        'enabled': enabled,
        'timeoutMs': timeoutMs,
      };

  factory McpServerConfig.fromJson(Map<String, dynamic> json) =>
      McpServerConfig(
        name: json['name'] as String? ?? '',
        transport: json['transport'] as String? ?? 'stdio',
        command: json['command'] as String? ?? '',
        args: (json['args'] as List?)?.map((e) => e.toString()).toList() ?? [],
        env: (json['env'] as Map?)?.map(
              (k, v) => MapEntry(k.toString(), v.toString()),
            ) ??
            {},
        url: json['url'] as String? ?? '',
        headers: (json['headers'] as Map?)?.map(
              (k, v) => MapEntry(k.toString(), v.toString()),
            ) ??
            {},
        enabled: json['enabled'] as bool? ?? true,
        timeoutMs: (json['timeoutMs'] as num?)?.toInt() ?? 30000,
      );

  McpServerConfig copy() => McpServerConfig.fromJson(toJson());
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

class AppSettings {
  String geminiApiKey;
  String openaiApiKey;
  String openaiBaseUrl;
  String workspacePath;
  bool autoApproveTools;
  String defaultModelLabel;
  List<ModelInfo> customModels;
  List<McpServerConfig> mcpServers;
  bool checkpointsEnabled;
  int maxSubagentDepth;
  bool browserEnabled;
  bool browserHeadless;
  String browserExecutable;
  String globalRules;
  bool completionEnabled;

  AppSettings({
    this.geminiApiKey = '',
    this.openaiApiKey = '',
    this.openaiBaseUrl = 'https://api.openai.com/v1',
    this.workspacePath = '',
    this.autoApproveTools = false,
    this.defaultModelLabel = 'Gemini 3 Pro',
    List<ModelInfo>? customModels,
    List<McpServerConfig>? mcpServers,
    this.checkpointsEnabled = true,
    this.maxSubagentDepth = 2,
    this.browserEnabled = true,
    this.browserHeadless = true,
    this.browserExecutable = '',
    this.globalRules = '',
    this.completionEnabled = true,
  })  : customModels = customModels ?? [],
        mcpServers = mcpServers ?? [];

  Map<String, dynamic> toJson() => {
        'geminiApiKey': geminiApiKey,
        'openaiApiKey': openaiApiKey,
        'openaiBaseUrl': openaiBaseUrl,
        'workspacePath': workspacePath,
        'autoApproveTools': autoApproveTools,
        'defaultModelLabel': defaultModelLabel,
        'customModels': customModels.map((m) => m.toJson()).toList(),
        'mcpServers': mcpServers.map((s) => s.toJson()).toList(),
        'checkpointsEnabled': checkpointsEnabled,
        'maxSubagentDepth': maxSubagentDepth,
        'browserEnabled': browserEnabled,
        'browserHeadless': browserHeadless,
        'browserExecutable': browserExecutable,
        'globalRules': globalRules,
        'completionEnabled': completionEnabled,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        geminiApiKey: json['geminiApiKey'] as String? ?? '',
        openaiApiKey: json['openaiApiKey'] as String? ?? '',
        openaiBaseUrl:
            json['openaiBaseUrl'] as String? ?? 'https://api.openai.com/v1',
        workspacePath: json['workspacePath'] as String? ?? '',
        autoApproveTools: json['autoApproveTools'] as bool? ?? false,
        defaultModelLabel:
            json['defaultModelLabel'] as String? ?? 'Gemini 3 Pro',
        customModels: (json['customModels'] as List?)
                ?.map((e) =>
                    ModelInfo.fromJson((e as Map).cast<String, dynamic>()))
                .toList() ??
            [],
        mcpServers: (json['mcpServers'] as List?)
                ?.map((e) => McpServerConfig.fromJson(
                    (e as Map).cast<String, dynamic>()))
                .toList() ??
            [],
        checkpointsEnabled: json['checkpointsEnabled'] as bool? ?? true,
        maxSubagentDepth: (json['maxSubagentDepth'] as num?)?.toInt() ?? 2,
        browserEnabled: json['browserEnabled'] as bool? ?? true,
        browserHeadless: json['browserHeadless'] as bool? ?? true,
        browserExecutable: json['browserExecutable'] as String? ?? '',
        globalRules: json['globalRules'] as String? ?? '',
        completionEnabled: json['completionEnabled'] as bool? ?? true,
      );

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}

// ---------------------------------------------------------------------------

int _counter = 0;

String uniqueId() {
  _counter++;
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-$_counter';
}
