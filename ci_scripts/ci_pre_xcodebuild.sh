#!/bin/sh
set -eu
[ "$CI_XCODEBUILD_ACTION" = archive ] || exit 0
cd "$CI_PRIMARY_REPOSITORY_PATH"
python3 -B - <<'PY'
import os
from tools.release import git, read_notes, require, tag_version, validated_main

sha = git('rev-parse', 'HEAD')
require(sha == os.environ['CI_COMMIT'], 'Archive does not match the selected commit.')
read_notes(sha, tag_version(os.environ.get('CI_TAG', '')))
validated_main(sha)
PY
