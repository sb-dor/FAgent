import 'dart:io' as io;

import 'package:flutter_code_agent/code_view/models/snippet.dart';
import 'package:flutter_code_agent/code_view/models/snippet_variables.dart';
import 'package:flutter_code_agent/snippets/models/snippet_file_reader.dart';
import 'package:flutter_code_agent/snippets/models/snippet_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final snippets = readSnippetFile(io.File('assets/snippets/dart.json').readAsStringSync());
  final names = <String>[for (final snippet in snippets) ...snippet.prefixes];

  String textOf(SnippetTemplate snippet, {String file = 'user_card.dart'}) => Snippet.parse(
    snippet.body,
    variables: snippetVariables('/app/lib/$file', DateTime(2026, 12, 23)),
  ).text;

  SnippetTemplate named(String name) =>
      snippets.singleWhere((snippet) => snippet.prefixes.contains(name));

  test('there are 104 snippets', () => expect(snippets, hasLength(104)));

  test('no short name comes twice', () {
    final seen = <String>{};
    expect(names.where((name) => !seen.add(name)), isEmpty);
  });

  test('the short names are those of the two extensions, without the dropped snippets', () {
    expect(names.toSet(), <String>{..._flutterSnippets, ..._flutterPlus});
  });

  test('no dropped snippet and none of the analysis server is there', () {
    expect(names.toSet().intersection(<String>{..._dropped, ..._ofServer}), isEmpty);
  });

  for (final (one, other) in _merged) {
    test('$one and $other are one snippet', () {
      final found = snippets.where(
        (snippet) => snippet.prefixes.contains(one) || snippet.prefixes.contains(other),
      );
      expect(found.single.prefixes, containsAll(<String>[one, other]));
    });
  }

  for (final snippet in snippets) {
    test('${snippet.prefixes.first} has a description and a body of today', () {
      expect(snippet.description.trim(), isNotEmpty);
      expect(snippet.description.length, lessThanOrEqualTo(60));
      final text = textOf(snippet);
      expect(text.trim(), isNotEmpty);
      for (final outdated in const <String>['Key? key', '@required', 'Container()']) {
        expect(text, isNot(contains(outdated)));
      }
      // A stop or a variable the parser did not understand would be left in the text.
      expect(text, isNot(matches(RegExp(r'\$\{?(\d|TM_)'))));
    });
  }

  test('a class snippet names the class after the file', () {
    expect(textOf(named('stl')), contains('class UserCard extends StatelessWidget {'));
  });

  test('a painter and a clipper do not repeat the ending of the file name', () {
    final painter = named('painter');
    expect(textOf(painter), contains('class UserCardPainter extends CustomPainter {'));
    expect(textOf(painter, file: 'chart_painter.dart'), contains('class ChartPainter extends'));
    expect(textOf(painter, file: 'painter.dart'), contains('class Painter extends'));
    final clipper = named('clipper');
    expect(textOf(clipper), contains('class UserCardClipper extends CustomClipper<Path> {'));
    expect(textOf(clipper, file: 'wave_clipper.dart'), contains('class WaveClipper extends'));
    expect(textOf(clipper, file: 'clipper.dart'), contains('class Clipper extends'));
  });

  test('hashCode and == start at the field: the class has its name already', () {
    final snippet = Snippet.parse(
      named('hashCode').body,
      variables: snippetVariables('/app/lib/user_card.dart', DateTime(2026, 12, 23)),
    );
    String textOfStop(int index) {
      final (start, end) = snippet.stops.singleWhere((stop) => stop.index == index).offsets.first;
      return snippet.text.substring(start, end);
    }

    expect(<String>[textOfStop(1), textOfStop(2)], <String>['id', 'UserCard']);
  });
}

/// The short names of Flutter Snippets 3.0.0 (alexisvt), without [_dropped].
const Set<String> _flutterSnippets = <String>{
  ...{'fstless', 'fstful', 'fscaff', 'fedgall', 'ftxt', 'dinvar', 'dprinvar', 'finitlf', 'dprmt'},
  ...{'dopnctor', 'fic', 'fcont', 'fcent', 'frow', 'fcol', 'fszb', 'fszbw', 'fszbh', 'fex'},
  ...{'fedgonly', 'fedgsym', 'fedgsymv', 'fedgsymh', 'dlist', 'dmap', 'dset', 'dgetarr', 'dimpas'},
  ...{'dimpshow', 'dimplazy', 'dimphide', 'dexhide', 'dexshow', 'dmt', 'dconvert', 'dvar'},
  ...{'dfinal', 'dconst', 'darr', 'dprarr', 'fimpmat', 'dimpmeta', 'fstream', 'felbtn', 'dan'},
  ...{'dcla', 'dclae'},
};

/// The short names of Flutter Plus 0.7.2 (plugfox), without [_dropped].
const Set<String> _flutterPlus = <String>{
  // dart.json
  ...{'stopwatch', 'conditional', 'conditional_imports', 'import_conditional', 'dvd'},
  ...{'divider_comment', 'reverseList', 'part', 'mocks', 'toStr', 'hashCode', 'equals', '=='},
  ...{'nosm', 'noSuchMethod', 'pragma', '@pragma', 'doc-category', '@doc-category', 'doc-image'},
  ...{'@doc-image', 'doc-animation', '@doc-animation', 'newtmpl', '@template', 'template'},
  ...{'doc-new-template', 'doc-new-macro', '@doc-template', 'usetmpl', '@macro', 'macro'},
  ...{'doc-use-template', 'doc-use-macro', '@doc-macro', 'doc-html', '@inject-html'},
  ...{'inject-html', '@doc-html', 'deprecated', '@deprecated', 'meta', '@meta', '@annotation'},
  ...{'annotation', 'coverage'},
  // flutter.json
  ...{'mateapp', 'cupeapp', 'scaffold', 'stl', 'statelessWidget', 'stlChild'},
  ...{'statelessWidgetWithChild', 'stf', 'statefulWidget', 'stfChild', 'statefulfWithChild'},
  ...{'inh', 'inheritedWidget', 'of', 'maybeOf', 'stateOf', 'widgetOf', 'build', 'painter'},
  ...{'customPainter', 'clipper', 'customClipper', 'debugFillProperties', 'initS', 'dispose'},
  ...{'reassemble', 'didChangeD', 'didUpdateW', 'listViewBuilder', 'listViewSeparated'},
  ...{'gridViewBuilder', 'gridViewCount', 'gridViewE', 'customScrollV', 'builder', 'stfBuilder'},
  ...{'statefulBuilder', 'strBuilder', 'streamBuilder', 'animBuilder', 'animatedBuilder'},
  ...{'lisBuilder', 'listenableBuilder', 'valLisBuilder', 'valueListenableBuilder', 'switcher'},
  ...{'animatedSwitcher', 'orientBuilder', 'orientationBuilder', 'layBuilder', 'layoutBuilder'},
  ...{'repBound', 'repaintBoundary', 'singleChildSV', 'futBuilder', 'futureBuilder'},
  ...{'tweenAnimBuilder', 'tweenAnimationBuilder', 'testWidget', 'widgetTest', 'row', 'col'},
  ...{'column', 'wrap', 'stack', 'fittedbox'},
};

/// In the extensions, but not in the set.
const Set<String> _dropped = <String>{
  ...{'fblocprov', 'main', 'try', 'test', 'unitTest', 'doc-disabled', '@doc-disabled'},
  ...{'wrapWithBuilder', 'timeout'},
};

/// The analysis server offers these itself.
const Set<String> _ofServer = <String>{
  ...{'stful', 'stless', 'stanim', 'class', 'fun', 'for', 'forin', 'if', 'ife', 'do', 'while'},
  ...{'switch', 'group'},
};

/// The short names of the snippets that both extensions have.
const List<(String, String)> _merged = <(String, String)>[
  ('fstless', 'stl'),
  ('fstful', 'stf'),
  ('fscaff', 'scaffold'),
  ('finitlf', 'initS'),
  ('frow', 'row'),
  ('fcol', 'col'),
  ('fstream', 'strBuilder'),
];
