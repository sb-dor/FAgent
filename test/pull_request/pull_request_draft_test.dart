import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_code_agent/pull_request/models/pull_request_draft.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the name of a new branch', () {
    for (final (title, name) in const <(String, String)>[
      ('feat(chat): restore files to before a message', 'restore-files-to-before-a-message'),
      ("fix!: don't crash", 'dont-crash'),
      ('Add `gh` support', 'add-gh-support'),
      ('Возврат файлов', ''),
      (
        'refactor: a very long title that goes on and on and on for ever',
        'a-very-long-title-that-goes-on-and-on',
      ),
    ]) {
      test(title, () => expect(branchNameFor(title), name));
    }
  });

  group('the page', () {
    String? page(String remote, String target, {String branch = 'feature/a#1'}) => comparePage(
      remote: GitRemote.parse('origin', remote),
      target: GitRemote.parse('upstream', target),
      branch: branch,
      base: 'main',
    )?.toString();

    test('of GitHub', () {
      const url = 'https://github.com/a/b.git';
      expect(page(url, url), 'https://github.com/a/b/compare/main...feature/a%231?expand=1');
      expect(
        page('git@github.com:me/b.git', url, branch: 'x'),
        'https://github.com/a/b/compare/main...me:x?expand=1',
      );
    });

    test('of GitLab', () {
      const url = 'git@gitlab.com:group/sub/app.git';
      expect(
        page(url, url, branch: 'x'),
        'https://gitlab.com/group/sub/app/-/merge_requests/new'
        '?merge_request%5Bsource_branch%5D=x&merge_request%5Btarget_branch%5D=main',
      );
    });

    test('of Bitbucket', () {
      const url = 'git@bitbucket.org:a/b.git';
      expect(
        page(url, url, branch: 'x'),
        'https://bitbucket.org/a/b/pull-requests/new?source=x&dest=main',
      );
    });

    test('of an unknown site', () {
      expect(page('https://example.com/a', 'https://example.com/a'), isNull);
    });
  });
}
