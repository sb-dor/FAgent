import 'package:flutter_code_agent/_core/utils/url_opener.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final url = Uri.parse('http://127.0.0.1:9100/?uri=ws://127.0.0.1:5000/abc=/ws');
  final text = url.toString();

  group('openCommand', () {
    test('macOS uses open', () {
      final (executable, arguments) = openCommand(url, operatingSystem: 'macos');
      expect(executable, 'open');
      expect(arguments, <String>[text]);
    });

    test('Linux uses xdg-open', () {
      final (executable, arguments) = openCommand(url, operatingSystem: 'linux');
      expect(executable, 'xdg-open');
      expect(arguments, <String>[text]);
    });

    test('Windows starts no shell, to which an & would be the end of a command', () {
      final (executable, arguments) = openCommand(url, operatingSystem: 'windows');
      expect(executable, 'rundll32');
      expect(arguments, <String>['url.dll,FileProtocolHandler', text]);
    });

    test('an unknown system has no command', () {
      expect(() => openCommand(url, operatingSystem: 'fuchsia'), throwsUnsupportedError);
    });
  });
}
