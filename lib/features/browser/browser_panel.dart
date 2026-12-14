import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/services/browser.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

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
      await session.waitFor(text: '', selector: 'body').catchError(
        (_) => 'ignored',
      );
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
    if (dir.isEmpty) return;
    final session = state.browserSession;
    if (session == null) return;
    await _run(() => session.setDownloadDir(dir));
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
            const Divider(height: 1, color: AgColors.border),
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
            style: const TextStyle(fontSize: 11.5, color: AgColors.textFaint),
          ),
          const Spacer(),
          if (session != null)
            Row(
              children: [
                const Text(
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
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      color: AgColors.red.withValues(alpha: 0.12),
      child: Text(
        _error!,
        style: const TextStyle(fontSize: 11.5, color: AgColors.red),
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
              const Text(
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
            const VerticalDivider(width: 1, color: AgColors.border),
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
                    ? const Center(
                        child: Text(
                          'No frame yet.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AgColors.textFaint,
                          ),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final width = constraints.maxWidth;
                          return GestureDetector(
                            onTapDown: (details) =>
                                _tapPreview(details, width),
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
              style: const TextStyle(fontSize: 11, color: AgColors.textFaint),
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
          const Padding(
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
              '${download.state} · ${download.sizeLabel}',
              style: const TextStyle(fontSize: 11, color: AgColors.textFaint),
            ),
          ),
      ],
    );
  }
}
