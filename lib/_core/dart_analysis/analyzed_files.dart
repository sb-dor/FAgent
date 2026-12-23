/// Which files the Dart analysis server takes part in.
library;

import 'package:path/path.dart' as p;

/// A `.dart` file.
bool isDartFile(String path) => path.endsWith('.dart');

/// A `pubspec.yaml`, in any folder.
bool isPubspec(String path) => p.basename(path) == 'pubspec.yaml';

/// A file the server is told about: Dart or `pubspec.yaml`.
bool isAnalyzedFile(String path) => isDartFile(path) || isPubspec(path);

/// The LSP language of the analyzed file [path].
String lspLanguageOf(String path) => isPubspec(path) ? 'yaml' : 'dart';
