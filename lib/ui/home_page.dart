import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/smb_controller.dart';
import '../native/native_dialogs.dart';
import '../smb/smb_service.dart';

/// Extensions whose contents can be previewed inline as plain text.
const _kTextExtensions = <String>{
  'txt', 'log', 'md', 'json', 'yaml', 'yml', 'toml', 'ini',
  'dart', 'js', 'ts', 'py', 'c', 'cpp', 'h', 'java', 'go', 'rs',
  'xml', 'csv', 'sh', 'ps1', 'bat', 'lua', 'php', 'rb', 'swift',
};

/// Extensions that can be shown in-app with `Image.memory`.
const _kImageExtensions = <String>{
  'png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp', 'ico',
};

const _kVideoExtensions = <String>{
  'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', 'm4v', '3gp',
};

const _kAudioExtensions = <String>{
  'mp3', 'wav', 'flac', 'aac', 'ogg', 'wma', 'm4a', 'mid',
};

const _kArchiveExtensions = <String>{'zip', 'rar', '7z', 'tar', 'gz'};

/// Extensions to route to the system default handler.
const _kSystemOpenExtensions = <String>{
  ..._kVideoExtensions,
  ..._kAudioExtensions,
  ..._kArchiveExtensions,
  // documents / other
  'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
  'exe', 'msi', 'apk', 'iso',
  'psd', 'ai', 'svg', 'tiff', 'heic',
};

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final SmbController controller = SmbController();
  final TextEditingController _server = TextEditingController();
  final TextEditingController _share = TextEditingController();
  final TextEditingController _user = TextEditingController();
  final TextEditingController _pass = TextEditingController();
  bool _remember = true;
  bool _showPass = false;
  String? _selectedPath;

  @override
  void initState() {
    super.initState();
    controller.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  void _selectItem(SmbFileItem item) {
    if (_selectedPath == item.relativePath) return;
    setState(() => _selectedPath = item.relativePath);
  }

  @override
  void dispose() {
    controller.dispose();
    _server.dispose();
    _share.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final s = _server.text.trim();
    final sh = _share.text.trim();
    if (s.isEmpty || sh.isEmpty) {
      _snack('请填写服务器和共享名。');
      return;
    }
    try {
      await controller.connect(
        server: s,
        share: sh,
        username: _user.text.trim(),
        password: _pass.text.trim(),
        remember: _remember,
      );
      _server.clear();
      _share.clear();
      _user.clear();
      _pass.clear();
      _snack('已连接 ${controller.active?.label}');
    } catch (e) {
      _snack('连接失败：$e');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Run a user-triggered action; show the returned success message, or a
  /// failure snack bar on error. A `null` result shows no success message.
  Future<void> _runGuardedUi(Future<String?> Function() action) async {
    try {
      final msg = await action();
      if (msg != null) _snack(msg);
    } catch (e) {
      _snack('操作失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = controller.active;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Samba Client'),
        actions: [
          if (active != null) ...[
            IconButton(
              tooltip: '刷新',
              onPressed: controller.busy ? null : controller.refresh,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: '断开连接',
              onPressed: controller.busy ? null : controller.closeActive,
              icon: const Icon(Icons.link_off),
            ),
          ],
        ],
      ),
      body: active == null ? _buildConnectionPanel() : _buildFileBrowser(),
    );
  }

  // ------------------------------------------------------------ connection
  Widget _buildConnectionPanel() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 760;
        final contentWidth = constraints.maxWidth - 40;
        final formWidth =
            isWide ? (contentWidth - 16) * 2 / 3 : contentWidth;
        final savedWidth =
            isWide ? contentWidth - 16 - formWidth : contentWidth;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              SizedBox(
                width: formWidth,
                child: Card(
                  elevation: 1,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('连接 Samba 共享',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _server,
                      enabled: !controller.busy,
                      decoration: const InputDecoration(
                        labelText: '服务器 (IP 或主机名)',
                        hintText: '192.168.1.10 或 nas',
                        prefixIcon: Icon(Icons.dns),
                      ),
                      onSubmitted: (_) => _connect(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _share,
                      enabled: !controller.busy,
                      decoration: const InputDecoration(
                        labelText: '共享名',
                        hintText: 'public',
                        prefixIcon: Icon(Icons.folder_shared),
                      ),
                      onSubmitted: (_) => _connect(),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _user,
                            enabled: !controller.busy,
                            decoration: const InputDecoration(
                              labelText: '用户名（可留空）',
                              prefixIcon: Icon(Icons.person),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _pass,
                            enabled: !controller.busy,
                            obscureText: !_showPass,
                            onSubmitted: (_) => _connect(),
                            decoration: InputDecoration(
                              labelText: '密码（可留空）',
                              prefixIcon: const Icon(Icons.lock),
                              suffixIcon: IconButton(
                                icon: Icon(
                                    _showPass ? Icons.visibility : Icons.visibility_off,
                                    size: 18),
                                onPressed: () => setState(() => _showPass = !_showPass),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('记住连接'),
                      value: _remember,
                      onChanged: controller.busy
                          ? null
                          : (v) => setState(() => _remember = v ?? false),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: controller.busy ? null : _connect,
                        icon: controller.busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.link),
                        label: const Text('连接'),
                      ),
                    ),
                    if (controller.error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(controller.error!,
                            style: const TextStyle(
                                color: Colors.red, fontSize: 13)),
                      ),
                  ],
                ),
              ),
            ),
          ),
              SizedBox(
                width: savedWidth,
                child: Card(
                  elevation: 1,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('最近连接',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (controller.saved.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text('暂无保存的连接。',
                            style: TextStyle(
                                color: Colors.grey.shade500, fontSize: 13)),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: controller.saved.length,
                          itemBuilder: (context, i) {
                            final c = controller.saved[i];
                            return ListTile(
                              dense: true,
                              enabled: !controller.busy,
                              leading:
                                  const Icon(Icons.folder_shared, size: 20),
                              title: Text('\\${c.server}\\${c.share}',
                                  style: const TextStyle(fontSize: 13)),
                              subtitle: Text(
                                  c.username.isEmpty ? '匿名' : c.username,
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.grey)),
                              isThreeLine: false,
                              onTap: () => _runGuardedUi(() async {
                                await controller.openSaved(c);
                                return '已连接 ${c.server}';
                              }),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18),
                                onPressed: controller.busy
                                    ? null
                                    : () => controller.removeSaved(c),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------- file browser
  Widget _buildFileBrowser() {
    final conn = controller.active!;
    return Column(
      children: [
        Container(
          height: 44,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              const Icon(Icons.lan, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  conn.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        _buildBreadcrumb(),
        _buildToolbar(),
        Expanded(child: _buildFileList()),
        if (controller.activity != null) _buildOperationStatus(),
        if (controller.error != null)
          Container(
            width: double.infinity,
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: Colors.red.shade50,
            child: Text(
              '⚠ ${controller.error}',
              style: const TextStyle(color: Colors.red, fontSize: 13),
            ),
          ),
      ],
    );
  }

  Widget _buildBreadcrumb() {
    final crumbs = controller.crumbs;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          if (crumbs.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.arrow_upward, size: 18),
              onPressed: controller.busy ? null : () => controller.goUp(),
              tooltip: '上级目录',
            ),
          const SizedBox(width: 4),
          Expanded(
            child: CrumbBar(
              crumbs: controller.crumbs,
              onNavigate: (i) {
                if (!controller.busy) controller.goUp(crumbIndex: i);
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _doUpload() {
    final srcFolder = pickFolder(title: '选择要上传的本地文件夹');
    if (srcFolder == null) return Future.value();
    return _runGuardedUi(() async {
      await controller.uploadDir(srcFolder);
      if (controller.wasCancelled) return '已取消上传';
      return '已把 $srcFolder 上传到当前目录';
    });
  }

  Future<void> _downloadAll() {
    final conn = controller.active;
    if (conn == null) return Future.value();
    final files = controller.items.where((i) => !i.isDirectory).toList();
    if (files.isEmpty) return Future.value();
    final dir = pickFolder(title: '选择保存目录');
    if (dir == null) return Future.value();
    return _runGuardedUi(() async {
      final (done, failed) = await controller.downloadAll(dir);
      if (controller.wasCancelled) {
        return '已取消批量下载：完成 $done 个，失败 $failed 个';
      }
      if (failed == 0) return '已下载 $done 个文件到 $dir';
      return '完成 $done 个，失败 $failed 个，保存到 $dir';
    });
  }

  Widget _buildOperationStatus() {
    final total = controller.progressTotal;
    final done = controller.progressDone ?? 0;
    final bytesTotal = controller.progressBytesTotal;
    final bytesReceived = controller.progressBytesReceived;
    final progress = bytesTotal != null && bytesTotal > 0
        ? bytesReceived == null
            ? null
            : (bytesReceived / bytesTotal).clamp(0.0, 1.0).toDouble()
        : total == null || total == 0
            ? null
            : done / total;
    final byteCount = bytesTotal != null && bytesTotal > 0
        ? '  ${_formatBytes(bytesReceived ?? 0)}/${_formatBytes(bytesTotal)}'
        : '';
    final fileCount = total == null ? '' : '  $done/$total';
    final count = '$byteCount$fileCount';
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: LinearProgressIndicator(value: progress),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              '${controller.activity}$count',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          if (controller.canCancel)
            IconButton(
              onPressed: controller.cancelCurrentOperation,
              icon: const Icon(Icons.close, size: 18),
              tooltip: '取消',
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(0)} KB'
      : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  Widget _buildToolbar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _toolBtn(Icons.folder, '上传本地文件夹', _doUpload),
            _toolBtn(Icons.create_new_folder, '新建文件夹', _newFolder),
            _toolBtn(Icons.file_download, '全部下载', _downloadAll),
          ],
        ),
      ),
    );
  }

  Future<void> _newFolder() async {
    final name = await _promptText('新建文件夹', '输入文件夹名称');
    if (name == null || name.isEmpty) return;
    await controller.createFolder(name);
  }

  Widget _toolBtn(IconData icon, String label, Future<void> Function() onTap) {
    return OutlinedButton.icon(
      onPressed: controller.busy ? null : onTap,
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }

  Widget _buildFileList() {
    final items = controller.items;
    if (controller.busy && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (items.isEmpty) {
      return Center(
        child: Text(
          controller.error != null ? controller.error! : '（空目录）',
          style: TextStyle(
            color: controller.error != null ? Colors.red : Colors.grey,
            fontSize: 14,
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        final item = items[i];
        return Dismissible(
          key: ValueKey(item.relativePath),
          direction: controller.busy
              ? DismissDirection.none
              : DismissDirection.endToStart,
          confirmDismiss: (_) => _confirmDelete(item),
          background: Container(
            color: Colors.red.withValues(alpha: 0.08),
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: Icon(Icons.delete, color: Colors.red.shade400),
          ),
          onDismissed: (_) async {
            await controller.deleteItem(item);
            if (controller.error != null) await controller.refresh();
          },
          child: ListTile(
            enabled: !controller.busy,
            selected: _selectedPath == item.relativePath,
            selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            leading: _kImageExtensions.contains(_extensionOf(item.name))
                ? _ListThumbnail(controller: controller, item: item)
                : Icon(
                    _iconForItem(item),
                    color: item.isDirectory
                        ? Colors.orange.shade700
                        : Colors.blueGrey.shade400,
                  ),
            title: Text(item.name, style: const TextStyle(fontSize: 14)),
            subtitle: Text(
              [
                if (item.lastModified != null) _fmtTime(item.lastModified!),
                if (!item.isDirectory && item.size != null)
                  _fmtSize(item.size!),
              ].join('  ·  '),
              style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
            ),
            trailing: PopupMenuButton<String>(
              tooltip: '操作',
              enabled: !controller.busy,
              onSelected: (action) => _onItemAction(item, action),
              itemBuilder: (_) {
                final isImg = _kImageExtensions
                    .contains(_extensionOf(item.name));
                final isText = _kTextExtensions
                        .contains(_extensionOf(item.name)) ||
                    item.name.split('.').length <= 1;
                final openLabel = item.isDirectory
                    ? '打开文件夹'
                    : (isImg ? '查看图片' : isText ? '查看文件' : '打开文件');
                return [
                  PopupMenuItem(value: 'open', child: Text(openLabel)),
                  const PopupMenuItem(value: 'download', child: Text('下载到本地')),
                  const PopupMenuItem(value: 'rename', child: Text('重命名')),
                  const PopupMenuItem(value: 'delete', child: Text('删除')),
                ];
              },
            ),
            onTap: () {
              _selectItem(item);
              if (item.isDirectory) {
                controller.enterDirectory(item.relativePath);
              } else {
                _preview(item);
              }
            },
          ),
        );
      },
    );
  }

  Future<void> _onItemAction(SmbFileItem item, String action) async {
    _selectItem(item);
    switch (action) {
      case 'open':
        if (item.isDirectory) {
          controller.enterDirectory(item.relativePath);
        } else {
          _preview(item); // routes to text / image / system handler
        }
        break;
      case 'download':
        final dir = pickFolder(title: '选择保存目录');
        if (dir != null) {
          final saved = await controller.download(item, dir);
          if (saved != null) {
            _snack('已保存到 $saved');
          } else if (controller.wasCancelled) {
            _snack('已取消下载');
          } else {
            _snack('下载失败。');
          }
        }
        break;
      case 'rename':
        final newName = await _promptText('重命名', '输入新名称',
            initial: item.name);
        if (newName != null &&
            newName.isNotEmpty &&
            newName != item.name) {
          await controller.renameItem(item, newName);
        }
        break;
      case 'delete':
        if (await _confirmDelete(item)) await controller.deleteItem(item);
        break;
    }
  }

  Future<bool> _confirmDelete(SmbFileItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.isDirectory ? '删除文件夹' : '删除文件'),
        content: Text(
          item.isDirectory
              ? '确定删除“${item.name}”及其中的全部内容吗？此操作不可撤销。'
              : '确定删除“${item.name}”吗？此操作不可撤销。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Route a file to the right preview / open path.
  void _preview(SmbFileItem item) {
    final ext = _extensionOf(item.name);
    if (_kTextExtensions.contains(ext) || item.name.split('.').length <= 1) {
      _textPreview(item);
    } else if (_kImageExtensions.contains(ext)) {
      _imagePreview(item);
    } else {
      // Known and unknown binary types both defer to Windows file associations.
      _openWithSystem(item);
    }
  }

  /// Download the file to a temp dir and invoke the Windows default program.
  Future<void> _openWithSystem(SmbFileItem item) async {
    final tempPath = await controller.openWithDefault(item);
    if (!mounted) return;
    if (tempPath == null) {
      _snack(controller.wasCancelled
          ? '已取消打开'
          : '无法打开 "${item.name}"：${controller.error ?? "未知错误"}');
    }
  }

  /// Run a preview read behind a modal loading indicator, always dismissing it.
  Future<T?> _runWithLoading<T>(Future<T> Function() task) async {
    if (!mounted) return null;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      return await task();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  /// Shared responsive frame for text and image previews.
  Future<void> _showPreviewDialog({
    required String title,
    required Widget content,
    String? footer,
  }) {
    final size = MediaQuery.sizeOf(context);
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: (size.width * 0.86).clamp(280.0, 1100.0).toDouble(),
          height: (size.height * 0.82).clamp(240.0, 820.0).toDouble(),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(dialogContext),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(child: content),
                if (footer != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      footer,
                      style: TextStyle(
                          color: Colors.grey.shade500, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Show an image in a dialog using `Image.memory`.
  Future<void> _imagePreview(SmbFileItem item) async {
    final bytes = await _runWithLoading(() => controller.readImage(item));
    if (!mounted) return;
    if (bytes == null) {
      _snack('读取图片失败：${controller.error ?? "未知错误"}');
      return;
    }
    final images = controller.items
        .where((entry) =>
            !entry.isDirectory &&
            _kImageExtensions.contains(_extensionOf(entry.name)))
        .toList();
    final initialIndex = images.indexWhere(
      (entry) => entry.relativePath == item.relativePath,
    );
    await showDialog<void>(
      context: context,
      builder: (_) => _ImagePreviewDialog(
        images: images,
        initialIndex: initialIndex < 0 ? 0 : initialIndex,
        initialBytes: bytes,
        loadImage: controller.readImage,
        onChanged: _selectItem,
      ),
    );
  }

  Future<void> _textPreview(SmbFileItem item) async {
    final content = await _runWithLoading(() => controller.readText(item));
    if (!mounted) return;
    if (content == null) {
      _snack('读取失败：${controller.error ?? "未知错误"}');
      return;
    }
    await _showPreviewDialog(
      title: '查看文件：${item.name}',
      content: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Scrollbar(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              content.length > 100000
                  ? '${content.substring(0, 100000)}\n\n…（内容过长，已截断）'
                  : content,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
        ),
      ),
    );
  }

  Future<String?> _promptText(String title, String hint,
      {String initial = ''}) async {
    if (!mounted) return null;
    final c = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, c.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    c.dispose();
    return result;
  }
}

class _ListThumbnail extends StatefulWidget {
  const _ListThumbnail({required this.controller, required this.item});

  final SmbController controller;
  final SmbFileItem item;

  @override
  State<_ListThumbnail> createState() => _ListThumbnailState();
}

class _ListThumbnailState extends State<_ListThumbnail> {
  late Future<Uint8List?> _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _ListThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.item.relativePath != widget.item.relativePath ||
        oldWidget.item.size != widget.item.size ||
        oldWidget.item.lastModified != widget.item.lastModified) {
      _load();
    }
  }

  void _load() {
    _bytes = widget.controller.readThumbnail(widget.item);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) {
          return Icon(Icons.image_outlined, color: Colors.blueGrey.shade400);
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.memory(
            bytes,
            width: 40,
            height: 40,
            fit: BoxFit.cover,
            cacheWidth: (40 * MediaQuery.devicePixelRatioOf(context)).round(),
            errorBuilder: (_, __, ___) =>
                Icon(Icons.image_outlined, color: Colors.blueGrey.shade400),
          ),
        );
      },
    );
  }
}

class _ImagePreviewDialog extends StatefulWidget {
  const _ImagePreviewDialog({
    required this.images,
    required this.initialIndex,
    required this.initialBytes,
    required this.loadImage,
    required this.onChanged,
  });

  final List<SmbFileItem> images;
  final int initialIndex;
  final Uint8List initialBytes;
  final Future<Uint8List?> Function(SmbFileItem) loadImage;
  final ValueChanged<SmbFileItem> onChanged;

  @override
  State<_ImagePreviewDialog> createState() => _ImagePreviewDialogState();
}

class _ImagePreviewDialogState extends State<_ImagePreviewDialog> {
  late int _index;
  late Uint8List? _bytes;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _bytes = widget.initialBytes;
  }

  Future<void> _showImage(int index) async {
    if (_loading || index < 0 || index >= widget.images.length) return;
    final item = widget.images[index];
    setState(() {
      _index = index;
      _bytes = null;
      _loading = true;
    });
    widget.onChanged(item);
    final bytes = await widget.loadImage(item);
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _loading = false;
    });
  }

  KeyEventResult _onKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.arrowLeft &&
        key != LogicalKeyboardKey.arrowUp &&
        key != LogicalKeyboardKey.arrowRight &&
        key != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    if (_loading) return KeyEventResult.handled;
    final previous =
        key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowUp;
    unawaited(_showImage(_index + (previous ? -1 : 1)));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.images[_index];
    final size = MediaQuery.sizeOf(context);
    final footer = item.size == null
        ? '←/↑ 上一张    →/↓ 下一张'
        : '${_fmtSize(item.size!)}  ·  ←/↑ 上一张    →/↓ 下一张';
    return Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: (size.width * 0.86).clamp(280.0, 1100.0).toDouble(),
          height: (size.height * 0.82).clamp(240.0, 820.0).toDouble(),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '查看图片：${item.name}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Text('${_index + 1}/${widget.images.length}'),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Container(
                    color: Colors.grey.shade100,
                    child: Center(
                      child: _loading
                          ? const CircularProgressIndicator()
                          : _bytes == null
                              ? const Text('读取图片失败')
                              : InteractiveViewer(
                                  minScale: 0.5,
                                  maxScale: 4.0,
                                  child: Image.memory(
                                    _bytes!,
                                    fit: BoxFit.contain,
                                    filterQuality: FilterQuality.medium,
                                    errorBuilder: (_, __, ___) => const Text(
                                      '图片无法解码，可下载后用系统程序打开',
                                      style: TextStyle(
                                        color: Colors.grey,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    footer,
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ helpers
String _extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

IconData _iconForItem(SmbFileItem item) {
  if (item.isDirectory) return Icons.folder;
  final ext = _extensionOf(item.name);
  if (_kImageExtensions.contains(ext)) return Icons.image_outlined;
  if (_kVideoExtensions.contains(ext)) return Icons.movie_outlined;
  if (_kAudioExtensions.contains(ext)) return Icons.audio_file_outlined;
  if (_kArchiveExtensions.contains(ext)) return Icons.folder_zip_outlined;
  if (ext == 'pdf') return Icons.picture_as_pdf_outlined;
  if (_kTextExtensions.contains(ext)) return Icons.description_outlined;
  return Icons.insert_drive_file_outlined;
}

String _fmtSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1048576) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1073741824) {
    return '${(bytes / 1048576).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1073741824).toStringAsFixed(2)} GB';
}

String _fmtTime(DateTime d) {
  String two(int x) => x.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}';
}

class CrumbBar extends StatelessWidget {
  final List<String> crumbs;
  final void Function(int index) onNavigate;

  const CrumbBar(
      {super.key, required this.crumbs, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          InkWell(
            onTap: () => onNavigate(-1),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.home, size: 14),
                  const SizedBox(width: 4),
                  Text('根目录',
                      style: TextStyle(
                          fontSize: 13,
                          color: crumbs.isEmpty
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey)),
                ],
              ),
            ),
          ),
          for (final (i, crumb) in crumbs.indexed) ...[
            const Icon(
                Icons.chevron_right, size: 14, color: Colors.grey),
            InkWell(
              onTap: () => onNavigate(i),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  crumb,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: i == crumbs.length - 1
                        ? FontWeight.bold
                        : FontWeight.normal,
                    color: i == crumbs.length - 1
                        ? Theme.of(context).colorScheme.primary
                        : Colors.grey,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
