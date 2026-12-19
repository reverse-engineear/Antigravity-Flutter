import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// TOCTOU-safe file access for local workspace paths (SEC-06).
///
/// On Linux the path is opened atomically relative to a directory fd of the
/// workspace root with `openat2(RESOLVE_BENEATH | RESOLVE_NO_MAGICLINKS)` plus
/// `O_NOFOLLOW` on the final component. If the kernel/libc lacks `openat2`,
/// every parent component is walked with `openat(O_DIRECTORY | O_NOFOLLOW)`
/// and the final component is opened with `O_NOFOLLOW` — never a check-then-use
/// on a path string. Other platforms keep the Dart path-containment check in
/// `workspace.dart`.
class PathGuardResult {
  final Uint8List? bytes;
  final String? error;

  const PathGuardResult(this.bytes, this.error);

  bool get ok => error == null;
}

final class _OpenHow extends Struct {
  @Uint64()
  external int flags;
  @Uint64()
  external int mode;
  @Uint64()
  external int resolve;
}

class _LinuxNative {
  static const int atFdcwd = -100;
  static const int oRdonly = 0;
  static const int oWronly = 1;
  static const int oCreat = 0x40;
  static const int oTrunc = 0x200;
  static const int oDirectory = 0x4000;
  static const int oNoFollow = 0x8000;
  static const int oCloExec = 0x80000;
  static const int resolveNoMagicLinks = 0x02;
  static const int resolveBeneath = 0x08;
  static const int enoent = 2;
  static const int e2big = 7;
  static const int eacces = 13;
  static const int eexist = 17;
  static const int exdev = 18;
  static const int enotdir = 20;
  static const int eisdir = 21;
  static const int einval = 22;
  static const int enosys = 38;
  static const int eloop = 40;

  static final DynamicLibrary _libc = DynamicLibrary.process();

  static final int Function(int, Pointer<Utf8>, int, int) _openat = _libc
      .lookupFunction<
        Int32 Function(Int32, Pointer<Utf8>, Int32, Int32),
        int Function(int, Pointer<Utf8>, int, int)
      >('openat');

  static final int Function(int, Pointer<Utf8>, int) _mkdirat = _libc
      .lookupFunction<
        Int32 Function(Int32, Pointer<Utf8>, Int32),
        int Function(int, Pointer<Utf8>, int)
      >('mkdirat');

  static final int Function(int) _close = _libc
      .lookupFunction<Int32 Function(Int32), int Function(int)>('close');

  static final int Function(int, Pointer<Uint8>, int) _read = _libc
      .lookupFunction<
        IntPtr Function(Int32, Pointer<Uint8>, IntPtr),
        int Function(int, Pointer<Uint8>, int)
      >('read');

  static final int Function(int, Pointer<Uint8>, int) _write = _libc
      .lookupFunction<
        IntPtr Function(Int32, Pointer<Uint8>, IntPtr),
        int Function(int, Pointer<Uint8>, int)
      >('write');

  static final Pointer<Int32> Function() _errnoLocation = _libc
      .lookupFunction<Pointer<Int32> Function(), Pointer<Int32> Function()>(
        '__errno_location',
      );

  static int _errno() => _errnoLocation().value;

  static late final int Function(int, Pointer<Utf8>, Pointer<_OpenHow>, int)
  _openat2Fn;
  static bool _openat2Checked = false;
  static bool _openat2Usable = false;

  static bool ensureOpenAt2() {
    if (_openat2Checked) return _openat2Usable;
    _openat2Checked = true;
    try {
      _openat2Fn = _libc
          .lookupFunction<
            Int32 Function(Int32, Pointer<Utf8>, Pointer<_OpenHow>, IntPtr),
            int Function(int, Pointer<Utf8>, Pointer<_OpenHow>, int)
          >('openat2');
      _openat2Usable = true;
    } catch (_) {
      _openat2Usable = false;
    }
    return _openat2Usable;
  }

  static int openAt(int dirFd, String path, int flags, [int mode = 0]) {
    final ptr = path.toNativeUtf8();
    try {
      return _openat(dirFd, ptr, flags, mode);
    } finally {
      malloc.free(ptr);
    }
  }

  static int mkdirAt(int dirFd, String name, int mode) {
    final ptr = name.toNativeUtf8();
    try {
      return _mkdirat(dirFd, ptr, mode);
    } finally {
      malloc.free(ptr);
    }
  }

  static int closeFd(int fd) => _close(fd);

  static int openBeneath(int rootFd, String relative, int flags, int mode) {
    final parts = relative.split('/');
    if (parts.isEmpty || parts.any((p) => p.isEmpty)) {
      _setErrno(22); // EINVAL
      return -1;
    }
    // Walk the parent components with O_NOFOLLOW so a symlinked directory can
    // never redirect the lookup. The final component is then opened atomically
    // relative to that verified parent fd with openat2(RESOLVE_BENEATH) when
    // available, or a plain O_NOFOLLOW openat as the fallback.
    var dirFd = rootFd;
    var ownsDir = false;
    for (var i = 0; i < parts.length - 1; i++) {
      final segment = parts[i];
      var next = openAt(
        dirFd,
        segment,
        oRdonly | oDirectory | oNoFollow | oCloExec,
      );
      if (next < 0 && _errno() == enoent && (flags & oCreat) != 0) {
        final made = mkdirAt(dirFd, segment, 0x1ed); // 0755
        if (made < 0 && _errno() != eexist) {
          final err = _errno();
          if (ownsDir) closeFd(dirFd);
          _setErrno(err);
          return -1;
        }
        next = openAt(
          dirFd,
          segment,
          oRdonly | oDirectory | oNoFollow | oCloExec,
        );
      }
      if (next < 0) {
        final err = _errno();
        if (ownsDir) closeFd(dirFd);
        _setErrno(err);
        return -1;
      }
      if (ownsDir) closeFd(dirFd);
      dirFd = next;
      ownsDir = true;
    }
    final name = parts.last;
    var fd = -1;
    try {
      if (!forceNoFollowWalk && ensureOpenAt2()) {
        final ptr = name.toNativeUtf8();
        final how = calloc<_OpenHow>();
        try {
          how.ref
            ..flags = flags | oNoFollow
            ..mode = mode
            ..resolve = resolveBeneath | resolveNoMagicLinks;
          fd = _openat2Fn(dirFd, ptr, how, sizeOf<_OpenHow>());
          if (fd < 0) {
            final err = _errno();
            if (err == enosys || err == einval || err == e2big) {
              // Kernel or seccomp profile does not know openat2: fall back to
              // O_NOFOLLOW openat for the rest of the process.
              _openat2Usable = false;
              fd = openAt(dirFd, name, flags | oNoFollow | oCloExec, mode);
              if (fd < 0) _setErrno(_errno());
            } else {
              _setErrno(err);
              return fd;
            }
          }
        } finally {
          malloc.free(ptr);
          calloc.free(how);
        }
      } else {
        fd = openAt(dirFd, name, flags | oNoFollow | oCloExec, mode);
      }
      return fd;
    } finally {
      if (ownsDir) closeFd(dirFd);
    }
  }

  static void _setErrno(int value) {
    try {
      _errnoLocation().value = value;
    } catch (_) {}
  }
}

/// Set by tests to exercise the O_NOFOLLOW walk without disabling openat2 for
/// the whole process.
bool forceNoFollowWalk = false;

bool get pathGuardSupported => Platform.isLinux;

String get pathGuardBackend {
  if (!Platform.isLinux) return 'dart-containment-fallback';
  if (forceNoFollowWalk) return 'openat(O_NOFOLLOW walk)';
  return _LinuxNative.ensureOpenAt2()
      ? 'openat2(RESOLVE_BENEATH)'
      : 'openat(O_NOFOLLOW walk)';
}

String? _normalizeRelative(String relative) {
  final raw = relative.trim();
  if (raw.isEmpty) return null;
  if (raw.startsWith('/') ||
      raw.startsWith('\\') ||
      RegExp(r'^[a-zA-Z]:').hasMatch(raw)) {
    return null;
  }
  final parts = raw.replaceAll('\\', '/').split('/');
  final segments = <String>[];
  for (final part in parts) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (segments.isEmpty) return null;
      segments.removeLast();
      continue;
    }
    if (part.contains('\u0000')) return null;
    segments.add(part);
  }
  if (segments.isEmpty) return null;
  return segments.join('/');
}

String _errorFor(int errno) {
  switch (errno) {
    case _LinuxNative.enoent:
      return 'File not found.';
    case _LinuxNative.exdev:
    case _LinuxNative.eloop:
    case _LinuxNative.enotdir:
    case _LinuxNative.eacces:
      return 'Path is outside the workspace.';
    case _LinuxNative.eisdir:
      return 'Path is a directory.';
    default:
      return 'File error (errno $errno).';
  }
}

/// Verifies the opened descriptor still resolves inside [root]. This catches
/// kernels/emulators that silently ignore RESOLVE_BENEATH/O_NOFOLLOW: the fd
/// cannot be swapped after open, so checking `/proc/self/fd` is race-free.
bool _fdInsideRoot(int fd, String root) {
  try {
    final target = Link('/proc/self/fd/$fd').targetSync();
    if (target.isEmpty) return false;
    final realRoot = Directory(root).resolveSymbolicLinksSync();
    final cleanTarget = target.endsWith(' (deleted)')
        ? target.substring(0, target.length - 10)
        : target;
    if (realRoot == '/') return cleanTarget.startsWith('/');
    return cleanTarget == realRoot || cleanTarget.startsWith('$realRoot/');
  } catch (_) {
    // /proc is unavailable (some sandboxed hosts): rely on the syscall guard.
    return true;
  }
}

/// Reads a workspace file through the native guard, up to [maxBytes].
PathGuardResult pathGuardReadBytes(
  String root,
  String relative, {
  int maxBytes = 2 * 1024 * 1024,
}) {
  if (!Platform.isLinux) {
    return const PathGuardResult(null, 'Native path guard unavailable.');
  }
  final normalized = _normalizeRelative(relative);
  if (normalized == null) {
    return const PathGuardResult(null, 'Path is outside the workspace.');
  }
  final rootFd = _LinuxNative.openAt(
    _LinuxNative.atFdcwd,
    root,
    _LinuxNative.oRdonly | _LinuxNative.oDirectory | _LinuxNative.oCloExec,
  );
  if (rootFd < 0) {
    final err = _LinuxNative._errno();
    return PathGuardResult(
      null,
      err == _LinuxNative.enoent
          ? 'File not found.'
          : 'Path is outside the workspace.',
    );
  }
  try {
    final fd = _LinuxNative.openBeneath(
      rootFd,
      normalized,
      _LinuxNative.oRdonly | _LinuxNative.oCloExec,
      0,
    );
    if (fd < 0) {
      return PathGuardResult(null, _errorFor(_LinuxNative._errno()));
    }
    if (!_fdInsideRoot(fd, root)) {
      _LinuxNative.closeFd(fd);
      return const PathGuardResult(null, 'Path is outside the workspace.');
    }
    try {
      final chunkSize = 64 * 1024;
      final buffer = calloc<Uint8>(chunkSize);
      final builder = BytesBuilder();
      try {
        while (true) {
          final n = _LinuxNative._read(fd, buffer, chunkSize);
          if (n < 0) {
            final err = _LinuxNative._errno();
            return PathGuardResult(null, _errorFor(err));
          }
          if (n == 0) break;
          builder.add(buffer.asTypedList(n));
          if (builder.length > maxBytes) {
            return PathGuardResult(
              null,
              'File is ${(builder.length / 1024 / 1024).toStringAsFixed(1)} MB; too '
              'large to open.',
            );
          }
        }
      } finally {
        calloc.free(buffer);
      }
      return PathGuardResult(builder.takeBytes(), null);
    } finally {
      _LinuxNative.closeFd(fd);
    }
  } finally {
    _LinuxNative.closeFd(rootFd);
  }
}

/// Writes UTF-8 content through the native guard, creating parent directories
/// relative to the root fd. Returns null on success or an error message.
String? pathGuardWriteText(String root, String relative, String content) {
  if (!Platform.isLinux) return 'Native path guard unavailable.';
  final normalized = _normalizeRelative(relative);
  if (normalized == null) return 'Path is outside the workspace.';
  final rootFd = _LinuxNative.openAt(
    _LinuxNative.atFdcwd,
    root,
    _LinuxNative.oRdonly | _LinuxNative.oDirectory | _LinuxNative.oCloExec,
  );
  if (rootFd < 0) return 'Path is outside the workspace.';
  try {
    // Ensure parent directories exist with O_NOFOLLOW walks; the final open is
    // still atomic from the root fd, so a parent swap cannot redirect it.
    final parts = normalized.split('/');
    var dirFd = rootFd;
    var ownsDir = false;
    try {
      for (var i = 0; i < parts.length - 1; i++) {
        final segment = parts[i];
        var next = _LinuxNative.openAt(
          dirFd,
          segment,
          _LinuxNative.oRdonly |
              _LinuxNative.oDirectory |
              _LinuxNative.oNoFollow |
              _LinuxNative.oCloExec,
        );
        if (next < 0 && _LinuxNative._errno() == _LinuxNative.enoent) {
          final made = _LinuxNative.mkdirAt(dirFd, segment, 0x1ed); // 0755
          if (made < 0 && _LinuxNative._errno() != _LinuxNative.eexist) {
            return _errorFor(_LinuxNative._errno());
          }
          next = _LinuxNative.openAt(
            dirFd,
            segment,
            _LinuxNative.oRdonly |
                _LinuxNative.oDirectory |
                _LinuxNative.oNoFollow |
                _LinuxNative.oCloExec,
          );
        }
        if (next < 0) return _errorFor(_LinuxNative._errno());
        if (ownsDir) _LinuxNative.closeFd(dirFd);
        dirFd = next;
        ownsDir = true;
      }
    } finally {
      if (ownsDir) _LinuxNative.closeFd(dirFd);
    }
    final fd = _LinuxNative.openBeneath(
      rootFd,
      normalized,
      _LinuxNative.oWronly | _LinuxNative.oCreat | _LinuxNative.oTrunc,
      0x1a4, // 0644
    );
    if (fd < 0) return _errorFor(_LinuxNative._errno());
    if (!_fdInsideRoot(fd, root)) {
      _LinuxNative.closeFd(fd);
      return 'Path is outside the workspace.';
    }
    try {
      final bytes = utf8.encode(content);
      if (bytes.isEmpty) return null;
      final buffer = calloc<Uint8>(bytes.length);
      try {
        buffer.asTypedList(bytes.length).setAll(0, bytes);
        var offset = 0;
        while (offset < bytes.length) {
          final written = _LinuxNative._write(
            fd,
            buffer + offset,
            bytes.length - offset,
          );
          if (written < 0) {
            final err = _LinuxNative._errno();
            if (err == 4) continue; // EINTR
            return _errorFor(err);
          }
          offset += written;
        }
      } finally {
        calloc.free(buffer);
      }
      return null;
    } finally {
      _LinuxNative.closeFd(fd);
    }
  } finally {
    _LinuxNative.closeFd(rootFd);
  }
}
