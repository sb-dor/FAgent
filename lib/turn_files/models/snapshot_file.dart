import 'package:meta/meta.dart';

/// {@template snapshot_file}
/// One version of a file as git keeps it: its kind ([mode]) and its content ([hash]). A file that
/// is not there has no [SnapshotFile].
/// {@endtemplate}
@immutable
final class SnapshotFile {
  /// {@macro snapshot_file}
  const SnapshotFile({required this.mode, required this.hash, this.original});

  /// Reads what [toString] wrote; `null` for anything else.
  static SnapshotFile? parse(Object? text) => switch (text) {
    final String text => switch (text.split(' ')) {
      [final mode, final hash, ...final rest]
          when mode.isNotEmpty && hash.isNotEmpty && rest.length < 2 =>
        SnapshotFile(mode: mode, hash: hash, original: rest.firstOrNull),
      _ => null,
    },
    _ => null,
  };

  /// The mode of a repository inside the repository: git knows its commit, not its files.
  static const String repositoryMode = '160000';

  /// `100644`, `100755` (executable) or `120000` (a link).
  final String mode;

  /// The id of the content in the object folder.
  final String hash;

  /// The SHA-256 of the file on disk, kept beside the objects, when git converts the content (a
  /// filter, line ends): [hash] is then not all there was. Two versions git sees no difference
  /// between are equal whatever it is.
  final String? original;

  /// This version with the [original] of the file.
  SnapshotFile withOriginal(String? original) =>
      original == null ? this : SnapshotFile(mode: mode, hash: hash, original: original);

  /// Whether [a] and [b] are different content, also where only the originals tell.
  static bool differ(SnapshotFile? a, SnapshotFile? b) =>
      a != b || (a?.original != null && b?.original != null && a?.original != b?.original);

  @override
  bool operator ==(Object other) =>
      other is SnapshotFile && other.mode == mode && other.hash == hash;

  @override
  int get hashCode => Object.hash(mode, hash);

  @override
  String toString() => <String>[mode, hash, ?original].join(' ');
}

/// What happened to one file between two moments; `null` means that it was not there.
typedef SnapshotChange = ({SnapshotFile? before, SnapshotFile? after});
