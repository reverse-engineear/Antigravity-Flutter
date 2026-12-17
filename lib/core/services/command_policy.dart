/// Command risk classification.
///
/// The agent can run shell commands, so "is this one normal development work
/// or something that can destroy the machine, rewrite history, or fetch and
/// execute remote code?" has to be answered *before* execution, from the
/// command text alone. The classifier is deliberately conservative: a false
/// positive costs one approval click, a false negative costs a filesystem.
///
/// This is not a sandbox. It is the approval gate that sits in front of one.
library;

enum CommandRisk {
  /// Reads, builds, tests, installs dependencies inside the workspace.
  safe,

  /// Changes files inside the workspace, e.g. `rm -rf build`.
  mutating,

  /// Can destroy data outside the workspace, escalate privileges, rewrite
  /// published history, or run unvetted remote code.
  destructive,
}

class CommandAssessment {
  final CommandRisk risk;
  final List<String> reasons;

  const CommandAssessment(this.risk, [this.reasons = const []]);

  bool get needsExplicitApproval => risk == CommandRisk.destructive;

  String describe() {
    if (reasons.isEmpty) return risk.name;
    return '${risk.name}: ${reasons.join('; ')}';
  }
}

class _Rule {
  final RegExp pattern;
  final CommandRisk risk;
  final String reason;
  const _Rule(this.pattern, this.risk, this.reason);
}

class CommandPolicy {
  /// Absolute paths that are never safe to delete recursively. Anything under
  /// the workspace is judged separately by [assess].
  static final List<RegExp> _systemRoots = [
    RegExp(r'^/(?:\s|$)'),
    RegExp(r'^/\*'),
    RegExp(r'^/etc(?:\s|/|$)'),
    RegExp(r'^/usr(?:\s|/|$)'),
    RegExp(r'^/bin(?:\s|/|$)'),
    RegExp(r'^/sbin(?:\s|/|$)'),
    RegExp(r'^/lib(?:64)?(?:\s|/|$)'),
    RegExp(r'^/boot(?:\s|/|$)'),
    RegExp(r'^/dev(?:\s|/|$)'),
    RegExp(r'^/proc(?:\s|/|$)'),
    RegExp(r'^/sys(?:\s|/|$)'),
    RegExp(r'^/var(?:\s|/|$)'),
    RegExp(r'^/home(?:\s|/|$)'),
    RegExp(r'^/root(?:\s|/|$)'),
    RegExp(r'^\$HOME'),
    RegExp(r'^~(?:\s|/|$)'),
    RegExp(r'^\.\.(?:\s|/|$)'),
  ];

  static final List<_Rule> _rules = [
    _Rule(
      RegExp(r'\b(?:mkfs(?:\.\w+)?|fdisk|parted|wipefs|blkdiscard)\b'),
      CommandRisk.destructive,
      'formats or repartitions a disk',
    ),
    _Rule(
      RegExp(r'\bdd\b[^\n]*\bof\s*=\s*/dev/'),
      CommandRisk.destructive,
      'writes raw bytes to a device',
    ),
    _Rule(
      RegExp(r'>\s*/dev/(?:sd|nvme|mmcblk|vd|hd)'),
      CommandRisk.destructive,
      'writes to a block device',
    ),
    _Rule(
      RegExp(r'\b(?:shutdown|reboot|halt|poweroff)\b'),
      CommandRisk.destructive,
      'shuts down or reboots the machine',
    ),
    _Rule(
      RegExp(r'\binit\s+[06]\b'),
      CommandRisk.destructive,
      'changes the machine run level',
    ),
    _Rule(
      RegExp(r':\s*\(\s*\)\s*\{[^}]*:\s*\|\s*:'),
      CommandRisk.destructive,
      'fork bomb',
    ),
    _Rule(
      RegExp(r'\bkill(?:all)?\s+(?:-9\s+)?-1\b'),
      CommandRisk.destructive,
      'signals every process',
    ),
    _Rule(
      RegExp(r'\bsudo\b|\bdoas\b|\bsu\s+-?\s*root\b'),
      CommandRisk.destructive,
      'requests root privileges',
    ),
    _Rule(
      RegExp(r'\b(?:curl|wget)\b[^\n|]*\|\s*(?:sudo\s+)?(?:ba|z|k|da)?sh\b'),
      CommandRisk.destructive,
      'pipes remote content into a shell',
    ),
    _Rule(
      RegExp(
        r'\b(?:curl|wget)\b[^\n]*(?:-o|--output)\s*(?:/etc/|/usr/|/bin/|/boot/)',
      ),
      CommandRisk.destructive,
      'downloads into a system directory',
    ),
    _Rule(
      RegExp(r'\bchmod\s+(?:-R\s+)?(?:777|a\+rwx)\s+/(?:\s|$)'),
      CommandRisk.destructive,
      'makes the whole filesystem writable',
    ),
    _Rule(
      RegExp(r'\bchown\s+-R\s+[^\s]+\s+/(?:\s|$)'),
      CommandRisk.destructive,
      'changes ownership of the whole filesystem',
    ),
    _Rule(
      RegExp(r'\bgit\s+push\b[^\n]*(?:--force\b|\s-f\b|--force-with-lease)'),
      CommandRisk.destructive,
      'rewrites published git history',
    ),
    _Rule(
      RegExp(r'\bgit\s+reset\s+--hard\b'),
      CommandRisk.destructive,
      'discards uncommitted work',
    ),
    _Rule(
      RegExp(r'\bgit\s+clean\s+-[a-z]*[fdx]'),
      CommandRisk.destructive,
      'deletes untracked files',
    ),
    _Rule(
      RegExp(r'\b(?:drop\s+database|truncate\s+table|drop\s+table)\b',
          caseSensitive: false),
      CommandRisk.destructive,
      'drops database data',
    ),
    _Rule(
      RegExp(r'\b(?:shred|wipe)\s+-[a-z]*\s+\S'),
      CommandRisk.destructive,
      'irreversibly erases files',
    ),
    _Rule(
      RegExp(r'\brm\s+(?:-[a-zA-Z]*[rR][a-zA-Z]*\s+)+(?:--\s+)?[^\s]'),
      CommandRisk.mutating,
      'recursive delete',
    ),
  ];

  /// Classifies [command]. [workspace] lets a recursive delete inside the
  /// project count as ordinary cleanup while the same command aimed at `/`,
  /// `~` or another absolute tree still requires explicit approval.
  static CommandAssessment assess(String command, {String? workspace}) {
    final source = command.trim();
    if (source.isEmpty) return const CommandAssessment(CommandRisk.safe);
    final reasons = <String>[];
    var risk = CommandRisk.safe;

    void raise(CommandRisk next, String reason) {
      if (reasons.contains(reason)) return;
      reasons.add(reason);
      if (next.index > risk.index) risk = next;
    }

    for (final rule in _rules) {
      if (rule.pattern.hasMatch(source)) raise(rule.risk, rule.reason);
    }

    // A recursive delete is only destructive when its target is outside the
    // workspace. `rm -rf build` inside a project is normal.
    final rm = RegExp(
      r'\brm\s+((?:-[a-zA-Z]+\s+)*)([^\s;|&]+)',
      caseSensitive: false,
    );
    for (final match in rm.allMatches(source)) {
      final target = (match.group(2) ?? '').trim();
      if (target.isEmpty || target.startsWith('-')) continue;
      if (_isOutsideWorkspace(target, workspace)) {
        raise(
          CommandRisk.destructive,
          'recursive delete outside the workspace ($target)',
        );
      }
    }

    // Writes redirected into system paths.
    final redirect = RegExp(r'>>?\s*(/[^\s;|&]+)');
    for (final match in redirect.allMatches(source)) {
      final target = match.group(1) ?? '';
      if (target.startsWith('/dev/')) continue; // /dev/null and friends
      if (_isOutsideWorkspace(target, workspace)) {
        raise(
          CommandRisk.mutating,
          'writes outside the workspace ($target)',
        );
      }
    }

    if (risk == CommandRisk.safe && _mentionsWorkspaceWrite(source)) {
      risk = CommandRisk.mutating;
    }
    return CommandAssessment(risk, reasons);
  }

  static bool _mentionsWorkspaceWrite(String command) {
    final mutators = RegExp(
      r'(?:^|[;&|]\s*)(?:rm|mv|cp|mkdir|touch|truncate|tee|sed\s+-i'
      r'|npm\s+(?:i|install|ci|run)|pip\s+install|dart\s+pub\s+get'
      r'|flutter\s+(?:build|pub)|cargo\s+(?:build|test)|make'
      r'|git\s+(?:add|commit|checkout|switch|merge|rebase|apply))\b',
    );
    return mutators.hasMatch(command);
  }

  static bool _isOutsideWorkspace(String target, String? workspace) {
    final value = target.trim().replaceAll('\\', '/');
    if (value.isEmpty) return false;
    final absolute = value.startsWith('/') ||
        value.startsWith('~') ||
        RegExp(r'^\$HOME\b').hasMatch(value) ||
        value == '..' ||
        value.startsWith('../');
    if (!absolute) return false;
    if (workspace == null || workspace.trim().isEmpty) return true;
    final root = workspace.trim().replaceAll('\\', '/').replaceAll(
          RegExp(r'/+$'),
          '',
        );
    if (root.isEmpty) return true;
    if (value.startsWith(r'$HOME') || value.startsWith('~')) return true;
    if (value == root || value.startsWith('$root/')) return false;
    // `rm -rf ..` from the workspace root escapes it.
    return true;
  }
}
