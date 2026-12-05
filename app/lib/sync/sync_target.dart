// The synchronization target of a database: an SFTP location, a file on a
// Windows share or another file on the phone. Stored with the recent file
// (no secret is stored: the user name and the password of a server come
// from an entry of the open database).
class SyncTarget {
  SyncTarget.sftp({
    required String this.host,
    this.port = 22,
    required String this.path,
    this.credentialEntry,
    this.userName,
  })  : kind = 'sftp',
        share = null,
        domain = null,
        uri = null,
        name = null;

  /// A file on a Windows share. [path] is the path of the file in the share,
  /// with forward slashes and without a slash at the start.
  SyncTarget.smb({
    required String this.host,
    required String this.share,
    required String this.path,
    this.credentialEntry,
    this.userName,
    this.domain,
  })  : kind = 'smb',
        port = 445,
        uri = null,
        name = null;

  SyncTarget.file({required String this.uri, required String this.name})
      : kind = 'file',
        host = null,
        port = 22,
        path = null,
        share = null,
        domain = null,
        credentialEntry = null,
        userName = null;

  final String kind;

  // SFTP and Windows share
  final String? host;
  final int port;
  final String? path;

  /// UUID (base64, as in the file) of the entry that holds the user name
  /// and the password for the server.
  final String? credentialEntry;

  /// User name when it differs from the user name of the entry.
  final String? userName;

  // Windows share
  final String? share;

  /// Windows domain or workgroup of the account (optional).
  final String? domain;

  // Local file
  final String? uri;
  final String? name;

  bool get isSftp => kind == 'sftp';
  bool get isSmb => kind == 'smb';

  String get label => switch (kind) {
        'sftp' => 'sftp://$host${port == 22 ? '' : ':$port'}$path',
        'smb' => 'smb://$host/$share/$path',
        _ => name ?? 'file',
      };

  Map<String, Object?> toJson() => {
        'kind': kind,
        if (isSftp) ...{
          'host': host,
          'port': port,
          'path': path,
          'credentialEntry': credentialEntry,
          'userName': userName,
        } else if (isSmb) ...{
          'host': host,
          'share': share,
          'path': path,
          'credentialEntry': credentialEntry,
          'userName': userName,
          'domain': domain,
        } else ...{
          'uri': uri,
          'name': name,
        },
      };

  static SyncTarget? fromJson(Map<String, Object?>? j) {
    if (j == null) return null;
    switch (j['kind']) {
      case 'sftp':
        final host = j['host'] as String?;
        final path = j['path'] as String?;
        if (host == null || path == null) return null;
        return SyncTarget.sftp(
          host: host,
          port: (j['port'] as num?)?.toInt() ?? 22,
          path: path,
          credentialEntry: j['credentialEntry'] as String?,
          userName: j['userName'] as String?,
        );
      case 'smb':
        final host = j['host'] as String?;
        final share = j['share'] as String?;
        final path = j['path'] as String?;
        if (host == null || share == null || path == null) return null;
        return SyncTarget.smb(
          host: host,
          share: share,
          path: path,
          credentialEntry: j['credentialEntry'] as String?,
          userName: j['userName'] as String?,
          domain: j['domain'] as String?,
        );
      case 'file':
        final uri = j['uri'] as String?;
        if (uri == null) return null;
        return SyncTarget.file(uri: uri, name: j['name'] as String? ?? 'file');
    }
    return null;
  }

  /// The share and the file path of a Windows share location, from the path
  /// parts after the server. Null when the share or the file is missing.
  static (String, String)? _shareAndPath(Iterable<String> parts) {
    final p = parts.map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (p.length < 2) return null;
    return (p.first, p.skip(1).join('/'));
  }

  /// Cleans the file path of a Windows share that the user typed: both
  /// slash forms are accepted, slashes at the start and the end go away.
  static String cleanSharePath(String text) =>
      text.split(RegExp(r'[\\/]')).map((s) => s.trim()).where((s) => s.isNotEmpty).join('/');

  /// Parses a KeePass file/URL text of a trigger: "sftp://host[:port]/path",
  /// "smb://server/share/path", the Windows form "\\server\share\path" or a
  /// `content` location. Returns null for other forms.
  static SyncTarget? fromUrl(String url, {String? userName}) {
    final text = url.trim();
    final user = (userName != null && userName.isNotEmpty) ? userName : null;

    // Windows form (UNC), as KeePass for Windows stores it.
    if (text.startsWith(r'\\')) {
      final parts = text.substring(2).split(RegExp(r'[\\/]'));
      final host = parts.first.trim();
      final sp = _shareAndPath(parts.skip(1));
      if (host.isEmpty || sp == null) return null;
      return SyncTarget.smb(host: host, share: sp.$1, path: sp.$2, userName: user);
    }

    final u = Uri.tryParse(text);
    if (u == null) return null;
    if (u.scheme == 'sftp' && u.host.isNotEmpty) {
      return SyncTarget.sftp(
        host: u.host,
        port: u.hasPort ? u.port : 22,
        path: Uri.decodeComponent(u.path),
        userName: user ?? (u.userInfo.isEmpty ? null : u.userInfo),
      );
    }
    if (u.scheme == 'smb' && u.host.isNotEmpty) {
      // The SMB library has no port setting: another port is refused.
      if (u.hasPort && u.port != 445) return null;
      final sp = _shareAndPath(u.pathSegments);
      if (sp == null) return null;
      // User part: "user" or "domain;user".
      String? domain;
      String? urlUser;
      if (u.userInfo.isNotEmpty) {
        final info = Uri.decodeComponent(u.userInfo.split(':').first);
        final i = info.indexOf(';');
        if (i >= 0) {
          domain = info.substring(0, i);
          urlUser = info.substring(i + 1);
        } else {
          urlUser = info;
        }
      }
      return SyncTarget.smb(
        host: u.host,
        share: sp.$1,
        path: sp.$2,
        userName: user ?? ((urlUser == null || urlUser.isEmpty) ? null : urlUser),
        domain: (domain == null || domain.isEmpty) ? null : domain,
      );
    }
    if (u.scheme == 'content') return SyncTarget.file(uri: text, name: u.pathSegments.isEmpty ? text : u.pathSegments.last);
    return null;
  }
}
