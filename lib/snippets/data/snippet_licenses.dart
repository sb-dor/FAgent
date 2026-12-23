import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The notices of the collections the built-in snippets come from, by the name of the collection.
const Map<String, String> _notices = <String, String>{
  'Flutter Snippets': 'assets/snippets/LICENSE-flutter-snippets.txt',
  'Flutter Plus': 'assets/snippets/LICENSE-flutter-plus.txt',
};

bool _registered = false;

/// Adds the notices of the built-in snippets to the [LicenseRegistry]. They are read from [bundle]
/// (the [rootBundle] by default) each time the licences are shown, not before.
///
/// Later calls do nothing: the registry lives as long as the app, while the initialization may run
/// again.
void registerSnippetLicenses({AssetBundle? bundle}) {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() => _read(bundle ?? rootBundle));
}

Stream<LicenseEntry> _read(AssetBundle bundle) async* {
  for (final MapEntry(key: collection, value: asset) in _notices.entries) {
    yield LicenseEntryWithLineBreaks(<String>[
      collection,
    ], await bundle.loadString(asset, cache: false));
  }
}
