/// An editor outside the app that can open the folder of a project.
enum ExternalEditor {
  /// Visual Studio Code.
  vsCode('VS Code', <String>['Visual Studio Code.app']),

  /// Cursor.
  cursor('Cursor', <String>['Cursor.app']),

  /// Windsurf.
  windsurf('Windsurf', <String>['Windsurf.app']),

  /// Zed.
  zed('Zed', <String>['Zed.app']),

  /// Android Studio, also a preview of it.
  androidStudio('Android Studio', <String>['Android Studio.app', 'Android Studio Preview.app']),

  /// IntelliJ IDEA in any of its editions.
  intelliJ('IntelliJ IDEA', <String>[
    'IntelliJ IDEA.app',
    'IntelliJ IDEA Ultimate.app',
    'IntelliJ IDEA CE.app',
    'IntelliJ IDEA Community Edition.app',
  ]),

  /// Xcode; it opens the project's iOS or macOS part.
  xcode('Xcode', <String>['Xcode.app']);

  const ExternalEditor(this.title, this.bundles);

  /// Its name, the same in every language.
  final String title;

  /// What its application is called on the disk, the usual name first.
  final List<String> bundles;
}
