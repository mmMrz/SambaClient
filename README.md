# Samba Client

一个面向 Windows 的轻量 Samba（SMB2/3）文件客户端，使用 Flutter 和 Dart 构建。应用直接连接 SMB 共享，可浏览和管理文件，并在应用内预览图片与文本。

## 功能

- 连接 SMB 共享、匿名登录和历史连接管理
- 浏览目录、面包屑导航和文件排序
- 递归上传文件夹，单文件下载和批量下载
- 显示传输进度，并可取消传输
- 新建文件夹、重命名和删除
- 图片和文本预览；图片列表使用懒加载缩略图
- 将其他文件类型下载到临时缓存后，用 Windows 默认程序打开

## 技术栈

- **平台：** Windows 10/11 x64
- **UI 框架：** Flutter 3.50 或更高版本
- **语言：** Dart 3.12.2 或更高版本（见 `pubspec.yaml` 的 SDK 约束）
- **SMB：** `dart_smb2` 0.5.0，支持 SMB 2.0–3.1；底层使用 libsmb2
- **其他依赖：** `ffi` 用于调用 Windows 系统 API，`path` 用于路径处理，`cupertino_icons` 提供图标

应用通过自己的 SMB 会话直接访问 TCP 445 端口，不映射网络驱动器，也不使用 UNC/WNet 重定向器。Windows 文件夹选择和默认程序打开通过 Dart FFI 调用系统 API，不依赖原生 Flutter 插件。

## 环境要求

- Flutter SDK（Windows 桌面支持已启用）
- Visual Studio 2022 或 Build Tools，安装 **Desktop development with C++** 工作负载
- 能访问目标 Samba 服务器的网络；防火墙允许 TCP 445

可先运行以下命令确认 Flutter 与 Windows 构建工具已就绪：

```powershell
flutter doctor -v
```

## 运行

在项目根目录执行：

```powershell
flutter pub get
flutter run -d windows
```

首次构建时，`dart_smb2` 的构建钩子会下载并校验所需的 libsmb2 原生二进制，因此需要联网。

## 连接配置

应用没有需要手工创建的配置文件或环境变量。启动后在连接面板填写：

1. **服务器**：NAS 的 IP 地址或主机名。
2. **共享名**：Samba 导出的共享名称。
3. **用户名和密码**：按服务器要求填写；匿名访问时用户名留空。跨域环境可尝试 `域名\用户名`。
4. 需要保存连接时勾选“记住连接”，然后点击“连接”。

首次使用时请确认服务器允许该账号访问共享，且客户端与服务器之间的 TCP 445 端口可达。

## 发布构建

```powershell
flutter build windows --release
```

生成目录通常为 `build\windows\x64\runner\Release\`。分发时复制整个 `Release` 目录，而不只是 `samba_client.exe`，因为程序还需要同目录下的 DLL 和 `data` 资源目录。

## 本地数据与安全

- 历史连接保存在 `%APPDATA%\samba_client\connections.json`，不属于项目目录，也不会随代码提交。
- 保存的密码使用本地混淆，不是强加密。不要在不可信的 Windows 账户上保存敏感凭据。
- “用默认程序打开”会先将文件放入应用缓存目录；退出时应用会尝试清理缓存。
- 本仓库忽略测试目录、探针工具、构建结果和 Flutter 生成文件。连接凭据及测试填充值不应提交。

## 分支约定

- `dev`：日常开发分支
- `test`：集成测试分支；从 `dev` 合并待测版本
- `master`：正式发布分支；只合并已验证的版本
