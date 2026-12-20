import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/services/browser.dart';
import '../../core/services/diagnostics.dart';
import '../../core/services/startup.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';
import '../hub/hub_error.dart';
import '../hub/hub_ui.dart';

/// Live view of the shared Chromium tab: a screenshot that accepts clicks, an
/// address bar, tab switching and the download feed.
Future<void> showBrowserPanel(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    builder: (context) => BrowserPanel(state: state),
  );
}

class BrowserPanel extends StatefulWidget {
  final AppState state;
  const BrowserPanel({super.key, required this.state});

  @override
  State<BrowserPanel> createState() => _BrowserPanelState();
}

class _BrowserPanelState extends State<BrowserPanel> {
  final TextEditingController _url = TextEditingController();
  List<BrowserTab> _tabs = const [];
  List<BrowserDownload> _downloads = const [];
  Uint8List? _preview;
  ({double width, double height}) _viewport = (width: 1280, height: 800);
  String? _error;
  Timer? _timer;
  bool _loading = true;
  bool _busy = false;
  bool _live = true;
  bool _showTabs = false;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(milliseconds: 2500), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _url.dispose();
    super.dispose();
  }

  Future<void> _tick() async {
    if (!AppActivity.active) return;
    if (!mounted || _busy) return;
    final session = state.browserSession;
    if (session == null || !_live) return;
    try {
      final bytes = await session.screenshotBytes();
      if (!mounted) return;
      setState(() => _preview = bytes);
    } catch (_) {
      // A navigation in flight can drop the frame; the next tick retries.
    }
  }

  Future<void> _refresh() async {
    final session = state.browserSession;
    if (session == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _tabs = const [];
        _downloads = const [];
        _preview = null;
        _error = state.browserError;
      });
      return;
    }
    try {
      final tabs = await session.tabs();
      final url = await session.currentUrl();
      final viewport = await session.viewportSize();
      final bytes = await session.screenshotBytes();
      if (!mounted) return;
      setState(() {
        _tabs = tabs;
        _downloads = List<BrowserDownload>.from(session.downloads);
        _preview = bytes;
        _viewport = viewport;
        _loading = false;
        _error = null;
      });
      if (_url.text.isEmpty && url.isNotEmpty && url != 'about:blank') {
        _url.text = url;
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _go() async {
    final raw = _url.text.trim();
    if (raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    final target = uri != null && uri.hasScheme ? raw : 'https://$raw';
    final session = state.browserSession;
    if (session == null) return;
    await _run(() async {
      await session.navigate(target);
      await session
          .waitFor(text: '', selector: 'body')
          .catchError((_) => 'ignored');
    });
  }

  Future<void> _newTab() async {
    final session = state.browserSession;
    if (session == null) return;
    await _run(() async {
      await session.newTab('');
    });
    _url.clear();
  }

  Future<void> _downloadsDir() async {
    final dir = state.settings.workspacePath.trim().isEmpty
        ? ''
        : '${state.settings.workspacePath}/.antigravity/downloads';
    if (dir.isEmpty || !mounted) return;
    // Downloads are staged and only moved here after approval; this button
    // just tells the user where approved files land.
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('Approved downloads are saved to $dir')),
    );
  }

  /// Compact shelf of recent downloads shown above the page preview.
  Widget _downloadShelf() {
    return Container(
      height: 34,
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      decoration: BoxDecoration(
        color: AgColors.surfaceHi,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AgColors.border),
      ),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Icon(Icons.download_outlined, size: 14, color: AgColors.accent),
          const SizedBox(width: 6),
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final download in _downloads)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Center(
                      child: Text(
                        '${download.label} · ${download.state}'
                        '${download.savedPath == null ? '' : ' → ${download.savedPath}'}'
                        '${download.state == 'completed' ? ' · ${download.sizeLabel}' : ''}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: download.state == 'denied'
                              ? AgColors.red
                              : AgColors.textDim,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _tapPreview(TapDownDetails details, double width) async {
    final session = state.browserSession;
    if (session == null) return;
    if (width <= 0) return;
    final x = details.localPosition.dx / width * _viewport.width;
    final y = details.localPosition.dy / width * _viewport.height;
    try {
      await session.clickAt(x, y);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
    unawaited(_tick());
  }

  @override
  Widget build(BuildContext context) {
    final session = state.browserSession;
    return Dialog(
      backgroundColor: AgColors.surface,
      insetPadding: const EdgeInsets.all(28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180, maxHeight: 820),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(session),
            Divider(height: 1, color: AgColors.border),
            if (_error != null) _errorBar(),
            if (session == null) _emptyState() else _browserBody(session),
          ],
        ),
      ),
    );
  }

  Widget _header(BrowserSession? session) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
      child: Row(
        children: [
          const Text(
            'Browser',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 10),
          Text(
            session == null
                ? 'not started'
                : '${_tabs.length} tab${_tabs.length == 1 ? '' : 's'}',
            style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
          ),
          const Spacer(),
          if (session != null)
            Row(
              children: [
                Text(
                  'Live',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textDim),
                ),
                const SizedBox(width: 4),
                Switch(
                  value: _live,
                  onChanged: (value) => setState(() => _live = value),
                ),
                const SizedBox(width: 4),
                IconSquareButton(
                  icon: _showTabs ? Icons.close_fullscreen : Icons.tab,
                  tooltip: _showTabs ? 'Hide tabs' : 'Tabs & downloads',
                  onPressed: () => setState(() => _showTabs = !_showTabs),
                ),
                const SizedBox(width: 4),
              ],
            ),
          IconSquareButton(
            icon: Icons.refresh,
            tooltip: 'Refresh',
            onPressed: _loading ? null : _refresh,
          ),
          IconSquareButton(
            icon: Icons.close,
            tooltip: 'Close',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _errorBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: HubErrorCard(
        error: ActionableError.fromMessage(_error!, context: 'browser'),
        logsPath: widget.state.settingsStore.storage.directoryPath ?? '',
        contextLabel: 'browser',
        onRetry: _refresh,
        compact: true,
      ),
    );
  }

  Widget _emptyState() {
    return Expanded(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'No browser session yet. It starts the first time a browser '
                'subagent needs a page, or you can start it now.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AgColors.textFaint),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _busy ? null : () => _run(state.ensureBrowser),
                style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
                child: const Text('Start browser'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _browserBody(BrowserSession session) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _previewPane()),
          if (_showTabs) ...[
            VerticalDivider(width: 1, color: AgColors.border),
            SizedBox(width: 320, child: _sidePane()),
          ],
        ],
      ),
    );
  }

  Widget _previewPane() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _url,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'https://…',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    prefixIcon: Icon(Icons.link, size: 16),
                  ),
                  style: const TextStyle(fontSize: 12),
                  onSubmitted: (_) => _go(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _busy ? null : _go,
                style: FilledButton.styleFrom(
                  backgroundColor: AgColors.accent,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Open', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 6),
              IconSquareButton(
                icon: Icons.add,
                tooltip: 'New tab',
                onPressed: _busy ? null : _newTab,
              ),
            ],
          ),
        ),
        if (_downloads.isNotEmpty) _downloadShelf(),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            decoration: BoxDecoration(
              color: AgColors.canvas,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AgColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _preview == null
                ? Center(
                    child: Text(
                      'No frame yet.',
                      style: TextStyle(fontSize: 12, color: AgColors.textFaint),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      return GestureDetector(
                        onTapDown: (details) => _tapPreview(details, width),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Image.memory(
                            _preview!,
                            gaplessPlayback: true,
                            fit: BoxFit.fitWidth,
                            width: width,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _sidePane() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
      children: [
        Row(
          children: [
            const Expanded(child: SectionLabel('Tabs')),
            IconSquareButton(
              icon: Icons.add,
              tooltip: 'New tab',
              onPressed: _busy ? null : _newTab,
            ),
          ],
        ),
        for (final tab in _tabs)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              tab.id == state.browserSession?.targetId
                  ? Icons.tab
                  : Icons.tab_unselected,
              size: 16,
              color: tab.id == state.browserSession?.targetId
                  ? AgColors.accent
                  : AgColors.textFaint,
            ),
            title: Text(
              tab.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5),
            ),
            subtitle: Text(
              tab.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: AgColors.textFaint),
            ),
            trailing: IconButton(
              tooltip: 'Close tab',
              iconSize: 16,
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      await state.browserSession?.closeTab(tab.id);
                    }),
              icon: const Icon(Icons.close),
            ),
            onTap: _busy
                ? null
                : () => _run(() async {
                    await state.browserSession?.selectTab(tab.id);
                  }),
          ),
        const SizedBox(height: 10),
        SectionLabel('Downloads (${_downloads.length})'),
        Row(
          children: [
            TextButton.icon(
              onPressed: _busy ? null : _downloadsDir,
              style: TextButton.styleFrom(
                foregroundColor: AgColors.textDim,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.download_outlined, size: 15),
              label: const Text(
                'Save to workspace',
                style: TextStyle(fontSize: 12),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: _busy ? null : () => _run(state.closeBrowser),
              style: TextButton.styleFrom(
                foregroundColor: AgColors.red,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Stop', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        if (_downloads.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'No downloads yet.',
              style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
            ),
          ),
        for (final download in _downloads)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              download.state == 'completed'
                  ? Icons.download_done
                  : Icons.downloading,
              size: 16,
              color: download.state == 'completed'
                  ? AgColors.green
                  : AgColors.amber,
            ),
            title: Text(
              download.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5),
            ),
            subtitle: Text(
              '${download.state} · ${download.sizeLabel}'
              '${download.savedPath == null ? '' : ' · ${download.savedPath}'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: AgColors.textFaint),
            ),
          ),
      ],
    );
  }
}

/// The right-panel browser: the same live Chromium tab as [BrowserPanel],
/// shown in place instead of in a dialog. The shipped hub opens Browser as a
/// tab inside its side panel; the page itself is rendered by a native web
/// view there, while this build paints the tab's live frame and forwards
/// clicks, so the Flutter process still embeds no webview.
class BrowserInline extends StatefulWidget {
  final AppState state;

  const BrowserInline({super.key, required this.state});

  @override
  State<BrowserInline> createState() => _BrowserInlineState();
}

class _BrowserInlineState extends State<BrowserInline> {
  final TextEditingController _url = TextEditingController();
  final FocusNode _urlFocus = FocusNode();
  Timer? _timer;
  Uint8List? _preview;
  ({double width, double height}) _viewport = (width: 1280, height: 800);
  String? _error;
  bool _loading = true;
  bool _busy = false;
  String? _requestedViewport;

  AppState get state => widget.state;
  BrowserSession? get session => state.browserSession;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(milliseconds: 1800), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _url.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  Future<void> _tick() async {
    if (!AppActivity.active) return;
    final live = session;
    if (!mounted || _busy || live == null) return;
    try {
      final bytes = await live.screenshotBytes();
      String? url;
      if (!_urlFocus.hasFocus) {
        try {
          url = await live.currentUrl();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _preview = bytes;
        if (url != null &&
            url.isNotEmpty &&
            url != 'about:blank' &&
            _url.text != url) {
          _url.text = url;
        }
      });
    } catch (_) {
      // A navigation in flight can drop a frame; the next tick retries.
    }
  }

  Future<void> _refresh() async {
    final live = session;
    if (live == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _preview = null;
        _error = state.browserError;
      });
      return;
    }
    try {
      final url = await live.currentUrl();
      final viewport = await live.viewportSize();
      final bytes = await live.screenshotBytes();
      if (!mounted) return;
      setState(() {
        _preview = bytes;
        _viewport = viewport;
        _loading = false;
        _error = null;
      });
      if (!_urlFocus.hasFocus &&
          url.isNotEmpty &&
          url != 'about:blank' &&
          _url.text != url) {
        _url.text = url;
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _go() async {
    final raw = _url.text.trim();
    if (raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    final target = uri != null && uri.hasScheme ? raw : 'https://$raw';
    final live = session;
    if (live == null) return;
    _urlFocus.unfocus();
    await _run(() async {
      await live.navigate(target);
      await Future<void>.delayed(const Duration(milliseconds: 350));
    });
  }

  Future<void> _tap(double x, double y, double width, double height) async {
    final live = session;
    if (live == null || width <= 0 || height <= 0) return;
    try {
      await live.clickAt(
        x / width * _viewport.width,
        y / height * _viewport.height,
      );
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
    unawaited(_tick());
  }

  void _syncViewport(double width, double height) {
    if (width < 50 || height < 50) return;
    final key = '${width.round()}x${height.round()}';
    if (_requestedViewport == key) return;
    _requestedViewport = key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final live = session;
      if (!mounted || live == null || _busy) return;
      try {
        await live.setViewport(width, height);
        final viewport = await live.viewportSize();
        final bytes = await live.screenshotBytes();
        if (!mounted) return;
        setState(() {
          _viewport = viewport;
          _preview = bytes;
          _loading = false;
        });
      } catch (_) {
        _requestedViewport = null;
      }
    });
  }

  Future<void> _downloads() async {
    final live = session;
    final list = live?.downloads ?? const <BrowserDownload>[];
    final base = state.settingsStore.storage.directoryPath ?? '';
    final dir = state.settings.workspacePath.trim().isEmpty
        ? ''
        : '${state.settings.workspacePath}/.antigravity/downloads';
    final summary = list.isEmpty
        ? 'No downloads yet.'
        : '${list.length} download${list.length == 1 ? '' : 's'} tracked.';
    final where = dir.isEmpty ? '' : '\nApproved downloads go to $dir';
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('$summary$where${base.isEmpty ? '' : ''}')),
    );
  }

  Future<void> _findInPage() async {
    final live = session;
    if (live == null) return;
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: HubColors.card,
        title: Text('Find in page', style: hubText(14)),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            style: hubText(13),
            decoration: const InputDecoration(hintText: 'Text to find'),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Find'),
          ),
        ],
      ),
    );
    controller.dispose();
    final query = text?.trim() ?? '';
    if (query.isEmpty) return;
    try {
      await live.evaluate('window.find(${_jsString(query)})');
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  static String _jsString(String value) =>
      '"${value.replaceAll(r'\\', r'\\\\').replaceAll('"', r'\"').replaceAll('\n', r'\n')}"';

  Future<void> _saveScreenshot() async {
    final live = session;
    if (live == null) return;
    try {
      final bytes = await live.screenshotBytes();
      final root = state.settings.workspacePath.trim();
      if (root.isEmpty) {
        if (mounted) setState(() => _preview = bytes);
        return;
      }
      final dir = Directory('$root/.antigravity/artifacts');
      await dir.create(recursive: true);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${dir.path}/browser-$stamp.png');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Screenshot saved to ${file.path}')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _openExternal() async {
    final raw = _url.text.trim();
    if (raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    final target = uri != null && uri.hasScheme ? raw : 'https://$raw';
    try {
      await state.openSystemBrowser(target);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = session;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(live),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
            child: HubErrorCard(
              error: ActionableError.fromMessage(_error!, context: 'browser'),
              logsPath: state.settingsStore.storage.directoryPath ?? '',
              contextLabel: 'browser',
              onRetry: _refresh,
              compact: true,
            ),
          ),
        Expanded(child: live == null ? _startState() : _frame()),
      ],
    );
  }

  Widget _toolbar(BrowserSession? live) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: HubColors.chrome,
        border: Border(bottom: BorderSide(color: HubColors.border)),
      ),
      child: Row(
        children: [
          HubIconButton(
            icon: Icons.arrow_back,
            size: 16,
            box: 28,
            tooltip: 'Back',
            onTap: _busy || live == null
                ? null
                : () => _run(() async {
                    await live.goBack();
                  }),
          ),
          HubIconButton(
            icon: Icons.arrow_forward,
            size: 16,
            box: 28,
            tooltip: 'Forward',
            onTap: _busy || live == null
                ? null
                : () => _run(() async {
                    await live.goForward();
                  }),
          ),
          HubIconButton(
            icon: Icons.refresh,
            size: 16,
            box: 28,
            tooltip: 'Reload',
            onTap: _busy || live == null
                ? null
                : () => _run(() async {
                    await live.reload();
                  }),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: 30,
              decoration: BoxDecoration(
                color: HubColors.input,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: HubColors.border),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  Icon(Icons.tune, size: 14, color: HubColors.textDim),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _url,
                      focusNode: _urlFocus,
                      style: hubText(12.5, color: HubColors.textBody),
                      cursorColor: HubColors.text,
                      onSubmitted: (_) => _go(),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: 'Search or enter a URL',
                        hintStyle: hubText(12.5, color: HubColors.textFaint),
                        contentPadding: const EdgeInsets.symmetric(vertical: 7),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
          HubIconButton(
            icon: Icons.download_outlined,
            size: 16,
            box: 28,
            tooltip: 'Downloads',
            onTap: _downloads,
          ),
          HubIconButton(
            icon: Icons.search,
            size: 16,
            box: 28,
            tooltip: 'Find in page',
            onTap: _busy || live == null ? null : _findInPage,
          ),
          HubIconButton(
            icon: Icons.photo_camera_outlined,
            size: 16,
            box: 28,
            tooltip: 'Screenshot',
            onTap: _busy || live == null ? null : _saveScreenshot,
          ),
          HubIconButton(
            icon: Icons.open_in_new,
            size: 16,
            box: 28,
            tooltip: 'Open in default browser',
            onTap: _openExternal,
          ),
        ],
      ),
    );
  }

  Widget _startState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.public, size: 28, color: HubColors.textFaint),
            const SizedBox(height: 10),
            Text('Browser session', style: hubText(13.5)),
            const SizedBox(height: 5),
            Text(
              'Navigate a live Chromium tab without leaving the side panel.',
              textAlign: TextAlign.center,
              style: hubText(11.5, color: HubColors.textDim),
            ),
            const SizedBox(height: 12),
            HubGhostButton(
              label: _busy ? 'Starting.' : 'Start browser',
              onTap: _busy ? null : () => _run(state.ensureBrowser),
            ),
          ],
        ),
      ),
    );
  }

  Widget _frame() {
    return Container(
      color: HubColors.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _syncViewport(constraints.maxWidth, constraints.maxHeight);
          if (_loading) {
            return const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          if (_preview == null) {
            return Center(
              child: Text(
                'No frame yet.',
                style: hubText(11.5, color: HubColors.textFaint),
              ),
            );
          }
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => _tap(
              details.localPosition.dx,
              details.localPosition.dy,
              width,
              height,
            ),
            child: Image.memory(
              _preview!,
              width: width,
              height: height,
              gaplessPlayback: true,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
            ),
          );
        },
      ),
    );
  }
}
