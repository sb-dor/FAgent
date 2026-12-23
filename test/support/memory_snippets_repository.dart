import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_code_agent/snippets/data/snippets_repository.dart';
import 'package:flutter_code_agent/snippets/models/snippet_library.dart';

/// [ISnippetsRepository] in memory: the test sets [library].
final class MemorySnippetsRepository implements ISnippetsRepository {
  /// Creates the repository with [library] already read.
  MemorySnippetsRepository([SnippetLibrary? library])
    : library = ValueNotifier<SnippetLibrary>(library ?? SnippetLibrary());

  @override
  final ValueNotifier<SnippetLibrary> library;

  /// How often [load] was called.
  int loads = 0;

  /// How often [openUserFile] was called.
  int opened = 0;

  /// When set, [load] ends with it.
  Completer<void>? loading;

  /// When set, [openUserFile] ends with it.
  Completer<void>? opening;

  /// When set, [openUserFile] fails with it.
  Exception? openError;

  @override
  Future<void> load() async {
    loads++;
    await loading?.future;
  }

  @override
  Future<void> openUserFile() async {
    opened++;
    await opening?.future;
    if (openError case final error?) throw error;
  }

  @override
  Future<void> dispose() async => library.dispose();
}
