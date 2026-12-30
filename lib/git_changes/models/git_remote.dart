import 'package:meta/meta.dart';

/// The site a remote is on, as far as Flarness can open its pages.
enum GitForge {
  /// GitHub, also the one of a company.
  gitHub,

  /// GitLab, also the one of a company.
  gitLab,

  /// bitbucket.org.
  bitbucket,
}

/// {@template git_remote}
/// A remote of a repository.
/// {@endtemplate}
@immutable
final class GitRemote {
  /// {@macro git_remote}
  const GitRemote({
    required this.name,
    required this.host,
    required this.path,
    this.port,
    this.isAlias = false,
  });

  /// Reads [url] as git does: `https://…`, `ssh://…`, `git@host:path` or a folder.
  factory GitRemote.parse(String name, String url) {
    final scheme = _scheme.firstMatch(url)?[1]?.toLowerCase();
    if (scheme == 'file') return GitRemote(name: name, host: '', path: url);
    if (scheme == null) {
      final scp = _scp.firstMatch(url);
      if (scp == null) return GitRemote(name: name, host: '', path: url);
      return _ssh(name, scp[1]!, scp[2]!);
    }
    final match = _url.firstMatch(url);
    final path = match?[3] ?? '';
    // Whatever this is, it may hold a password.
    if (match == null || path.contains('@')) {
      return GitRemote(name: name, host: '', path: '$scheme://…');
    }
    if (scheme.contains('ssh')) return _ssh(name, match[1]!, path);
    return GitRemote(
      name: name,
      host: match[1]!.toLowerCase(),
      port: int.tryParse(match[2] ?? ''),
      path: _withoutSuffix(_decoded(path)),
    );
  }

  /// The port of ssh is not the one of the site, and the host may be a name of `~/.ssh/config`.
  static GitRemote _ssh(String name, String host, String path) {
    final site = _site(host.toLowerCase());
    return GitRemote(
      name: name,
      host: site,
      path: _withoutSuffix(path),
      isAlias: !site.contains('.'),
    );
  }

  static String _site(String host) => switch (host) {
    'ssh.github.com' => 'github.com',
    'altssh.gitlab.com' => 'gitlab.com',
    'altssh.bitbucket.org' => 'bitbucket.org',
    _ => _secondAccount.firstMatch(host)?[1] ?? host,
  };

  static String _decoded(String path) {
    if (_badEscape.hasMatch(path)) return path;
    try {
      return Uri.decodeComponent(path);
    } on FormatException {
      return path;
    }
  }

  static final RegExp _badEscape = RegExp('%(?![0-9a-fA-F]{2})');

  static String _withoutSuffix(String path) => path.replaceAll(RegExp(r'^/+|/+$|\.git/*$'), '');

  static final RegExp _scheme = RegExp(r'^([a-zA-Z][\w+.-]*)://');

  /// Host, port and path. The user and the password go up to the last `@` before the path.
  static final RegExp _url = RegExp(
    r'^[a-zA-Z][\w+.-]*://(?:[^/]*@)?([\w.-]+|\[[\da-fA-F:.]+\])(?::(\d*))?(?:/(.*))?$',
  );

  /// `git@github.com:owner/name.git`. One letter before the colon is a drive of Windows.
  static final RegExp _scp = RegExp(r'^(?:[^@/\s]+@)?([^:/\s]{2,}):(?!//)(.+)$');

  /// `github.com-work`, the usual way to have two accounts. No real host ends like this.
  static final RegExp _secondAccount = RegExp(
    r'^(github\.com|gitlab\.com|bitbucket\.org)[-_][\w-]+$',
  );

  /// `origin`.
  final String name;

  /// `github.com`; empty for a folder.
  final String host;

  /// `owner/name`, or the folder.
  final String path;

  /// The port of the site, unless it is the usual one.
  final int? port;

  /// [host] is only a name on this computer: there is no site to open.
  final bool isAlias;

  /// Where the repository is, for people; never with a user or a password.
  String get address => switch ((host, port)) {
    ('', _) => path,
    (_, null) => '$host/$path',
    (_, final int port) => '$host:$port/$path',
  };

  /// The account or group the repository belongs to.
  String get owner => path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : path;

  /// The site, or `null` when Flarness does not know its pages.
  GitForge? get forge => switch (host) {
    _ when isAlias || host.isEmpty => null,
    'bitbucket.org' => GitForge.bitbucket,
    _ when host.split('.').any((part) => part == 'github' || part == 'ghe') => GitForge.gitHub,
    _ when host.split('.').any((part) => part == 'gitlab') => GitForge.gitLab,
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is GitRemote &&
      other.name == name &&
      other.host == host &&
      other.port == port &&
      other.path == path;

  @override
  int get hashCode => Object.hash(name, host, port, path);

  @override
  String toString() => '$name $address';
}
