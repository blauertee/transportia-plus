#!/usr/bin/env bash
# Decide what this run releases and write it to $GITHUB_ENV and
# $GITHUB_OUTPUT: CHANNEL, VERSION_NAME, RELEASE_TAG, BUILD_COMMIT, and for a
# stable release CHANGELOG, the file that says what is new in it.
# Without a tag: a nightly of the checked-out commit. With a nightly's tag:
# that nightly's commit as a stable release, refused where it would be unsafe.
# Run from a checkout of nightly's newest commit.
# Usage: plan-release.sh <run number> [nightly tag]
set -euo pipefail

# F-Droid cuts a changelog off after this many characters.
max_changelog_length=500

run_number=$1
nightly_tag=${2:-}
changelog=

fail() {
  echo "::error::$1" >&2
  exit 1
}

# The version in a commit's pubspec.yaml, without the build number.
pubspec_version() {
  git show "$1:pubspec.yaml" | sed -nE 's/^version:[[:space:]]*([0-9.]+).*/\1/p'
}

head_commit=$(git rev-parse HEAD)
head_version=$(pubspec_version "$head_commit")
[[ -n "$head_version" ]] || fail "no version in pubspec.yaml"

if [[ -z "$nightly_tag" ]]; then
  channel=nightly
  version_name=$head_version-dev.$run_number
  commit=$head_commit
else
  [[ "$nightly_tag" =~ ^v([0-9]+(\.[0-9]+)+)-dev\.[0-9]+$ ]] \
    || fail "'$nightly_tag' is not a nightly tag like v1.0.5-dev.41"
  channel=stable
  version_name=${BASH_REMATCH[1]}

  gh release view "$nightly_tag" > /dev/null \
    || fail "there is no release $nightly_tag; only a published nightly can become stable"
  git fetch --quiet --depth 1 origin "refs/tags/$nightly_tag"
  commit=$(git rev-parse 'FETCH_HEAD^{commit}')

  tag_version=$(pubspec_version "$commit")
  [[ "$tag_version" == "$version_name" ]] \
    || fail "$nightly_tag was built from a pubspec.yaml that says $tag_version"

  # The stable build gets a higher versionCode than every nightly so far, so
  # nightly phones install it too. The version goes up with every storage
  # change: an older one would put old code on storage it cannot read.
  [[ "$head_version" == "$version_name" ]] \
    || fail "nightly is already on $head_version; releasing $version_name would move nightly phones back to older code. Release a $head_version nightly instead"

  ! gh release view "v$version_name" > /dev/null 2>&1 \
    || fail "v$version_name is already released; raise the version in pubspec.yaml first"

  # Read from nightly's newest commit, so it can still be written after the
  # nightly it describes.
  changelog=changelogs/$version_name.txt
  [[ -s "$changelog" ]] \
    || fail "$changelog is missing; write what is new since the last stable release"
  length=$(LC_ALL=C.UTF-8 wc -m < "$changelog")
  ((length <= max_changelog_length)) \
    || fail "$changelog has $length characters; F-Droid shows $max_changelog_length"

  existing=$(git ls-remote --tags origin "refs/tags/v$version_name" "refs/tags/v$version_name^{}" \
    | tail -1 | cut -f1)
  if [[ -n "$existing" ]]; then
    [[ "$existing" == "$commit" ]] \
      || fail "the tag v$version_name exists but is not at $nightly_tag's commit"
  else
    # GitHub lets no workflow token tag a commit whose workflow files differ
    # from the default branch's. Say so now, not after the build.
    git fetch --quiet --depth 1 origin HEAD
    [[ "$(git rev-parse "$commit:.github/workflows")" == "$(git rev-parse 'FETCH_HEAD:.github/workflows')" ]] \
      || fail "the workflows changed since $nightly_tag, so GitHub won't let this run tag it. Tag it by hand, then run this again: git push origin $commit:refs/tags/v$version_name"
  fi
fi

tee -a "$GITHUB_ENV" "$GITHUB_OUTPUT" <<EOF
CHANNEL=$channel
VERSION_NAME=$version_name
RELEASE_TAG=v$version_name
BUILD_COMMIT=$commit
CHANGELOG=$changelog
EOF
