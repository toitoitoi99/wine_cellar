#!/bin/sh
set -eu
[ "$CI_XCODEBUILD_ACTION" = archive ] || exit 0
[ "$CI_XCODEBUILD_EXIT_CODE" = 0 ] || exit "$CI_XCODEBUILD_EXIT_CODE"
cd "$CI_PRIMARY_REPOSITORY_PATH"
python3 -B tools/verify_ipa.py "$CI_APP_STORE_SIGNED_APP_PATH/WineCellar.ipa" "$CI_TAG" "$CI_BUILD_NUMBER"
