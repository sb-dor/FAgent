import 'package:meta/meta.dart';

/// The site a remote is on, as far as FAgent can open its pages.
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
  const GitRemote({required this.name, required this.host, required this.path});

  /// Reads [url] as git does: `https://…`, `ssh://…`, `git@host:path` or a folder.
  factory GitRemote.parse(String name, String url) {
    final uri = url.contains('://') ? Uri.tryParse(url) : null;
    final scp = uri == null ? _scp.firstMatch(url) : null;
    final (host, path) = switch ((uri, scp)) {
      (final Uri uri, _) when uri.scheme != 'file' => (uri.host, Uri.decodeComponent(uri.path)),
      (_, final RegExpMatch scp) => (scp[1]!, scp[2]!),
      _ => ('', url),
    };
    if (host.isEmpty) return GitRemote(name: name, host: '', path: path);
    return GitRemote(
      name: name,
      host: host.toLowerCase(),
      path: path.replaceAll(RegExp(r'^/+|/+$|\.git/*$'), ''),
    );
  }

  /// `git@github.com:owner/name.git`. One letter before the colon is a drive of Windows.
  static final RegExp _scp = RegExp(r'^(?:[^@/\s]+@)?([^:/\s]{2,}):(?!//)(.+)$');

  /// `origin`.
  final String name;

  /// `github.com`; empty for a folder.
  final String host;

  /// `owner/name`, or the folder.
  final String path;

  /// Where the repository is, for people; never with a user or a password.
  String get address => host.isEmpty ? path : '$host/$path';

  /// The account or group the repository belongs to.
  String get owner => path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : path;

  /// The site, or `null` when FAgent does not know its pages.
  GitForge? get forge => switch (host) {
    '' => null,
    'bitbucket.org' => GitForge.bitbucket,
    _ when host.split('.').any((part) => part == 'github' || part == 'ghe') => GitForge.gitHub,
    _ when host.split('.').any((part) => part == 'gitlab') => GitForge.gitLab,
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is GitRemote && other.name == name && other.host == host && other.path == path;

  @override
  int get hashCode => Object.hash(name, host, path);

  @override
  String toString() => '$name $address';
}
