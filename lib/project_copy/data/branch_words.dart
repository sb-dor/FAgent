const int _maxWords = 5;
const int _maxLength = 40;

const Map<String, String> _latin = <String, String>{
  'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'e', 'ж': 'zh', 'з': 'z', //
  'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', //
  'с': 's', 'т': 't', 'у': 'u', 'ф': 'f', 'х': 'kh', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', //
  'щ': 'shch', 'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya', //
};

/// The first words of [message] as a part of a branch name: Latin letters and digits joined with
/// `-` (`Экран корзины!` → `ekran-korziny`); `null` when it has none.
String? branchWords(String message) {
  final line = message.trim().split('\n').first.toLowerCase();
  final latin = line.split('').map((letter) => _latin[letter] ?? letter).join();
  final name = StringBuffer();
  for (final match in RegExp('[a-z0-9]+').allMatches(latin).take(_maxWords)) {
    final word = match[0]!;
    if (name.isEmpty) {
      name.write(word.length > _maxLength ? word.substring(0, _maxLength) : word);
    } else {
      if (name.length + 1 + word.length > _maxLength) break;
      name.write('-$word');
    }
  }
  return name.isEmpty ? null : '$name';
}
