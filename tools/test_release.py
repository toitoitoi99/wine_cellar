import unittest
from unittest.mock import patch

import release


class ReleaseGuardTests(unittest.TestCase):
    def test_tag_needs_exact_version_and_positive_attempt(self):
        for tag in ('release-1.1', 'release-1.1-rc.0', 'release-1.1-rc.1-extra', 'release-1-rc.1'):
            with self.subTest(tag=tag), self.assertRaises(SystemExit):
                release.tag_version(tag)
        self.assertEqual(release.tag_version('release-1.0.2-rc.3'), '1.0.2')

    def test_no_approval_or_stale_approval_cannot_push(self):
        with patch.object(release, 'git', side_effect=['abc', 'main', ''] * 2), \
             patch.object(release, 'validated_main'), patch.object(release, 'read_notes', return_value='New filters'), \
             patch('subprocess.run') as push, patch('builtins.print'):
            release.candidate('release-1.1-rc.1', None)
            with self.assertRaisesRegex(SystemExit, 'Approval'):
                release.candidate('release-1.1-rc.1', 'def')
            push.assert_not_called()

    def test_latest_apple_status_must_pass_on_current_main(self):
        def status(state, source='xcode-cloud[bot]'):
            return {'context': 'WineCellar | Wine Cellar CI', 'state': state, 'creator': {'login': source}}

        main = {'commit': {'sha': 'abc'}}
        with patch.object(release, 'api', return_value=main), self.assertRaisesRegex(SystemExit, 'current main'):
            release.validated_main('old')
        for statuses in ([], [status('success', 'someone')], [status('pending'), status('success')],
                         [status('failure'), status('success')]):
            with self.subTest(statuses=statuses), patch.object(release, 'api', side_effect=[main, statuses]), \
                 self.assertRaisesRegex(SystemExit, 'successful'):
                release.validated_main('abc')

    def test_wrong_version_and_stale_or_missing_notes_block_archive(self):
        for version, notes in [('1.0', 'Wine Cellar 1.1\nNew filters'), ('1.1', 'Wine Cellar 1.0\nNew filters'),
                               ('1.1', 'Wine Cellar 1.1\n'), ('1.1', 'Wine Cellar 1.1\n' + 'x' * 4000)]:
            with self.subTest(version=version, size=len(notes)), \
                 patch.object(release, 'git', side_effect=[f'MARKETING_VERSION = {version};', notes]), \
                 self.assertRaises(SystemExit):
                release.read_notes('abc', '1.1')
