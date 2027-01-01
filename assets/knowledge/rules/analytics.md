---
name: analytics
description: "Analytics: the packages/analytics workspace package, one class per event with typed parameters, IAnalyticsReporter behind Firebase Analytics or the log, the 'Analytics' startup step, where events are sent from, Firebase limits, consent, several services, and testing with a recording fake."
---

# Analytics

Analytics answers "what do people do in the app": which screens they open, which actions they
finish, where they give up. It is not the crash reporter (errors go through `ErrorUtil`, see
`docs/rules/security.md`) and not the log (`l`, for the developer).

The app sends analytics through one interface, `IAnalyticsReporter`, and every event is its own
class. Code that sends an event never names the service: Firebase Analytics, PostHog or the log is
decided once, at startup.

## The package

Analytics is a package of the pub workspace, `packages/analytics`, next to `packages/ui`; in a
monorepo every app in `apps/` depends on the same one. The app imports
`package:analytics/analytics.dart` and nothing under `src/`.

```text
packages/analytics/
  pubspec.yaml                          resolution: workspace
  lib/analytics.dart                    exports src/
  lib/src/analytics_event.dart          AnalyticsEvent, AnalyticsParameter and its kinds
  lib/src/analytics_reporter.dart       IAnalyticsReporter
  lib/src/log_analytics_reporter.dart   writes to the log, sends nothing
  lib/src/firebase_analytics_reporter.dart   (Firebase only) sends to Firebase Analytics
  lib/src/create_analytics_reporter.dart     picks the reporter at startup
  test/
```

Only this package depends on `firebase_analytics`; the app does not. A project made with "Log only"
has no Firebase files and no Firebase packages in it. Adding a service later means adding its
reporter here and returning it from `createAnalyticsReporter`.

## Events

Each event the app sends is a class. It passes its name and its parameters to `AnalyticsEvent`
once, and its doc comment says when it is sent. A typo in a name or a missing parameter does not
compile, and every place that sends the event can be found by its class.

Parameters are typed: `StringAnalyticsParameter`, `NumberAnalyticsParameter` and
`FlagAnalyticsParameter`. Firebase Analytics takes only strings and numbers, so a flag is sent as
`'true'` or `'false'` and an enum by its `name`. Parameters compare by value, so the set of an event
is never `const` (a `const` set cannot hold values with their own `==`): build it as
`{const StringAnalyticsParameter(...)}`.

```dart
// file: analytics_event.dart
import 'package:flutter/foundation.dart';

/// An event the app sends to analytics. Each event is its own class that passes its name and
/// parameters here (see `product_events.dart`).
@immutable
base class AnalyticsEvent {
  const AnalyticsEvent(this.name, {this.parameters = const <AnalyticsParameter<Object>>{}});

  /// 1 to 40 letters, digits and `_`, starting with a letter; never `firebase_`, `google_` or
  /// `ga_`.
  final String name;

  /// At most 25, each name as [name], string values up to 100 characters.
  final Set<AnalyticsParameter<Object>> parameters;

  /// The parameters as the service takes them; the limits are checked in debug builds.
  Map<String, Object> toParameters() {
    assert(_isName(name), 'Bad analytics event name: $name');
    final result = <String, Object>{
      for (final parameter in parameters) parameter.name: parameter.sentValue,
    };
    assert(result.length <= 25, '$name: more than 25 parameters');
    assert(
      parameters.every((parameter) => _isName(parameter.name)),
      '$name: a parameter name is not 1-40 letters, digits and _: ${result.keys}',
    );
    assert(
      result.values.every((value) => value is! String || value.length <= 100),
      '$name: a string parameter is longer than 100 characters',
    );
    return result;
  }

  static bool _isName(String value) =>
      _validName.hasMatch(value) && !_reservedPrefix.hasMatch(value);

  static final RegExp _validName = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,39}$');
  static final RegExp _reservedPrefix = RegExp('^(firebase_|google_|ga_)');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnalyticsEvent &&
          other.runtimeType == runtimeType &&
          other.name == name &&
          setEquals(other.parameters, parameters);

  @override
  int get hashCode => Object.hash(runtimeType, name, Object.hashAllUnordered(parameters));

  @override
  String toString() => 'AnalyticsEvent($name, ${parameters.join(', ')})';
}

/// A parameter of an [AnalyticsEvent]: a string, a number or a flag.
@immutable
sealed class AnalyticsParameter<T extends Object> {
  const AnalyticsParameter(this.name, this.value);

  final String name;
  final T value;

  /// The value as the service takes it.
  Object get sentValue => value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnalyticsParameter<Object> &&
          other.runtimeType == runtimeType &&
          other.name == name &&
          other.value == value;

  @override
  int get hashCode => Object.hash(runtimeType, name, value);

  @override
  String toString() => '$name: $value';
}

/// Up to 100 characters. Never text the user typed, an email or a name.
final class StringAnalyticsParameter extends AnalyticsParameter<String> {
  const StringAnalyticsParameter(super.name, super.value);
}

/// A count, a price, a duration in milliseconds.
final class NumberAnalyticsParameter extends AnalyticsParameter<num> {
  const NumberAnalyticsParameter(super.name, super.value);
}

/// Sent as `'true'` or `'false'`: Firebase Analytics takes no `bool`.
final class FlagAnalyticsParameter extends AnalyticsParameter<bool> {
  const FlagAnalyticsParameter(super.name, super.value);

  @override
  Object get sentValue => value ? 'true' : 'false';
}
```

The events of a feature live in one file of that feature (`lib/catalog/models/catalog_events.dart`),
not in the package: the package knows how to send, the feature knows what happened.

```dart
// file: product_events.dart
import 'analytics_event.dart';

/// Where the user came to a product from.
enum ProductSource { search, catalog, deepLink }

/// The user opened a product's page.
final class ProductViewed extends AnalyticsEvent {
  ProductViewed({
    required String productId,
    required ProductSource source,
    required bool discounted,
  }) : super(
         'product_viewed',
         parameters: <AnalyticsParameter<Object>>{
           StringAnalyticsParameter('product_id', productId),
           StringAnalyticsParameter('source', source.name),
           FlagAnalyticsParameter('discounted', discounted),
         },
       );
}

/// The user put a product in the cart.
final class ProductAddedToCart extends AnalyticsEvent {
  ProductAddedToCart({required String productId, required int quantity})
    : super(
        'product_added_to_cart',
        parameters: <AnalyticsParameter<Object>>{
          StringAnalyticsParameter('product_id', productId),
          NumberAnalyticsParameter('quantity', quantity),
        },
      );
}
```

## The reporter

`IAnalyticsReporter` is the whole surface the app sees. No method throws: analytics never breaks
what the user is doing, so each implementation catches and logs its own failures.

```dart
// file: analytics_reporter.dart
import 'analytics_event.dart';

/// Sends analytics. The app depends on this interface only; the startup step `'Analytics'` decides
/// which implementation it is. No method throws.
abstract interface class IAnalyticsReporter {
  /// Sends [event].
  Future<void> logEvent(AnalyticsEvent event);

  /// Sets the app's opaque id of the user, or clears it with `null`. Never an email, a phone
  /// number or a name.
  Future<void> setUserId(String? id);

  /// Turns collection on or off (see "Consent").
  Future<void> setEnabled(bool enabled);
}
```

The log reporter is the one of a project without a service, of a platform the service does not
run on, and of a build before the service is configured. It writes through `l` (`package:l`), the
app's logger, never through a `Logger` field.

```dart
// file: log_analytics_reporter.dart
import 'package:l/l.dart';

import 'analytics_event.dart';
import 'analytics_reporter.dart';

/// Writes every call to the log and sends nothing.
final class LogAnalyticsReporter implements IAnalyticsReporter {
  const LogAnalyticsReporter();

  @override
  Future<void> logEvent(AnalyticsEvent event) async =>
      l.d('Analytics | ${event.name} ${event.toParameters()}');

  @override
  Future<void> setUserId(String? id) async =>
      l.d('Analytics | user id ${id == null ? 'cleared' : 'set'}');

  @override
  Future<void> setEnabled(bool enabled) async =>
      l.d('Analytics | collection ${enabled ? 'on' : 'off'}');
}
```

The Firebase reporter is the only code that names `FirebaseAnalytics`. It writes each call to the
log first (the developer sees the event in the console while Firebase batches it), then sends it;
a failure goes to the log as a warning.

```dart
// file: firebase_analytics_reporter.dart
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:l/l.dart';

import 'analytics_event.dart';
import 'analytics_reporter.dart';

/// Sends analytics to Firebase Analytics, after writing each call to the log. A failed call is
/// logged, not thrown. `Firebase.initializeApp` must have succeeded before it is made.
final class FirebaseAnalyticsReporter implements IAnalyticsReporter {
  /// On `analytics`, the default instance unless a test gives one.
  FirebaseAnalyticsReporter({this._analytics});

  final FirebaseAnalytics? _analytics;

  FirebaseAnalytics get _instance => _analytics ?? FirebaseAnalytics.instance;

  @override
  Future<void> logEvent(AnalyticsEvent event) async {
    final parameters = event.toParameters();
    l.d('Analytics | ${event.name} $parameters');
    await _guard(
      'logEvent ${event.name}',
      () => _instance.logEvent(
        name: event.name,
        parameters: parameters.isEmpty ? null : parameters,
      ),
    );
  }

  @override
  Future<void> setUserId(String? id) async {
    l.d('Analytics | user id ${id == null ? 'cleared' : 'set'}');
    await _guard('setUserId', () => _instance.setUserId(id: id));
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    l.d('Analytics | collection ${enabled ? 'on' : 'off'}');
    await _guard('setEnabled', () => _instance.setAnalyticsCollectionEnabled(enabled));
  }

  Future<void> _guard(String what, Future<void> Function() call) async {
    try {
      await call();
    } on Object catch (error, stackTrace) {
      l.w('Analytics | $what failed: $error', stackTrace);
    }
  }
}
```

## Starting it

`createAnalyticsReporter()` in the package picks the reporter: Firebase Analytics on Android, iOS,
macOS and the web once `Firebase.initializeApp()` succeeds, the log reporter otherwise (Windows and
Linux, and a project not yet connected by `flutterfire configure`). It never throws. A second
`Firebase.initializeApp()` without options (the crash reporter's, with Crashlytics) returns the app
that is already running, so each caller starts Firebase itself.

The app starts it in its own initialization step, right after the error log, and keeps it in
`Dependencies` (see `docs/rules/dependencies.md`):

```dart
// lib/initialization/data/initialize_dependencies.dart
final Map<String, _InitializationStep> _initializationSteps = <String, _InitializationStep>{
  'Error log': (dependencies) async => ...,
  // Never fails: without a service the events go to the log.
  'Analytics': (dependencies) async => dependencies.analytics = await createAnalyticsReporter(),
  ...
};

// lib/initialization/models/dependencies.dart
late final IAnalyticsReporter analytics;
```

On the web Firebase starts only with options: after `flutterfire configure`, pass
`DefaultFirebaseOptions.currentPlatform` (from the generated `lib/firebase_options.dart`) to
`Firebase.initializeApp` in `createAnalyticsReporter`, and on every platform it starts from the
same options.

## Where events are sent from

- A controller (or a bloc) sends an event after the action it describes succeeded. It gets
  `IAnalyticsReporter` in its constructor, from `Dependencies` in the feature's config widget, like
  a repository.
- Widgets never call the reporter: a tap that matters goes to a controller method, which sends the
  event. A screen view is sent by a navigation guard (`docs/rules/navigation.md`) or by the
  controller that loads the screen, never by `build`.
- Repositories do not send analytics: they do not know why they were called.
- The send is not awaited on the user's path: the reporter never throws, and the action does not
  wait for the network.

```dart
final class CartController extends StateController<CartState> with SequentialControllerHandler {
  CartController({required this._repository, required this._analytics, required super.initialState});

  final ICartRepository _repository;
  final IAnalyticsReporter _analytics;

  void add(Product product, {int quantity = 1}) => handle(() async {
    setState(CartState.processing(items: state.items));
    final items = await _repository.add(product.id, quantity: quantity);
    setState(CartState.successful(items: items));
    // After the action succeeded; not awaited.
    unawaited(_analytics.logEvent(ProductAddedToCart(productId: product.id, quantity: quantity)));
  }, error: (error, _) async => setState(CartState.error(items: state.items, error: error)));
}
```

## Firebase Analytics limits

Firebase Analytics drops at run time what does not fit; `toParameters` checks the first three in
debug builds (checked: `firebase_analytics` 13.0.0):

- Event and parameter names: 1 to 40 letters, digits and `_`, starting with a letter,
  case-sensitive; the prefixes `firebase_`, `google_` and `ga_` are reserved.
- At most 25 parameters; string values up to 100 characters; values are strings or numbers only.
- Some event names are reserved and `logEvent` throws an `ArgumentError` for them in every build:
  among them `error`, `app_exception`, `session_start`, `first_open`, `user_engagement`,
  `notification_open` and `app_update`. Name a failure event after what failed (`checkout_failed`).
- Events reach the console after a delay (batched, up to hours); use DebugView
  (`-FIRDebugEnabled` on iOS, `adb shell setprop debug.firebase.analytics.app <package>` on
  Android) to see them at once.

## Privacy and consent

- No personal data in an event or in `setUserId`: no email, phone, name, address or text the user
  typed. Send the app's opaque user id (see "Rules" in `docs/rules/security.md`).
- Firebase Analytics collects from the first launch once the project is connected. An app that
  must ask first (GDPR, a children's app, the App Store's tracking rules) turns collection off in
  the native config and on after consent:
  - iOS and macOS `Info.plist`: `FIREBASE_ANALYTICS_COLLECTION_ENABLED` = `NO`;
  - Android `AndroidManifest.xml`, in `<application>`:
    `<meta-data android:name="firebase_analytics_collection_enabled" android:value="false" />`;
  - when the user agrees, `analytics.setEnabled(true)`; when they withdraw, `setEnabled(false)`.
    The setting persists across launches.
  - a consent to statistics is not one to ads: say so with
    `setConsent(analyticsStorageConsentGranted: true, adStorageConsentGranted: false,
    adUserDataConsentGranted: false, adPersonalizationSignalsConsentGranted: false)` in the
    reporter's `setEnabled(true)`;
  - "no" after a "yes" also calls `resetAnalyticsData()`, which clears the data on the device and the
    app instance id.
- On iOS and macOS a `GoogleService-Info.plist` in the target "Runner" makes `firebase_core` start
  Firebase when the plugins are registered, before any Dart code. An app that must not start it without a
  consent takes the file out of the target and starts Firebase only from Dart
  (`Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)`).
- A new event or parameter can go beyond what the user agreed to. Compare it with the text of the
  consent and the privacy policy, and ask the owner of the app before you add it. What is collected also
  goes into the privacy manifest (see "Questions of the App Store" in `docs/rules/security.md`).
- Clear the user id on sign-out: `analytics.setUserId(null)`.

## Several services

When the app sends the same events to several services (Firebase Analytics and PostHog), each
service is a reporter in the package, and one more forwards every call to all of them. Adding or
dropping a service changes the list `createAnalyticsReporter` builds, not the callers. The merged
reporter catches each service's error itself: `Future.wait` waits for every future and then throws
the first error, so one failing service would otherwise fail the others (see "Waiting for several
futures" in `docs/rules/dart.md`).

```dart
// file: merged_analytics_reporter.dart
import 'package:l/l.dart';

import 'analytics_event.dart';
import 'analytics_reporter.dart';

/// Sends every call to all [_reporters]; an error in one is logged and does not stop the others.
final class MergedAnalyticsReporter implements IAnalyticsReporter {
  const MergedAnalyticsReporter(this._reporters);

  final List<IAnalyticsReporter> _reporters;

  @override
  Future<void> logEvent(AnalyticsEvent event) => _forEach((reporter) => reporter.logEvent(event));

  @override
  Future<void> setUserId(String? id) => _forEach((reporter) => reporter.setUserId(id));

  @override
  Future<void> setEnabled(bool enabled) => _forEach((reporter) => reporter.setEnabled(enabled));

  Future<void> _forEach(Future<void> Function(IAnalyticsReporter reporter) call) => Future.wait(
    _reporters.map((reporter) async {
      try {
        await call(reporter);
      } on Object catch (error, stackTrace) {
        l.w('Analytics | ${reporter.runtimeType} failed: $error', stackTrace);
      }
    }),
  );
}
```

## Testing

A controller test gives the controller a reporter that records what it was sent and checks the
event by its class and fields. The Firebase reporter itself is tested in the package, with a `Fake`
of `FirebaseAnalytics` (`packages/analytics/test/`).

```dart
/// Records every event; the other calls do nothing.
final class RecordingAnalyticsReporter implements IAnalyticsReporter {
  final List<AnalyticsEvent> events = <AnalyticsEvent>[];

  @override
  Future<void> logEvent(AnalyticsEvent event) async => events.add(event);

  @override
  Future<void> setUserId(String? id) async {}

  @override
  Future<void> setEnabled(bool enabled) async {}
}

test('adding to the cart sends product_added_to_cart', () async {
  final analytics = RecordingAnalyticsReporter();
  final controller = CartController(repository: FakeCartRepository(), analytics: analytics, ...);

  controller.add(product, quantity: 2);
  await pumpEventQueue();

  expect(analytics.events, <AnalyticsEvent>[
    ProductAddedToCart(productId: product.id, quantity: 2),
  ]);
});
```

Events compare by name and parameters, so `equals` works on them. A test of the event itself
checks `toParameters()`: a flag is `'true'`, an enum its name.

## Steps

1. Name the event after what the user did, in the past tense (`product_added_to_cart`), and write
   its class in the feature's `models/<feature>_events.dart`.
2. Give it the parameters a question about it needs (which product, how many), typed; nothing
   personal.
3. Send it from the controller, after the action succeeded, through the injected
   `IAnalyticsReporter`, not awaited.
4. Test it with a recording reporter.

## Checks

- No `FirebaseAnalytics` outside `packages/analytics/lib/src/firebase_analytics_reporter.dart`.
- No `AnalyticsEvent('name', ...)` at a call site: every event is a class.
- No `bool` sent as a value, no `const` set of parameters, no reserved name.
- No email, name, phone or typed text in an event or a user id.
- No widget and no repository calls the reporter.
