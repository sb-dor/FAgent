/// Whether the name of [path] says that the file holds passwords or keys: it is never committed
/// without the user choosing it.
bool looksSecret(String path) {
  final name = path.split('/').last.toLowerCase();
  if (_examples.hasMatch(name)) return false;
  return _secrets.hasMatch(name);
}

final RegExp _examples = RegExp(r'[._-](example|sample|template|dist|defaults?)(\.\w+)?$');

final RegExp _secrets = RegExp(
  r'^(\.env(\..+)?|.+\.env'
  r'|.+\.(pem|key|p8|p12|pfx|jks|keystore|ppk|mobileprovision|provisionprofile)'
  '|id_(rsa|dsa|ecdsa|ed25519)'
  r'|key\.properties|keystore\.properties|\.netrc|\.pgpass|\.htpasswd|\.git-credentials'
  r'|(.+[._-])?(credentials|secrets?|service[_-]?account(key)?)([._-].+)?\.(json|ya?ml|toml|ini|txt|properties)'
  r'|.+-firebase-adminsdk-.+\.json)$',
);
