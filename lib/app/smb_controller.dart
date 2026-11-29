// Central UI state for the SMB client. Wraps SmbService and drives the file
// browser. Pure foundation ChangeNotifier so no extra state package is needed.
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:dart_smb2/dart_smb2.dart' as smb2;

import '../app/connection_store.dart';
import '../smb/smb_service.dart';
import '../native/native_dialogs.dart' as native show openWithDefault;

class SmbController extends ChangeNotifier {
  final SmbService service = SmbService();
  final ConnectionStore store = ConnectionStore();

  SmbConnection? active;
  String currentDir = ''; // share-relative path of the open folder.
  List<SmbFileItem> items = [];

  /// Capacity of the connected share's filesystem; null when unavailable.
  SmbDiskUsage? diskUsage;
  bool busy = false;
  String? error;

  /// Human-readable description of a long-running operation. Navigation does
  /// not set this, so ordinary browsing never shows a transfer indicator.
  String? activity;

  List<SavedConnection> saved = [];

  /// Bulk transfer progress; `null` when no bulk transfer is running.
  int? progressDone;
  int? progressTotal;
  bool get hasProgress => progressTotal != null && progressTotal! > 0;
  int? progressBytesReceived;
  int? progressBytesTotal;
  smb2.Smb2CancelToken? _cancelToken;
  bool get canCancel => _cancelToken != null;
  bool wasCancelled = false;

  static const _maxThumbnailReads = 3;
  static const _maxThumbnailCacheBytes = 24 * 1024 * 1024;
  static const _maxThumbnailCacheEntries = 100;
  final _thumbnailCache = <String, Uint8List>{};
  final _thumbnailReads = <String, Future<Uint8List?>>{};
  final _thumbnailWaiters = Queue<Completer<void>>();
  int _thumbnailCacheBytes = 0;
  int _activeThumbnailReads = 0;

  int _refreshGeneration = 0;

  SmbController() {
    saved = store.load();
  }

  // ------------------------------------------------------------------ connect
  Future<SmbConnection?> connect({
    required String server,
    required String share,
    String? username,
    String? password,
    bool remember = true,
  }) async {
    error = null;
    busy = true;
    notifyListeners();
    try {
      final conn = await service.connect(
        server: server,
        share: share,
        username: username,
        password: password,
      );
      try {
        // Commit the UI state only after authentication and the initial list
        // both succeed; otherwise the session is torn down again.
        final rootItems = await service.list(conn.id, '');
        if (remember) {
          store.add(
            SavedConnection(
              server: conn.server,
              share: conn.share,
              username: username ?? '',
              password: password ?? '',
              createdAt: DateTime.now(),
            ),
          );
          saved = store.load();
        }
        active = conn;
        currentDir = '';
        items = rootItems;
        diskUsage = null;
        unawaited(_loadDiskUsage(conn.id));
        return conn;
      } catch (_) {
        await service.disconnect(conn.id);
        rethrow;
      }
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> openSaved(SavedConnection c) async {
    final connection = await connect(
      server: c.server,
      share: c.share,
      username: c.username,
      password: c.password,
      remember: false,
    );
    final isMostRecent =
        saved.isNotEmpty &&
        saved.first.server == c.server &&
        saved.first.share == c.share;
    if (connection != null && !isMostRecent) {
      try {
        // Reinsert the existing record so the next launch restores the most
        // recently used share, without changing its credentials or schema.
        store.add(c);
        saved = store.load();
        notifyListeners();
      } catch (_) {
        // Recency is a convenience; a read-only store must not invalidate an
        // SMB session that has already connected successfully.
      }
    }
  }

  void removeSaved(SavedConnection c) {
    store.remove(c.server, c.share);
    saved = store.load();
    notifyListeners();
  }

  // ------------------------------------------------------------------- browse
  /// Refresh share capacity without disturbing the file list when the server
  /// does not support the query.
  Future<void> _loadDiskUsage(String id) async {
    final usage = await service.diskUsage(id);
    if (active?.id != id) return;
    diskUsage = usage;
    notifyListeners();
  }

  Future<void> refresh() async {
    final a = active;
    if (a == null) return;
    final gen = _refreshGeneration;
    error = null;
    notifyListeners();
    try {
      final result = await service.list(a.id, currentDir);
      if (gen == _refreshGeneration) {
        items = result;
        unawaited(_loadDiskUsage(a.id));
      }
    } catch (e) {
      if (gen == _refreshGeneration) {
        error = e.toString();
        items = [];
      }
    } finally {
      if (gen == _refreshGeneration) {
        // Directory navigation is intentionally non-blocking: the previous
        // list stays interactive until the new result arrives.
        notifyListeners();
      }
    }
  }

  void enterDirectory(String relativePath) {
    _refreshGeneration++;
    currentDir = relativePath;
    refresh();
  }

  void popToRoot() {
    _refreshGeneration++;
    currentDir = '';
    refresh();
  }

  /// Non-empty path segments of [currentDir].
  List<String> get _segments =>
      currentDir.split(r'\').where((s) => s.isNotEmpty).toList();

  /// Path segments for breadcrumb navigation.
  List<String> get crumbs =>
      currentDir.isEmpty ? const [] : List.unmodifiable(_segments);

  /// Navigate to the parent directory. If [crumbIndex] is provided, navigate
  /// to that breadcrumb level instead (-1 means root).
  void goUp({int? crumbIndex}) {
    final segs = _segments;
    if (crumbIndex == null) {
      currentDir = segs.length <= 1
          ? ''
          : segs.sublist(0, segs.length - 1).join(r'\');
    } else {
      // -1 is the root crumb; index 0 is the first nested folder.
      currentDir = crumbIndex < 0
          ? ''
          : segs.sublist(0, crumbIndex + 1).join(r'\');
    }
    _refreshGeneration++;
    refresh();
  }

  // ------------------------------------------------------------------- ops
  /// Download a single file. Returns the saved local path, or `null` on failure.
  Future<String?> download(SmbFileItem item, String destDir) async {
    final a = active;
    if (a == null) return null;
    final token = _beginTransfer();
    busy = true;
    error = null;
    activity = '正在下载 ${item.name}';
    notifyListeners();
    try {
      return await service.download(
        a.id,
        item.relativePath,
        destDir,
        cancelToken: token,
        onProgress: _setByteProgress,
      );
    } catch (e) {
      if (!token.isCancelled) {
        error = e.toString();
        notifyListeners();
      }
      return null;
    } finally {
      _endTransfer();
      busy = false;
      activity = null;
      notifyListeners();
    }
  }

  /// Download every file in the current directory to [destDir].
  /// Returns `(done, failed)` counts. Per-file failures do not abort the batch.
  Future<(int, int)> downloadAll(String destDir) async {
    final a = active;
    if (a == null) return (0, 0);
    final files = items.where((i) => !i.isDirectory).toList();
    if (files.isEmpty) return (0, 0);

    final token = _beginTransfer();
    busy = true;
    error = null;
    activity = '正在批量下载';
    progressTotal = files.length;
    progressDone = 0;
    progressBytesTotal = files.every((f) => f.size != null)
        ? files.fold<int>(0, (sum, f) => sum + f.size!)
        : null;
    var completedBytes = 0;
    notifyListeners();

    var done = 0;
    var failed = 0;
    try {
      for (final f in files) {
        try {
          await service.download(
            a.id,
            f.relativePath,
            destDir,
            cancelToken: token,
            onProgress: (received, _) {
              progressBytesReceived = completedBytes + received;
              notifyListeners();
            },
          );
          done++;
          completedBytes += f.size ?? 0;
          progressBytesReceived = completedBytes;
        } catch (_) {
          if (token.isCancelled) break;
          failed++;
          completedBytes += f.size ?? 0;
          progressBytesReceived = completedBytes;
        }
        progressDone = done + failed;
        notifyListeners();
      }
    } finally {
      _endTransfer();
      busy = false;
      activity = null;
      progressTotal = null;
      progressDone = null;
      notifyListeners();
    }
    return (done, failed);
  }

  /// Run a share write operation under the standard busy/error state guard,
  /// then refresh the directory on success.
  Future<void> _runGuarded(
    Future<void> Function() action, {
    required String message,
  }) async {
    if (active == null) return;
    busy = true;
    error = null;
    activity = message;
    notifyListeners();
    try {
      await action();
      await refresh();
    } catch (e) {
      if (_cancelToken?.isCancelled == true) {
        final a = active;
        if (a != null) {
          try {
            items = await service.list(a.id, currentDir);
          } catch (_) {}
        }
      } else {
        error = e.toString();
      }
      notifyListeners();
    } finally {
      _endTransfer();
      busy = false;
      activity = null;
      notifyListeners();
    }
  }

  /// Recursively upload a local folder into the current share directory.
  Future<void> uploadDir(String localFolder) async {
    final a = active;
    if (a == null) return;
    final token = _beginTransfer();
    await _runGuarded(
      () => service.uploadDirectory(
        a.id,
        localFolder,
        currentDir,
        cancelToken: token,
        onProgress: _setByteProgress,
      ),
      message: '正在上传本地文件夹',
    );
  }

  Future<void> createFolder(String name) => _runGuarded(
    () => service.createDirectory(active!.id, currentDir, name),
    message: '正在新建文件夹',
  );

  Future<void> deleteItem(SmbFileItem item) => _runGuarded(
    () => service.delete(
      active!.id,
      item.relativePath,
      isDirectory: item.isDirectory,
    ),
    message: '正在删除 ${item.name}',
  );

  Future<void> renameItem(SmbFileItem item, String newName) => _runGuarded(
    () => service.rename(active!.id, item.relativePath, currentDir, newName),
    message: '正在重命名 ${item.name}',
  );

  Future<String?> readText(SmbFileItem item) async {
    final a = active;
    if (a == null) return null;
    try {
      final content = await service.readText(a.id, item.relativePath);
      if (error != null) {
        error = null;
        notifyListeners();
      }
      return content;
    } catch (e) {
      error = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Read image bytes for in-app preview. Returns null on failure.
  Future<Uint8List?> readImage(SmbFileItem item) async {
    final a = active;
    if (a == null) return null;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final bytes = await service.readBytes(a.id, item.relativePath);
      if (error != null) {
        error = null;
        notifyListeners();
      }
      return bytes;
    } catch (e) {
      error = e.toString();
      notifyListeners();
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Read a visible list thumbnail into memory, reusing a bounded cache.
  Future<Uint8List?> readThumbnail(SmbFileItem item) async {
    final a = active;
    if (a == null) return null;
    final key =
        '${a.id}:${item.relativePath}:${item.size}:${item.lastModified?.millisecondsSinceEpoch}';
    final cached = _thumbnailCache.remove(key);
    if (cached != null) {
      _thumbnailCache[key] = cached;
      return cached;
    }
    final pending = _thumbnailReads[key];
    if (pending != null) return pending;

    final future = _fetchThumbnail(a.id, item, key);
    _thumbnailReads[key] = future;
    try {
      return await future;
    } finally {
      _thumbnailReads.remove(key);
    }
  }

  Future<Uint8List?> _fetchThumbnail(
    String id,
    SmbFileItem item,
    String key,
  ) async {
    await _acquireThumbnailSlot();
    try {
      final bytes = await service.readBytes(id, item.relativePath);
      if (bytes.length <= _maxThumbnailCacheBytes) {
        while (_thumbnailCache.isNotEmpty &&
            (_thumbnailCache.length >= _maxThumbnailCacheEntries ||
                _thumbnailCacheBytes + bytes.length >
                    _maxThumbnailCacheBytes)) {
          final oldestKey = _thumbnailCache.keys.first;
          _thumbnailCacheBytes -= _thumbnailCache.remove(oldestKey)!.length;
        }
        _thumbnailCache[key] = bytes;
        _thumbnailCacheBytes += bytes.length;
      }
      return bytes;
    } catch (_) {
      return null;
    } finally {
      _releaseThumbnailSlot();
    }
  }

  Future<void> _acquireThumbnailSlot() async {
    if (_activeThumbnailReads < _maxThumbnailReads) {
      _activeThumbnailReads++;
      return;
    }
    final waiter = Completer<void>();
    _thumbnailWaiters.add(waiter);
    await waiter.future;
  }

  void _releaseThumbnailSlot() {
    if (_thumbnailWaiters.isNotEmpty) {
      _thumbnailWaiters.removeFirst().complete();
    } else {
      _activeThumbnailReads--;
    }
  }

  /// Download to a temp file and open with the Windows default program.
  /// Returns the temp path on success (caller can clean up), or null.
  Future<String?> openWithDefault(SmbFileItem item) async {
    final a = active;
    if (a == null) return null;
    final cancelToken = _beginTransfer();
    progressBytesReceived = null;
    progressBytesTotal = null;
    busy = true;
    error = null;
    activity = '正在准备 ${item.name}';
    notifyListeners();
    try {
      final tempPath = await service.downloadToTemp(
        a.id,
        item.relativePath,
        cancelToken: cancelToken,
        onProgress: (received, total) {
          progressBytesReceived = received;
          progressBytesTotal = total;
          notifyListeners();
        },
      );
      final ok = native.openWithDefault(tempPath);
      if (!ok) {
        error = '无法找到打开此文件的程序。';
        notifyListeners();
        return null;
      }
      if (error != null) {
        error = null;
        notifyListeners();
      }
      return tempPath;
    } catch (e) {
      if (!cancelToken.isCancelled) {
        error = e.toString();
        notifyListeners();
      }
      return null;
    } finally {
      _endTransfer();
      busy = false;
      activity = null;
      notifyListeners();
    }
  }

  /// Cancel the active file transfer.
  void cancelCurrentOperation() {
    final token = _cancelToken;
    if (token == null) return;
    wasCancelled = true;
    activity = '正在取消…';
    notifyListeners();
    token.cancel();
  }

  smb2.Smb2CancelToken _beginTransfer() {
    final token = smb2.Smb2CancelToken();
    _cancelToken = token;
    wasCancelled = false;
    progressBytesReceived = null;
    progressBytesTotal = null;
    return token;
  }

  void _setByteProgress(int sent, int total) {
    progressBytesReceived = sent;
    progressBytesTotal = total > 0 ? total : null;
    notifyListeners();
  }

  void _endTransfer() {
    _cancelToken = null;
    progressBytesReceived = null;
    progressBytesTotal = null;
  }

  Future<void> closeActive() async {
    final a = active;
    if (a == null) return;
    busy = true;
    activity = null;
    notifyListeners();
    try {
      await service.disconnect(a.id);
    } catch (e) {
      error = '断开连接时出现问题：$e';
    } finally {
      // Local UI state must reset even when the server is already unreachable.
      active = null;
      currentDir = '';
      items = [];
      diskUsage = null;
      progressDone = null;
      progressTotal = null;
      busy = false;
      activity = null;
      notifyListeners();
    }
  }

  /// Release all SMB sessions and clear the app cache, then notify listeners.
  @override
  void dispose() {
    // Fire-and-forget; the app is shutting down.
    service.closeAll();
    service.clearTempCache();
    super.dispose();
  }
}
