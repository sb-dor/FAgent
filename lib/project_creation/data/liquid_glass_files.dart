import 'package:flutter_code_agent/project_rules/data/project_rules_files.dart';

/// Where the files of Liquid Glass live in the app's assets.
const String liquidGlassRoot = 'assets/project_template/liquid_glass/';

/// The rule of Liquid Glass. It is not one of the built-in rules: those go to every project and
/// chat, and this one only makes sense with its code.
const String liquidGlassRuleAsset = '${liquidGlassRoot}liquid-glass.md';

/// Where a project has the rule.
const String liquidGlassRulePath = '$projectRulesFolder/liquid-glass.md';

/// The Swift class [appDelegateWithGlass] puts into the app.
const String liquidGlassSwiftAsset = '${liquidGlassRoot}GlassConditions.swift';

/// The Dart files an app with glass gets, relative to [liquidGlassRoot] and to the app.
const List<String> liquidGlassAppFiles = <String>[
  'lib/_core/glass/clear_of_glass.dart',
  'lib/_core/glass/floating_glass.dart',
  'lib/_core/glass/glass_panels_host.dart',
  'lib/_core/glass/glass_setting.dart',
  'test/_core/glass/fake_glass_platform.dart',
  'test/_core/glass/glass_test.dart',
];

/// The file of the iOS app that [appDelegateWithGlass] changes, relative to the app.
const String appDelegateFile = 'ios/Runner/AppDelegate.swift';

/// Opens the section of Liquid Glass in a project's `AGENTS.md`.
const String glassSectionStart = '<!-- flutter_code_agent:liquid-glass -->';

/// Closes the section of Liquid Glass in a project's `AGENTS.md`.
const String glassSectionEnd = '<!-- /flutter_code_agent:liquid-glass -->';

/// [appDelegate] as `flutter create` writes it, with the class of [swift] at its end and the line
/// that registers it. In this file, because Xcode builds no new one before it is added to the
/// project. Unchanged when the class is there; `null` when the file has another layout.
String? appDelegateWithGlass(String appDelegate, String swift) {
  if (appDelegate.contains('class GlassConditions')) return appDelegate;
  const import = 'import UIKit\n';
  const plugins = 'GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)\n';
  const glass = 'GlassConditions.register(with: engineBridge.applicationRegistrar.messenger())\n';
  if (!appDelegate.contains(import) || !appDelegate.contains(plugins)) return null;
  final text = appDelegate
      .replaceFirst(import, 'import Metal\n$import')
      .replaceFirst(plugins, '$plugins    $glass');
  return '${text.trimRight()}\n\n$swift';
}

/// [existing] `AGENTS.md` (`null`: there is none) with the section that leads to the rule of Liquid
/// Glass; the rest of the file, the section of the built-in rules too, stays.
String agentsMdWithGlass(String? existing) => agentsMdWithSection(
  existing,
  '$glassSectionStart\n'
  'This app can draw Liquid Glass on iPhone and iPad. Before you build or change a panel that floats '
  'over a page (tabs, buttons at the top, a menu, a sheet), read `$liquidGlassRulePath`.\n'
  '$glassSectionEnd\n',
  start: glassSectionStart,
  end: glassSectionEnd,
);
