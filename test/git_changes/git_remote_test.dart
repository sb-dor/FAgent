import 'package:flutter_code_agent/git_changes/models/git_remote.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (url, address, forge) in <(String, String, GitForge?)>[
    ('https://github.com/sb-dor/FAgent.git', 'github.com/sb-dor/FAgent', GitForge.gitHub),
    ('https://me:s3cret@github.com/a/b', 'github.com/a/b', GitForge.gitHub),
    ('git@github.com:a/b.git', 'github.com/a/b', GitForge.gitHub),
    ('github.com:a/b.git', 'github.com/a/b', GitForge.gitHub),
    ('ssh://git@gitlab.com:22/group/sub/app.git', 'gitlab.com/group/sub/app', GitForge.gitLab),
    ('https://gitlab.company.com/a/b.git/', 'gitlab.company.com/a/b', GitForge.gitLab),
    ('https://github.company.com/a/b', 'github.company.com/a/b', GitForge.gitHub),
    ('git@bitbucket.org:a/b.git', 'bitbucket.org/a/b', GitForge.bitbucket),
    ('https://notgithub.com/a/b', 'notgithub.com/a/b', null),
    ('https://example.com/github/b', 'example.com/github/b', null),
    ('/srv/git/app.git', '/srv/git/app.git', null),
    ('../app', '../app', null),
    ('file:///srv/app.git', 'file:///srv/app.git', null),
    (r'C:\git\app', r'C:\git\app', null),
  ]) {
    test(url, () {
      final remote = GitRemote.parse('origin', url);
      expect(remote.address, address);
      expect(remote.forge, forge);
    });
  }

  test('the owner is all but the name', () {
    expect(GitRemote.parse('origin', 'https://gitlab.com/group/sub/app').owner, 'group/sub');
  });
}
