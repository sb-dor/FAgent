import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/services.dart';
import 'package:flutter_code_agent/_core/acp/agent_hub.dart';
import 'package:flutter_code_agent/_core/app_mcp/app_mcp_server.dart';
import 'package:flutter_code_agent/_core/chat_queue/queued_chats.dart';
import 'package:flutter_code_agent/_core/database/database.dart';
import 'package:flutter_code_agent/_core/unsaved_files/unsaved_files.dart';
import 'package:flutter_code_agent/agents/data/agent_probe.dart';
import 'package:flutter_code_agent/app_run/data/app_run_repository.dart';
import 'package:flutter_code_agent/app_run/data/devices_repository.dart';
import 'package:flutter_code_agent/app_run/data/widget_picker_repository.dart';
import 'package:flutter_code_agent/app_settings/data/app_settings_repository.dart';
import 'package:flutter_code_agent/mcp_servers/data/mcp_probe.dart';
import 'package:flutter_code_agent/project_creation/data/project_creation_repository.dart';
import 'package:l/l.dart';
import 'package:window_manager/window_manager.dart';

/// Closing the app while agents work.
abstract interface class IAppCloseRepository {
  /// Close requests of the window (close button, ⌘Q). While listened to, the
  /// window does not close by itself; cancelling the subscription restores
  /// that.
  Stream<void> closeRequests();

  /// Chats with a turn or setup in flight, with queued messages or with a command of the user that
  /// runs, plus a running login.
  Future<int> busyChats();

  /// Whether quitting while agents work asks the user first (a setting).
  Future<bool> askBeforeQuit();

  /// Files edited in the Code view and not saved yet.
  int unsavedFiles();

  /// Saves them; `true` when every one was saved.
  Future<bool> saveAllFiles();

  /// Ends a widget pick, then stops the commands of the user, the runs, the devices daemon, a project creation, the agent
  /// list, the message queues, the agents, the app's MCP server, the MCP status probes and the agent probes, writes the drafts, then
  /// closes the database.
  Future<void> shutdown();

  /// Quits the app (answering a pending ⌘Q or logout on macOS).
  Future<void> quit();

  /// Keeps the app open, declining a pending ⌘Q or logout.
  Future<void> cancelQuit();
}

/// window_manager-backed [IAppCloseRepository].
final class AppCloseRepositoryImpl implements IAppCloseRepository {
  /// Creates the repository. It takes the other repositories only for quitting (the ask-before-quit
  /// setting, the busy chats, then releasing each one): shutdown plumbing, not feature logic.
  AppCloseRepositoryImpl({
    required this._hub,
    required this._database,
    required this._settings,
    required this._appRun,
    required this._devices,
    required this._widgetPicker,
    required this._appMcpServer,
    required this._mcpProbe,
    required this._agentProbe,
    required this._projectCreation,
    required this._queuedChats,
    this._runningCommands,
    this._unsavedFiles,
    this._writeDrafts,
    this._stopAgentList,
    this._stopCodeViews,
    this._stopMcpServers,
    this._stopShellCommands,
    this._closeErrorLog,
  });

  final AgentHub _hub;
  final AppDatabase _database;
  final IAppSettingsRepository _settings;
  final IAppRunRepository _appRun;
  final IDevicesRepository _devices;
  final IWidgetPickerRepository _widgetPicker;
  final IAppMcpServer _appMcpServer;
  final IMcpProbe _mcpProbe;
  final IAgentProbe _agentProbe;
  final IProjectCreationRepository _projectCreation;
  final IQueuedChats _queuedChats;

  /// The chats with a command of the user that still runs.
  final Set<int> Function()? _runningCommands;

  /// The Code view's unsaved files; none without it.
  final IUnsavedFiles? _unsavedFiles;

  /// Writes the messages being typed; called before the database closes.
  final Future<void> Function()? _writeDrafts;

  /// Stops feeding the agent list into the hub; called before the hub is disposed.
  final Future<void> Function()? _stopAgentList;

  /// Closes the Code views, which stops their Dart analysis servers.
  final Future<void> Function()? _stopCodeViews;

  /// Closes the change stream of the MCP servers repository; called before the probes stop.
  final Future<void> Function()? _stopMcpServers;

  /// Ends the commands the user started from a message field.
  final Future<void> Function()? _stopShellCommands;

  /// Closes the error log (`logs.sqlite`, the sender, the Sentry gateway); the last thing to close.
  final Future<void> Function()? _closeErrorLog;

  /// macOS: `AppDelegate` waits for the answer to a quit request.
  static const MethodChannel _channel = MethodChannel('flutter_code_agent/app_close');

  @override
  Stream<void> closeRequests() {
    final controller = StreamController<void>();
    final listener = _CloseListener(() {
      if (!controller.isClosed) controller.add(null);
    });
    controller
      ..onListen = () {
        windowManager.addListener(listener);
        windowManager.setPreventClose(true).ignore();
      }
      ..onCancel = () async {
        windowManager.removeListener(listener);
        await windowManager.setPreventClose(false);
        if (!controller.isClosed) await controller.close();
      };
    return controller.stream;
  }

  @override
  Future<int> busyChats() async {
    // A busy chat with queued messages and a command is one chat.
    final chats = <int>{
      for (final session in await _hub.busySessions()) session.id,
      ..._queuedChats.sessionIds,
      ...?_runningCommands?.call(),
    };
    return chats.length + (_hub.auth.isRunning ? 1 : 0);
  }

  @override
  Future<bool> askBeforeQuit() async => (await _settings.watch().first).askBeforeQuit;

  @override
  int unsavedFiles() => _unsavedFiles?.count() ?? 0;

  @override
  Future<bool> saveAllFiles() async => await _unsavedFiles?.saveAll() ?? true;

  @override
  Future<void> shutdown() async {
    // `flutter run` and `flutter daemon` live in their own process groups, so they outlive the app
    // unless they are killed here (the app on the device closes with them); so does the command of
    // a project creation (what it wrote stays on disk, the project is not added). One that refuses
    // to stop must not keep the agents running or the database open.
    // The picker first: it turns the select mode off in an app that still runs, then closes its
    // connections to the apps.
    await _stopQuietly('widget picker', _widgetPicker.dispose);
    // `dart language-server` lives in its own process group too.
    if (_stopCodeViews case final stop?) await _stopQuietly('code views', stop);
    await Future.wait<void>(<Future<void>>[
      if (_stopShellCommands case final stop?) _stopQuietly('shell commands', stop),
      _stopQuietly('runs', _appRun.dispose),
      _stopQuietly('devices', _devices.dispose),
      _stopQuietly('project creation', _projectCreation.dispose),
    ]);
    // No agent list change may start or close an agent while the hub stops.
    if (_stopAgentList case final stop?) await _stopQuietly('agent list', stop);
    // No queued message may start a turn while the hub stops the turns.
    _queuedChats.dispose();
    await _hub.dispose();
    // After the agents, so none of them is cut off mid-call; before the database its tools read.
    await _stopQuietly('app MCP server', _appMcpServer.close);
    if (_stopMcpServers case final stop?) await _stopQuietly('MCP servers', stop);
    // The status probes of Settings run user servers (`npx` and the like) in their own process
    // groups, which would outlive the app.
    await _stopQuietly('MCP probes', _mcpProbe.dispose);
    // The agent checks of Settings run `npx` in their own process groups too.
    await _stopQuietly('agent probes', _agentProbe.dispose);
    if (_writeDrafts case final write?) await _stopQuietly('drafts', write);
    await _database.close();
    // Last, so what the stops above report still reaches the log.
    if (_closeErrorLog case final close?) await _stopQuietly('error log', close);
  }

  Future<void> _stopQuietly(String what, Future<void> Function() dispose) async {
    try {
      await dispose();
    } on Object catch (error, stackTrace) {
      l.w('App close | stopping the $what failed: $error', stackTrace);
    }
  }

  @override
  Future<void> quit() async {
    try {
      if (io.Platform.isMacOS) {
        await _channel.invokeMethod<void>('quit');
      } else {
        await windowManager.setPreventClose(false);
        await windowManager.destroy();
      }
    } on Object catch (error, stackTrace) {
      // Never leave the user with a window that cannot close.
      l.w('App close | quitting through the window failed: $error', stackTrace);
      io.exit(0);
    }
  }

  @override
  Future<void> cancelQuit() async {
    if (!io.Platform.isMacOS) return;
    await _channel.invokeMethod<void>('cancelQuit');
  }
}

class _CloseListener with WindowListener {
  _CloseListener(this._onClose);

  final void Function() _onClose;

  @override
  void onWindowClose() => _onClose();
}
