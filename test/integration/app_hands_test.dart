@Tags(<String>['flutter'])
library;

import 'dart:io' as io;

import 'package:flutter_code_agent/_core/flutter_daemon/flutter_executable.dart';
import 'package:flutter_code_agent/_core/shell_env/shell_environment.dart';
import 'package:flutter_code_agent/app_hands/data/app_hands_repository.dart';
import 'package:flutter_code_agent/app_hands/models/app_screen.dart';
import 'package:flutter_code_agent/app_hands/models/hands_failure.dart';
import 'package:flutter_code_agent/app_hands/models/ui_element.dart';
import 'package:flutter_code_agent/app_run/data/app_run_repository.dart';
import 'package:flutter_code_agent/app_run/models/device.dart';
import 'package:flutter_code_agent/app_run/models/log_entry.dart';
import 'package:flutter_code_agent/app_run/models/run_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Runs a small app with the real `flutter run --machine` and uses its screen: the programs are
/// source that only a real app compiles.
///
/// Opt-in: `FLUTTER_RUN_TEST=1 flutter test --tags flutter test/integration/app_hands_test.dart`.
/// It runs without a window (`flutter-tester`); `HANDS_DEVICE=macos` (or `chrome`, an emulator, a
/// simulator) uses that device instead.
void main() {
  final enabled = io.Platform.environment['FLUTTER_RUN_TEST'] == '1';
  final device = io.Platform.environment['HANDS_DEVICE'] ?? 'flutter-tester';

  group('the screen of a real app on $device', () {
    late io.Directory root;
    late AppRunRepositoryImpl runs;
    late AppHandsRepositoryImpl hands;

    List<LogEntry> logs() => runs.recentLogs(1);
    String output() => logs().map((entry) => entry.text).join('\n');

    setUpAll(() async {
      final environment = ShellEnvironment(Map<String, String>.of(io.Platform.environment));
      final flutter = flutterExecutableFor(null, which: environment.which)!;
      root = io.Directory.systemTemp.createTempSync('app_hands_test');
      final project = p.join(root.path, 'hands_probe');
      final created = await io.Process.run(flutter, <String>[
        'create',
        '--platforms=macos,web,ios,android',
        '--project-name',
        'hands_probe',
        project,
      ], environment: environment.variables);
      expect(created.exitCode, 0, reason: '${created.stdout}\n${created.stderr}');
      io.File(p.join(project, 'lib', 'main.dart')).writeAsStringSync(_app);
      io.File(p.join(project, 'lib', 'odd.dart')).writeAsStringSync(_odd);
      runs = AppRunRepositoryImpl(
        projectPath: (_) async => project,
        flutter: (_) => flutter,
        environment: environment.variables,
      );
      hands = AppHandsRepositoryImpl(currentRun: runs.currentRun, watchRun: runs.watchRun);
      await runs.start(
        1,
        device: Device(
          id: device,
          name: device,
          platform: DevicePlatform.macos,
          kind: DeviceKind.running,
        ),
        mode: BuildMode.debug,
        target: 'lib/main.dart',
      );
      final deadline = DateTime.now().add(const Duration(minutes: 5));
      while (runs.currentRun(1) is! RunRunning) {
        if (DateTime.now().isAfter(deadline)) fail('The app never ran.\n${output()}');
        if (runs.currentRun(1) is RunFailed) fail('The run failed.\n${output()}');
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    });

    tearDownAll(() async {
      await hands.dispose();
      await runs.stop(1);
      await runs.dispose();
      root.deleteSync(recursive: true);
    });

    /// Every test starts with the first page at its top.
    setUp(() => runs.hotRestart(1));

    UiElement? named(AppScreen screen, String text) =>
        screen.elements.where((e) => e.text == text).firstOrNull;
    Future<String> idOf(String text) async {
      final screen = await hands.screen(1);
      final element = named(screen, text);
      expect(element?.id, isNotNull, reason: 'no $text in\n${screen.forAgent()}');
      return element!.id!;
    }

    Future<bool> shows(String text) async => named(await hands.screen(1), text) != null;

    test('lists what is on the screen', () async {
      final screen = await hands.screen(1);
      // ignore: avoid_print
      print(screen.forAgent());

      final add = named(screen, 'Add')!;
      expect(add.kind, 'FilledButton');
      expect(add.visible, isTrue);
      expect(named(screen, 'Cart')?.kind, 'IconButton');
      expect(named(screen, 'Cart')?.key, 'cart');
      expect(named(screen, 'Count 0')?.id, isNull);
      expect(named(screen, 'Buy pill')?.kind, 'GestureDetector');
      // A disabled button is a text only.
      expect(named(screen, 'Disabled')?.id, isNull);
      final name = named(screen, 'Name')!;
      expect((name.kind, name.key, name.value), ('TextField', 'name', ''));
      final password = named(screen, 'Password')!;
      expect((password.value, password.hiddenLength), (null, 6));
      expect('$screen${screen.forAgent()}', isNot(contains('secret')));
      expect(screen.elements.where((e) => e.kind == 'Switch').single.checked, isFalse);
      // The tap area around the whole page is no button.
      expect(screen.elements.where((e) => e.text.length > 60), isEmpty);
      expect(named(screen, 'Item 0')?.kind, 'ListTile');
    });

    test('taps a button and a switch', () async {
      final tapped = await hands.tap(1, await idOf('Add'));
      expect(tapped.text, 'Add');
      expect(await shows('Count 1'), isTrue);

      final screen = await hands.screen(1);
      await hands.tap(1, screen.elements.singleWhere((e) => e.kind == 'Switch').id!);
      final after = await hands.screen(1);
      expect(after.elements.singleWhere((e) => e.kind == 'Switch').checked, isTrue);
    });

    test('does not tap an element that is something else by now', () async {
      final screen = await hands.screen(1);
      await hands.tap(1, named(screen, 'Delete Milk')!.id!);
      // The row of the milk went away, and Flutter gave its element to the bread.
      await expectLater(
        hands.tap(1, named(screen, 'Delete Bread')!.id!),
        throwsA(isA<HandsFailure>().having((e) => e.message, 'message', contains('Delete Eggs'))),
      );

      expect(await shows('Delete Eggs'), isTrue);
      expect(await shows('Delete Bread'), isTrue);
    });

    test('types into a field again although its counter and error changed', () async {
      final code = await idOf('Code 0/4');
      expect((await hands.enterText(1, code, '12'))?.text, contains('2/4'));
      expect((await hands.enterText(1, code, '123'))?.value, '123');
    });

    test('a widget of the project may have the name of one of Flutter', () async {
      await hands.tap(1, await idOf('Odd'));

      expect(await shows('Log: odd'), isTrue);
    });

    test('taps a point', () async {
      final place = named(await hands.screen(1), 'Buy pill')!.place!;
      await hands.tapAt(1, place.center.dx, place.center.dy);

      expect(await shows('Log: pill'), isTrue);
      await expectLater(hands.tapAt(1, 100000, 1), throwsA(isA<HandsFailure>()));
    });

    test('types any text, and the app hears it', () async {
      const text = 'Анна "x" \'y\' \$z \${1} 😀';
      final field = await hands.enterText(1, await idOf('Name'), text);

      expect(field?.value, text);
      expect(await shows('Log: changed $text'), isTrue);
      final sent = await hands.enterText(1, await idOf('Name'), 'Bob', submit: true);
      expect(sent?.value, 'Bob');
      expect(await shows('Log: sent Bob'), isTrue);
    });

    test('the handles of a selected text are not on the list', () async {
      final before = (await hands.screen(1)).elements.map((e) => e.kind).toSet();
      await hands.enterText(1, await idOf('Name'), 'Bob');

      expect((await hands.screen(1)).elements.map((e) => e.kind).toSet(), before);
    });

    test('a field cuts the text as it does for a key', () async {
      final field = await hands.enterText(1, await idOf('Code 0/4'), '12345678');

      expect(field?.value, '1234');
    });

    test('does not type into a read-only field', () async {
      await expectLater(
        hands.enterText(1, await idOf('Date'), 'x'),
        throwsA(isA<HandsFailure>().having((e) => e.message, 'message', contains('read-only'))),
      );
    });

    test('scrolls to a text and taps it', () async {
      final result = await hands.scroll(1, ScrollTowards.down, until: 'Item 60');

      expect(result.found?.text, 'Item 60');
      await hands.tap(1, result.found!.id!);
      expect(await shows('Log: item 60'), isTrue);

      final back = await hands.scroll(1, ScrollTowards.up, distance: 100000);
      expect(back.left, 0);
      expect(await shows('Item 0'), isTrue);
    });

    test('works in a window that is covered, where Flutter draws nothing by itself', () async {
      await hands.tap(1, await idOf('Cover'));
      // The scroll bar fades: an animation that does not go on.
      await hands.scroll(1, ScrollTowards.down);
      final time = Stopwatch()..start();
      final result = await hands.scroll(1, ScrollTowards.down, until: 'Item 30');

      expect(result.found?.text, 'Item 30');
      expect(time.elapsed, lessThan(const Duration(seconds: 12)));
      await hands.tap(1, await idOf('Add'));
      expect(await shows('Count 1'), isTrue);
    });

    test('scrolls the list around an element, also when the element leaves it', () async {
      final result = await hands.scroll(
        1,
        ScrollTowards.down,
        until: 'Item 30',
        element: await idOf('Item 0'),
      );

      expect(result.found?.text, 'Item 30');
    });

    test('an animation without an end does not hold it up', () async {
      await hands.tap(1, await idOf('Spin'));

      await hands.tap(1, await idOf('Add'));
      expect(await shows('Count 1'), isTrue);
    });

    test('says when a text is not in the list', () async {
      final result = await hands.scroll(1, ScrollTowards.down, until: 'Nowhere');

      expect(result.found, isNull);
      expect(result.left, 0);
    });

    test('nothing scrolls sideways', () async {
      await expectLater(
        hands.scroll(1, ScrollTowards.right),
        throwsA(isA<HandsFailure>().having((e) => e.message, 'message', contains('right'))),
      );
    });

    test('a dialog hides the page under it', () async {
      final add = await idOf('Add');
      await hands.tap(1, await idOf('Dialog'));

      final screen = await hands.screen(1);
      expect(named(screen, 'Sure?'), isNotNull, reason: screen.forAgent());
      expect(named(screen, 'Add'), isNull);
      await expectLater(hands.tap(1, add), throwsA(isA<HandsFailure>()));
      await hands.tap(1, await idOf('Yes'));
      expect(await shows('Add'), isTrue);
    });

    for (final (button, error) in const <(String, String)>[
      ('Throw', 'sync boom'),
      ('Throw later', 'async boom'),
    ]) {
      test('the app reports the error of "$button" as after a finger', () async {
        await hands.tap(1, await idOf(button));

        expect(output(), contains(error));
        expect(await shows('Add'), isTrue);
      });
    }

    test('the elements of the app before a hot restart are refused', () async {
      final add = await idOf('Add');
      await runs.hotRestart(1);

      await expectLater(hands.tap(1, add), throwsA(isA<HandsFailure>()));
      expect(await shows('Count 0'), isTrue);
    });
  }, skip: enabled ? false : 'Runs a real app; set FLUTTER_RUN_TEST=1');
}

const String _app = r'''
import 'dart:async';

import 'package:flutter/material.dart';

import 'odd.dart' as odd;

void main() => runZonedGuarded(
  () => runApp(const MaterialApp(home: Home())),
  (error, stack) => print('ZONE $error'),
);

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final password = TextEditingController(text: 'secret');
  final goods = ['Milk', 'Bread', 'Eggs'];
  int count = 0;
  bool on = false;
  bool spin = false;
  String log = '';

  void say(String value) => setState(() => log = value);

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => FocusScope.of(context).unfocus(),
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Shop'),
        actions: [
          IconButton(
            key: const ValueKey('cart'),
            tooltip: 'Cart',
            icon: const Icon(Icons.shopping_cart),
            onPressed: () => say('cart'),
          ),
        ],
      ),
      body: Column(
        children: [
          Wrap(
            children: [
              Text('Count $count'),
              FilledButton(onPressed: () => setState(() => count++), child: const Text('Add')),
              const FilledButton(onPressed: null, child: Text('Disabled')),
              ElevatedButton(
                onPressed: () => throw StateError('sync boom'),
                child: const Text('Throw'),
              ),
              ElevatedButton(
                onPressed: () async {
                  await null;
                  throw StateError('async boom');
                },
                child: const Text('Throw later'),
              ),
              ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Sure?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Yes'),
                      ),
                    ],
                  ),
                ),
                child: const Text('Dialog'),
              ),
              TextButton(
                onPressed: () {
                  for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
                    WidgetsBinding.instance.handleAppLifecycleStateChanged(state);
                  }
                },
                child: const Text('Cover'),
              ),
              GestureDetector(onTap: () => say('pill'), child: const Text('Buy pill')),
              for (final name in goods)
                TextButton(
                  onPressed: () => setState(() => goods.remove(name)),
                  child: Text('Delete $name'),
                ),
              odd.Slider(
                child: GestureDetector(
                  onTap: () => say('odd'),
                  child: const odd.Tooltip(child: Text('Odd')),
                ),
              ),
              if (spin) const CircularProgressIndicator(),
              TextButton(onPressed: () => setState(() => spin = true), child: const Text('Spin')),
              Switch(value: on, onChanged: (value) => setState(() => on = value)),
            ],
          ),
          TextField(
            key: const Key('name'),
            decoration: const InputDecoration(labelText: 'Name'),
            onChanged: (value) => say('changed $value'),
            onSubmitted: (value) => say('sent $value'),
          ),
          TextField(
            obscureText: true,
            controller: password,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          TextField(
            maxLength: 4,
            decoration: const InputDecoration(labelText: 'Code'),
          ),
          const TextField(readOnly: true, decoration: InputDecoration(labelText: 'Date')),
          Text('Log: $log'),
          Expanded(
            child: ListView.builder(
              itemCount: 100,
              itemBuilder: (context, index) => ListTile(
                title: Text('Item $index'),
                onTap: () => say('item $index'),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
''';

/// Widgets of the project that only share their names with Flutter's.
const String _odd = '''
import 'package:flutter/widgets.dart';

class Tooltip extends StatelessWidget {
  const Tooltip({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class Slider extends StatelessWidget {
  const Slider({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
''';
