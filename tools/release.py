"""Prepare a version PR, authorize a TestFlight candidate, or print its review handoff."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from urllib.request import urlopen

REPO = 'toitoitoi99/wine_cellar'
PROJECT = Path('WineCellar.xcodeproj/project.pbxproj')
NOTES = Path('TestFlight/WhatToTest.en-US.txt')
VERSION = r'(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){1,2}'
SETTING = re.compile(r'(?<=MARKETING_VERSION = )[^;]+(?=;)')


def git(*args):
    return subprocess.check_output(['git', *args], text=True).strip()


def api(path):
    endpoint = f'repos/{REPO}/{path}'
    if os.getenv('CI_XCODE_CLOUD'):
        # Public read-only endpoints. Signing jobs need no GitHub secret.
        with urlopen(f'https://api.github.com/{endpoint}', timeout=30) as response:
            return json.load(response)
    return json.loads(subprocess.check_output(['gh', 'api', endpoint]))


def require(condition, message):
    if not condition:
        sys.exit(message)


def tag_version(tag):
    match = re.fullmatch(rf'release-({VERSION})-rc\.[1-9][0-9]*', tag)
    require(match, 'Expected a release tag such as release-1.1-rc.1.')
    return match[1]


def project_version(project):
    versions = set(SETTING.findall(project))
    require(len(versions) == 1, 'Project configurations must share one marketing version.')
    return versions.pop()


def prepare(version, since):
    require(re.fullmatch(VERSION, version), 'Expected a version such as 1.1 or 1.0.1.')
    require(re.fullmatch(r'task/\d+', git('branch', '--show-current')), 'Prepare in a release task, not main.')
    project = PROJECT.read_text()
    current = project_version(project)
    require(tuple(map(int, version.split('.'))) >= tuple(map(int, current.split('.'))), 'Version would go backwards.')
    base = git('rev-parse', '--verify', '--end-of-options', f'{since}^{{commit}}')
    require(git('merge-base', base, 'HEAD') == base, 'Baseline is not an ancestor of main.')
    changes = git('log', '--first-parent', '--reverse', '--format=%s', f'{base}..HEAD', '--', 'WineCellar', 'Info.plist', 'WineCellar.entitlements')
    require(changes, 'No app changes since this baseline. Check the last shipped commit.')
    bullets = [re.sub(r' \(#\d+\)$', '', title) for title in changes.splitlines()]
    draft = f'Wine Cellar {version}\n\n' + ''.join(f'- {item}\n' for item in bullets)
    NOTES.parent.mkdir(exist_ok=True)
    NOTES.write_text(draft)
    if version != current:
        PROJECT.write_text(SETTING.sub(version, project))
    print(draft, f'\nEdit {NOTES} for customers before opening the version PR. No upload started.')


def read_notes(sha, version):
    project = git('show', f'{sha}:{PROJECT}')
    require(project_version(project) == version, 'Tag does not match the project version.')
    text = git('show', f'{sha}:{NOTES}')
    heading, _, body = text.partition('\n')
    require(heading == f'Wine Cellar {version}' and body.strip() and len(text) <= 4000,
            'Provide reviewed release notes with the matching heading and at most 4000 characters.')
    return body.strip()


def validated_main(sha):
    require(api('branches/main')['commit']['sha'] == sha, 'Only the current main commit is eligible.')
    statuses = api(f'commits/{sha}/statuses?per_page=100')
    latest = next((s for s in statuses if s['context'] == 'WineCellar | Wine Cellar CI'
                   and s['creator']['login'] == 'xcode-cloud[bot]'), None)
    require(latest and latest['state'] == 'success', 'Wait for successful Wine Cellar CI on this main commit.')


def candidate(tag, approve):
    version = tag_version(tag)
    sha = git('rev-parse', 'HEAD')
    require(git('branch', '--show-current') == 'main', 'Run from the clean main checkout.')
    require(not git('ls-remote', '--tags', 'origin', f'refs/tags/{tag}'), 'Tag already exists. Use a new candidate number.')
    notes = read_notes(sha, version)
    validated_main(sha)
    print(f'{tag} at {sha}\n\n{notes}', flush=True)
    if approve is None:
        print('Preview only. After owner approval, repeat with --approve and the full commit SHA.')
        return
    require(approve == sha, 'Approval does not match the exact main commit.')
    subprocess.run(['git', 'push', 'origin', f'{sha}:refs/tags/{tag}'], check=True)


def review(tag, build):
    version = tag_version(tag)
    require(build > 0, 'Provide the positive build number from Xcode Cloud.')
    ref = api(f'git/ref/tags/{tag}')['object']
    require(ref['type'] == 'commit', 'Expected a candidate tag pointing directly to a commit.')
    sha = ref['sha']
    notes = read_notes(sha, version)
    print(f'Confirm {tag} at {sha} produced Wine Cellar {version} ({build}) in Xcode Cloud.\n'
          'Verify the same build in TestFlight and complete physical-device acceptance.\n\n'
          f"What’s New (updates only):\n{notes}\n\n"
          'https://appstoreconnect.apple.com/apps/6852051369/distribution/ios/version/inflight\n'
          'Resolve review issues. Select manual release and obtain approval before submission.\n'
          'Do not publish without Unlisted status and separate owner approval. No changes made.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    draft = commands.add_parser('prepare', help='draft notes and version changes in a clean task')
    draft.add_argument('version')
    draft.add_argument('--since', required=True)
    upload = commands.add_parser('candidate', help='preview a candidate; --approve SHA triggers upload')
    upload.add_argument('tag')
    upload.add_argument('--approve', metavar='SHA')
    handoff = commands.add_parser('review', help='print a manual review handoff without submitting')
    handoff.add_argument('tag')
    handoff.add_argument('build', type=int)
    args = parser.parse_args()
    os.chdir(Path(__file__).resolve().parents[1])
    if args.command == 'review':
        review(args.tag, args.build)
        return
    require(not git('status', '--porcelain'), 'Preserve local work; use a clean checkout.')
    if args.command == 'prepare':
        require(api('branches/main')['commit']['sha'] == git('rev-parse', 'HEAD'), 'Start from current main.')
        prepare(args.version, args.since)
    else:
        candidate(args.tag, args.approve)


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
