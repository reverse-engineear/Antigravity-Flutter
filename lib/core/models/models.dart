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

/// FreeAI OpenAI-compatible endpoint defaults.
const String kFreeAiBaseUrl = 'https://www.freeai.com/api/v1';
const String kFreeAiDefaultModelId = 'auto/coding:free';
const String kFreeAiDefaultModelLabel = 'Auto: best free for coding';

/// Built-in catalog. Real API ids, so a configured key actually works.
const List<ModelInfo> kBuiltinModels = [
  ModelInfo(
    label: kFreeAiDefaultModelLabel,
    modelId: kFreeAiDefaultModelId,
    provider: 'openai',
    group: 'FreeAI',
    contextTokens: 128000,
    maxTokensUntilCompaction: 96000,
    baseUrl: kFreeAiBaseUrl,
  ),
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
];

/// Human-readable provider/group name shown to the left of a model label.
String modelProviderName(ModelInfo model) {
  final group = model.group.trim();
  if (group.isNotEmpty) return group;
  return model.provider == 'gemini' ? 'Gemini' : 'OpenAI-compatible';
}

/// Provider-qualified display name, e.g. `FreeAI/Auto: best free for coding`.
String modelQualifiedName(ModelInfo model) =>
    '${modelProviderName(model)}/${model.label}';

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

/// Semantic version shown in Settings and compared by the update checker.
const String kAppVersion = '0.10.0';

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

/// The autonomous project pipeline: requirement → plan → parallel code
/// generation → install → build → test → repair → verify → deliver. It runs
/// real commands and writes a stage-by-stage report into the workspace.
const ToolSpec kDevPipelineSpec = ToolSpec(
  'run_dev_pipeline',
  'Build a complete, working project from a requirement in this workspace. '
      'Runs the full loop by itself: requirement analysis, architecture, task '
      'decomposition, parallel code generation by delegated workers, dependency '
      'installation, a real build, real tests, automatic repair of compiler and '
      'test errors, final verification and a written report. Use this for "build '
      'me an app" requests instead of writing files one at a time; it reports '
      'every stage and stops if it cannot make progress.',
  {
    'type': 'object',
    'properties': {
      'title': {'type': 'string', 'description': 'Short project name.'},
      'brief': {
        'type': 'string',
        'description':
            'What the project must do, including the stack and any acceptance '
            'criteria.',
      },
      'platform': {
        'type': 'string',
        'enum': ['auto', 'flutter', 'node', 'python', 'android'],
        'description': 'Target platform, or auto to let the planner decide.',
      },
      'smoke_command': {
        'type': 'string',
        'description':
            'Optional command that proves the app runs, e.g. a CLI invocation '
            'or a scripted check. Long-running servers are skipped.',
      },
      'smoke_expect': {
        'type': 'string',
        'description': 'Substring the smoke command output must contain.',
      },
    },
    'required': ['title', 'brief'],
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
    {'type': 'object', 'properties': <String, dynamic>{}},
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
    {'type': 'object', 'properties': <String, dynamic>{}},
  ),
  ToolSpec(
    'browser_wait',
    'Wait until a selector exists or a text fragment appears in the page body.',
    {
      'type': 'object',
      'properties': {
        'selector': {'type': 'string'},
        'text': {'type': 'string'},
        'timeout_ms': {'type': 'integer'},
      },
    },
  ),
  ToolSpec(
    'browser_scroll',
    'Scroll the page or a scrollable element by a pixel delta.',
    {
      'type': 'object',
      'properties': {
        'selector': {'type': 'string'},
        'delta_y': {'type': 'number'},
        'delta_x': {'type': 'number'},
      },
    },
  ),
  ToolSpec(
    'browser_hover',
    'Move the real pointer over the first element matching a selector.',
    {
      'type': 'object',
      'properties': {
        'selector': {'type': 'string'},
      },
      'required': ['selector'],
    },
  ),
  ToolSpec(
    'browser_select',
    'Set a <select> element to a value and fire input/change events.',
    {
      'type': 'object',
      'properties': {
        'selector': {'type': 'string'},
        'value': {'type': 'string'},
      },
      'required': ['selector', 'value'],
    },
  ),
  ToolSpec(
    'browser_network',
    'List recent network requests with status, method, URL and resource type.',
    {'type': 'object', 'properties': <String, dynamic>{}},
  ),
  ToolSpec(
    'browser_tabs',
    'List every open browser tab with its index, title, URL and id.',
    {'type': 'object', 'properties': <String, dynamic>{}},
  ),
  ToolSpec(
    'browser_new_tab',
    'Open a new tab, make it active, and optionally navigate it to a URL.',
    {
      'type': 'object',
      'properties': {
        'url': {'type': 'string'},
      },
    },
  ),
  ToolSpec(
    'browser_select_tab',
    'Switch the active tab by 1-based index, title, URL or tab id.',
    {
      'type': 'object',
      'properties': {
        'tab': {'type': 'string'},
      },
      'required': ['tab'],
    },
  ),
  ToolSpec(
    'browser_close_tab',
    'Close a tab by 1-based index, title, URL or tab id.',
    {
      'type': 'object',
      'properties': {
        'tab': {'type': 'string'},
      },
      'required': ['tab'],
    },
  ),
  ToolSpec(
    'browser_downloads',
    'Return downloads started in this browser session and their state.',
    {'type': 'object', 'properties': <String, dynamic>{}},
  ),
  ToolSpec(
    'browser_upload',
    'Attach real local files to a file input matching a CSS selector.',
    {
      'type': 'object',
      'properties': {
        'selector': {'type': 'string'},
        'files': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': 'Absolute paths.',
        },
      },
      'required': ['selector', 'files'],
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
  ToolSpec(
    'view_file',
    'View a file with numbered lines. Same as read_file; the shipped client '
        'uses this name for the same operation.',
    {
      'type': 'object',
      'properties': {
        'path': {'type': 'string'},
        'start_line': {'type': 'integer'},
        'end_line': {'type': 'integer'},
      },
      'required': ['path'],
    },
  ),
  ToolSpec(
    'ask_question',
    'Ask the user a question and wait for the answer. Use only when a decision '
        'cannot be inferred from the workspace or the request.',
    {
      'type': 'object',
      'properties': {
        'question': {'type': 'string'},
        'options': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': 'Suggested answers. Omit for free-form input.',
        },
      },
      'required': ['question'],
    },
  ),
  ToolSpec(
    'update_steps',
    'Alias for update_tasks used by the shipped agent: keep the visible step '
        'list current.',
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
                'enum': ['pending', 'in_progress', 'done'],
              },
            },
            'required': ['title'],
          },
        },
      },
      'required': ['tasks'],
    },
  ),
  ToolSpec(
    'finish',
    'Call once when the task is complete and no further work remains.',
    {
      'type': 'object',
      'properties': {
        'summary': {'type': 'string'},
      },
    },
  ),
  ToolSpec(
    'code_action',
    'Apply a mechanical code action to a workspace file. Supported actions: '
        '"format" (dart format, prettier, gofmt, rustfmt, black) and '
        '"organize_imports" for Dart.',
    {
      'type': 'object',
      'properties': {
        'path': {'type': 'string'},
        'action': {
          'type': 'string',
          'enum': ['format', 'organize_imports'],
        },
      },
      'required': ['path', 'action'],
    },
  ),
  ToolSpec(
    'lsp_rename',
    'Rename a symbol across the workspace through the language server. Pass '
        'apply: false (default) for a diff preview; apply: true writes the '
        'edits and records a checkpoint first. line and column are 1-based.',
    {
      'type': 'object',
      'properties': {
        'path': {'type': 'string'},
        'line': {'type': 'integer'},
        'column': {'type': 'integer'},
        'new_name': {'type': 'string'},
        'apply': {'type': 'boolean'},
      },
      'required': ['path', 'line', 'column', 'new_name'],
    },
  ),
  ToolSpec(
    'repo_map',
    'Show the workspace repository map of top-level symbols, or rank symbols '
        'relevant to a query for context selection. Omit query for an overview.',
    {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
        'limit': {'type': 'integer'},
      },
    },
  ),
  ToolSpec(
    'semantic_search',
    'Search the workspace using the opt-in local embedding index (requires '
        'enabling Semantic search index and an embedding model in Settings).',
    {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
        'limit': {'type': 'integer'},
      },
      'required': ['query'],
    },
  ),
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
  ToolSpec(
    'list_dir',
    'List files and directories under a path. In a multi-root workspace an '
        'optional root id/name scopes the listing; otherwise roots are listed.',
    {
      'type': 'object',
      'properties': {
        'path': {'type': 'string'},
        'root': {'type': 'string'},
      },
      'required': ['path'],
    },
  ),
  ToolSpec(
    'grep',
    'Search file contents in the workspace with a regular expression. In a '
        'multi-root workspace an optional root id/name scopes the search; '
        'otherwise every root is searched.',
    {
      'type': 'object',
      'properties': {
        'pattern': {'type': 'string'},
        'path': {'type': 'string'},
        'root': {'type': 'string'},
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
    'find',
    'Find files by glob pattern (for example `*.dart`, `test_*.py`) under the '
        'workspace or a subdirectory. In a multi-root workspace an optional '
        'root id/name scopes the search; otherwise every root is searched.',
    {
      'type': 'object',
      'properties': {
        'pattern': {'type': 'string'},
        'path': {'type': 'string'},
        'root': {'type': 'string'},
      },
      'required': ['pattern'],
    },
  ),
  ToolSpec(
    'sed',
    'Edit a file surgically: replace every regex match, or replace a line '
        'range with new text. Prefer this over rewriting a whole file.',
    {
      'type': 'object',
      'properties': {
        'path': {'type': 'string'},
        'pattern': {'type': 'string'},
        'replacement': {'type': 'string'},
        'start_line': {'type': 'integer'},
        'end_line': {'type': 'integer'},
      },
      'required': ['path'],
    },
  ),
  ToolSpec(
    'list_resources',
    'List MCP resources and prompt templates exposed by connected servers.',
    {'type': 'object', 'properties': {}},
  ),
  ToolSpec(
    'read_resource',
    'Read one MCP resource by URI or name and return its text contents.',
    {
      'type': 'object',
      'properties': {
        'uri': {'type': 'string'},
      },
      'required': ['uri'],
    },
  ),
  ToolSpec(
    'get_prompt',
    'Expand an MCP prompt template into messages for this conversation.',
    {
      'type': 'object',
      'properties': {
        'name': {'type': 'string'},
        'arguments': {'type': 'object'},
      },
      'required': ['name'],
    },
  ),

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

/// Tools that depend on app services rather than the filesystem runner: web
/// access, image generation, notebooks, workflows, custom agents, messaging,
/// scheduling, permissions and memory. The agent loop routes them to the
/// automation hub.
const List<ToolSpec> kAutomationToolSpecs = [
  ToolSpec(
    'search_web',
    'Search the web and return ranked results with URLs and snippets. Use it '
        'for current information, then read_url_content on the best result.',
    {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
        'limit': {'type': 'integer'},
      },
      'required': ['query'],
    },
  ),
  ToolSpec(
    'read_url_content',
    'Fetch a web page and return its readable text with scripts and markup '
        'removed.',
    {
      'type': 'object',
      'properties': {
        'url': {'type': 'string'},
        'max_chars': {'type': 'integer'},
      },
      'required': ['url'],
    },
  ),
  ToolSpec(
    'generate_image',
    'Generate an image from a text prompt and save it as a workspace artifact.',
    {
      'type': 'object',
      'properties': {
        'prompt': {'type': 'string'},
        'size': {'type': 'string'},
        'label': {'type': 'string'},
      },
      'required': ['prompt'],
    },
  ),
  ToolSpec(
    'notebook_execution',
    'Execute the code cells of a Jupyter notebook (.ipynb) with the local '
        'Python interpreter and return the combined output.',
    {
      'type': 'object',
      'properties': {
        'path': {'type': 'string'},
        'max_cells': {'type': 'integer'},
      },
      'required': ['path'],
    },
  ),
  ToolSpec(
    'run_workflow',
    'Run a Python workflow in an isolated directory. Supply the script as '
        '`code`, optional support files, and a timeout in seconds.',
    {
      'type': 'object',
      'properties': {
        'code': {'type': 'string'},
        'files': {'type': 'object'},
        'timeout_seconds': {'type': 'integer'},
      },
      'required': ['code'],
    },
  ),
  ToolSpec(
    'define_subagent',
    'Create or update a reusable subagent definition (name, description, tools '
        'and instructions) that spawn_subagent can invoke by name.',
    {
      'type': 'object',
      'properties': {
        'id': {'type': 'string'},
        'name': {'type': 'string'},
        'description': {'type': 'string'},
        'instructions': {'type': 'string'},
        'tools': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      'required': ['name', 'instructions'],
    },
  ),
  ToolSpec(
    'manage_subagents',
    'List, inspect or delete custom subagent definitions.',
    {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['list', 'show', 'delete'],
        },
        'id': {'type': 'string'},
      },
      'required': ['action'],
    },
  ),
  ToolSpec(
    'send_message',
    'Leave a message for the user in the Inbox and raise a desktop '
        'notification. Use it to report results of scheduled or background work.',
    {
      'type': 'object',
      'properties': {
        'title': {'type': 'string'},
        'body': {'type': 'string'},
        'kind': {
          'type': 'string',
          'enum': ['note', 'result', 'alert'],
        },
      },
      'required': ['title'],
    },
  ),
  ToolSpec(
    'schedule',
    'Schedule a prompt to run later, once or on a repeating interval. `when` '
        'accepts an ISO timestamp or a relative delay such as `10m`, `2h`, `3d`.',
    {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['create', 'list', 'cancel'],
        },
        'prompt': {'type': 'string'},
        'when': {'type': 'string'},
        'recurrence': {
          'type': 'string',
          'enum': ['once', 'hourly', 'daily', 'weekly'],
        },
        'title': {'type': 'string'},
        'id': {'type': 'string'},
      },
      'required': ['action'],
    },
  ),
  ToolSpec(
    'ask_permission',
    'Ask the user for a durable permission grant (or denial) for a scope such '
        'as `fs.write:/path`, `command:npm` or `mcp:github`, so later calls do '
        'not prompt again.',
    {
      'type': 'object',
      'properties': {
        'scope': {'type': 'string'},
        'reason': {'type': 'string'},
        'persistent': {'type': 'boolean'},
      },
      'required': ['scope', 'reason'],
    },
  ),
  ToolSpec(
    'list_permissions',
    'List stored permission grants and recent permission decisions.',
    {'type': 'object', 'properties': {}},
  ),
  ToolSpec(
    'remember',
    'Store a durable fact about this workspace or the user for later '
        'conversations. Recall happens automatically when relevant.',
    {
      'type': 'object',
      'properties': {
        'text': {'type': 'string'},
        'scope': {
          'type': 'string',
          'enum': ['workspace', 'global', 'conversation'],
        },
        'tags': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      'required': ['text'],
    },
  ),
  ToolSpec('recall', 'Search stored memories for facts relevant to a query.', {
    'type': 'object',
    'properties': {
      'query': {'type': 'string'},
      'limit': {'type': 'integer'},
    },
    'required': ['query'],
  }),
  ToolSpec(
    'computer_status',
    'Report whether this desktop supports computer use and which driver is '
        'active.',
    {'type': 'object', 'properties': {}},
  ),
  ToolSpec(
    'computer_screenshot',
    'Capture the whole desktop into the workspace artifacts folder.',
    {'type': 'object', 'properties': {}},
  ),
  ToolSpec(
    'computer_move',
    'Move the desktop pointer to absolute screen coordinates.',
    {
      'type': 'object',
      'properties': {
        'x': {'type': 'integer'},
        'y': {'type': 'integer'},
      },
      'required': ['x', 'y'],
    },
  ),
  ToolSpec(
    'computer_click',
    'Click the desktop at absolute screen coordinates. Always asks first.',
    {
      'type': 'object',
      'properties': {
        'x': {'type': 'integer'},
        'y': {'type': 'integer'},
        'button': {
          'type': 'string',
          'enum': ['left', 'right', 'middle'],
        },
      },
      'required': ['x', 'y'],
    },
  ),
  ToolSpec(
    'computer_type',
    'Type text into the focused desktop window. Always asks first.',
    {
      'type': 'object',
      'properties': {
        'text': {'type': 'string'},
      },
      'required': ['text'],
    },
  ),
  ToolSpec(
    'computer_key',
    'Press a key or chord such as `ctrl+s` in the focused window.',
    {
      'type': 'object',
      'properties': {
        'key': {'type': 'string'},
      },
      'required': ['key'],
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

  TaskItem({
    required this.id,
    required this.title,
    this.status = TaskStatus.pending,
  });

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

  Map<String, dynamic> toJson() => {'path': path, 'name': name, 'mime': mime};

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
  int? thinkingDurationMs;
  int? durationMs;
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
    this.thinkingDurationMs,
    this.durationMs,
    this.toolCalls = const [],
    DateTime? createdAt,
    this.modelLabel,
    this.isError = false,
    this.toolCallId,
    this.toolName,
    List<Attachment>? attachments,
  }) : createdAt = createdAt ?? DateTime.now(),
       attachments = attachments ?? [];

  Map<String, dynamic> toJson() => {
    'id': id,
    'role': role.name,
    'text': text,
    'thinking': thinking,
    'thinkingDurationMs': thinkingDurationMs,
    'durationMs': durationMs,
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
    thinkingDurationMs: (json['thinkingDurationMs'] as num?)?.toInt(),
    durationMs: (json['durationMs'] as num?)?.toInt(),
    toolCalls:
        (json['toolCalls'] as List?)
            ?.map(
              (e) =>
                  ToolCallRecord.fromJson((e as Map).cast<String, dynamic>()),
            )
            .toList() ??
        const [],
    createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
    modelLabel: json['modelLabel'] as String?,
    isError: json['isError'] as bool? ?? false,
    toolCallId: json['toolCallId'] as String?,
    toolName: json['toolName'] as String?,
    attachments:
        (json['attachments'] as List?)
            ?.map(
              (e) => Attachment.fromJson((e as Map).cast<String, dynamic>()),
            )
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
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    files:
        (json['files'] as List?)
            ?.map(
              (e) =>
                  CheckpointFile.fromJson((e as Map).cast<String, dynamic>()),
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
  bool pinned;
  bool unread;
  bool archived;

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
    this.pinned = false,
    this.unread = false,
    this.archived = false,
  }) : messages = messages ?? [],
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
    'pinned': pinned,
    'unread': unread,
    'archived': archived,
  };

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
    id: json['id'] as String? ?? uniqueId(),
    title: json['title'] as String? ?? 'New conversation',
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    updatedAt:
        DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
    workspace: json['workspace'] as String? ?? '',
    modelLabel: json['modelLabel'] as String? ?? 'Gemini 3 Pro',
    pinned: json['pinned'] as bool? ?? false,
    unread: json['unread'] as bool? ?? false,
    archived: json['archived'] as bool? ?? false,
    messages:
        (json['messages'] as List?)
            ?.map(
              (e) => ChatMessage.fromJson((e as Map).cast<String, dynamic>()),
            )
            .toList() ??
        [],
    checkpoints:
        (json['checkpoints'] as List?)
            ?.map(
              (e) => Checkpoint.fromJson((e as Map).cast<String, dynamic>()),
            )
            .toList() ??
        [],
    artifacts:
        (json['artifacts'] as List?)
            ?.map((e) => Artifact.fromJson((e as Map).cast<String, dynamic>()))
            .toList() ??
        [],
    tasks:
        (json['tasks'] as List?)
            ?.map((e) => TaskItem.fromJson((e as Map).cast<String, dynamic>()))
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

  /// Tool names this server may expose (tool's own name or namespaced form).
  /// Empty means every tool the server lists.
  List<String> allowedTools;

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
    List<String>? allowedTools,
  }) : args = args ?? [],
       env = env ?? {},
       headers = headers ?? {},
       allowedTools = allowedTools ?? [];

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
    allowedTools.join('\u0001'),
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
    'allowedTools': allowedTools,
  };

  factory McpServerConfig.fromJson(Map<String, dynamic> json) =>
      McpServerConfig(
        name: json['name'] as String? ?? '',
        transport: json['transport'] as String? ?? 'stdio',
        command: json['command'] as String? ?? '',
        args: (json['args'] as List?)?.map((e) => e.toString()).toList() ?? [],
        env:
            (json['env'] as Map?)?.map(
              (k, v) => MapEntry(k.toString(), v.toString()),
            ) ??
            {},
        url: json['url'] as String? ?? '',
        headers:
            (json['headers'] as Map?)?.map(
              (k, v) => MapEntry(k.toString(), v.toString()),
            ) ??
            {},
        enabled: json['enabled'] as bool? ?? true,
        timeoutMs: (json['timeoutMs'] as num?)?.toInt() ?? 30000,
        allowedTools: [
          for (final item in (json['allowedTools'] as List? ?? const []))
            if (item.toString().trim().isNotEmpty) item.toString().trim(),
        ],
      );

  McpServerConfig copy() => McpServerConfig.fromJson(toJson());
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

/// A project shown in the hub sidebar. The clone keeps one folder per project,
/// matching the shipped app's "Local" project mode.
class ProjectInfo {
  String id;
  String name;
  String path;
  bool archived;

  ProjectInfo({
    required this.id,
    required this.name,
    required this.path,
    this.archived = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'path': path,
    'archived': archived,
  };

  factory ProjectInfo.fromJson(Map<String, dynamic> json) => ProjectInfo(
    id: json['id'] as String? ?? uniqueId(),
    name: json['name'] as String? ?? '',
    path: json['path'] as String? ?? '',
    archived: json['archived'] as bool? ?? false,
  );

  ProjectInfo copy() => ProjectInfo.fromJson(toJson());
}

/// An extra folder mounted alongside the primary workspace root (AGT-20).
/// Search can target one root or all of them; rule files in each root are
/// injected with a root-qualified label.
class WorkspaceRoot {
  String id;
  String name;
  String path;

  WorkspaceRoot({required this.id, required this.name, required this.path});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'path': path};

  factory WorkspaceRoot.fromJson(Map<String, dynamic> json) => WorkspaceRoot(
    id: json['id'] as String? ?? uniqueId(),
    name: json['name'] as String? ?? '',
    path: json['path'] as String? ?? '',
  );

  WorkspaceRoot copy() => WorkspaceRoot.fromJson(toJson());
}

/// A named shell configuration for the terminal panel. An empty [shell] uses
/// the process `$SHELL` (or `COMSPEC` on Windows); an empty [cwd] starts in the
/// active workspace.
class TerminalProfile {
  String id;
  String name;
  String shell;
  String cwd;
  Map<String, String> env;

  TerminalProfile({
    required this.id,
    required this.name,
    this.shell = '',
    this.cwd = '',
    Map<String, String>? env,
  }) : env = env ?? {};

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'shell': shell,
    'cwd': cwd,
    'env': env,
  };

  factory TerminalProfile.fromJson(Map<String, dynamic> json) {
    final raw = json['env'];
    final env = <String, String>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final key = entry.key.toString().trim();
        if (key.isEmpty) continue;
        env[key] = entry.value?.toString() ?? '';
      }
    }
    return TerminalProfile(
      id: json['id'] as String? ?? uniqueId(),
      name: json['name'] as String? ?? 'Profile',
      shell: json['shell'] as String? ?? '',
      cwd: json['cwd'] as String? ?? '',
      env: env,
    );
  }

  TerminalProfile copy() => TerminalProfile.fromJson(toJson());

  /// Parses `KEY=value` lines for the profile editor. Blank lines, comments
  /// and entries without `=` are ignored; surrounding quotes are removed.
  static Map<String, String> parseEnv(String text) {
    final result = <String, String>{};
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final split = line.indexOf('=');
      if (split <= 0) continue;
      final key = line.substring(0, split).trim();
      if (key.isEmpty) continue;
      var value = line.substring(split + 1).trim();
      if (value.length >= 2 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1);
      }
      result[key] = value;
    }
    return result;
  }

  String get envText {
    final lines =
        env.entries.map((entry) => '${entry.key}=${entry.value}').toList()
          ..sort();
    return lines.join('\n');
  }
}

/// A terminal tab remembered across launches. The shell itself is not
/// restored; the tab is recreated with its profile and starting directory.
class TerminalTabSnapshot {
  final String title;
  final String profileId;
  final String cwd;

  const TerminalTabSnapshot({
    required this.title,
    this.profileId = '',
    this.cwd = '',
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'profileId': profileId,
    'cwd': cwd,
  };

  factory TerminalTabSnapshot.fromJson(Map<String, dynamic> json) =>
      TerminalTabSnapshot(
        title: json['title'] as String? ?? 'shell',
        profileId: json['profileId'] as String? ?? '',
        cwd: json['cwd'] as String? ?? '',
      );
}

class AppSettings {
  String geminiApiKey;
  String openaiApiKey;
  String openaiBaseUrl;

  /// Extra credentials keyed by model label. A model with an entry here uses
  /// that key instead of the global provider key, so several endpoints can be
  /// configured at once (one subscription per model, for example).
  Map<String, String> modelApiKeys;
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

  /// Per-domain browser policy for agent runs: one host pattern per line or
  /// comma (same syntax as the egress allowlist). Blocked wins; a non-empty
  /// allow list restricts navigation to matching hosts.
  String browserAllowedDomains;
  String browserBlockedDomains;

  /// Off by default: every launch uses a clean temporary Chromium profile.
  /// Turning this on reuses [browserProfileDir] (default
  /// `<workspace>/.antigravity/browser-profile`), keeping cookies and logins.
  bool browserPersistentProfile;
  String browserProfileDir;

  /// Browser network configuration (EDT-13). Empty [browserProxy] follows the
  /// egress proxy; proxy/basic-auth passwords are stored in the credential
  /// vault and stripped from settings.json when a vault is active.
  String browserProxy;
  String browserProxyUsername;
  String browserProxyPassword;
  String browserBasicAuthHosts;
  String browserBasicAuthUsername;
  String browserBasicAuthPassword;

  /// Chromium AutoSelectCertificateForUrls patterns (one http(s) origin per
  /// line) and an optional issuer common-name filter for client certificates.
  String browserClientCertificateUrls;
  String browserClientCertificateIssuer;
  String globalRules;
  bool completionEnabled;
  bool formatOnSave;
  String updateManifestUrl;

  /// Update channel: `stable` sees only stable releases, `beta` opts into
  /// prereleases. Stored as a string so an unknown value from a future build
  /// loads without losing settings; `normalizedUpdateChannel` guards it.
  String updateChannel;

  /// Model label per task role (`planner`, `editor`, `summarizer`). An absent
  /// or empty entry means "use the selected model".
  Map<String, String> taskModels;

  /// Extra models tried, in order, after `modelFallbackLabel` when a provider
  /// keeps failing with a retryable error.
  List<String> modelFallbackChain;

  /// Workspace-relative path of the rule pack whose model binding is in force.
  /// Empty means every rule file is injected and no pack model is used.
  String activeRulePack;

  /// Whether the user (or the model picker) chose [activeRulePack] explicitly.
  /// When false, loading a workspace adopts a pack written for the selected
  /// model; when true, clearing the pack in the Rules panel stays cleared.
  bool rulePackPinned;
  String workspaceKind;
  String workspaceHost;
  String workspaceDistro;
  String workspaceContainer;

  /// Hub projects and the folder currently active.
  List<ProjectInfo> projects;
  String activeProjectId;

  /// Extra workspace roots mounted beside [workspacePath] for monorepo or
  /// multi-folder work. Their rules are loaded per root and workspace search
  /// can be scoped to any root or all of them.
  List<WorkspaceRoot> extraWorkspaceRoots;

  /// Settings > General > Interface Layout.
  String interfaceLayout;

  /// Antigravity 2.42 sidebar layout, matching the desktop app's
  /// `projectsGroupBy` / sort controls. `sidebarGroupBy` is one of `status`
  /// (flat Idle list, the shipped default), `project`, `repo`, `environment`
  /// or `none`. `sidebarSortBy` is `updated`, `created` or `title`.
  String sidebarGroupBy;
  String sidebarSortBy;
  bool sidebarArchivedOnly;

  /// False until the first-run setup wizard finishes. An existing settings file
  /// without the key is treated as complete, so upgrades do not replay setup.
  bool onboardingComplete;

  /// Give each general subagent its own git worktree on a branch, reviewed
  /// and merged from the Agent manager. Falls back to the shared workspace
  /// outside git repositories.
  bool subagentWorktrees;

  /// Opt-in local semantic index (AGT-05). Off by default: no embeddings are
  /// requested and no index file is written until enabled explicitly.
  bool semanticIndexEnabled;

  /// Model id used for embeddings (`POST <openaiBaseUrl>/embeddings`).
  String embeddingModel;

  /// Mirrors the OS reduced-motion preference into `MediaQueryData`
  /// `disableAnimations` for the whole app.
  bool reduceMotion;

  /// `''` (not decided yet), `'granted'` or `'denied'`. This build sends no
  /// telemetry or crash uploads; the choice is recorded and gates any future
  /// opt-in diagnostics.
  String telemetryConsent;

  /// Terminal profiles and the last used one. Empty id means the built-in
  /// shell. `restoreTerminalTabs` recreates tabs (not sessions) next launch.
  List<TerminalProfile> terminalProfiles;
  String terminalProfileId;
  bool restoreTerminalTabs;
  List<TerminalTabSnapshot> terminalTabSnapshots;

  /// Settings > Application.
  bool automaticUpdates;
  bool keepInMenuBar;
  bool preventSleep;
  String interfaceLanguage;

  /// Settings > Appearance. `system`, `light` or `dark`.
  String themeMode;

  /// `default` or `strong`; raises text and outline contrast.
  String uiContrast;

  /// A platform font family, or `System` for the default.
  String uiFont;

  /// Base UI size in logical pixels; applied as a text scale (13 = 1.0x).
  int uiFontSize;

  /// Settings > Shortcuts. Action id -> key combination, for the remappable
  /// hub shortcuts in `services/shortcuts.dart`. Actions without an entry use
  /// their shipped default, so adding a default later still reaches the user.
  Map<String, String> shortcutOverrides;

  /// Settings > Notifications.
  bool notificationsEnabled;
  bool notificationSounds;
  double notificationVolume;

  /// Workspace search skips these extra names/globs (comma or newline
  /// separated), on top of the built-in directory list.
  String searchIgnoreRules;

  /// Security hardening.
  /// `auto` probes for bubblewrap, `bwrap` requires it, `rlimit` only applies
  /// resource limits, `off` runs commands unsandboxed.
  String commandSandbox;
  bool sandboxAllowNetwork;

  /// Egress policy (Settings > General > Network access rules).
  bool egressBlockByDefault;
  String egressAllowedHosts;
  String egressAllowedTools;
  String egressProxy;
  bool requireApprovalForDangerous;
  bool redactSensitiveOutput;

  /// Mask credential-shaped values found in files the agent reads, not just
  /// files with a sensitive name. The file on disk is never changed.
  bool scanFileSecrets;

  /// Hard spend ceilings. Zero means unlimited; see [BudgetLimits].
  int sessionTokenBudget;
  double sessionCostBudget;
  int turnTokenBudget;

  /// Gateway reliability.
  int gatewayMaxAttempts;
  int gatewayTimeoutSeconds;
  String modelFallbackLabel;
  bool allowModelFallback;

  /// Crash recovery.
  bool resumeInterruptedRuns;

  /// Run the project's own test command once after a turn that changed files,
  /// before the agent declares itself done.
  bool selfCheckOnFinish;

  /// Release/update verification.
  String updatePublicKey;
  bool updateRequireSignature;

  /// Recorded credential backend name, for the Settings read-out.
  String secretsBackend;

  AppSettings({
    this.geminiApiKey = '',
    this.openaiApiKey = '',
    this.openaiBaseUrl = kFreeAiBaseUrl,
    Map<String, String>? modelApiKeys,
    this.workspacePath = '',
    this.autoApproveTools = true,
    this.defaultModelLabel = kFreeAiDefaultModelLabel,
    List<ModelInfo>? customModels,
    List<McpServerConfig>? mcpServers,
    this.checkpointsEnabled = true,
    this.maxSubagentDepth = 2,
    this.browserEnabled = true,
    this.browserHeadless = true,
    this.browserExecutable = '',
    this.browserAllowedDomains = '',
    this.browserBlockedDomains = '',
    this.browserPersistentProfile = false,
    this.browserProfileDir = '',
    this.browserProxy = '',
    this.browserProxyUsername = '',
    this.browserProxyPassword = '',
    this.browserBasicAuthHosts = '',
    this.browserBasicAuthUsername = '',
    this.browserBasicAuthPassword = '',
    this.browserClientCertificateUrls = '',
    this.browserClientCertificateIssuer = '',
    this.globalRules = '',
    this.completionEnabled = true,
    this.formatOnSave = true,
    this.updateManifestUrl = '',
    this.updateChannel = 'stable',
    Map<String, String>? taskModels,
    List<String>? modelFallbackChain,
    this.activeRulePack = '',
    this.rulePackPinned = false,
    this.workspaceKind = 'local',
    this.workspaceHost = '',
    this.workspaceDistro = '',
    this.workspaceContainer = '',
    List<ProjectInfo>? projects,
    this.activeProjectId = '',
    List<WorkspaceRoot>? extraWorkspaceRoots,
    this.interfaceLayout = 'Software Engineering',
    this.sidebarGroupBy = 'status',
    this.sidebarSortBy = 'updated',
    this.sidebarArchivedOnly = false,
    this.onboardingComplete = false,
    this.subagentWorktrees = true,
    this.semanticIndexEnabled = false,
    this.embeddingModel = '',
    this.reduceMotion = false,
    this.telemetryConsent = '',
    List<TerminalProfile>? terminalProfiles,
    this.terminalProfileId = '',
    this.restoreTerminalTabs = true,
    List<TerminalTabSnapshot>? terminalTabSnapshots,
    this.automaticUpdates = true,
    this.keepInMenuBar = false,
    this.preventSleep = false,
    this.interfaceLanguage = 'System default',
    this.themeMode = 'dark',
    this.uiContrast = 'default',
    this.uiFont = 'System',
    this.uiFontSize = 14,
    Map<String, String>? shortcutOverrides,
    this.notificationsEnabled = true,
    this.notificationSounds = true,
    this.notificationVolume = 0.6,
    this.searchIgnoreRules = '',
    this.commandSandbox = 'auto',
    this.sandboxAllowNetwork = true,
    this.egressBlockByDefault = false,
    this.egressAllowedHosts = '',
    this.egressAllowedTools = 'web_fetch,browser',
    this.egressProxy = '',
    this.requireApprovalForDangerous = false,
    this.redactSensitiveOutput = true,
    this.scanFileSecrets = true,
    this.sessionTokenBudget = 0,
    this.sessionCostBudget = 0,
    this.turnTokenBudget = 0,
    this.gatewayMaxAttempts = 4,
    this.gatewayTimeoutSeconds = 180,
    this.modelFallbackLabel = '',
    this.allowModelFallback = false,
    this.resumeInterruptedRuns = true,
    this.selfCheckOnFinish = false,
    this.updatePublicKey = '',
    this.updateRequireSignature = false,
    this.secretsBackend = '',
  }) : shortcutOverrides = shortcutOverrides ?? {},
       customModels = customModels ?? [],
       mcpServers = mcpServers ?? [],
       modelApiKeys = modelApiKeys ?? {},
       taskModels = taskModels ?? {},
       modelFallbackChain = modelFallbackChain ?? [],
       terminalProfiles = terminalProfiles ?? [],
       terminalTabSnapshots = terminalTabSnapshots ?? [],
       projects = projects ?? [],
       extraWorkspaceRoots = extraWorkspaceRoots ?? [];

  Map<String, dynamic> toJson() => {
    'geminiApiKey': geminiApiKey,
    'openaiApiKey': openaiApiKey,
    'openaiBaseUrl': openaiBaseUrl,
    'modelApiKeys': modelApiKeys,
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
    'browserAllowedDomains': browserAllowedDomains,
    'browserBlockedDomains': browserBlockedDomains,
    'browserPersistentProfile': browserPersistentProfile,
    'browserProfileDir': browserProfileDir,
    'browserProxy': browserProxy,
    'browserProxyUsername': browserProxyUsername,
    'browserProxyPassword': browserProxyPassword,
    'browserBasicAuthHosts': browserBasicAuthHosts,
    'browserBasicAuthUsername': browserBasicAuthUsername,
    'browserBasicAuthPassword': browserBasicAuthPassword,
    'browserClientCertificateUrls': browserClientCertificateUrls,
    'browserClientCertificateIssuer': browserClientCertificateIssuer,
    'globalRules': globalRules,
    'completionEnabled': completionEnabled,
    'formatOnSave': formatOnSave,
    'updateManifestUrl': updateManifestUrl,
    'updateChannel': updateChannel,
    'taskModels': taskModels,
    'modelFallbackChain': modelFallbackChain,
    'activeRulePack': activeRulePack,
    'rulePackPinned': rulePackPinned,
    'workspaceKind': workspaceKind,
    'workspaceHost': workspaceHost,
    'workspaceDistro': workspaceDistro,
    'workspaceContainer': workspaceContainer,
    'projects': projects.map((p) => p.toJson()).toList(),
    'activeProjectId': activeProjectId,
    'extraWorkspaceRoots': extraWorkspaceRoots.map((r) => r.toJson()).toList(),
    'interfaceLayout': interfaceLayout,
    'sidebarGroupBy': sidebarGroupBy,
    'sidebarSortBy': sidebarSortBy,
    'sidebarArchivedOnly': sidebarArchivedOnly,
    'onboardingComplete': onboardingComplete,
    'subagentWorktrees': subagentWorktrees,
    'semanticIndexEnabled': semanticIndexEnabled,
    'embeddingModel': embeddingModel,
    'reduceMotion': reduceMotion,
    'telemetryConsent': telemetryConsent,
    'terminalProfiles': terminalProfiles.map((p) => p.toJson()).toList(),
    'terminalProfileId': terminalProfileId,
    'restoreTerminalTabs': restoreTerminalTabs,
    'terminalTabSnapshots': terminalTabSnapshots
        .map((t) => t.toJson())
        .toList(),
    'automaticUpdates': automaticUpdates,
    'keepInMenuBar': keepInMenuBar,
    'preventSleep': preventSleep,
    'interfaceLanguage': interfaceLanguage,
    'themeMode': themeMode,
    'uiContrast': uiContrast,
    'uiFont': uiFont,
    'uiFontSize': uiFontSize,
    'shortcutOverrides': shortcutOverrides,
    'notificationsEnabled': notificationsEnabled,
    'notificationSounds': notificationSounds,
    'notificationVolume': notificationVolume,
    'searchIgnoreRules': searchIgnoreRules,
    'commandSandbox': commandSandbox,
    'sandboxAllowNetwork': sandboxAllowNetwork,
    'egressBlockByDefault': egressBlockByDefault,
    'egressAllowedHosts': egressAllowedHosts,
    'egressAllowedTools': egressAllowedTools,
    'egressProxy': egressProxy,
    'requireApprovalForDangerous': requireApprovalForDangerous,
    'redactSensitiveOutput': redactSensitiveOutput,
    'scanFileSecrets': scanFileSecrets,
    'sessionTokenBudget': sessionTokenBudget,
    'sessionCostBudget': sessionCostBudget,
    'turnTokenBudget': turnTokenBudget,
    'gatewayMaxAttempts': gatewayMaxAttempts,
    'gatewayTimeoutSeconds': gatewayTimeoutSeconds,
    'modelFallbackLabel': modelFallbackLabel,
    'allowModelFallback': allowModelFallback,
    'resumeInterruptedRuns': resumeInterruptedRuns,
    'selfCheckOnFinish': selfCheckOnFinish,
    'updatePublicKey': updatePublicKey,
    'updateRequireSignature': updateRequireSignature,
    'secretsBackend': secretsBackend,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    geminiApiKey: json['geminiApiKey'] as String? ?? '',
    openaiApiKey: json['openaiApiKey'] as String? ?? '',
    openaiBaseUrl: json['openaiBaseUrl'] as String? ?? kFreeAiBaseUrl,
    modelApiKeys:
        (json['modelApiKeys'] as Map?)?.map(
          (key, value) => MapEntry('$key', '$value'),
        ) ??
        <String, String>{},
    workspacePath: json['workspacePath'] as String? ?? '',
    autoApproveTools: json['autoApproveTools'] as bool? ?? true,
    defaultModelLabel:
        json['defaultModelLabel'] as String? ?? kFreeAiDefaultModelLabel,
    customModels:
        (json['customModels'] as List?)
            ?.map((e) => ModelInfo.fromJson((e as Map).cast<String, dynamic>()))
            .toList() ??
        [],
    mcpServers:
        (json['mcpServers'] as List?)
            ?.map(
              (e) =>
                  McpServerConfig.fromJson((e as Map).cast<String, dynamic>()),
            )
            .toList() ??
        [],
    checkpointsEnabled: json['checkpointsEnabled'] as bool? ?? true,
    maxSubagentDepth: (json['maxSubagentDepth'] as num?)?.toInt() ?? 2,
    browserEnabled: json['browserEnabled'] as bool? ?? true,
    browserHeadless: json['browserHeadless'] as bool? ?? true,
    browserExecutable: json['browserExecutable'] as String? ?? '',
    browserAllowedDomains: json['browserAllowedDomains'] as String? ?? '',
    browserBlockedDomains: json['browserBlockedDomains'] as String? ?? '',
    browserPersistentProfile:
        json['browserPersistentProfile'] as bool? ?? false,
    browserProfileDir: json['browserProfileDir'] as String? ?? '',
    browserProxy: json['browserProxy'] as String? ?? '',
    browserProxyUsername: json['browserProxyUsername'] as String? ?? '',
    browserProxyPassword: json['browserProxyPassword'] as String? ?? '',
    browserBasicAuthHosts: json['browserBasicAuthHosts'] as String? ?? '',
    browserBasicAuthUsername: json['browserBasicAuthUsername'] as String? ?? '',
    browserBasicAuthPassword: json['browserBasicAuthPassword'] as String? ?? '',
    browserClientCertificateUrls:
        json['browserClientCertificateUrls'] as String? ?? '',
    browserClientCertificateIssuer:
        json['browserClientCertificateIssuer'] as String? ?? '',
    globalRules: json['globalRules'] as String? ?? '',
    completionEnabled: json['completionEnabled'] as bool? ?? true,
    formatOnSave: json['formatOnSave'] as bool? ?? true,
    updateManifestUrl: json['updateManifestUrl'] as String? ?? '',
    updateChannel: switch (json['updateChannel']) {
      'beta' => 'beta',
      _ => 'stable',
    },
    taskModels: {
      for (final entry in (json['taskModels'] as Map? ?? {}).entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    },
    modelFallbackChain: [
      for (final label in (json['modelFallbackChain'] as List? ?? []))
        if (label is String && label.trim().isNotEmpty) label,
    ],
    activeRulePack: json['activeRulePack'] as String? ?? '',
    rulePackPinned: json['rulePackPinned'] as bool? ?? false,
    workspaceKind: json['workspaceKind'] as String? ?? 'local',
    workspaceHost: json['workspaceHost'] as String? ?? '',
    workspaceDistro: json['workspaceDistro'] as String? ?? '',
    workspaceContainer: json['workspaceContainer'] as String? ?? '',
    projects:
        (json['projects'] as List?)
            ?.map(
              (e) => ProjectInfo.fromJson((e as Map).cast<String, dynamic>()),
            )
            .toList() ??
        [],
    activeProjectId: json['activeProjectId'] as String? ?? '',
    extraWorkspaceRoots:
        (json['extraWorkspaceRoots'] as List?)
            ?.map(
              (e) => WorkspaceRoot.fromJson((e as Map).cast<String, dynamic>()),
            )
            .where((root) => root.path.trim().isNotEmpty)
            .toList() ??
        [],
    interfaceLayout:
        json['interfaceLayout'] as String? ?? 'Software Engineering',
    sidebarGroupBy: switch (json['sidebarGroupBy']) {
      'project' ||
      'repo' ||
      'environment' ||
      'none' => json['sidebarGroupBy'] as String,
      _ => 'status',
    },
    sidebarSortBy: switch (json['sidebarSortBy']) {
      'created' || 'title' => json['sidebarSortBy'] as String,
      _ => 'updated',
    },
    sidebarArchivedOnly: json['sidebarArchivedOnly'] as bool? ?? false,
    onboardingComplete: json['onboardingComplete'] as bool? ?? true,
    subagentWorktrees: json['subagentWorktrees'] as bool? ?? true,
    semanticIndexEnabled: json['semanticIndexEnabled'] as bool? ?? false,
    embeddingModel: json['embeddingModel'] as String? ?? '',
    reduceMotion: json['reduceMotion'] as bool? ?? false,
    telemetryConsent: json['telemetryConsent'] as String? ?? '',
    terminalProfiles: [
      for (final item in (json['terminalProfiles'] as List? ?? const []))
        if (item is Map) TerminalProfile.fromJson(item.cast<String, dynamic>()),
    ],
    terminalProfileId: json['terminalProfileId'] as String? ?? '',
    restoreTerminalTabs: json['restoreTerminalTabs'] as bool? ?? true,
    terminalTabSnapshots: [
      for (final item in (json['terminalTabSnapshots'] as List? ?? const []))
        if (item is Map)
          TerminalTabSnapshot.fromJson(item.cast<String, dynamic>()),
    ],
    automaticUpdates: json['automaticUpdates'] as bool? ?? true,
    keepInMenuBar: json['keepInMenuBar'] as bool? ?? false,
    preventSleep: json['preventSleep'] as bool? ?? false,
    interfaceLanguage: json['interfaceLanguage'] as String? ?? 'System default',
    themeMode: json['themeMode'] as String? ?? 'dark',
    uiContrast: json['uiContrast'] as String? ?? 'default',
    uiFont: json['uiFont'] as String? ?? 'System',
    uiFontSize: (json['uiFontSize'] as num?)?.toInt() ?? 14,
    shortcutOverrides:
        (json['shortcutOverrides'] as Map?)?.map(
          (key, value) => MapEntry('$key', '$value'),
        ) ??
        <String, String>{},
    notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
    notificationSounds: json['notificationSounds'] as bool? ?? true,
    notificationVolume: (json['notificationVolume'] as num?)?.toDouble() ?? 0.6,
    searchIgnoreRules: json['searchIgnoreRules'] as String? ?? '',
    commandSandbox: json['commandSandbox'] as String? ?? 'auto',
    sandboxAllowNetwork: json['sandboxAllowNetwork'] as bool? ?? true,
    egressBlockByDefault: json['egressBlockByDefault'] as bool? ?? false,
    egressAllowedHosts: json['egressAllowedHosts'] as String? ?? '',
    egressAllowedTools:
        json['egressAllowedTools'] as String? ?? 'web_fetch,browser',
    egressProxy: json['egressProxy'] as String? ?? '',
    requireApprovalForDangerous:
        json['requireApprovalForDangerous'] as bool? ?? false,
    redactSensitiveOutput: json['redactSensitiveOutput'] as bool? ?? true,
    scanFileSecrets: json['scanFileSecrets'] as bool? ?? true,
    sessionTokenBudget: (json['sessionTokenBudget'] as num?)?.toInt() ?? 0,
    sessionCostBudget: (json['sessionCostBudget'] as num?)?.toDouble() ?? 0,
    turnTokenBudget: (json['turnTokenBudget'] as num?)?.toInt() ?? 0,
    gatewayMaxAttempts: (json['gatewayMaxAttempts'] as num?)?.toInt() ?? 4,
    gatewayTimeoutSeconds:
        (json['gatewayTimeoutSeconds'] as num?)?.toInt() ?? 180,
    modelFallbackLabel: json['modelFallbackLabel'] as String? ?? '',
    allowModelFallback: json['allowModelFallback'] as bool? ?? false,
    resumeInterruptedRuns: json['resumeInterruptedRuns'] as bool? ?? true,
    selfCheckOnFinish: json['selfCheckOnFinish'] as bool? ?? false,
    updatePublicKey: json['updatePublicKey'] as String? ?? '',
    updateRequireSignature: json['updateRequireSignature'] as bool? ?? false,
    secretsBackend: json['secretsBackend'] as String? ?? '',
  );

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}

// ---------------------------------------------------------------------------

int _counter = 0;

String uniqueId() {
  _counter++;
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-$_counter';
}
