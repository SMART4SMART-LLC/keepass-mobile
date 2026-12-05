// The synchronization target of a database: an SFTP location or another
// file on the phone. Stored with the recent file (no secret is stored: the
// SFTP user name and password come from an entry of the open database).
class SyncTarget {
  SyncTarget.sftp({
    required String this.host,
    this.port = 22,
    required String this.path,
    this.credentialEntry,
    this.userName,
  })  : kind = 'sftp',
        uri = null,
        name = null;

  SyncTarget.file({required String this.uri, required String this.name})
      : kind = 'file',
        host = null,
        port = 22,
        path = null,
        credentialEntry = null,
        userName = null;

  final String kind;

  // SFTP
  final String? host;
  final int port;
  final String? path;

  /// UUID (base64, as in the file) of the entry that holds the user name
  /// and the password for the SFTP server.
  final String? credentialEntry;

  /// User name when it differs from the user name of the entry.
  final String? userName;

  // Local file
  final String? uri;
  final String? name;

  bool get isSftp => kind == 'sftp';

  String get label => isSftp ? 'sftp://$host${port == 22 ? '' : ':$port'}$path' : (name ?? 'file');

  Map<String, Object?> toJson() => {
        'kind': kind,
        if (isSftp) ...{
          'host': host,
          'port': port,
          'path': path,
          'credentialEntry': credentialEntry,
          'userName': userName,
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
      case 'file':
        final uri = j['uri'] as String?;
        if (uri == null) return null;
        return SyncTarget.file(uri: uri, name: j['name'] as String? ?? 'file');
    }
    return null;
  }

  /// Parses a KeePass file/URL text of a trigger: "sftp://host[:port]/path"
  /// or a `content` location. Returns null for other forms.
  static SyncTarget? fromUrl(String url, {String? userName}) {
    final u = Uri.tryParse(url.trim());
    if (u == null) return null;
    if (u.scheme == 'sftp' && u.host.isNotEmpty) {
      return SyncTarget.sftp(
        host: u.host,
        port: u.hasPort ? u.port : 22,
        path: Uri.decodeComponent(u.path),
        userName: (userName != null && userName.isNotEmpty) ? userName : (u.userInfo.isEmpty ? null : u.userInfo),
      );
    }
    if (u.scheme == 'content') return SyncTarget.file(uri: url.trim(), name: u.pathSegments.isEmpty ? url : u.pathSegments.last);
    return null;
  }
}
