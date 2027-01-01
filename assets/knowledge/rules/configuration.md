---
name: configuration
description: "Build-time configuration with --dart-define, no .env assets, what assets and fonts ship, generated icon fonts and asset paths, and the app icon."
---

# Configuration

## Rules

- Build-time values (API URL, flavor, public keys) come from `--dart-define` or
  `--dart-define-from-file`, read with `const String.fromEnvironment(...)`. No `flutter_dotenv`
  and no `.env` file among the assets.
- Everything in `assets` ships inside the app, readable by anyone who has it (on the web it is a
  plain `GET` away). Never put credentials there. `.gitignore` keeps a `.env` out of git, not out of
  the app: listed in `assets`, it still ships, and a web build serves it to anyone.
- No secret belongs on the client at all: anything compiled into or shipped with the app can be
  extracted. A key the app must have is restricted on the provider's side instead. See
  `docs/rules/security.md`.
- Fonts go under `flutter: fonts:`, not `assets`. Google fonts too: ship the files, do not
  fetch them at run time. See "Assets and fonts".
- The version is `MAJOR.MINOR.PATCH+BUILD` in `pubspec.yaml`: semantic versioning for the name, and
  a build number that grows with every build, set by CI. See "Versioning".
- Every change users or developers should know about adds an entry to `CHANGELOG.md` under
  `[Unreleased]` in the same pull request; a release turns that section into the new version. See
  "Changelog".

## Build-time values

Pass values to the build and read them as compile-time constants:

```bash
flutter run --dart-define=API_URL=https://api.example.com --dart-define=FLAVOR=dev
flutter build apk --dart-define-from-file=config/prod.json
```

```dart
// lib/_core/config/config.dart
abstract final class Config {
  static const String apiUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://api.example.com',
  );
  static const String flavor = String.fromEnvironment('FLAVOR', defaultValue: 'dev');
  static const bool isProduction = flavor == 'prod';
}
```

- Read them only in `const` expressions: `String.fromEnvironment`, `bool.fromEnvironment` and
  `int.fromEnvironment` are guaranteed only when evaluated as constants.
- `--dart-define-from-file` takes a `.json` or a `.env` file; repeat the flag for several files, and
  a `--dart-define` with the same key wins. The file stays on the build machine: only the values
  are compiled in. (That is the difference from `flutter_dotenv`, which ships the `.env` file
  itself as an asset.)
- In CI, take the values from the CI's secrets: `--dart-define=MAPS_KEY=${{ secrets.MAPS_KEY }}`.
- Where `--dart-define` cannot be used, generate a Dart file before the build, keep it out of git,
  and import its constants:

```bash
echo "const String mapsKey = '$MAPS_KEY';" > lib/_core/config/env.dart
```

- Keep one `Config` (in `_core/config/`) as the only place that reads the environment; the rest
  of the app imports its constants.

### The Sentry DSN

The DSN of the crash reporter is a build-time value, not a secret (an ingest key can only send
events), and it still stays out of the repository: the owner of the project puts their own into
`config/sentry.local.json` (git-ignored) with one key per app, `SENTRY_DSN`:

```json
{ "SENTRY_DSN": "https://<key>@<host>/<project>" }
```

```dart
// lib/_core/config/config.dart
static const String sentryDsn = String.fromEnvironment('SENTRY_DSN');
```

- Pass the file as a `--dart-define-from-file` (a later file wins over an earlier one):
  `flutter run -d macos --dart-define-from-file=config/sentry.local.json`. In a project with a
  Makefile, the `run` and `build` targets pass it when the file exists, so a clone without the
  file still builds.
- An empty DSN switches sending off. The log and the queue are still kept, so the errors are
  there once a DSN is set (what was recorded before the user's consent is still never sent, see
  "Crash reports" in `docs/rules/security.md`).
- One key per app: an app of a monorepo reads its own `SENTRY_DSN` from its own file, so the apps
  report to separate Sentry projects. Do not add a second key for a variant of the same app.
- The `environment` of an event is the flavor (`dev`, `prod`) and the `release` is the app
  version.
- On macOS the app is sandboxed and may open no outgoing connection unless its entitlements say
  so: a new project gets `<key>com.apple.security.network.client</key><true/>` in
  `macos/Runner/DebugProfile.entitlements` and `Release.entitlements`. Without it nothing reaches
  Sentry or Crashlytics (the check of the connection always fails). Keep it there, and add it to a
  macOS app made before.
- The project's `.gitignore` lists `config/sentry.local.json`; a committed `config/*.json` holds
  only empty values.

## Flavors

A flavor is one more app built from the same code: its own application and bundle ID, name, icon,
splash, Firebase app and signing key. `flutter run --flavor globex` picks the Gradle product
flavor of that name on Android, the Xcode scheme of that name on iOS and macOS, a separate build
folder on Windows and Linux, and in Dart sets `appFlavor` (`package:flutter/services.dart`), a
compile-time constant. The web has no flavors.

- **Flavor and environment are two things.** The flavor says which app (a brand, a store
  listing); the environment says which backend and settings, from
  `--dart-define-from-file=config/<flavor>/<environment>.json`. A staging build is a flavor only
  when it must be installed next to the production app (its own `applicationIdSuffix`); otherwise
  it is an environment of the same app.
- **Dart reads the flavor as constants** (`app_brand.dart`): `AppBrand.current` and the brand's
  names, logos and accent colors are `static const`, so `const` widgets keep working and the
  other brand's branches are removed from the build. Not `static get`, which turns every check into
  a run-time one. Business logic is the same for every flavor; only presentation and
  configuration differ, and a brand-specific widget is chosen in one place.
- **Check the combination at startup**: every config file carries a `BRAND` key, and
  `validateBrandBuild()` stops the app when the config belongs to another flavor, instead of
  building one brand pointed at the other's server. Every config file has the same keys.
- `pubspec.yaml`: `default-flavor: <name>` keeps plain `flutter run` (and builds without a flavor)
  working once Android has product flavors. Assets only one brand ships go under
  `- path: assets/brands/globex/` with `flavors: [globex]`; builds of other flavors, and
  `flutter test` without `--flavor globex`, do not have them.
- **Native checklist.**
  - Android: `productFlavors` with the same names. The label is `@string/app_name` from
    `src/<flavor>/res/values/strings.xml`, and anything in `src/<flavor>/` replaces `src/main/`.
    The `signingConfig` goes on each flavor and none on the `release` build type, which would
    override it. `google-services.json` needs a client for every application ID, or the build
    fails.
  - iOS: `Debug-<flavor>`, `Profile-<flavor>` and `Release-<flavor>` configurations, each with an
    xcconfig, plus a **shared** scheme named exactly like the flavor. The Podfile maps every new
    configuration to `:debug` or `:release`. `PRODUCT_BUNDLE_IDENTIFIER` and the app icon set are
    set per configuration, `Info.plist` reads the name from an xcconfig variable, and a build phase
    copies the flavor's `GoogleService-Info.plist`.
  - Icons and splash: one `flutter_launcher_icons-<flavor>.yaml` and
    `flutter_native_splash-<flavor>.yaml` per flavor. Once flavor files exist, the plain
    `flutter_launcher_icons.yaml` is ignored.
- **Builds**: outputs get the flavor in their path
  (`build/app/outputs/bundle/globexRelease/app-globex-release.aab`), so copy each one away before
  building the next. CI runs one job per flavor, with that flavor's secrets. Google Play takes the
  first upload of a new app only by hand.

### `app_brand.dart`

```dart
// file: app_brand.dart
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appFlavor;

/// The flavor this build was made with; builds without one (web, tests) are the default brand.
const String kFlavor = appFlavor ?? 'acme';

/// Whether this is the Globex app: a constant, so the other brand's code is removed.
const bool kIsGlobex = kFlavor == 'globex';

/// The apps built from this code.
enum AppBrand {
  acme,
  globex;

  /// The brand of this build.
  static const AppBrand current = kIsGlobex ? globex : acme;
}

/// What differs between the brands' presentation.
@immutable
final class BrandConfig {
  const BrandConfig._({required this.appName, required this.logoAsset});

  static const BrandConfig current = kIsGlobex
      ? BrandConfig._(appName: 'Globex', logoAsset: 'assets/brands/globex/logo.png')
      : BrandConfig._(appName: 'Acme', logoAsset: 'assets/brands/acme/logo.png');

  final String appName;
  final String logoAsset;
}

/// Stops the app when the flavor is unknown or the config file belongs to another brand.
void validateBrandBuild() {
  if (appFlavor case final String flavor
      when !AppBrand.values.any((brand) => brand.name == flavor)) {
    throw StateError('Unknown flavor "$flavor"');
  }
  const configBrand = String.fromEnvironment('BRAND');
  if (configBrand.isNotEmpty && configBrand != AppBrand.current.name) {
    throw StateError('The config is for "$configBrand", but this is the ${AppBrand.current.name} app');
  }
}
```

## Signing the Android release

Android installs an update only over a build with the same signature, and Google Play refuses the debug
key with which `flutter create` signs a release. Google Play has
[two keys](https://developer.android.com/studio/publish/app-signing): the *upload key* is yours and
signs what you send; the *app signing key*, as a rule made and held by Google, signs what the phones get.

- A lost upload key can be reset in the Play Console. The app signing key can be exchanged for your own
  only [before the first open test or production release](https://support.google.com/googleplay/android-developer/answer/9842756).
- With Google's key, an APK you built yourself does not update the version from Google Play, nor the other
  way round. For people outside the store take the signed universal APK from the Play Console ("Latest
  releases and bundles", the bundle, "Downloads").
- An app that is not in Google Play has only your key: when it is lost, nobody can update the app.

**Make the key** once, outside the project. This is a step for the owner: `keytool` asks for the password
itself, so it gets neither into the chat nor into the history of the shell. The name in `-dname` can be
read in every APK. `keytool` comes with Android Studio (on a Mac in
`/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/`).

```bash
mkdir -p ~/keys/shop && chmod 700 ~/keys/shop
keytool -genkeypair -v -storetype PKCS12 -keystore ~/keys/shop/upload.jks \
  -alias upload -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Shop"
```

**Describe it** in `android/key.properties`, which git ignores, or better outside the project, in
`~/keys/shop/key.properties`, named by `ANDROID_KEY_PROPERTIES`. `storeFile` is a full path, without `~`;
a PKCS12 file has one password for both:

```properties
storeFile=/full/path/to/upload.jks
storePassword=<the password>
keyAlias=upload
keyPassword=<the same password>
```

**Use it** in `android/app/build.gradle.kts` (checked with Flutter 3.50.4):

```kotlin
import java.util.Properties

val keyPropertiesFile =
    System.getenv("ANDROID_KEY_PROPERTIES")?.let { file(it) } ?: rootProject.file("key.properties")
val keyProperties = Properties()
if (keyPropertiesFile.exists()) keyPropertiesFile.inputStream().use { keyProperties.load(it) }

android {
    signingConfigs {
        create("release") {
            storeFile = keyProperties.getProperty("storeFile")?.let { file(it) }
            storePassword = keyProperties.getProperty("storePassword")
            keyAlias = keyProperties.getProperty("keyAlias")
            keyPassword = keyProperties.getProperty("keyPassword")
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}
```

Without the key a release build stops with "Keystore file not set for signing config release"; a debug
build needs none. Do not fall back to the debug key: such a build looks finished,
and nobody can install it over the app they have.

**Check the fingerprint**: the SHA-256 of the key and of the build are the same.

```bash
keytool -list -v -keystore ~/keys/shop/upload.jks -alias upload
~/Library/Android/sdk/build-tools/<version>/apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```

**Keep a copy** of the key in two places besides the computer, such as an encrypted drive and a password
manager, with the password in the password manager. Not in git and not in a chat.

## Versioning

`version: 1.4.2+1777062097` in `pubspec.yaml` is the version name (`1.4.2`, shown to users and in
the stores) and the build number (after the `+`). `flutter build --build-name=1.4.2
--build-number=...` overrides both, which is how CI sets them.

- **The name: semantic versioning.** It tells a reader what kind of update this is: a patch for a
  fix, a minor version for features, a major one for a change that breaks what users or other
  apps rely on. Calendar versions (`26.4.25`) say only when; several builds on one day (a hotfix,
  a staging or beta build, a web or self-hosted release that skips store review) then need a
  build number anyway.
- **The build number: always larger than the last one**, across every build that may be
  installed, staging and beta included. The stores require it: Google Play rejects a
  `versionCode` it has seen, and App Store Connect one that is not higher for the same version.
- **A number once given out is never used again**, also when a store refused the build or it was
  withdrawn. Builds for several platforms from one commit share their number.
- **A build that is given out gets a git tag** on its commit: `git tag v1.4.2+12`, then
  `git push origin v1.4.2+12`. So a crash report leads to the code, and the used numbers can be seen with
  `git tag -l 'v*'`.
- **The version is written only in `pubspec.yaml`.** The Flutter tool gives it to the platforms and to
  Dart (`appBuildName` and `appBuildNumber` of `package:flutter/services.dart`). Use digits and dots
  only: iOS and macOS take no suffix such as `-beta`.
- **Unix time works as the build number** (`--build-number=$(date +%s)`): it always grows, and no
  counter has to be stored anywhere. Its limits:
  - Android's `versionCode` may be at most 2,100,000,000, which Unix time reaches on 2036-07-18.
    With `--split-per-abi`, Flutter adds 1000, 2000 or 4000 per ABI, which still fits.
    With small numbers an APK for all ABIs then no longer installs over a split one: do not give
    out both kinds.
  - Windows keeps each part of a file version in 16 bits (at most 65535), so a ten-digit build
    number does not fit; MSIX packages have the same limit. A Windows build needs a small number:
    the CI run number, or the days since a fixed date.
  - Where those limits bite, use the CI run number (`github.run_number`) everywhere.
- On the web, `flutter build web` writes the version and the build number to `version.json`, which
  `package_info_plus` reads; on the other platforms they end up in the platform's own fields.

### Changelog

`CHANGELOG.md` at the root of the project lists every release, newest first. New projects start
with one.

```markdown
## [Unreleased]

## [1.4.0] - 2026-11-06

### Added

- Orders can be filtered by status and date on the orders screen.

### Improved

- The product list keeps its scroll position after a refresh.

### Fixed

- Signing out on one device no longer signs the user out on the others.

### Technical

- Upgraded to Flutter 3.47 and moved the database to drift 2.35.
```

- One section per release: `## [<version>] - <YYYY-MM-DD>`, with the version name from
  `pubspec.yaml` without the build number. A build that only raises the build number (a staging
  upload, a rebuilt release) gets no section.
- Inside it, only the groups that have entries, in this order: `Added` (new features), `Improved`
  (changes to what exists), `Fixed` (bugs), `Technical` (upgrades, CI, refactors users do not see).
- An entry is one or two sentences about what changed for the person who uses the app: the
  screen, the action, the result. Not the files, classes or commits; the pull request has those.
- Every pull request with such a change adds its entry under `## [Unreleased]`, so nothing has to
  be reconstructed from the history at release time.
- A release, in one commit: rename `[Unreleased]` to the new version and today's date, add an
  empty `## [Unreleased]` above it, and raise `version:` in `pubspec.yaml`. The entries choose the
  step: only `Fixed` and `Technical` is a patch, anything `Added` or `Improved` a minor version, a
  change that breaks what users or other apps rely on a major one.
- The section is also the source of the store's "What's new" text: shorten it, do not rewrite it.

## Secrets

Secrets, obfuscation and what an installed app gives away: `docs/rules/security.md`.

## Assets and fonts

- Every file listed under `flutter: assets:` is bundled with the app: it makes the app bigger, and
  on the web each one is downloaded with a `GET` to the web server. List only what the app shows,
  and do not ship sources (design files, unused SVGs).
- Fonts are declared under `flutter: fonts:`. That section takes only fonts, and icon fonts are
  tree-shaken in release builds (`--tree-shake-icons`, on by default): only the glyphs the code
  uses, through constant `IconData`, stay in `MaterialIcons` and other icon fonts. Text fonts ship
  whole: include only the weights the design uses.
- A Google font is a font file like any other: download the weights the design uses, declare
  them under `flutter: fonts:` and set `fontFamily` in the theme, with no package. `google_fonts`
  downloads each font from `fonts.gstatic.com` the first time it is used
  (`GoogleFonts.config.allowRuntimeFetching` is `true` by default): the first launch without a
  network shows the fallback font, and every install calls Google's servers. If the project uses
  the package, ship the files under `flutter: assets:` with the names the Google Fonts download
  gives them (`Lato-Bold.ttf`; the package finds them in the asset manifest before fetching), and
  set `GoogleFonts.config.allowRuntimeFetching = false` in `main`: a missing file then throws
  ("allowRuntimeFetching is false but font ... was not found in the application assets")
  instead of being fetched. (From the `google_fonts` 9.0.0 source and README.)
- Prefer WebP to PNG and JPEG for raster images: often a third smaller or more at the same quality.
  It matters most on the web, where every asset the first screen needs is downloaded before it
  appears. Keep the PNG sources and convert at build time with the `webp` transformer (below), so
  no path changes; or convert once with ImageMagick (with WebP support), then update every
  reference in `pubspec.yaml` and the code from `.png` to `.webp`:

```bash
cd assets
find . -name '*.png' -exec mogrify -format webp {} \;   # writes x.webp next to x.png
find . -name '*.png' -delete                            # only after checking the results
```

- Asset paths typed as strings fail only at run time. Generate them: `spider` (dev dependency,
  `dart run spider build`) reads `spider.yaml` and writes a class of `static const String` paths
  per group. Set `use_part_of: false` (the file `spider create` writes has `true`, and the rules
  use no `part` files), and `generate_tests: true` for a test that each file exists. In a package
  with `flutter` under `dependencies` the generated test imports `flutter_test`, so no `test`
  dependency is needed; do not add `package:test` to a Flutter app, where it can make
  `pub get` fail (see "Pub workspaces" in `docs/rules/tooling.md`). Checked with spider 4.2.3:

```yaml
# spider.yaml
generate_tests: true
no_comments: true
export: true
use_part_of: false
package: _core/resources            # lib/_core/resources/images.dart
groups:
  - path: assets/images
    class_name: Images               # Images.logo == 'assets/images/logo.png'
    types: [ .png, .webp ]
```

  A class of paths is not a "magic numbers" constants file: paths are not design values. Icons in
  a font need no paths at all (`AppIcons.search`).


### Icons

- **Icons are a font.** The app's icons, drawn as SVGs by the designer, are turned into one icon
  font (IcoMoon, Fontello, FlutterIcon or a similar generator) and used as `const IconData`
  constants (`static const IconData home = IconData(0xe800, fontFamily: 'AppIcons')`) in the
  `Icon` widget. A glyph is drawn like text: no loading, no parsing, the color and size come from
  `IconTheme`, and it scales with the text. A release build keeps only the glyphs the code uses
  (icon tree shaking is on by default); a non-`const` `IconData` anywhere makes that build fail,
  and each icon font family must be a single font file. A glyph has one color: an icon with
  several colors or a gradient is an illustration (below).
- **The font is generated from the SVGs** by the designer's tool or on the command line with
  `icon_font_generator` (dev dependency). It writes the `.otf` and a class of `static const
  IconData` constants; register the font under `flutter: fonts:` with the same family name.
  Checked with 4.1.0:

```bash
dart run icon_font_generator:generator assets/icons assets/fonts/app_icons.otf \
  --font-name AppIcons --class-name AppIcons \
  --output-class-file lib/_core/design/app_icons.dart --no-ignore-shapes
```

  `--no-ignore-shapes` turns `<circle>`, `<rect>` and other shapes into paths (by default they
  are skipped); `-r` also reads subfolders. Never edit the outputs: re-run the command when an
  icon changes and keep the font and the class from the same run. A build does not run it, so
  commit both, or run it in CI before building.
- **Multi-colour illustrations** are compiled when the app is built (the `vector_graphics_compiler`
  transformer below) and shown with `VectorGraphic(loader: AssetBytesLoader('assets/x.svg'))`.
- **Simple shapes** (a notch, a badge, a divider with a curve) are a `CustomPainter`.
- **`flutter_svg` at run time** is for SVGs that only arrive at run time. It compiles each
  distinct SVG from XML into a `vector_graphics` picture on first use (in an isolate through
  `compute`, which on the web runs on the main thread), keeps up to 100 compiled results, and
  keeps the picture only while a widget shows it. It does not reparse on every frame, but a list
  where every row shows different SVG icons compiles each of them, and on the web every SVG
  asset is one more download.

### The app icon

The launcher icon is not a Flutter asset: it lives in the platform folders. `flutter create` makes
only `ic_launcher.png` files for Android and no adaptive icon (checked with Flutter 3.50.2).
Generate the full set with `flutter_launcher_icons` (dev dependency; checked with 0.14.4):

```yaml
# flutter_launcher_icons.yaml, then: dart run flutter_launcher_icons
flutter_launcher_icons:
  android: true
  ios: true
  image_path: assets/icon/icon.png                          # 1024x1024, opaque, no rounded corners
  min_sdk_android: 24
  adaptive_icon_background: "#0050C8"                       # a color or an image
  adaptive_icon_foreground: assets/icon/foreground.png      # the logo, transparent around it
  adaptive_icon_monochrome: assets/icon/monochrome.png      # its one-color silhouette
  remove_alpha_ios: true
```

- **Android 8 (API 26) and newer** use the adaptive icon, `res/mipmap-anydpi-v26/ic_launcher.xml`:
  a background and a foreground layer that the launcher cuts to its own shape. The generator
  writes it only when both the background and the foreground are set.
- **Keep the logo in the safe zone.** A layer is 108x108 dp and only the middle 66x66 dp is never
  cut. The generator insets the foreground by 16% on each side (`adaptive_icon_foreground_inset`),
  so the logo may fill about 90% of `foreground.png`; the background fills the whole layer.
- **The monochrome layer** is what Android 13 and newer tint for themed icons. Without it the icon
  stays in full color, and from Android 16 QPR2 the system makes a themed one by itself.
- **The `ic_launcher.png` files stay** while `minSdk` is below 26: Android 7 shows them.
- A layer may be a PNG or a vector drawable. To turn an SVG into a vector drawable by hand, use
  Android Studio's Vector Asset Studio (the `svg2android` site is deprecated and points to it).
- Google Play takes its own icon, uploaded in the console: a 512x512 32-bit PNG of up to 1024 KB,
  a full square without rounded corners or a shadow, which the store adds.
- The sources in `assets/icon/` are not listed under `flutter: assets:`: nothing in the app reads
  them. Never edit the generated files: change the source and run the command again.
- **After the command, look at `git diff ios/Runner.xcodeproj/project.pbxproj`.** The generator
  (0.14.4) writes the icon's name into every `ASSETCATALOG` setting, also into
  `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`, which takes `YES` or `NO`. Put that one
  back to `YES`.
- With flavors, one file per flavor: see "Flavors".

### Asset transformers

An asset can be transformed while the app builds, so the repository keeps the source and the app
ships the result (Flutter's "Asset transformation" docs). The transformer is a package in
`dev_dependencies`, and the asset keeps its path:

```yaml
flutter:
  assets:
    - path: assets/photo.png
      transformers:
        - package: webp            # to WebP (cwebp); args: ['--quality=75']
    - path: assets/logo.svg
      transformers:
        - package: vector_graphics_compiler
```

- `webp`: raster images to WebP. `Image.asset('assets/photo.png')` still works: Flutter decodes
  by content, not by extension.
- `vector_graphics_compiler`: an SVG to the binary format of `vector_graphics`, which loads without
  parsing XML at run time. Show it with `VectorGraphic(loader: AssetBytesLoader('assets/logo.svg'))`
  (or `SvgPicture(AssetBytesLoader(...))` from `flutter_svg`), not `SvgPicture.asset`.
- What `vector_graphics` caches (checked in 1.3.2): `AssetBytesLoader` does not cache bytes (its
  doc). Widgets that show the same asset at the same time share one decoded picture (a
  reference-counted cache keyed by the loader's `cacheKey`, the locale, the text direction and
  `clipViewbox`), and loads of the same key that overlap run once. When the last widget showing it
  goes, the picture is disposed: the next one reads and decodes the asset again, and shows nothing
  until that finishes. Raster images embedded in the SVG go through `imageCache`. See "Preloading
  vectors" for the few that must not appear late.
- `jovial_svg_transformer`: SVG to `jovial_svg`'s binary format, for apps that render with
  `jovial_svg`.
- Several transformers of one asset run in the order they are listed.

### Preloading vectors

A compiled vector is still read from the bundle each time it appears, so it is missing from the
first frames. For the few on the first screen (a logo, an onboarding picture), read the bytes
before `runApp` and keep them:

```dart
// lib/_core/widget/preloaded_vector_loader.dart
class PreloadedVectorLoader extends AssetBytesLoader {
  const PreloadedVectorLoader(super.assetName);

  static final Map<String, ByteData> _bytes = <String, ByteData>{};

  static Future<void> preload(Iterable<String> assets) => Future.wait<void>(
    assets.map((asset) async => _bytes[asset] = await AssetBytesLoader(asset).loadBytes(null)),
  );

  @override
  Future<ByteData> loadBytes(BuildContext? context) {
    final bytes = _bytes[assetName];
    return bytes == null ? super.loadBytes(context) : SynchronousFuture<ByteData>(bytes);
  }
}
```

- Call `PreloadedVectorLoader.preload([...])` in an initialization step, and show the picture with
  `VectorGraphic(loader: PreloadedVectorLoader('assets/logo.svg'))`. Checked with 1.3.2 and a
  bundle that takes 100 ms to answer: `AssetBytesLoader` shows the placeholder for those 100 ms
  every time the widget comes back, the preloaded one is there without waiting.
- Not every vector of the app: each one makes the start longer (on the web it is a download) and
  its bytes stay in memory. Icons need none of this, they are a font.

### Web bundle size

What makes a Flutter web app slow to open is its first download: the engine (CanvasKit or skwasm,
several megabytes of WebAssembly), `main.dart.js`, and the assets.

- Fewer and smaller assets: drop unused ones, WebP instead of PNG, no SVG that a font icon or a
  compiled vector would replace.
- Split the code with deferred imports. On the web, every `deferred as` library becomes its own
  `.part.js`, downloaded when `loadLibrary()` is first awaited: the total stays the same, but the
  first screen arrives sooner. On other platforms the library ships in the app and `loadLibrary()`
  just completes.

```dart
import 'reports_screen.dart' deferred as reports;

Future<void> openReports(BuildContext context) async {
  await reports.loadLibrary();
  if (!context.mounted) return;
  AppNavigator.push(context, reports.ReportsPage());
}
```

- Show a real splash in `web/index.html` (plain HTML and CSS), so the page is not blank while the
  engine loads; Flutter replaces it when its first frame is ready.
