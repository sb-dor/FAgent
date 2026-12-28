/// Whether the name of [path] says that the file holds passwords or keys: it is never committed
/// without the user choosing it.
bool looksSecret(String path) {
  final name = path.split('/').last.toLowerCase();
  if (_keyFiles.hasMatch(name)) return true;
  return _secrets.hasMatch(name) && !_examples.hasMatch(name);
}

/// Whatever the rest of the name says: `ios_dist.p12` is a certificate, not an example.
final RegExp _keyFiles = RegExp(
  r'\.(pem|key|p8|p12|pfx|jks|keystore|ppk|mobileprovision|provisionprofile)$',
);

final RegExp _examples = RegExp(r'[._-](example|sample|template|dist|defaults?)(\.\w+)?$');

final RegExp _secrets = RegExp(
  r'^(\.env(\..+)?|.+\.env'
  '|id_(rsa|dsa|ecdsa|ed25519)'
  r'|key\.properties|keystore\.properties|\.envrc|\.npmrc|credentials|\.netrc|\.pgpass|\.htpasswd|\.git-credentials'
  r'|(.+[._-])?(credentials|secrets?|service[_-]?account(key)?)([._-].+)?\.(json|ya?ml|toml|ini|txt|properties)'
  r'|.+-firebase-adminsdk-.+\.json)$',
);
