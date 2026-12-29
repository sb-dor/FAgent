import 'package:flutter_test/flutter_test.dart';
import 'package:{{package}}/_core/constant/config.dart';

void main() {
  test('each environment is known by its name', () {
    for (final flavor in EnvironmentFlavor.values) {
      expect(EnvironmentFlavor.from(flavor.value), flavor);
    }
  });

  test('staging is an environment of its own', () {
    final staging = EnvironmentFlavor.from(' Staging ');
    expect(staging.value, 'staging');
    expect(staging.isStaging, isTrue);
    expect(staging.isDevelopment, isFalse);
    expect(staging.isProduction, isFalse);
  });
}
