import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/smb_controller.dart';
import '../native/native_dialogs.dart';
import '../smb/smb_service.dart';

/// Extensions whose contents can be previewed inline as plain text.
const _kTextExtensions = <String>{
  'txt',
  'log',
  'md',
  'json',
  'yaml',
  'yml',
  'toml',
  'ini',
  'dart',
  'js',
  'ts',
  'py',
  'c',
  'cpp',
  'h',
  'java',
  'go',
  'rs',
  'xml',
  'csv',
  'sh',
  'ps1',
  'bat',
  'lua',
  'php',
  'rb',
  'swift',
};

/// Extensions that can be shown in-app with `Image.memory`.
const _kImageExtensions = <String>{
  'png',
  'jpg',
  'jpeg',
  'gif',
  'bmp',
  'webp',
  'ico',
};

const _kVideoExtensions = <String>{
  'mp4',
  'mkv',
  'avi',
  'mov',
  'wmv',
  'flv',
  'webm',
  'm4v',
  '3gp',
};

const _kAudioExtensions = <String>{
  'mp3',
  'wav',
  'flac',
  'aac',
  'ogg',
  'wma',
  'm4a',
  'mid',
};

const _kArchiveExtensions = <String>{'zip', 'rar', '7z', 'tar', 'gz'};

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.autoConnect = true});

  final bool autoConnect;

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
  bool _autoConnecting = false;
  SavedConnection? _autoTarget;
  String? _selectedPath;

  @override
  void initState() {
    super.initState();
    controller.addListener(_onChanged);
    if (widget.autoConnect && controller.saved.isNotEmpty) {
      _autoConnecting = true;
      _autoTarget = controller.saved.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _restoreLastConnection();
      });
    }
  }

  Future<void> _restoreLastConnection() async {
    final target = _autoTarget;
    if (target == null) return;
    try {
      await controller.openSaved(target);
      _snack('已自动连接 ${target.server}');
    } catch (_) {
      // The connection error stays visible in the form for manual recovery.
    } finally {
      if (mounted) {
        setState(() {
          _autoConnecting = false;
          _autoTarget = null;
        });
      }
    }
  }

  Future<void> _openSaved(SavedConnection connection) {
    return _runGuardedUi(() async {
      await controller.openSaved(connection);
      return '已连接 ${connection.server}';
    });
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
    final scheme = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 280);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.lan_rounded, color: scheme.primary, size: 19),
            ),
            const SizedBox(width: 10),
            const Text('Samba Client'),
          ],
        ),
        actions: [
          if (active != null) ...[
            IconButton(
              tooltip: '刷新',
              onPressed: controller.refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
            const SizedBox(width: 4),
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: FilledButton.tonalIcon(
                onPressed: controller.busy ? null : controller.closeActive,
                icon: const Icon(Icons.link_off_rounded, size: 18),
                label: const Text('断开连接'),
                style: FilledButton.styleFrom(minimumSize: const Size(44, 42)),
              ),
            ),
          ] else if (MediaQuery.widthOf(context) >= 720)
            const Padding(
              padding: EdgeInsets.only(right: 20),
              child: Center(
                child: Text(
                  '本地会话 · 不映射网络驱动器',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ),
            ),
        ],
      ),
      body: AnimatedSwitcher(
        duration: duration,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: active == null
            ? KeyedSubtree(
                key: const ValueKey('connection'),
                child: _buildConnectionPanel(),
              )
            : KeyedSubtree(
                key: const ValueKey('browser'),
                child: _buildFileBrowser(),
              ),
      ),
    );
  }

  // ------------------------------------------------------------ connection
  Widget _buildConnectionPanel() {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 940;
        final horizontalPadding = constraints.maxWidth < 600 ? 20.0 : 36.0;
        final form = _buildConnectionForm();
        final saved = _buildSavedConnections();
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 32,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1160),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          Icons.folder_shared_outlined,
                          color: scheme.primary,
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '连接 Samba 共享',
                              style: text.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.7,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '输入共享信息，或从最近连接继续。文件只通过当前 SMB 会话传输。',
                              style: text.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 7, child: form),
                        const SizedBox(width: 24),
                        Expanded(flex: 5, child: saved),
                      ],
                    )
                  else ...[
                    form,
                    const SizedBox(height: 24),
                    saved,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildConnectionForm() {
    final scheme = Theme.of(context).colorScheme;
    final target = _autoTarget;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '新建连接',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              '服务器和共享名为必填项，用户名与密码可留空。',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
            if (_autoConnecting && target != null) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(Icons.history_rounded, color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '正在自动连接最近使用的\n${target.label}',
                        style: TextStyle(
                          color: scheme.onPrimaryContainer,
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            LayoutBuilder(
              builder: (context, constraints) {
                final server = TextField(
                  controller: _server,
                  enabled: !controller.busy,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '服务器（IP 或主机名）',
                    hintText: '192.168.1.10 或 nas',
                    prefixIcon: Icon(Icons.dns_outlined),
                  ),
                  onSubmitted: (_) => _connect(),
                );
                final share = TextField(
                  controller: _share,
                  enabled: !controller.busy,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '共享名',
                    hintText: 'public',
                    prefixIcon: Icon(Icons.folder_shared_outlined),
                  ),
                  onSubmitted: (_) => _connect(),
                );
                if (constraints.maxWidth < 520) {
                  return Column(
                    children: [server, const SizedBox(height: 14), share],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: server),
                    const SizedBox(width: 14),
                    Expanded(child: share),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final username = TextField(
                  controller: _user,
                  enabled: !controller.busy,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '用户名（可留空）',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                );
                final password = TextField(
                  controller: _pass,
                  enabled: !controller.busy,
                  obscureText: !_showPass,
                  enableSuggestions: false,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _connect(),
                  decoration: InputDecoration(
                    labelText: '密码（可留空）',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      tooltip: _showPass ? '隐藏密码' : '显示密码',
                      icon: Icon(
                        _showPass
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                      ),
                      onPressed: () {
                        setState(() => _showPass = !_showPass);
                      },
                    ),
                  ),
                );
                if (constraints.maxWidth < 520) {
                  return Column(
                    children: [username, const SizedBox(height: 14), password],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: username),
                    const SizedBox(width: 14),
                    Expanded(child: password),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text(
                '记住连接并自动重连',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              ),
              subtitle: const Text(
                '下次启动时自动连接最近使用的共享',
                style: TextStyle(fontSize: 12),
              ),
              value: _remember,
              onChanged: controller.busy
                  ? null
                  : (value) => setState(() => _remember = value ?? false),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: controller.busy ? null : _connect,
                icon: controller.busy
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link_rounded, size: 20),
                label: Text(_autoConnecting ? '正在自动连接…' : '连接'),
                style: FilledButton.styleFrom(minimumSize: const Size(44, 52)),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '凭据仅保存在当前 Windows 账户下，并使用本地混淆存储；公共设备上请勿保存敏感凭据。',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 11,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
            if (controller.error != null) ...[
              const SizedBox(height: 18),
              _buildErrorBanner(controller.error!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSavedConnections() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '最近连接',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (controller.saved.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${controller.saved.length}',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '点击记录即可重新连接，最近使用的排在最前。',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 20),
          if (controller.saved.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 34),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.folder_off_outlined,
                      size: 34,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.65),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '还没有保存的连接',
                      style: TextStyle(color: scheme.onSurface, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '成功连接后，可在这里快速访问。',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: controller.saved.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final connection = controller.saved[index];
                  final account = connection.username.isEmpty
                      ? '匿名访问'
                      : connection.username;
                  return Material(
                    color: scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(12),
                    child: ListTile(
                      enabled: !controller.busy,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(
                            alpha: 0.65,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.folder_shared_outlined,
                          size: 20,
                          color: scheme.primary,
                        ),
                      ),
                      title: Text(
                        connection.label,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        index == 0 ? '最近使用 · $account' : account,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      onTap: () => _openSaved(connection),
                      trailing: IconButton(
                        tooltip: '删除此记录',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 19,
                        ),
                        onPressed: controller.busy
                            ? null
                            : () => controller.removeSaved(connection),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 20, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              message,
              style: TextStyle(
                color: scheme.onErrorContainer,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------- file browser
  Widget _buildFileBrowser() {
    final conn = controller.active!;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        _buildShareStrip(conn),
        Expanded(
          child: Material(
            color: scheme.surfaceContainerLowest,
            child: Column(
              children: [
                _buildWorkspaceBar(),
                const Divider(height: 1),
                Expanded(child: _buildFileList()),
              ],
            ),
          ),
        ),
        if (controller.activity != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: _buildOperationStatus(),
          ),
        ],
        if (controller.error != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: _buildErrorBanner(controller.error!),
          ),
        ],
      ],
    );
  }

  /// Compact connection summary with live share capacity.
  Widget _buildShareStrip(SmbConnection conn) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.widthOf(context);
    final account = conn.username.isEmpty ? '匿名访问' : conn.username;
    final usage = controller.diskUsage;
    return Container(
      height: 56,
      padding: EdgeInsets.symmetric(horizontal: width < 600 ? 14 : 20),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(Icons.lan_outlined, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    conn.label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (width >= 840) ...[
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      '$account · SMB 2/3',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (usage != null && width >= 640) ...[
            const SizedBox(width: 12),
            _DiskUsageMeter(usage: usage, showBar: width >= 940),
          ],
          const SizedBox(width: 16),
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
          ),
          if (width >= 520) ...[
            const SizedBox(width: 6),
            Text(
              '已连接',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  /// Breadcrumb and primary actions share one slim row on wide windows.
  Widget _buildWorkspaceBar() {
    final scheme = Theme.of(context).colorScheme;
    final crumbs = controller.crumbs;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inlineActions = constraints.maxWidth >= 860;
        final showLabels = constraints.maxWidth >= 720;
        final showCount = constraints.maxWidth >= 620;
        final actions = _buildHeaderActions(showLabels: showLabels);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 10, 2),
              child: Row(
                children: [
                  IconButton(
                    onPressed: crumbs.isEmpty || controller.busy
                        ? null
                        : () => controller.goUp(),
                    tooltip: '上级目录',
                    icon: const Icon(Icons.arrow_upward_rounded, size: 19),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 34,
                      height: 34,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: CrumbBar(
                      crumbs: crumbs,
                      onNavigate: (index) {
                        if (!controller.busy) {
                          controller.goUp(crumbIndex: index);
                        }
                      },
                    ),
                  ),
                  if (showCount) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${controller.items.length} 个项目',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                  if (inlineActions) ...[
                    const SizedBox(width: 10),
                    Container(
                      width: 1,
                      height: 20,
                      color: scheme.outlineVariant,
                    ),
                    const SizedBox(width: 6),
                    ...actions,
                  ],
                ],
              ),
            ),
            if (!inlineActions)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(spacing: 8, runSpacing: 8, children: actions),
                ),
              ),
          ],
        );
      },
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
    final scheme = Theme.of(context).colorScheme;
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.sync_rounded, color: scheme.primary, size: 21),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${controller.activity}$count',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 9),
                LinearProgressIndicator(value: progress, minHeight: 5),
              ],
            ),
          ),
          if (controller.canCancel) ...[
            const SizedBox(width: 8),
            IconButton(
              onPressed: controller.cancelCurrentOperation,
              icon: const Icon(Icons.close_rounded, size: 19),
              tooltip: '取消传输',
              visualDensity: VisualDensity.compact,
            ),
          ],
        ],
      ),
    );
  }

  String _formatBytes(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(0)} KB'
      : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  List<Widget> _buildHeaderActions({required bool showLabels}) {
    final hasFiles = controller.items.any((item) => !item.isDirectory);
    return [
      _headerAction(
        icon: Icons.drive_folder_upload_outlined,
        label: '上传文件夹',
        onPressed: controller.busy ? null : _doUpload,
        primary: true,
        showLabel: showLabels,
      ),
      _headerAction(
        icon: Icons.create_new_folder_outlined,
        label: '新建文件夹',
        onPressed: controller.busy ? null : _newFolder,
        showLabel: showLabels,
      ),
      _headerAction(
        icon: Icons.file_download_outlined,
        label: '全部下载',
        onPressed: controller.busy || !hasFiles ? null : _downloadAll,
        showLabel: showLabels,
      ),
    ];
  }

  Widget _headerAction({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    required bool showLabel,
    bool primary = false,
  }) {
    if (!showLabel) {
      return IconButton(
        tooltip: label,
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        padding: EdgeInsets.zero,
      );
    }
    const padding = EdgeInsets.symmetric(horizontal: 10, vertical: 6);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(9),
    );
    const textStyle = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);
    if (primary) {
      return FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: Icon(icon, size: 17),
        label: Text(label),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 34),
          padding: padding,
          shape: shape,
          textStyle: textStyle,
          visualDensity: VisualDensity.compact,
        ),
      );
    }
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      label: Text(label),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 34),
        padding: padding,
        shape: shape,
        textStyle: textStyle,
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Future<void> _newFolder() async {
    final name = await _promptText('新建文件夹', '输入文件夹名称');
    if (name == null || name.isEmpty) return;
    await controller.createFolder(name);
  }

  Widget _buildFileList() {
    final scheme = Theme.of(context).colorScheme;
    final items = controller.items;
    if (items.isEmpty) {
      final hasError = controller.error != null;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  hasError
                      ? Icons.cloud_off_outlined
                      : Icons.folder_open_outlined,
                  size: 30,
                  color: hasError ? scheme.error : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                hasError ? '暂时无法显示此目录' : '这个文件夹是空的',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                hasError ? '请查看下方错误信息，然后重试。' : '可上传本地文件夹，或新建一个文件夹。',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 2),
      itemBuilder: (context, index) {
        final item = items[index];
        final isImage = _kImageExtensions.contains(_extensionOf(item.name));
        return Dismissible(
          key: ValueKey(item.relativePath),
          direction: controller.busy
              ? DismissDirection.none
              : DismissDirection.endToStart,
          confirmDismiss: (_) => _confirmDelete(item),
          background: Container(
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: Icon(Icons.delete_outline_rounded, color: scheme.error),
          ),
          onDismissed: (_) async {
            await controller.deleteItem(item);
            if (controller.error != null) await controller.refresh();
          },
          child: ListTile(
            enabled: !controller.busy,
            selected: _selectedPath == item.relativePath,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 2,
            ),
            leading: isImage
                ? _ListThumbnail(controller: controller, item: item)
                : Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      _iconForItem(item),
                      size: 19,
                      color: item.isDirectory
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
            title: Text(
              item.name,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                [
                  if (item.lastModified != null) _fmtTime(item.lastModified!),
                  if (!item.isDirectory && item.size != null)
                    _fmtSize(item.size!),
                ].join('  ·  '),
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
              ),
            ),
            // Isolate each row tooltip from ListView's merged semantics tree.
            trailing: Semantics(
              container: true,
              child: PopupMenuButton<String>(
                tooltip: '操作',
                enabled: !controller.busy,
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (action) => _onItemAction(item, action),
                itemBuilder: (_) {
                  final isText =
                      _kTextExtensions.contains(_extensionOf(item.name)) ||
                      item.name.split('.').length <= 1;
                  final openLabel = item.isDirectory
                      ? '打开文件夹'
                      : (isImage
                            ? '查看图片'
                            : isText
                            ? '查看文件'
                            : '打开文件');
                  return [
                    PopupMenuItem(value: 'open', child: Text(openLabel)),
                    const PopupMenuItem(
                      value: 'download',
                      child: Text('下载到本地'),
                    ),
                    const PopupMenuItem(value: 'rename', child: Text('重命名')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('删除', style: TextStyle(color: scheme.error)),
                    ),
                  ];
                },
              ),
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
        final newName = await _promptText('重命名', '输入新名称', initial: item.name);
        if (newName != null && newName.isNotEmpty && newName != item.name) {
          await controller.renameItem(item, newName);
        }
        break;
      case 'delete':
        if (await _confirmDelete(item)) await controller.deleteItem(item);
        break;
    }
  }

  Future<bool> _confirmDelete(SmbFileItem item) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(Icons.delete_outline_rounded, color: scheme.error),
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
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('删除'),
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
      _snack(
        controller.wasCancelled
            ? '已取消打开'
            : '无法打开 "${item.name}"：${controller.error ?? "未知错误"}',
      );
    }
  }

  /// Run a preview read behind a modal loading indicator, always dismissing it.
  Future<T?> _runWithLoading<T>(Future<T> Function() task) async {
    if (!mounted) return null;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Dialog(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24, vertical: 22),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              SizedBox(width: 16),
              Text('正在读取文件…'),
            ],
          ),
        ),
      ),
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
    final scheme = Theme.of(context).colorScheme;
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
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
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
        .where(
          (entry) =>
              !entry.isDirectory &&
              _kImageExtensions.contains(_extensionOf(entry.name)),
        )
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
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Scrollbar(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              content.length > 100000
                  ? '${content.substring(0, 100000)}\n\n…（内容过长，已截断）'
                  : content,
              style: const TextStyle(
                fontFamily: 'Consolas',
                fontFamilyFallback: ['Microsoft YaHei UI'],
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<String?> _promptText(
    String title,
    String hint, {
    String initial = '',
  }) async {
    if (!mounted) return null;
    final c = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(labelText: title, hintText: hint),
          onSubmitted: (_) => Navigator.pop(dialogContext, c.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, c.text),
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
          return Icon(
            Icons.image_outlined,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.memory(
            bytes,
            width: 40,
            height: 40,
            fit: BoxFit.cover,
            cacheWidth: (40 * MediaQuery.devicePixelRatioOf(context)).round(),
            errorBuilder: (_, _, _) => Icon(
              Icons.image_outlined,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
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
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp;
    unawaited(_showImage(_index + (previous ? -1 : 1)));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.images[_index];
    final size = MediaQuery.sizeOf(context);
    final scheme = Theme.of(context).colorScheme;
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
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                    ),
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
                                errorBuilder: (_, _, _) => Text(
                                  '图片无法解码，可下载后用系统程序打开',
                                  style: TextStyle(
                                    color: scheme.onSurfaceVariant,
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
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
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

String _fmtCapacity(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 || unit <= 1 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String _fmtTime(DateTime d) {
  String two(int x) => x.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}';
}

/// Compact "used / free" readout for the connected share.
class _DiskUsageMeter extends StatelessWidget {
  const _DiskUsageMeter({required this.usage, required this.showBar});

  final SmbDiskUsage usage;
  final bool showBar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final percent = (usage.usedRatio * 100).round();
    return Tooltip(
      message:
          '已用 ${_fmtCapacity(usage.usedBytes)} / 共 ${_fmtCapacity(usage.totalBytes)}（$percent%）',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '已用 ${_fmtCapacity(usage.usedBytes)}',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
          if (showBar) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 84,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: usage.usedRatio,
                  minHeight: 4,
                  backgroundColor: scheme.surfaceContainerHighest,
                  color: usage.usedRatio >= 0.9 ? scheme.error : scheme.primary,
                ),
              ),
            ),
          ],
          const SizedBox(width: 10),
          Text(
            '剩余 ${_fmtCapacity(usage.freeBytes)}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class CrumbBar extends StatelessWidget {
  final List<String> crumbs;
  final void Function(int index) onNavigate;

  const CrumbBar({super.key, required this.crumbs, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildCrumb(
            context,
            label: '根目录',
            index: -1,
            selected: crumbs.isEmpty,
            showHome: true,
          ),
          for (final (index, crumb) in crumbs.indexed) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
            ),
            _buildCrumb(
              context,
              label: crumb,
              index: index,
              selected: index == crumbs.length - 1,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCrumb(
    BuildContext context, {
    required String label,
    required int index,
    required bool selected,
    bool showHome = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.08)
          : const Color(0x00000000),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => onNavigate(index),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showHome) ...[
                Icon(
                  Icons.home_outlined,
                  size: 15,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
