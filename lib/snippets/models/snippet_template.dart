import 'package:meta/meta.dart';

/// {@template snippet_template}
/// A snippet as its file has it: the short names it is found by and the text it inserts.
/// {@endtemplate}
@immutable
final class SnippetTemplate {
  /// {@macro snippet_template}
  const SnippetTemplate({required this.prefixes, required this.description, required this.body});

  /// The short names, in the order of the file; at least one.
  final List<String> prefixes;

  /// What it inserts, for the row in the list.
  final String description;

  /// The text with its tab stops and variables, not parsed yet.
  final String body;

  @override
  String toString() => 'SnippetTemplate(${prefixes.join(', ')})';
}
