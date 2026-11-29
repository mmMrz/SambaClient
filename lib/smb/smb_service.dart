// SMB service built on the pure-Dart `dart_smb2` package (libsmb2 SMB2/3
// client, async worker-isolate pool). This is the same client stack as the
// Android build: no system drive-letter mapping, no Windows WNet
// redirector, no UNC paths — the app opens its own authenticated SMB
// sessions to port 445 and performs all file operations through them.
library;

import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';
import 'dart:async' show unawaited;

import 'package:path/path.dart' as p;
import 'package:dart_smb2/dart_smb2.dart' as smb2;

/// A single item inside a shared directory.
class SmbFileItem {
  final String name;
  final String relativePath; // share-relative, backslash separators; "" = root.
  final bool isDirectory;
  final int? size;
  final DateTime? lastModified;
  SmbFileItem({
    required this.name,
    required this.relativePath,
    required this.isDirectory,
    this.size,
    this.lastModified,
  });
}

/// A live SMB connection (an authenticated `dart_smb2` pool session).
class SmbConnection {
  final String id;
  final String server;
  final String share;
  final String username;
  final bool passwordProvided;

  SmbConnection({
    required this.id,
    required this.server,
    required this.share,
    required this.username,
    required this.passwordProvided,
  });

  String get label => '\\\\$server\\$share';
}

/// Filesystem capacity reported by the server for the mounted share.
class SmbDiskUsage {
  final int totalBytes;
  final int freeBytes;

  const SmbDiskUsage({required this.totalBytes, required this.freeBytes});

  int get usedBytes {
    final used = totalBytes - freeBytes;
    return used < 0 ? 0 : used;
  }

  double get usedRatio =>
      totalBytes <= 0 ? 0 : (usedBytes / totalBytes).clamp(0.0, 1.0);
}

/// Saved connection record (for "recent connections").
class SavedConnection {
  final String server;
  final String share;
  final String username;
  final String password; // empty means "anonymous".
  final DateTime createdAt;
  SavedConnection({
    required this.server,
    required this.share,
    required this.username,
    required this.password,
    required this.createdAt,
  });

  String get label => '\\\\$server\\$share';

  Map<String, dynamic> toJson() => {
    'server': server,
    'share': share,
    'username': username,
    'password': password,
    'createdAt': createdAt.toIso8601String(),
  };

  factory SavedConnection.fromJson(Map<String, dynamic> j) => SavedConnection(
    server: j['server'] as String,
    share: j['share'] as String,
    username: (j['username'] as String?) ?? '',
    password: (j['password'] as String?) ?? '',
    createdAt:
        DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
  );
}

class SmbException implements Exception {
  final String message;
  SmbException(this.message);
  @override
  String toString() => message;
}

/// Share-relative paths inside the UI use backslash separators.
const String _sep = r'\';

String _sanitize(String name) =>
    name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

/// Last path segment of a backslash-separated path.
String _baseName(String path) => path.split(_sep).last;

/// Convert a share-relative path (backslash separators, used by the UI) to
/// the forward-slash form expected by [smb2.Smb2Pool].
String _poolPath(String relativePath) => relativePath.replaceAll(_sep, '/');

/// Run an SMB operation and translate [smb2.Smb2Exception] into [SmbException].
Future<T> _guard<T>(Future<T> Function() operation) async {
  try {
    return await operation();
  } on smb2.Smb2Exception catch (e) {
    throw SmbException(_explain(e));
  }
}

/// Translate a [smb2.Smb2Exception] into a user-readable Chinese message.
String _explain(smb2.Smb2Exception e) {
  switch (e.type) {
    case smb2.Smb2ErrorType.auth:
      return '认证失败：用户名或密码错误。请检查 Samba 账号（必要时使用 域名\\用户 形式）。';
    case smb2.Smb2ErrorType.notFound:
      return '找不到共享或路径：请确认共享名拼写，以及文件/目录是否仍然存在。';
    case smb2.Smb2ErrorType.accessDenied:
      return '访问被拒绝：当前账号对该资源没有权限。';
    case smb2.Smb2ErrorType.timeout:
      return '连接超时：请检查目标机器是否在线、445 端口是否被防火墙拦截。';
    case smb2.Smb2ErrorType.connection:
      return '网络连接中断。';
    default:
      break;
  }
  return e.message;
}

class SmbService {
  final Map<String, smb2.Smb2Pool> _pools = {};
  io.Directory? _cacheDir;

  smb2.Smb2Pool _pool(String id) {
    final p = _pools[id];
    if (p == null) throw SmbException('连接不存在或已断开。');
    return p;
  }

  /// Per-app cache dir for files handed to the system handler. Prefers a
  /// `cache` subfolder next to the executable; falls back to APPDATA when the
  /// executable folder is read-only.
  io.Directory _resolveCacheDir() {
    final cached = _cacheDir;
    if (cached != null) return cached;

    final exeDir = io.File(io.Platform.resolvedExecutable).parent;
    final local = io.Directory(p.join(exeDir.path, 'cache'));
    try {
      if (!local.existsSync()) local.createSync(recursive: true);
      final probe = io.File(p.join(local.path, '.write_probe'));
      probe.writeAsStringSync('x');
      probe.deleteSync();
      _cacheDir = local;
    } catch (_) {
      final appData = io.Platform.environment['APPDATA'] ?? '.';
      final fallback = io.Directory(p.join(appData, 'samba_client', 'cache'));
      if (!fallback.existsSync()) fallback.createSync(recursive: true);
      _cacheDir = fallback;
    }
    return _cacheDir!;
  }

  /// Delete every file in the cache dir. Files still locked by an external
  /// program are skipped instead of aborting the shutdown cleanup.
  Future<void> clearTempCache() async {
    final dir = _cacheDir;
    if (dir == null || !await dir.exists()) return;
    try {
      await for (final entity in dir.list()) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {
          // Locked by the opened external program; leave it for next run.
        }
      }
    } catch (_) {
      // Cache dir unavailable; nothing to clean.
    }
  }

  /// Open an authenticated SMB session to `server`/`share`.
  ///
  /// `Smb2Pool.connect` throws [smb2.Smb2Exception] (auth / notFound /
  /// network) when the share cannot be opened, so no separate share
  /// verification step is needed.
  Future<SmbConnection> connect({
    required String server,
    required String share,
    String? username,
    String? password,
  }) async {
    final uname = username?.trim() ?? '';
    final psw = password?.trim() ?? '';
    final id = '${server.trim()}|${share.trim()}';

    // Open a new session first, then tear down any existing one so a failed
    // connect never leaves the user without a working session.
    final smb2.Smb2Pool pool;
    try {
      pool = await _guard(
        () => smb2.Smb2Pool.connect(
          host: server.trim(),
          share: share.trim(),
          // Empty username → anonymous login; a non-empty username with an
          // empty password logs on to an account whose password is empty.
          user: uname.isEmpty ? null : uname,
          password: uname.isEmpty ? null : psw,
          workers: 2,
        ),
      );
    } on SmbException catch (e) {
      throw SmbException('连接 $id 失败：${e.message}');
    }

    // Replace any existing session for the same target.
    final old = _pools.remove(id);
    _pools[id] = pool;
    if (old != null) {
      unawaited(old.disconnect());
    }

    return SmbConnection(
      id: id,
      server: server.trim(),
      share: share.trim(),
      username: uname,
      passwordProvided: psw.isNotEmpty,
    );
  }

  /// Tear down a single session.
  Future<void> disconnect(String id) async {
    final p = _pools.remove(id);
    if (p != null) await p.disconnect();
  }

  /// Disconnect every open session. Call on app shutdown to release all
  /// worker isolates. Individual failures must not leave stale pool entries.
  Future<void> closeAll() async {
    if (_pools.isEmpty) return;
    final pools = _pools.values.toList();
    _pools.clear();
    await Future.wait(
      pools.map((pool) async {
        try {
          await pool.disconnect();
        } catch (_) {
          // Shutdown is best-effort; the process is releasing the sessions.
        }
      }),
    );
  }

  /// List a directory (share-relative).
  Future<List<SmbFileItem>> list(String id, String relativePath) async {
    final pool = _pool(id);
    final entries = await _guard(
      () => pool.listDirectory(_poolPath(relativePath)),
    );
    final items = <SmbFileItem>[
      for (final e in entries)
        SmbFileItem(
          name: e.name,
          relativePath: relativePath.isEmpty
              ? e.name
              : '$relativePath$_sep${e.name}',
          isDirectory: e.isDirectory,
          size: e.isDirectory ? null : e.size,
          lastModified: e.stat.modified,
        ),
    ];
    items.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  /// Capacity of the share's filesystem. Returns null when the server does not
  /// report usage; this is optional metadata and must not break browsing.
  Future<SmbDiskUsage?> diskUsage(String id) async {
    final pool = _pool(id);
    try {
      final vfs = await _guard(() => pool.statvfs(''));
      if (vfs.totalSize <= 0) return null;
      return SmbDiskUsage(totalBytes: vfs.totalSize, freeBytes: vfs.freeSize);
    } catch (_) {
      return null;
    }
  }

  /// Read a file's bytes.
  Future<Uint8List> readBytes(String id, String relativePath) {
    final pool = _pool(id);
    return _guard(() => pool.readFile(_poolPath(relativePath)));
  }

  /// Read a file as text for preview (UTF-8 tolerant).
  Future<String> readText(String id, String relativePath) async {
    final bytes = await readBytes(id, relativePath);
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Copy a shared file into a local directory. Returns the saved path.
  Future<String> download(
    String id,
    String relativePath,
    String destDir, {
    void Function(int received, int total)? onProgress,
    smb2.Smb2CancelToken? cancelToken,
  }) async {
    final pool = _pool(id);
    final name = _sanitize(_baseName(relativePath));
    final dest = '$destDir$_sep$name';
    await _guard(
      () => pool.downloadToFile(
        _poolPath(relativePath),
        dest,
        onProgress: onProgress,
        cancelToken: cancelToken,
      ),
    );
    return dest;
  }

  /// Download a shared file into the app cache dir and return the local path.
  /// Used for "open with default program" so the system handler can read it.
  /// The file gets a unique prefix so repeated opens never overwrite each other.
  ///
  /// [onProgress] is called with `(received, total)` bytes after each chunk.
  /// [cancelToken] can be used to abort the download; the partial file is
  /// removed and a [Smb2Exception] of type `cancelled` is thrown.
  Future<String> downloadToTemp(
    String id,
    String relativePath, {
    void Function(int received, int total)? onProgress,
    smb2.Smb2CancelToken? cancelToken,
  }) async {
    final pool = _pool(id);
    final dir = _resolveCacheDir();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final safeName = _sanitize(_baseName(relativePath));
    final dest = p.join(dir.path, '${stamp}_$safeName');
    await _guard(
      () => pool.downloadToFile(
        _poolPath(relativePath),
        dest,
        onProgress: onProgress,
        cancelToken: cancelToken,
      ),
    );
    return dest;
  }

  /// Copy a local file into the share directory.
  Future<void> upload(String id, String localPath, String destRelativeDir) {
    final pool = _pool(id);
    final name = _sanitize(_baseName(localPath));
    final target = destRelativeDir.isEmpty
        ? name
        : '$destRelativeDir$_sep$name';
    return _guard(() => pool.uploadFile(localPath, _poolPath(target)));
  }

  /// Recursively copy every file from a local directory into the share's
  /// [destRelativeDir]. Returns the number of files copied.
  Future<int> uploadDirectory(
    String id,
    String localDir,
    String destRelativeDir, {
    void Function(int sent, int total)? onProgress,
    smb2.Smb2CancelToken? cancelToken,
  }) async {
    final pool = _pool(id);
    final src = io.Directory(localDir);
    if (!await src.exists()) {
      throw SmbException('本地目录不存在：$localDir');
    }
    final sizes = <String, int>{};
    await for (final child in src.list(recursive: true, followLinks: false)) {
      cancelToken?.throwIfCancelled();
      if (child is io.File) sizes[child.path] = await child.length();
    }
    final totalBytes = sizes.values.fold<int>(0, (sum, size) => sum + size);
    var sentBytes = 0;
    var copied = 0;
    onProgress?.call(0, totalBytes);
    Future<void> walk(String localPath, String relBackslash) async {
      final ent = io.Directory(localPath);
      final children = await ent.list(followLinks: false).toList();
      for (final child in children) {
        cancelToken?.throwIfCancelled();
        final segName = _baseName(child.path);
        final target = relBackslash.isEmpty
            ? segName
            : '$relBackslash$_sep$segName';
        try {
          if (child is io.Directory) {
            // Create this directory on the share before descending so the
            // parent always exists when deeper files are written.
            await pool.mkdir(
              _poolPath(target),
              recursive: true,
              cancelToken: cancelToken,
            );
            await walk(child.path, target);
          } else if (child is io.File) {
            final size = sizes[child.path] ?? 0;
            await pool.uploadFile(
              child.path,
              _poolPath(target),
              cancelToken: cancelToken,
              onProgress: (sent, _) =>
                  onProgress?.call(sentBytes + sent, totalBytes),
            );
            sentBytes += size;
            copied++;
            onProgress?.call(sentBytes, totalBytes);
          }
        } on smb2.Smb2Exception catch (e) {
          throw SmbException('上传 ${child.path} 失败：${_explain(e)}');
        }
      }
    }

    await walk(src.path, destRelativeDir);
    return copied;
  }

  /// Create a new folder in the share.
  Future<void> createDirectory(String id, String parentRelative, String name) {
    final pool = _pool(id);
    final clean = _sanitize(name);
    if (clean.isEmpty) throw SmbException('文件夹名无效。');
    final target = parentRelative.isEmpty
        ? clean
        : '$parentRelative$_sep$clean';
    return _guard(() => pool.mkdir(_poolPath(target), recursive: true));
  }

  /// Delete a file or folder in the share (folders recursively).
  Future<void> delete(
    String id,
    String relativePath, {
    required bool isDirectory,
  }) {
    final pool = _pool(id);
    return _guard(
      () => isDirectory
          ? pool.rmdir(_poolPath(relativePath), recursive: true)
          : pool.deleteFile(_poolPath(relativePath)),
    );
  }

  /// Rename / move within the share.
  Future<void> rename(
    String id,
    String fromRelative,
    String toParentRelative,
    String newName,
  ) {
    final pool = _pool(id);
    final clean = _sanitize(newName);
    if (clean.isEmpty) throw SmbException('名称无效。');
    final target = toParentRelative.isEmpty
        ? clean
        : '$toParentRelative$_sep$clean';
    return _guard(
      () => pool.rename(
        _poolPath(fromRelative),
        _poolPath(target),
        overwrite: true,
      ),
    );
  }
}
