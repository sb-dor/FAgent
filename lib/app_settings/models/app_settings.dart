import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter_code_agent/_core/constant/window_constants.dart';
import 'package:flutter_code_agent/_core/localization/localization.dart';
import 'package:material_ui/material_ui.dart';

/// How tightly the chat feed packs its rows.
enum FeedDensity {
  /// The default spacing.
  comfortable,

  /// Rows closer together.
  compact,
}

/// How much of the agent's work the feed of a chat shows.
enum FeedView {
  /// Reads in a row and the work of subagents folded, the output of tools closed.
  normal,

  /// Every call by itself, with its output, thoughts and subagents open.
  everything,

  /// Messages, questions and problems; what is between them is one row.
  answers;

  /// The one after this; the first after the last.
  FeedView get next => values[(index + 1) % values.length];
}

/// What a new project starts from.
enum NewProjectTemplate {
  /// The architecture skeleton of the project instructions.
  architecture,

  /// A plain `flutter create` project.
  plain,

  /// A plain project with a git repository.
  git,
}

/// Where Flutter DevTools opens.
enum DevToolsTarget {
  /// The system browser.
  browser,

  /// A window of the app.
  app,
}

/// Window-level settings: theme, language, panels and the default agent.
@immutable
final class AppSettings {
  /// Creates settings; every field has a default.
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.locale,
    this.sidebarVisible = true,
    this.rightPaneVisible,
    this.rightPaneWidth = defaultRightPaneWidth,
    this.chatPaneWidth = defaultChatPaneWidth,
    this.defaultAgentId = 'claude',
    this.sessionDefaults = const <String, Map<String, String>>{},
    this.reloadAfterTurn = false,
    this.askBeforeQuit = true,
    this.feedDensity = FeedDensity.comfortable,
    this.feedView = FeedView.normal,
    this.projectOrg = defaultProjectOrg,
    this.projectTemplate = NewProjectTemplate.architecture,
    this.devToolsTarget = DevToolsTarget.browser,
    this.formatOnSave = true,
    this.closingLabels = true,
    this.notifications = true,
    this.flutterSnippets = true,
    this.promptSuggestions = true,
    this.keepAwake = true,
    this.zoom = 1,
    this.crashReports = false,
    this.crashReportsSince,
  });

  /// Reads settings from stored JSON. Never throws: anything unreadable becomes the default.
  factory AppSettings.fromJson(Object? json) {
    if (json is! Map<Object?, Object?>) return const AppSettings();
    final themeName = json['themeMode'];
    final localeCode = json['locale'];
    final width = json['rightPaneWidth'];
    final chatWidth = json['chatPaneWidth'];
    final agentId = json['defaultAgentId'];
    final sidebarVisible = json['sidebarVisible'];
    final rightPaneVisible = json['rightPaneVisible'];
    final reloadAfterTurn = json['reloadAfterTurn'];
    final askBeforeQuit = json['askBeforeQuit'];
    final projectOrg = json['projectOrg'];
    final formatOnSave = json['formatOnSave'];
    final closingLabels = json['closingLabels'];
    final notifications = json['notifications'];
    final flutterSnippets = json['flutterSnippets'];
    final promptSuggestions = json['promptSuggestions'];
    final keepAwake = json['keepAwake'];
    final zoom = json['zoom'];
    final crashReports = json['crashReports'];
    final crashReportsSince = json['crashReportsSince'];
    return AppSettings(
      themeMode: ThemeMode.values.firstWhere(
        (mode) => mode.name == themeName,
        orElse: () => ThemeMode.system,
      ),
      locale: localeCode is String
          ? Localization.supportedLocales
                .where((locale) => locale.languageCode == localeCode)
                .firstOrNull
          : null,
      sidebarVisible: sidebarVisible is! bool || sidebarVisible,
      rightPaneVisible: rightPaneVisible is bool ? rightPaneVisible : null,
      rightPaneWidth: width is num && width.isFinite
          ? width.toDouble().clamp(minRightPaneWidth, maxRightPaneWidth)
          : defaultRightPaneWidth,
      chatPaneWidth: chatWidth is num && chatWidth.isFinite
          ? math.max(chatWidth.toDouble(), minChatPaneWidth)
          : defaultChatPaneWidth,
      defaultAgentId: agentId is String && agentId.isNotEmpty ? agentId : 'claude',
      sessionDefaults: _readSessionDefaults(json['sessionDefaults']),
      reloadAfterTurn: reloadAfterTurn is bool && reloadAfterTurn,
      askBeforeQuit: askBeforeQuit is! bool || askBeforeQuit,
      feedDensity: FeedDensity.values.firstWhere(
        (density) => density.name == json['feedDensity'],
        orElse: () => FeedDensity.comfortable,
      ),
      feedView: FeedView.values.firstWhere(
        (view) => view.name == json['feedView'],
        orElse: () => FeedView.normal,
      ),
      projectOrg: projectOrg is String && orgPattern.hasMatch(projectOrg)
          ? projectOrg
          : defaultProjectOrg,
      projectTemplate: NewProjectTemplate.values.firstWhere(
        (template) => template.name == json['projectTemplate'],
        orElse: () => NewProjectTemplate.architecture,
      ),
      devToolsTarget: DevToolsTarget.values.firstWhere(
        (target) => target.name == json['devToolsTarget'],
        orElse: () => DevToolsTarget.browser,
      ),
      formatOnSave: formatOnSave is! bool || formatOnSave,
      closingLabels: closingLabels is! bool || closingLabels,
      notifications: notifications is! bool || notifications,
      flutterSnippets: flutterSnippets is! bool || flutterSnippets,
      promptSuggestions: promptSuggestions is! bool || promptSuggestions,
      keepAwake: keepAwake is! bool || keepAwake,
      zoom: zoom is num && zoom.isFinite ? _stepOf(zoom.toDouble()) : 1,
      crashReports: crashReports is bool && crashReports,
      crashReportsSince: crashReportsSince is String
          ? DateTime.tryParse(crashReportsSince)?.toUtc()
          : null,
    );
  }

  /// Keeps string-to-string entries only and drops `mode: bypassPermissions`.
  static Map<String, Map<String, String>> _readSessionDefaults(Object? json) {
    if (json is! Map<Object?, Object?>) return const <String, Map<String, String>>{};
    return _sanitize(<String, Map<Object?, Object?>>{
      for (final MapEntry(:key, :value) in json.entries)
        if (key is String && value is Map<Object?, Object?>) key: value,
    });
  }

  static Map<String, Map<String, String>> _sanitize(Map<String, Map<Object?, Object?>> raw) =>
      <String, Map<String, String>>{
        for (final MapEntry(:key, :value) in raw.entries)
          key: <String, String>{
            for (final MapEntry(key: configId, value: choice) in value.entries)
              if (configId is String &&
                  choice is String &&
                  !(configId == 'mode' && choice == _bypassMode))
                configId: choice,
          },
      };

  static const String _bypassMode = 'bypassPermissions';

  /// A reverse-domain organization, as `flutter create --org` takes it.
  static final RegExp orgPattern = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$');

  /// The organization of a new project until the user changes it.
  static const String defaultProjectOrg = 'com.example';

  /// The smallest the window is drawn.
  static const double minZoom = 0.8;

  /// The largest the window is drawn.
  static const double maxZoom = 1.5;

  /// One step of the zoom.
  static const double zoomStep = 0.1;

  /// The step nearest to [zoom], without what adding tenths leaves behind.
  static double _stepOf(double zoom) => (zoom.clamp(minZoom, maxZoom) * 10).round() / 10;

  /// Narrowest right pane.
  static const double minRightPaneWidth = 340;

  /// Widest right pane.
  static const double maxRightPaneWidth = 560;

  /// Right pane width until the user drags it.
  static const double defaultRightPaneWidth = 380;

  /// Narrowest chat beside the code.
  static const double minChatPaneWidth = kMinChatWidth;

  /// Chat width beside the code until the user drags it.
  static const double defaultChatPaneWidth = 420;

  /// Light, dark, or follow the system.
  final ThemeMode themeMode;

  /// The app language; `null` follows the system.
  final Locale? locale;

  /// Whether the project sidebar is shown.
  final bool sidebarVisible;

  /// Whether the right pane is shown; `null` decides by the window width.
  final bool? rightPaneVisible;

  /// Right pane width, within [minRightPaneWidth]–[maxRightPaneWidth].
  final double rightPaneWidth;

  /// The chat's width beside the code, at least [minChatPaneWidth]; the room in the window limits
  /// what is shown.
  final double chatPaneWidth;

  /// The agent a new chat starts with.
  final String defaultAgentId;

  /// Config option values a new chat starts with: agent id → config id → value (model, mode, …).
  ///
  /// `mode: bypassPermissions` is never stored; it needs the user's consent in each chat.
  final Map<String, Map<String, String>> sessionDefaults;

  /// Whether the running app is hot-reloaded after the agent finishes a turn.
  final bool reloadAfterTurn;

  /// Whether quitting while agents work asks first.
  final bool askBeforeQuit;

  /// How tightly the chat feed packs its rows.
  final FeedDensity feedDensity;

  /// How much of the agent's work the feeds show.
  final FeedView feedView;

  /// The organization (`--org`) of a new project.
  final String projectOrg;

  /// What a new project starts from.
  final NewProjectTemplate projectTemplate;

  /// Where Flutter DevTools opens.
  final DevToolsTarget devToolsTarget;

  /// Whether saving a Dart file in the Code view formats it first.
  final bool formatOnSave;

  /// Whether the Code view says after a closing bracket of Dart code which widget it closes.
  final bool closingLabels;

  /// Whether the system tells the user what the chats need while the app is in the background.
  final bool notifications;

  /// Whether the Code view offers the built-in Flutter snippets while typing; the user's own are
  /// always offered.
  final bool flutterSnippets;

  /// Whether the agent suggests the next message, gray in the empty field of a chat.
  final bool promptSuggestions;

  /// Whether the computer stays awake while an agent works.
  final bool keepAwake;

  /// How many times larger than usual the window is drawn, [minZoom] to [maxZoom].
  final double zoom;

  /// The next zoom, [steps] of [zoomStep] away from what is seen in a window that has room for
  /// [limit]. A larger one that is kept for a larger window stays when there is no room to grow.
  double zoomBy(int steps, {double limit = maxZoom}) {
    // The rounding keeps 1.1 from becoming 1 when it is a little less.
    final largest = (limit * 10 + 1e-6).floor() / 10;
    if (steps > 0 && zoom >= largest) return zoom;
    return _stepOf(math.min(math.min(zoom, largest) + steps * zoomStep, largest));
  }

  /// Whether unexpected errors may be sent to the crash reporter. Off until the user turns it on.
  final bool crashReports;

  /// When the user last turned [crashReports] on (UTC): only errors first seen at or after it may
  /// be sent. Kept when the switch is turned off; `null` before the first time.
  final DateTime? crashReportsSince;

  /// The JSON stored in `app_settings`.
  Map<String, Object?> toJson() => <String, Object?>{
    'themeMode': themeMode.name,
    'locale': locale?.languageCode,
    'sidebarVisible': sidebarVisible,
    'rightPaneVisible': rightPaneVisible,
    'rightPaneWidth': rightPaneWidth,
    'chatPaneWidth': chatPaneWidth,
    'defaultAgentId': defaultAgentId,
    'sessionDefaults': sessionDefaults,
    'reloadAfterTurn': reloadAfterTurn,
    'askBeforeQuit': askBeforeQuit,
    'feedDensity': feedDensity.name,
    'feedView': feedView.name,
    'projectOrg': projectOrg,
    'projectTemplate': projectTemplate.name,
    'devToolsTarget': devToolsTarget.name,
    'formatOnSave': formatOnSave,
    'closingLabels': closingLabels,
    'notifications': notifications,
    'flutterSnippets': flutterSnippets,
    'promptSuggestions': promptSuggestions,
    'keepAwake': keepAwake,
    'zoom': zoom,
    'crashReports': crashReports,
    'crashReportsSince': crashReportsSince?.toUtc().toIso8601String(),
  };

  /// A copy with the given fields replaced.
  ///
  /// [locale] and [rightPaneVisible] can be reset to `null` through their `Reset` flags.
  AppSettings copyWith({
    ThemeMode? themeMode,
    Locale? locale,
    bool resetLocale = false,
    bool? sidebarVisible,
    bool? rightPaneVisible,
    bool resetRightPaneVisible = false,
    double? rightPaneWidth,
    double? chatPaneWidth,
    String? defaultAgentId,
    Map<String, Map<String, String>>? sessionDefaults,
    bool? reloadAfterTurn,
    bool? askBeforeQuit,
    FeedDensity? feedDensity,
    FeedView? feedView,
    String? projectOrg,
    NewProjectTemplate? projectTemplate,
    DevToolsTarget? devToolsTarget,
    bool? formatOnSave,
    bool? closingLabels,
    bool? notifications,
    bool? flutterSnippets,
    bool? promptSuggestions,
    bool? keepAwake,
    double? zoom,
    bool? crashReports,
    DateTime? crashReportsSince,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    locale: resetLocale ? null : locale ?? this.locale,
    sidebarVisible: sidebarVisible ?? this.sidebarVisible,
    rightPaneVisible: resetRightPaneVisible ? null : rightPaneVisible ?? this.rightPaneVisible,
    rightPaneWidth: rightPaneWidth ?? this.rightPaneWidth,
    chatPaneWidth: chatPaneWidth ?? this.chatPaneWidth,
    defaultAgentId: defaultAgentId ?? this.defaultAgentId,
    sessionDefaults: sessionDefaults == null
        ? this.sessionDefaults
        : _sanitize(<String, Map<Object?, Object?>>{
            for (final MapEntry(:key, :value) in sessionDefaults.entries) key: value,
          }),
    reloadAfterTurn: reloadAfterTurn ?? this.reloadAfterTurn,
    askBeforeQuit: askBeforeQuit ?? this.askBeforeQuit,
    feedDensity: feedDensity ?? this.feedDensity,
    feedView: feedView ?? this.feedView,
    projectOrg: projectOrg ?? this.projectOrg,
    projectTemplate: projectTemplate ?? this.projectTemplate,
    devToolsTarget: devToolsTarget ?? this.devToolsTarget,
    formatOnSave: formatOnSave ?? this.formatOnSave,
    closingLabels: closingLabels ?? this.closingLabels,
    notifications: notifications ?? this.notifications,
    flutterSnippets: flutterSnippets ?? this.flutterSnippets,
    promptSuggestions: promptSuggestions ?? this.promptSuggestions,
    keepAwake: keepAwake ?? this.keepAwake,
    zoom: zoom ?? this.zoom,
    crashReports: crashReports ?? this.crashReports,
    crashReportsSince: crashReportsSince ?? this.crashReportsSince,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettings &&
          other.themeMode == themeMode &&
          other.locale == locale &&
          other.sidebarVisible == sidebarVisible &&
          other.rightPaneVisible == rightPaneVisible &&
          other.rightPaneWidth == rightPaneWidth &&
          other.chatPaneWidth == chatPaneWidth &&
          other.defaultAgentId == defaultAgentId &&
          other.reloadAfterTurn == reloadAfterTurn &&
          other.askBeforeQuit == askBeforeQuit &&
          other.feedDensity == feedDensity &&
          other.feedView == feedView &&
          other.projectOrg == projectOrg &&
          other.projectTemplate == projectTemplate &&
          other.devToolsTarget == devToolsTarget &&
          other.formatOnSave == formatOnSave &&
          other.closingLabels == closingLabels &&
          other.notifications == notifications &&
          other.flutterSnippets == flutterSnippets &&
          other.promptSuggestions == promptSuggestions &&
          other.keepAwake == keepAwake &&
          other.zoom == zoom &&
          other.crashReports == crashReports &&
          other.crashReportsSince == crashReportsSince &&
          const DeepCollectionEquality().equals(other.sessionDefaults, sessionDefaults);

  @override
  int get hashCode => Object.hashAll(<Object?>[
    themeMode,
    locale,
    sidebarVisible,
    rightPaneVisible,
    rightPaneWidth,
    chatPaneWidth,
    defaultAgentId,
    const DeepCollectionEquality().hash(sessionDefaults),
    reloadAfterTurn,
    askBeforeQuit,
    feedDensity,
    feedView,
    projectOrg,
    projectTemplate,
    devToolsTarget,
    formatOnSave,
    closingLabels,
    notifications,
    flutterSnippets,
    promptSuggestions,
    keepAwake,
    zoom,
    crashReports,
    crashReportsSince,
  ]);

  @override
  String toString() => 'AppSettings(${toJson()})';
}
