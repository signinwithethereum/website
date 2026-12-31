#!/bin/sh
# Check the release before the package script loads the operator's secrets.
set -eu

if [ "${GITHUB_ACTIONS:-}" = true ]; then
  echo 'Deploy from an authorized operator workstation.' >&2
  exit 1
fi

branch=$(git branch --show-current)
changes=$(git status --porcelain --untracked-files=normal)
if [ "$branch" != main ] || [ -n "$changes" ]; then
  echo 'Deployment requires a clean checkout of main.' >&2
  exit 1
fi

head=$(git rev-parse HEAD)
remote=$(git ls-remote --exit-code origin refs/heads/main)
if [ "$head" != "${remote%%[[:space:]]*}" ]; then
  echo 'Local HEAD differs from origin/main. Review the changes before deploying.' >&2
  exit 1
fi
printf 'Deploying %s\n' "$head"
