import 'package:flutter_code_agent/git_changes/models/secret_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final path in <String>[
    '.env',
    'config/.env.production',
    'config/prod.env',
    'android/key.properties',
    'android/app/upload-keystore.jks',
    'release.KEYSTORE',
    'ios/AuthKey_ABC.p8',
    'certs/server.pem',
    'server.key',
    'id_ed25519',
    'credentials.json',
    'google-credentials.json',
    'service-account.json',
    'serviceAccountKey.json',
    'secrets.yaml',
    'my-app-firebase-adminsdk-x1.json',
    'ios_dist.p12',
    'apple-dist.mobileprovision',
    'app-default.keystore',
    '.envrc',
    '.npmrc',
    '.aws/credentials',
  ]) {
    test('$path looks secret', () => expect(looksSecret(path), isTrue));
  }

  for (final path in <String>[
    '.env.example',
    '.env.sample',
    '.env.dist',
    'secrets.example.yaml',
    'lib/environment.dart',
    'lib/secrets/secrets_screen.dart',
    'lib/credentials.dart',
    'id_ed25519.pub',
    'assets/key.png',
    'lib/l10n/en.arb',
    'pubspec.lock',
  ]) {
    test('$path does not', () => expect(looksSecret(path), isFalse));
  }
}
