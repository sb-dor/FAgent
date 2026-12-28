import 'dart:io';

import 'package:flutter_code_agent/changes_pane/models/changed_file.dart';
import 'package:flutter_code_agent/changes_pane/models/changes_entry.dart';
import 'package:flutter_code_agent/git_changes/models/git_changes.dart';
import 'package:flutter_code_agent/git_changes/models/git_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ChangedFile file(String path, [String status = 'edited']) =>
      ChangedFile(path: path, status: status, diffs: const []);

  List<(String, String, bool, bool)> merge(
    List<ChangedFile> files,
    List<GitFile> git, {
    String root = '/r',
    String project = '/r',
  }) => <(String, String, bool, bool)>[
    for (final entry in mergeChanges(
      files,
      GitChanges(root: root, files: git),
      projectRoot: project,
    ))
      (entry.file.path, entry.file.status, entry.ofChat, entry.git != null),
  ];

  test('without git only the files of the chat are there', () {
    final entries = mergeChanges(<ChangedFile>[file('/r/a')], null, projectRoot: '/r');
    expect(entries.single.git, isNull);
    expect(entries.single.ofChat, isTrue);
  });

  test('files of the chat first, with what git says about them, then the others', () {
    expect(
      merge(
        <ChangedFile>[file('/r/b.txt'), file('/r/done.txt', 'modified'), file('/else/x.txt')],
        const <GitFile>[GitFile(path: 'a.txt', status: '??'), GitFile(path: 'b.txt', status: ' D')],
      ),
      <Object>[
        ('/r/b.txt', 'deleted', true, true),
        ('/r/done.txt', 'modified', true, false),
        ('/else/x.txt', 'edited', true, false),
        ('/r/a.txt', 'added', false, true),
      ],
    );
  });

  test('a file the chat renamed is one row, whichever name the chat knows', () {
    const renamed = <GitFile>[GitFile(path: 'new.txt', status: 'R ', from: 'old.txt')];
    expect(merge(<ChangedFile>[file('/r/new.txt'), file('/r/old.txt')], renamed), <Object>[
      ('/r/new.txt', 'renamed', true, true),
    ]);
    expect(merge(<ChangedFile>[file('/r/old.txt')], renamed), <Object>[
      ('/r/new.txt', 'renamed', true, true),
    ]);
  });

  test('a new file under the old name keeps its row', () {
    expect(
      merge(
        <ChangedFile>[file('/r/old.txt')],
        const <GitFile>[
          GitFile(path: 'new.txt', status: 'R ', from: 'old.txt'),
          GitFile(path: 'old.txt', status: '??'),
        ],
      ),
      <Object>[('/r/old.txt', 'added', true, true), ('/r/new.txt', 'renamed', false, true)],
    );
  });

  test('a project opened through a link, inside a larger repository', () {
    final folder = Directory(
      Directory.systemTemp.createTempSync('entry').resolveSymbolicLinksSync(),
    );
    addTearDown(() => folder.deleteSync(recursive: true));
    final repo = '${folder.path}/repo';
    Directory('$repo/app/lib').createSync(recursive: true);
    Link('${folder.path}/link').createSync('$repo/app');
    final project = '${folder.path}/link';
    expect(
      merge(
        <ChangedFile>[
          ChangedFile(
            path: '$project/lib/a.dart',
            resolvedPath: '$repo/app/lib/a.dart',
            status: 'edited',
            diffs: const [],
          ),
        ],
        const <GitFile>[
          GitFile(path: 'app/lib/a.dart', status: ' M'),
          GitFile(path: 'app/lib/b.dart', status: ' M'),
          GitFile(path: 'other/c.dart', status: ' M'),
        ],
        root: repo,
        project: project,
      ),
      <Object>[
        ('$project/lib/a.dart', 'modified', true, true),
        ('$project/lib/b.dart', 'modified', false, true),
        ('$repo/other/c.dart', 'modified', false, true),
      ],
    );
  });
}
