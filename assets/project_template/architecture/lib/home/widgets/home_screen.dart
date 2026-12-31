import 'package:material_ui/material_ui.dart';
import 'package:{{package}}/_core/localization/localization.dart';

/// {@template home_screen}
/// The first screen of the app. Replace it with the real one.
/// {@endtemplate}
class HomeScreen extends StatefulWidget {
  /// {@macro home_screen}
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  Widget build(BuildContext context) {
    final localization = Localization.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(localization.appTitle)),
      body: Center(child: Text(localization.homeMessage)),
    );
  }
}
