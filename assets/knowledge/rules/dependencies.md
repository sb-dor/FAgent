---
name: dependencies
description: "Pure DI: the graph is built by hand at startup, dependencies come through constructors and context; no service locator."
---

# Dependencies

## Rules

- App-wide services live in `Dependencies` and are read with `DependenciesScope.of(context)`.
  Add a new service as a step of the app's initialization.
- Of the controllers and blocs, only those that live on every screen for as long as the app does
  are kept in `Dependencies`; every other one is created and disposed by the `StatefulWidget` that
  needs it. See "Which controllers and blocs are app-wide".
- A feature config widget creates its controllers in `initState`, builds repositories from
  `DependenciesScope`, disposes controllers in `dispose` and exposes itself through
  `XConfigInhWidget.of(context)` (`updateShouldNotify` returns `false`).
- Widgets get controllers from that scope, never from a repository.
- Code against `IFooRepository` interfaces; give dependencies to constructors, never create them
  inside a controller.
- Pure DI, no service locator: no `GetIt.instance`, no global or static holder of services, no DI
  container (`injectable`). Dependencies come through the constructor, and widgets read them only
  from `context`. See "Pure DI, not a service locator".
- One HTTP client, the project's `ApiClient` (`packages/api_client/`), created once at startup
  (base URL, middlewares) and shared by every data provider; no Dio, no second wrapper, a second
  instance only for a real difference. It returns the decoded JSON and every failure as an
  `APIClientException`, never the transport's. See "HTTP clients".
- At startup, the stored session (a local read) is awaited before the first frame; checking it
  with the server is started and not awaited. See "Startup and creating dependencies".
- Constructors are synchronous, always: no "async factory" for a controller or repository. Async work
  (loading, reading the disk) is a method the controller runs after it is built. See "Startup and
  creating dependencies".
- A failed startup's "Retry" runs every step again: each attempt defers and allows the first frame
  once, and a failing step first closes what the earlier steps opened. See "Retrying a failed
  startup".
- A dialog does not see the scopes inside the page that opened it: pass it what it needs. See
  "Global: `Dependencies` and `DependenciesScope`".

## Dependency injection

### Pure DI, not a service locator

Three things get called "DI" and are not the same:

- **Dependency injection (DI)**: an object gets its dependencies from outside, already built,
  instead of creating or fetching them. The usual form is constructor injection:
  `ExampleController({required IExampleRepository repository})`.
- **Service locator (SL)**: a box you register objects in and take them out of later, from
  anywhere (`get_it`). Reading dependencies from a global service locator instead of the
  constructor hides them: a class's constructor no longer says what it needs, any code can reach
  any service, and a test has to remember to register everything first. A dependency nobody
  registered fails only when the code that asks for it runs, on whatever screen that is (`get_it`
  throws `StateError: GetIt: Object/factory with type X is not registered inside GetIt`); a
  missing constructor argument does not compile. The registry is global to the isolate, so tests
  share it: each one must `await GetIt.I.reset()` in `tearDown`, or one test's registration leaks
  into the next.
- **DI container**: registers classes and builds them itself, passing each one the dependencies its
  constructor asks for, in the right order (`injectable` on top of `get_it`). It does DI for you,
  through a service locator, with code generation.

This project uses **Pure DI** (Poor Man's DI): the whole graph is built by hand, in order, at
startup, in the steps of `initialize_dependencies.dart`, and handed down through constructors and
`context`. Nothing is magic and every dependency is visible in a constructor.

- A widget reads a dependency only through `context`: `DependenciesScope.of(context)` for app-wide
  services, `XConfigInhWidget.of(context)` for a feature's controllers. Never from a global variable
  or a static field, even when one would be shorter.
- Reading an `InheritedWidget` is cheap: `dependOnInheritedWidgetOfExactType` and
  `getInheritedWidgetOfExactType` are a hash-map lookup (O(1)) kept by every element.
  `findAncestorWidgetOfExactType` is the one that walks up the tree (O(depth)); never use it to
  find a scope.
- A class that is not a widget gets everything through its constructor; it never reaches for
  `context` or a locator.
- Expose things with your own scopes, not the `provider` package. A scope is a `StatefulWidget`
  that owns what it exposes, a private `InheritedWidget` its `State` builds around the child, and a
  static `of(context)` on the public widget. `of` reads with `getInheritedWidgetOfExactType` (no
  rebuild); offer `of(context, listen: true)` with `dependOnInheritedWidgetOfExactType` only for a
  value whose change must rebuild the reader, and then `updateShouldNotify` returns `true` when it
  changed. The config widgets below are such scopes. The exception is a project on `flutter_bloc`,
  where a screen may give its own blocs to its subtree with `BlocProvider.value`.
- A scope whose readers must rebuild when a `Listenable` notifies is an `InheritedNotifier`: it is
  what `provider` does for a `ChangeNotifier`, without the package. Using a `ChangeNotifier` does
  not mean using `provider`.
- A scope with independent parts (settings: locale, theme mode) whose readers each need one part is
  an `InheritedModel<Aspect>`: a reader subscribes to its aspect with
  `InheritedModel.inheritFrom<SettingsModel>(context, aspect: SettingsAspect.locale)`, and
  `updateShouldNotifyDependent(oldWidget, aspects)` returns `true` only when one of that reader's
  aspects changed (`settings_model.dart`). A reader subscribed without an aspect
  (`dependOnInheritedWidgetOfExactType`) rebuilds on every change. For one part of a
  `ChangeNotifier`, use `select` (see "Rebuilding on one part of a notifier" in
  `docs/rules/widgets.md`).

### Global: `Dependencies` and `DependenciesScope`

App-wide services are created once at startup, held by a `Dependencies` object and exposed to the
tree by `DependenciesScope` (template `dependencies.dart`).

```dart
class Dependencies {
  Dependencies();

  /// The short way to `DependenciesScope.of(context)`.
  factory Dependencies.of(BuildContext context) => DependenciesScope.of(context);

  late final AppMetadata metadata;
  late final SharedPreferences sharedPreferences;
  late final AppDatabase database;
  late final ApiClient apiClient;
  late final InternetConnectionController internetConnectionController;
  // ... other dependencies
  final Disposer disposer = Disposer(); // what the steps opened, see "Retrying a failed startup"

  Widget inject({required Widget child, Key? key}) =>
      DependenciesScope(dependencies: this, key: key, child: child);
}

class DependenciesScope extends InheritedWidget {
  const DependenciesScope({required this.dependencies, required super.child, super.key});

  final Dependencies dependencies;

  static Dependencies of(BuildContext context) =>
      maybeOf(context) ?? _notFoundInheritedWidgetOfExactType();

  @override
  bool updateShouldNotify(covariant DependenciesScope oldWidget) => false;
}
```

Provide it once at the top, and read it anywhere:

```dart
dependencies.inject(child: MaterialApp(...))   // main app setup
final deps = Dependencies.of(context);         // in widgets, the same as DependenciesScope.of
```

A new app-wide service is a new late field plus an initialization step that creates it before the
app runs. If the project has an `initialize_dependencies` file, add the step there.

Where a scope goes decides who sees it:

- `DependenciesScope`, and any app-wide scope that needs nothing from `MaterialApp`, goes above
  `MaterialApp`. A scope that reads `Theme`, `Localizations` or `Directionality` goes in
  `MaterialApp.builder`: they exist there, and it is still above every navigator, so every page
  and dialog sees it.
- A scope inside a page (a feature's config widget) is not visible from a dialog or sheet opened
  from that page: the dialog is a route of a navigator, a sibling of the page, not its child. With
  the root navigator (the `showDialog` default) and with `useRootNavigator: false` alike,
  `XConfigInhWidget.of(dialogContext)` finds nothing, or an outer scope of the same type. Pass the
  dialog what it needs (the deletion dialog takes its controller), or create the dialog's own
  config widget in the `builder` of `showDialog`.
- Lookups go by the exact runtime type: `getInheritedWidgetOfExactType<BaseScope>()` does not find
  a `SubScope extends BaseScope`, and `Scope<int>` is found only as `Scope<int>`, never as
  `Scope<num>`. The nearest scope of a type hides the outer ones, which overrides a value for a
  subtree. So a scope's `of` names its own private `InheritedWidget` class, and scopes are not
  subclassed.

### Which controllers and blocs are app-wide

The same rule for a `StateController` of `package:control` and for a bloc:

- **App-wide**: it lives on every screen for as long as the app does (authentication, settings, the
  internet connection). An initialization step builds it, `Dependencies` keeps it, and it is closed
  with the app (`$disposeApp`, or a `d.disposer.defer` step). A widget reads it into a `State` field
  and never disposes it:

```dart
late final _settingsController = Dependencies.of(context).settingsController;
```

- **Everything else** (a list, a form, a deletion) is not in `Dependencies`. The `StatefulWidget`
  that needs it creates it in `initState`, from the repositories and services in `Dependencies`,
  and disposes it in its own `dispose`:

```dart
late final ProductsController _productsController;

@override
void initState() {
  super.initState();
  final dependencies = Dependencies.of(context);
  _productsController = ProductsController(
    productsRepository: dependencies.productsRepository,
  )..load();
}

@override
void dispose() {
  _productsController.dispose();
  super.dispose();
}
```

- The object is already in `Dependencies`, so nothing gives it to the tree a second time: no
  `MultiBlocProvider`, no list of scopes above `MaterialApp`, one per controller.
- Used by two screens is not app-wide: pass it to the second screen. What sits in `Dependencies`
  keeps its data and its subscriptions until the app closes.

### Startup and creating dependencies

- **Nothing created at startup throws or waits on the outside world.** Opening the database,
  reading preferences, building the API client: local, fast, reliable. Restoring the session is
  two steps. Reading the stored tokens from the Keychain or Keystore is local, and the first screen
  depends on it (sign-in or home): await it, with a timeout inside, and treat a failure as signed
  out (`AuthSession.restore` in `docs/rules/security.md`). Checking the session with the server
  (the user's profile, whether the account still exists) calls the network: start it, never await
  it.
- **No lazy global dependencies "to save memory".** A controller or repository object costs nearly
  nothing; creating it eagerly is simpler and fails early instead of on some later screen.
- **Riverpod and `get_it` are global variables too.** A provider declared at the top level is a
  global variable, wrapped in more machinery, that builds the repository and keeps it in memory;
  `ProviderScope` does not make it anything else. Dart's top-level and static variables are already
  lazy (initialized on first read), so the wrapper buys nothing. A repository, client or data
  provider is a small class with a few methods: create it at startup and pass it down. What lives
  with a screen (text controllers, a state machine) is created in that screen's `initState`.
- **There are no async constructors.** Dart constructors and factory constructors are synchronous,
  and so is creating a controller or repository. An `AsyncFactory` that `await`s something before it
  returns a controller is the wrong shape: build the controller at once, and let it load what it
  needs in a method (`fetchAll()`), going `processing` → `idle` with the data. A static `Future`
  method that builds an object is possible, but controllers and repositories never need one.
- **A dependency that a screen needs is passed in, already built**, through the constructor or
  `context`; never awaited while the user waits for the screen to open.
- **Pass data through methods, not the constructor.** A controller that needs the current user takes
  it as an argument of the call (`load(user: user)`), rather than depending on a user repository or a
  user object in its constructor. The fewer constructor dependencies, the simpler the class.
- **If a dependency really is asynchronous** (rare: almost always the code above is the answer), wrap
  the subtree in a small widget that waits for it and shows a placeholder meanwhile:

```dart
/// Builds [builder] once [dependency] is ready, [loading] until then.
class AsyncDependency<T> extends StatelessWidget {
  const AsyncDependency({
    required this.dependency,
    required this.builder,
    this.loading = const Center(child: CircularProgressIndicator()),
    super.key,
  });

  final Future<T> dependency;
  final Widget Function(BuildContext context, T dependency) builder;
  final Widget loading;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: dependency,
    builder: (context, snapshot) =>
        snapshot.hasData ? builder(context, snapshot.requireData) : loading,
  );
}
```

  Create the `Future` once (in a `State` field, not in `build`), or `FutureBuilder` restarts it on
  every rebuild. A future that can fail needs a `snapshot.hasError` branch, or the placeholder
  stays forever.

### Initialization steps

Startup is a list of named steps run in order, each filling in part of `Dependencies`:

```dart
final Map<String, InitializationStep> initializationSteps = <String, InitializationStep>{
  'Shared preferences': (d) async => d.sharedPreferences = await SharedPreferences.getInstance(),
  'Database': (d) {
    d.database = Config.inMemoryDatabase ? AppDatabase.memory() : AppDatabase();
    d.disposer.defer('Close the database', d.database.close); // released if a later step fails
  },
  'API client': (d) {
    d.apiClient = ApiClientHttp(baseUrl: Config.apiUrl, middlewares: [...]);
    d.disposer.defer('Close the API client', d.apiClient.close);
  },
  'Authentication': (d) => d.authenticationController = AuthenticationController(
    repository: AuthenticationRepositoryImpl(database: d.database, apiClient: d.apiClient),
  ),
  // The Keychain or Keystore, with a timeout: awaited, the first screen depends on it.
  'Restore the session': (d) => d.authenticationController.restore(),
  // The network: started, never awaited, so a slow server never holds the splash.
  'Check the session': (d) => d.authenticationController.refreshUser().ignore(),
  'Settings': (d) async {
    d.settingsController = SettingsController(repository: SettingsRepositoryImpl(database: d.database));
    await d.settingsController.fetch(); // local and fast: the first screen needs it
  },
};

Future<void> main() => _start();

Future<void> _start() async {
  try {
    final dependencies = await initializeApp(steps: initializationSteps);
    runApp(dependencies.inject(child: const App()));
  } on Object catch (error) {
    // A screen with the error; its "Retry" runs the whole startup again.
    runApp(InitializationFailedApp(error: error, onRetry: _start));
  }
}
```

- The steps are a map from a name to a function: the order is visible in one place, the name goes
  to the log and the progress, and a failed step says which one it was (`initialization.dart`).
- A new app-wide service is a new step, in the place where what it needs already exists.
- The first frame is deferred (`deferFirstFrame`) until the steps are done, so the native splash
  stays on screen instead of an empty frame; `allowFirstFrame` after the first `runApp` frame.
- The error handlers and `Controller.observer` are set before the first step, so a failing step
  is already reported.
- Work that may wait on the network (checking the session with the server) is started and not
  awaited (`.ignore()`), so a slow server never holds the splash; what the first screen needs from
  local storage is awaited. Reading the stored session is such a local step: not awaiting it draws
  the first frame as signed out, and a signed-in user sees the sign-in page flash before home.
- The steps may fill a mutable holder that only initialization sees (`$MutableDependencies` with
  plain fields) and end with `freeze()`, which returns the app's immutable `Dependencies` (an
  interface with final fields): nothing after startup can reassign a service, and there are no
  `late` fields to read too early.
- Callbacks connect services created in different steps without making them depend on each other:
  the API client's authentication middleware reads the token and reports a 401 through closures,
  so it never imports the authentication controller. See "Callbacks instead of references".

### Retrying a failed startup

"Retry" on `InitializationFailedApp` runs `initializeApp` again from the start, into a new
`Dependencies`. Three things make a second attempt safe (`initialization.dart` does all three;
checked in a widget test: a failing attempt, then a retry):

- **One `deferFirstFrame` and one `allowFirstFrame` per attempt.** `allowFirstFrame` asserts that a
  deferral is pending, so deferring once before the first attempt and allowing in every attempt's
  `finally` throws an `AssertionError` in debug builds when the user taps "Retry". A pair per
  attempt is fine even after the first frame was sent: deferring then has no effect.
- **A failed attempt closes what its earlier steps opened.** A step that opens something (the
  database, an HTTP client, a socket) registers its close with `d.disposer.defer(...)` right after
  creating it (`Disposer`, see "Release in reverse order" in `docs/rules/repositories.md`), and a
  failing step disposes them, last first, before the error goes on. Otherwise the retry opens a
  second database on the same file; drift warns in debug builds that two instances on one executor
  race and can corrupt it.
- **The error handlers are installed once.** `_catchErrors` keeps the previous
  `FlutterError.onError` and calls it; run twice, it wraps its own handler and every error is
  reported twice.

### Uncaught errors

Set the app's error handlers first thing in `main`, before anything else runs, and send what they
catch to the log and the crash reporter:

- `FlutterError.onError`: errors the framework catches itself (in `build`, layout, paint, and
  gesture callbacks). The framework marks some as `FlutterErrorDetails.silent`: failures of the
  environment, not of the code, such as an image that failed to load. Release builds do not print
  them. Log a `silent` error as a warning (or a breadcrumb), never as a crash: one broken avatar URL
  in a list otherwise fills the crash reporter.
- `PlatformDispatcher.instance.onError`: errors nothing caught, such as a failed `Future` nobody
  awaited. Return `true` once it is reported. (`runZonedGuarded` around `runApp` does the same
  job; `WidgetsFlutterBinding.ensureInitialized()` must then run inside that zone.)
- Controllers report their own errors through their observer (`Controller.observer`, `BlocObserver`
  in `bloc`): an awaited error inside `handle` reaches neither handler above. See "Where the
  error goes" in `docs/rules/controllers.md`.

### The error log and the reporter

A project that has `ErrorUtil` starts its error log as the first initialization step; a project
with another reporter keeps it and follows the same order; a new project starts with this one.
The log is first so that every later step, and the failure of one, is already recorded.

- **Where the code lives.** The module in `packages/telemetry/` and the database in
  `packages/database/`; the app's glue (`isExpectedFailure`, the step, the gateway choice) in
  `lib/_core/telemetry/` of one app, `apps/<app>/lib/_core/telemetry/` of a monorepo. The module
  is plain Dart, imports no Flutter and nothing of the app.
- **The first step** (`'Error log'`) calls `startTelemetry(...)`: it creates the folder, opens
  `logs.sqlite` in the application support directory (its own drift database, never a table of the
  app's database), reads the old lines into the buffer, builds the runtime (log buffer, queue,
  reporter, sender), connects `ErrorUtil` to it, registers its shutdown in the `Disposer` right
  after creation, and starts the sender. If the database cannot be opened (full disk, locked or
  corrupt file) it returns `null`: the app runs without the log on disk and the errors go to the
  console. Its parameters: `isExpected: isExpectedFailure`, the app version, the gateway, whether a
  DSN is set, the project's own packages (for the fingerprint), and `enabled: false` until the
  user's setting is read.
- **`ErrorUtil` is a static facade,** not an injected service: `catch` blocks and zone handlers
  have no `Dependencies`. Before the first step connects it, errors go to the console and wait in
  memory (up to 100, each with its own time and log lines), so nothing before the log is lost.
- **The zone and the handlers.** `main` runs everything in `appZone` (`runZonedGuarded` plus the
  log capture, so `print` reaches the log). `catchExceptions()` installs `FlutterError.onError` and
  `PlatformDispatcher.instance.onError` once (a retry must not wrap them twice; see "Retrying a
  failed startup"), and `Controller.observer` is set next to it:

```dart
void main() => appZone(_start);

Future<void> _start() async {
  try {
    final dependencies = await initializeApp();
    runApp(DependenciesScope(dependencies: dependencies, child: const App()));
  } on Object {
    // runInitializationSteps already recorded the error; "Retry" runs every step again.
    runApp(const App(home: StartupFailedScreen(onRetry: _start)));
  }
}

Future<Dependencies> runInitializationSteps(Map<String, InitializationStep> steps) async {
  final dependencies = $MutableDependencies();
  for (final MapEntry(key: name, value: step) in steps.entries) {
    try {
      await step(dependencies);
    } on Object catch (error, stackTrace) {
      await ErrorUtil.logError(error, stackTrace, hint: 'STARTUP ERROR', fatal: true);
      await ErrorUtil.settled(); // the record reaches the log before the disposer closes it
      await dependencies.disposer.dispose(); // the steps before this one, last first
      Error.throwWithStackTrace(StateError('Initialization failed at "$name": $error'), stackTrace);
    }
  }
  return dependencies.freeze();
}
```

- **A failing step** is logged as `STARTUP ERROR` (`fatal`), the steps before it are disposed, and
  the error goes on to the failed-startup screen. The log is closed last, so the line is written.
- **Shutdown order** (the one the log step registers): stop the sender, wait for the records and
  queue counters already begun (`settled`), disconnect `ErrorUtil`, flush the log lines to
  `logs.sqlite`, dispose the sender, close the database. The gateway is closed when the user's
  switch goes off and on exit.
- **The sender** runs at start and every 5 minutes, only while the user's switch is on and the DSN
  is not empty (see "The Sentry DSN" in `docs/rules/configuration.md`).
- A test that starts the log uses an in-memory database and a fake gateway; the console output of
  `l` is switched off in the test.

### Callbacks instead of references

A constructor can take functions as well as interfaces. A class then reaches the outside world
(asks for a value, reports an event) without holding a reference to what answers:

```dart
final client = ApiClientHttp(
  baseUrl: Config.apiUrl,
  middlewares: <ApiClientMiddleware>[
    ApiClient$AuthenticationMiddleware(
      getToken: session.accessToken, // from memory, see "Tokens" in docs/rules/security.md
      onUnauthorized: session.onUnauthorized, // a new token, or null once signed out
      isPublic: (url) => publicPaths.contains(url.path),
    ).call,
  ],
);
```

- The middleware (in "HTTP middleware") does not know the authentication controller, the storage
  or the session; whoever creates it decides what the callbacks do. The session tells the
  controller about a sign-out through its own callback. That breaks the cycle a client and an
  authentication controller otherwise make (each needs the other).
- It suits a package in plain Dart that a Flutter app will use: the package declares
  `Future<String?> Function() getToken` and needs nothing from Flutter or the app.
- With several related callbacks, declare a small interface instead (`ITokenStorage` with `read` and
  `clear`), which the app implements.

### Context shortcuts

Widgets read the same things over and over (dependencies, localization, navigation). Gather the
shortcuts behind one extension getter, `context.ext`, which returns an extension type over the
context: `context.ext.dependencies`, `context.ext.push(page)`. The helpers stay in one place, they
do not crowd the autocomplete of `BuildContext` itself, and the wrapper costs nothing at run time
(example `context_extension.dart`).

- Group further by area when it grows: `context.ext.lcl.errors` for one localization,
  `context.ext.settings.darkMode()` for settings read through an `InheritedModel` aspect.
- A shortcut that reads something that can change takes `{bool listen = true}` and picks
  `dependOn...` or `get...` accordingly, like the scopes it wraps.
- Shortcuts that act rather than read (`context.ext.hapticLight()`, which checks the haptics
  setting first; `push`) read what they need with `listen: false`: they run in callbacks, where
  subscribing is wrong.
- Shortcuts are for widgets only: nothing below the widgets takes a `BuildContext`.

### HTTP clients

A new project has its HTTP client in `packages/api_client/`: the `ApiClient` interface, the
`ApiClientBase` that holds the middlewares, the status mapping and the decoding, and
`ApiClientHttp`, which sends through `package:http`. Use it; fields and parameters take the
`ApiClient` type. A project made before this layout has a concrete `ApiClient` class and no
`ApiClientHttp`: construct that class instead and follow what the project has. When it lacks
something, add it in its pattern: a method next to `get` and `post` (in `ApiClient` and
`ApiClientBase`), or a middleware (see "HTTP middleware"). Do not add
Dio or a second wrapper around `package:http`. Create it once, as an app-wide dependency, with
its base URL and middlewares; close it with the app (`close()` in `$disposeApp`, or a
`d.disposer.defer` step as above); and pass that instance to every data provider through its
constructor. Reusing it keeps one configuration and reuses open connections.

```dart
// initialize_dependencies.dart
d.apiClient = ApiClientHttp(
  baseUrl: Config.apiUrl,
  middlewares: <ApiClientMiddleware>[
    const ApiClient$LoggerMiddleware().call, // the project's own, in middleware/logger_mw.dart
    const ApiClient$TimeoutMiddleware(Duration(seconds: 30)).call, // the client has none
    ApiClient$AuthenticationMiddleware(/* ... */).call, // see "HTTP middleware"
  ],
);

// Every data provider gets the same instance.
ProductsDataProviderRemote(client: d.apiClient);
OrdersDataProviderRemote(client: d.apiClient);
```

Its methods are `get(path, {query, headers})`, `post`, `put` and `patch(path, {headers, body})`,
and `delete(path, {query, headers, body})`. `body` is a `Map<String, Object?>`, sent as UTF-8 JSON.
Each returns an `APIClientResponse`: `body` is the decoded JSON object (`{}` for an empty body; a
top-level JSON array fails as `decoding_error`), next to `statusCode` and `headers`.

Every failure leaves it as the sealed `APIClientException` (`statusCode`, `code`, `message`,
`error`, `data`), never as `ClientException`, `SocketException` or a status code. It is an
`Exception`, not an `ExpectedException`: what passes on unchanged is shown by `errorText` (see
"Error messages" in `docs/rules/localization.md`) and reported. What the data provider does with
each (see "Errors" in `docs/rules/repositories.md`):

| Type | When (`code`) | The data provider |
|---|---|---|
| `APIClientException$Network` | not sent, no connection, `statusCode` 0 (`network_error`); 5xx (`internal_server_error`); the body could not be read (`body_stream_error`) | passes it on |
| `APIClientException$Authorization` | 401 and 403 (`unauthorized_error`); `data` is the server's JSON error body, when it sent one | passes it on; maps the code only where a 401 is an answer (a wrong password on sign-in, sent without a token) |
| `APIClientException$Client` | another 4xx (`bad_request_error`); `data` is the server's JSON error body, such as `{"code": "email_taken", "message": "..."}` | maps the codes it knows to a feature type or `RejectedException`, rethrows the rest |
| `APIClientException$Client` | 3xx (`redirection_error`), a success body that is not JSON (`invalid_content_type_error`), a body that failed to decode (`decoding_error`, `data` holds the bytes), anything else (`unknown_error`) | passes it on |

`TimeoutException` comes from a timeout middleware, not from the client. A provider's test gives it
a real `ApiClientHttp` over `MockClient` (see "Testing the data layer" in `docs/rules/testing.md`).

A second client is for a real difference, not for every feature:

- a different cache, cookie jar or set of middlewares (a public CDN next to the signed-in API);
- keep-alive on for the API and off elsewhere;
- large downloads through the platform's own client (a background download), so they do not hold
  up API calls.

Head-of-line blocking is the reason to keep long transfers apart: on one connection, a slow
response holds up the requests behind it. HTTP/1.1 has it per connection, HTTP/2 multiplexes
requests but still blocks at the TCP level, and HTTP/3 (QUIC) removes it; most backends still
serve HTTP/1.1. `dart:io`'s `HttpClient` opens a connection per concurrent request
(`maxConnectionsPerHost` is unlimited by default) and does not pipeline, so one client rarely
blocks itself. Checked against a local server where `/a` takes a second: three requests at once
used three connections and `/b` and `/c` answered in about 30 ms; with `maxConnectionsPerHost =
1` they waited for `/a`. Keep-alive only reuses a connection that is free; browsers open several
per host. A client limited to few connections, or a proxy that serialises them, does block.

### HTTP middleware

Cross-cutting work around every request (the token, retries, timeouts, logging, the connection
state) is middleware of the one client, each kind in its own. A middleware
(`ApiClientMiddleware`, in `package:api_client`) takes the inner handler and returns a handler that
wraps it; a handler (`ApiClientHandler`) is
`Future<APIClientResponse> Function(APIClientRequest request, Map<String, Object?> context)`.
`APIClientRequest` is the `package:http` request (headers can still be changed before it is
sent), and `context` is a map that lives for one call and is shared by its middlewares.
A middleware is a class with `ApiClientHandler call(ApiClientHandler innerHandler)` in
`packages/api_client/lib/src/middleware/`, exported by `lib/api_client.dart`, like the logging
one a project already has (`ApiClient$LoggerMiddleware` in `logger_mw.dart`);
`ApiClientMiddlewareWrapper(onRequest:, onResponse:, onError:)` builds a small one from
callbacks. The list takes their `.call` (the `implicit_call_tearoffs` lint asks for it, and an
extension type has no implicit one).

The list wraps in order, the first outermost. With connection state, retry and authentication in
that order, each retry passes authentication again and gets a fresh token, and "offline" is
reported only after the last attempt. The middlewares run outside the client's own error mapping:
what one throws (a `TimeoutException`) reaches the caller as it is. Checked with `MockClient`: the
order, the refresh and retry, and the timeout below.

```dart
// packages/api_client/lib/src/middleware/authentication_mw.dart and timeout_mw.dart
import 'dart:async';

import 'package:api_client/src/api_client_exception.dart';
import 'package:api_client/src/middleware.dart';
import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';

/// Adds the access token to every protected request. On a 401 asks [onUnauthorized] for the token
/// to retry with and sends a copy of the request once more, or rethrows once signed out.
@immutable
class ApiClient$AuthenticationMiddleware {
  const ApiClient$AuthenticationMiddleware({
    required this.getToken,
    required this.onUnauthorized,
    required this.isPublic,
  });

  final Future<String?> Function() getToken;
  final Future<String?> Function(String failedToken) onUnauthorized;
  final bool Function(Uri url) isPublic;

  ApiClientHandler call(ApiClientHandler innerHandler) => (request, context) async {
    if (isPublic(request.url)) return innerHandler(request, context);
    final token = await getToken();
    if (token == null) {
      // Signed out: fail here instead of collecting a 401 from the server.
      throw const APIClientException$Authorization(
        code: 'unauthorized_error',
        message: 'Not signed in.',
        statusCode: 0,
      );
    }
    request.headers['Authorization'] = 'Bearer $token';
    try {
      return await innerHandler(request, context);
    } on APIClientException$Authorization catch (error) {
      if (error.statusCode != 401) rethrow; // a 403 is a missing permission: no refresh
      final fresh = await onUnauthorized(token);
      if (fresh == null) rethrow;
      final retry = _copy(request)..headers['Authorization'] = 'Bearer $fresh';
      // To the inner handler: through the client it would pass this middleware again.
      return innerHandler(APIClientRequest(retry), context);
    }
  };

  /// A sent request cannot be sent again: the retry is a copy.
  static http.Request _copy(APIClientRequest request) {
    if (request case final http.Request sent) {
      return http.Request(sent.method, sent.url)
        ..headers.addAll(sent.headers)
        ..maxRedirects = sent.maxRedirects
        ..bodyBytes = sent.bodyBytes;
    }
    throw StateError('Cannot resend a ${request.runtimeType}');
  }
}

/// Fails a call that takes longer than [timeout] with a [TimeoutException]. The request is not
/// cancelled: it still runs, and its answer is dropped.
@immutable
class ApiClient$TimeoutMiddleware {
  const ApiClient$TimeoutMiddleware(this.timeout);

  final Duration timeout;

  ApiClientHandler call(ApiClientHandler innerHandler) =>
      (request, context) => innerHandler(request, context).timeout(timeout);
}
```

- **Authentication**: adds the token from memory (see "Tokens" in `docs/rules/security.md`). On a
  401 it refreshes once and retries the request once, with a copy (a request whose body is a
  stream cannot be sent twice: fail instead). A 401 on a request sent without a token (sign-in,
  a one-time code) is a wrong code, not an expired session: no refresh. A 403 is a missing
  permission: never sign out on it.
  - It passes the token the failed request carried to `onUnauthorized`, so a request that raced a
    refresh is retried with the new token.
  - The retry goes to `innerHandler`, the handler inside it, not to the client: through the client
    it would pass the authentication middleware again. The refresh call goes through a client
    without this middleware (or to a path `isPublic` lets through), so a 401 for the refresh cannot
    start another refresh.
  - Which requests are public (sign-in, sign-up, refresh) is an explicit list or a separate
    client, not "the token is null". A protected request with no token fails at once with
    `APIClientException$Authorization` instead of going out to collect a 401.
  - Concurrent requests share one refresh future; never serialize every request through the
    middleware to avoid duplicate refreshes.
- **Retry**: only requests that are safe to repeat (`GET`, `HEAD`, `PUT`, `DELETE`, or a `POST`
  with an `Idempotency-Key` the server honours): a retried `POST` after a 500 or a timeout can
  create the order twice. Only for a `TimeoutException`, an `APIClientException$Network` (no
  connection, 5xx) and an `APIClientException$Client` with `statusCode` 408 or 429; never for
  another 4xx or a `decoding_error`. Send a copy each time (`_copy` above). Wait longer each time
  (doubling, with some randomness), stop after a few attempts, and skip streaming responses (SSE).
  The client's exceptions carry no response headers: honouring `Retry-After` on 429 and 503 needs
  `ApiClientBase` to put it into the exception.
- **Side effects**: a middleware may report to a controller (online after a response, offline on
  `APIClientException$Network(code: 'network_error')`) and rethrow; it never swallows the error.
- **Headers from memory**: values added to every request (the selected store, the warehouse) are
  read once and kept in memory, not parsed from preferences on every request.
- **Logging** (`ApiClient$LoggerMiddleware`): the method, the path, the status and the time, never
  the `Authorization` header, cookies or bodies with personal data.

### Feature level: config widgets

A feature's config widget (`example_config_widget.dart`) initializes and provides its controllers:

- In `initState` it reads `DependenciesScope.of(context)`, builds the repository from the shared
  services and creates the controllers. It disposes them in `dispose`.
- It exposes itself through an `InheritedWidget`:

```dart
class ExampleConfigInhWidget extends InheritedWidget {
  const ExampleConfigInhWidget({super.key, required this.state, required super.child});

  static ExampleConfigWidgetState of(BuildContext context) {
    final widget = context
        .getElementForInheritedWidgetOfExactType<ExampleConfigInhWidget>()
        ?.widget;
    assert(widget != null, 'ExampleConfigInhWidget was not found in element tree');
    return (widget as ExampleConfigInhWidget).state;
  }

  final ExampleConfigWidgetState state;

  @override
  bool updateShouldNotify(ExampleConfigInhWidget old) => false; // prevent unnecessary rebuilds
}
```

- If the project has authentication, the config widget listens to the authentication controller
  and initializes controllers when the state becomes authenticated:

```dart
void _authenticationListener() {
  if (_controllersCreated) return;
  if (_authenticationController.state case Authentication$AuthenticatedState()) {
    _controllersCreated = true;
    // create the controllers that need a signed-in user
  }
}
```

### Reaching feature dependencies

Widgets below the config widget use `ExampleConfigInhWidget.of(context)`:

```dart
class _ExampleMobileWidgetState extends State<ExampleMobileWidget> {
  late final _exampleInhWidget = ExampleConfigInhWidget.of(context);
  late final _exampleDataController = _exampleInhWidget.exampleDataController;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _exampleDataController,
    builder: (context, child) => /* UI from the controller's state */,
  );
}
```

### Interfaces and constructor injection

- Repositories and data providers always have an interface and an implementation:
  `abstract interface class IExampleRepository` and `final class ExampleRepositoryImpl implements
  IExampleRepository` (`implements` an interface, not `extends` a base class). Tests replace them,
  and a second implementation (another backend, a cache) needs nothing above it to change; the
  interface costs a few lines, not a noticeable part of a feature.
- Models, controllers and widgets get no interface by default: until there is a second
  implementation it is code that does nothing.
- Dependencies come through constructors:

```dart
// A repository implementation receives its services.
ExampleRepositoryImpl({required final ApiClient apiClient}) : _apiClient = apiClient;

// A controller receives the repository interface.
ExampleController({required final IExampleRepository exampleRepository, /* ... */})
```

- Widgets get app-wide services from `DependenciesScope` and feature controllers from the feature
  scope. A widget never builds a repository itself and never holds one (see
  `docs/rules/architecture.md`).
- Never create a dependency inside a controller: it cannot be replaced in a test.

## Examples

Whole files, one per block; put each where the layout above says and adjust the imports.

### `context_extension.dart`

```dart
// file: context_extension.dart
import 'package:flutter/widgets.dart';

import 'app_navigator.dart';
import 'app_pages.dart';
import 'dependencies.dart';

/// `context.ext`: the app's shortcuts, kept out of [BuildContext]'s own members.
extension BuildContextX on BuildContext {
  /// The app's shortcuts for this context.
  AppContext get ext => AppContext(this);
}

/// Shortcuts over a [BuildContext]. An extension type: compiled away, nothing is allocated.
extension type AppContext(BuildContext _context) {
  /// The app-wide dependencies.
  Dependencies get dependencies => DependenciesScope.of(_context);

  /// Shows [page] on top of the stack.
  void push(AppPage page) => AppNavigator.push(_context, page);

  /// Removes the top page.
  void pop() => AppNavigator.pop(_context);
}
```

### `initialization.dart`

```dart
// file: initialization.dart
import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'dependencies.dart';

/// One named step of startup; the steps run in order and fill in [Dependencies].
typedef InitializationStep = FutureOr<void> Function(Dependencies dependencies);

/// Sets up error reporting, then runs [steps] in order while the native splash stays on screen.
///
/// The first frame is held back until the first `runApp` after this has drawn one.
Future<Dependencies> initializeApp({
  required Map<String, InitializationStep> steps,
  void Function(int percent, String step)? onProgress,
}) async {
  final binding = WidgetsFlutterBinding.ensureInitialized()..deferFirstFrame();
  try {
    _catchErrors();
    Controller.observer = const ReportingControllerObserver();
    return await _runSteps(steps, onProgress);
  } finally {
    binding.addPostFrameCallback((_) => binding.allowFirstFrame());
  }
}

Future<Dependencies> _runSteps(
  Map<String, InitializationStep> steps,
  void Function(int percent, String step)? onProgress,
) async {
  final dependencies = Dependencies();
  var done = 0;
  for (final MapEntry(key: name, value: step) in steps.entries) {
    onProgress?.call(done * 100 ~/ steps.length, name);
    try {
      await step(dependencies);
    } on Object catch (error, stackTrace) {
      _report(error, stackTrace, 'STARTUP ERROR');
      // Close what the earlier steps opened: a retry runs every step again.
      await dependencies.disposer.dispose();
      // The step's name travels with the error; the stack trace stays the original one.
      Error.throwWithStackTrace(StateError('Initialization failed at "$name": $error'), stackTrace);
    }
    done++;
  }
  onProgress?.call(100, 'Done');
  return dependencies;
}

var _errorsCaught = false;

void _catchErrors() {
  // A retry runs initializeApp again: wrapping the handlers twice would report every error twice.
  if (_errorsCaught) return;
  _errorsCaught = true;
  final presentError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.silent) {
      // An image that failed to load and the like: the environment, not a bug. Not a crash,
      // so it is not reported (a project with a log writes it there as a warning).
    } else {
      _report(details.exception, details.stack ?? StackTrace.current, 'Flutter error');
    }
    presentError?.call(details); // keep the red screen and the console output in debug
  };
  PlatformDispatcher.instance.onError = (error, stackTrace) {
    _report(error, stackTrace, 'Uncaught error');
    return true;
  };
}

/// The one place startup reports an error. A project that has `ErrorUtil` calls
/// `ErrorUtil.logError(error, stackTrace, hint: hint)` here (see "The error log and the reporter");
/// this sample hands the error to the zone's handler, which is the same path without the pipeline.
/// Never `print`, `debugPrint` or `developer.log`: they reach neither the log nor the reporter.
void _report(Object error, StackTrace stackTrace, String hint) =>
    Zone.current.handleUncaughtError(error, stackTrace);

/// Reports the errors of every controller; the observer sees all of them, expected or not.
final class ReportingControllerObserver implements IControllerObserver {
  const ReportingControllerObserver();

  @override
  void onCreate(Controller controller) {}

  @override
  void onDispose(Controller controller) {}

  @override
  void onHandler(HandlerContext context) {}

  @override
  void onStateChanged<S extends Object>(StateController<S> controller, S prevState, S nextState) {}

  @override
  void onError(Controller controller, Object error, StackTrace stackTrace) =>
      _report(error, stackTrace, '${controller.name} failed');
}
```

### `dependencies.dart`

```dart
// file: dependencies.dart
import 'package:flutter/widgets.dart';

import 'disposer.dart';
import 'example_repository.dart';

/// App-wide services, created once at startup and shared through [DependenciesScope].
class Dependencies {
  Dependencies();

  /// The dependencies of the closest [DependenciesScope] above [context].
  factory Dependencies.of(BuildContext context) => DependenciesScope.of(context);

  /// The shared service repositories are built on (an API client, a database, ...).
  late final ExampleService exampleService;

  /// Closes, last first, what the initialization steps opened; a failing step runs it.
  final Disposer disposer = Disposer();

  /// Wraps [child] so every descendant can reach these dependencies.
  Widget inject({required Widget child, Key? key}) =>
      DependenciesScope(dependencies: this, key: key, child: child);
}

/// Exposes [Dependencies] to the widget tree.
class DependenciesScope extends InheritedWidget {
  const DependenciesScope({required this.dependencies, required super.child, super.key});

  final Dependencies dependencies;

  /// The dependencies, or `null` when there is no scope above [context].
  static Dependencies? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DependenciesScope>()?.dependencies;

  /// The dependencies; throws when there is no scope above [context].
  static Dependencies of(BuildContext context) =>
      maybeOf(context) ?? _notFoundInheritedWidgetOfExactType();

  static Never _notFoundInheritedWidgetOfExactType() => throw ArgumentError(
    'DependenciesScope was not found in the widget tree. '
    'Wrap the app with Dependencies.inject(child: ...).',
  );

  // Dependencies never change after startup, so nothing needs to rebuild.
  @override
  bool updateShouldNotify(covariant DependenciesScope oldWidget) => false;
}
```

### `settings_model.dart`

```dart
// file: settings_model.dart
import 'package:material_ui/material_ui.dart';

/// The parts of [SettingsModel] a widget can depend on.
enum SettingsAspect { locale, themeMode }

/// The settings, each part rebuilding only the widgets that read it.
class SettingsModel extends InheritedModel<SettingsAspect> {
  const SettingsModel({
    required this.locale,
    required this.themeMode,
    required super.child,
    super.key,
  });

  final Locale locale;
  final ThemeMode themeMode;

  /// The locale; the reader rebuilds only when the locale changes.
  static Locale localeOf(BuildContext context) =>
      InheritedModel.inheritFrom<SettingsModel>(context, aspect: SettingsAspect.locale)!.locale;

  /// The theme mode; the reader rebuilds only when the theme mode changes.
  static ThemeMode themeModeOf(BuildContext context) => InheritedModel.inheritFrom<SettingsModel>(
    context,
    aspect: SettingsAspect.themeMode,
  )!.themeMode;

  @override
  bool updateShouldNotify(SettingsModel oldWidget) =>
      locale != oldWidget.locale || themeMode != oldWidget.themeMode;

  @override
  bool updateShouldNotifyDependent(SettingsModel oldWidget, Set<SettingsAspect> dependencies) =>
      (dependencies.contains(SettingsAspect.locale) && locale != oldWidget.locale) ||
      (dependencies.contains(SettingsAspect.themeMode) && themeMode != oldWidget.themeMode);
}
```
