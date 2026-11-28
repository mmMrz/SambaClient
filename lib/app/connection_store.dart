// Persists "saved connections" as a JSON file under the app-support dir.
// Passwords are obfuscated (XOR + base64) — this is a local convenience, not
// strong security; the OS already trusts the user account that runs the app.
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:path/path.dart' as p;

import '../smb/smb_service.dart';

class ConnectionStore {
  final io.File _file;

  ConnectionStore._(this._file);

  factory ConnectionStore({io.Directory? directory}) {
    // Tests can inject an isolated directory; production uses APPDATA.
    final dir = directory ??
        io.Directory(p.join(
            io.Platform.environment['APPDATA'] ?? '.', 'samba_client'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return ConnectionStore._(io.File(p.join(dir.path, 'connections.json')));
  }

  // Obfuscation key (per-install). Not secret-grade.
  static const _obfKey = 0x5A;
  static const _utf8Prefix = 'v1:';

  String _encode(String plain) {
    if (plain.isEmpty) return '';
    // UTF-8 first: XOR operates on bytes, so non-ASCII credentials survive.
    final bytes = utf8.encode(plain).map((b) => b ^ _obfKey).toList();
    return '$_utf8Prefix${base64Encode(bytes)}';
  }

  String _decode(String enc) {
    if (enc.isEmpty) return '';
    if (enc.startsWith(_utf8Prefix)) {
      final bytes = base64Decode(enc.substring(_utf8Prefix.length));
      return utf8.decode(bytes.map((b) => b ^ _obfKey).toList());
    }
    // Backward compatibility with records written by the legacy codec.
    final bytes = base64Decode(enc);
    return String.fromCharCodes(bytes.map((b) => b ^ _obfKey).toList());
  }

  List<SavedConnection> load() {
    if (!_file.existsSync()) return [];
    try {
      final raw = jsonDecode(_file.readAsStringSync()) as List<dynamic>;
      final result = <SavedConnection>[];
      for (final e in raw) {
        try {
          final m = e as Map<String, dynamic>;
          final c = SavedConnection.fromJson(m);
          result.add(SavedConnection(
            server: c.server,
            share: c.share,
            username: c.username,
            password: _decode((m['password'] as String?) ?? ''),
            createdAt: c.createdAt,
          ));
        } catch (_) {
          // One damaged record must not hide every other saved connection.
        }
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  /// Persist the full list, obfuscating each password on the way out.
  void _commit(List<SavedConnection> all) {
    final list = all
        .map((c) => {
              ...c.toJson(),
              'password': _encode(c.password),
            })
        .toList();
    _file.writeAsStringSync(jsonEncode(list));
  }

  /// Existing records that do not match the given server/share pair.
  List<SavedConnection> _exclude(String server, String share) => load()
      .where((x) => !(x.server == server && x.share == share))
      .toList();

  void add(SavedConnection c) {
    final all = _exclude(c.server, c.share);
    all.insert(0, c);
    _commit(all);
  }

  void remove(String server, String share) => _commit(_exclude(server, share));
}
