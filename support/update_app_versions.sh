#!/bin/bash

# This script updates the Ruby and Docker Alpine Versions for each app in the
# necessary places to make updating simpler.
#
# Run it from the support directory with the versions to update to. It will
# create a branch, make the necessary updates, commit the changes and push to
# Github for you to raise a PR.
#
# Usage: ./update_app_versions.sh RUBY_VERSION ALPINE_VERSION
# For example: ./update_app_versions.sh 3.4.13 3.24

set -e

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 RUBY_VERSION ALPINE_VERSION" >&2
  exit 2
fi

NEW_RUBY_VERSION="$1"
NEW_ALPINE_VERSION="$2"

# Check that Docker is running
if ! docker info > /dev/null 2>&1 ; then
    echo "Docker is not running. Docker is required to find the correct docker
    base image for the new version of Ruby. Start Docker and try again. more
    info here: https://www.docker.com/products/docker-desktop/"
    exit 1
fi

# Constants that should not need to be updated
APPS=(forms-admin forms-runner forms-product-page forms-e2e-tests)
DOCKER_IMAGE_NAME=ruby
DOCKER_IMAGE_TAG="${NEW_RUBY_VERSION}-alpine${NEW_ALPINE_VERSION}"
GIT_BRANCH_NAME="bump_base_image_to_${DOCKER_IMAGE_TAG}"
GIT_COMMIT_MSG=$'Bump base image\n\nBumps core dependencies and base image in Dockerfile.'

append_commit_msg () {
  GIT_COMMIT_MSG_APPEND+=$'\n'
  GIT_COMMIT_MSG_APPEND+="$*"
}

# Anything already staged would end up in the commit, and so could changes left
# by a run that failed part way.
check_no_uncommitted_changes () {
  local APP CHANGES FOUND_CHANGES=false

  for APP in "${APPS[@]}"; do
    CHANGES="$(git -C "../../${APP}" status --porcelain --untracked-files=no)"

    if [ -n "$CHANGES" ]; then
      echo "${APP} has uncommitted changes:" >&2
      echo "$CHANGES" >&2
      FOUND_CHANGES=true
    fi
  done

  if [ "$FOUND_CHANGES" = true ]; then
    echo "Discard any changes left by a failed run of this script, commit or stash" >&2
    echo "anything else, and try again" >&2
    exit 1
  fi
}

# Runs Ruby in a directory with the new .ruby-version, so that this works with
# any version manager. The directory is next to the apps, not in this repo, so
# that it doesn't pick up mise settings that the apps don't have.
check_ruby_installed () {
  local TEMP_DIR INSTALLED_RUBY_VERSION

  TEMP_DIR="$(mktemp -d ../../ruby-version-check.XXXXXX)"
  echo "$NEW_RUBY_VERSION" > "${TEMP_DIR}/.ruby-version"
  INSTALLED_RUBY_VERSION="$(cd "$TEMP_DIR" && ruby -e 'puts RUBY_VERSION')" || true
  rm -r "$TEMP_DIR"

  if [ "$INSTALLED_RUBY_VERSION" != "$NEW_RUBY_VERSION" ]; then
    echo "Ruby ${NEW_RUBY_VERSION} is not installed. Install it and try again" >&2
    exit 1
  fi
}

# Checks out main branch and pulls latests. Then creates a new
# branch for the updates. If the branch already exists it continues
# on and uses it.
setup_git_branch () {
  git checkout main
  git pull

  # The branch on Github may have moved on since the last run, which would make
  # the push fail
  if git rev-parse --verify --quiet "origin/${GIT_BRANCH_NAME}" > /dev/null; then
    echo "Continuing with existing branch from Github"
    git checkout "$GIT_BRANCH_NAME"
    git merge --ff-only "origin/${GIT_BRANCH_NAME}"
  else
    git branch "$GIT_BRANCH_NAME" || echo "Continuing with existing branch"
    git checkout "$GIT_BRANCH_NAME"
  fi

  GIT_COMMIT_MSG_APPEND=""
}

# Find the manifest list sha for the version of ruby and alpine
get_new_docker_image_digest () {
  docker buildx imagetools inspect "${DOCKER_IMAGE_NAME}:${DOCKER_IMAGE_TAG}" \
    | grep Digest \
    | cut -d : -f 2-3 \
    | tr -d ' '
}

update_ruby_version () {
  local OLD_RUBY_VERSION

  # Gemfile.lock is updated last, so .ruby-version can be ahead of it if an
  # earlier run failed
  OLD_RUBY_VERSION="$(sed -E -n 's/^ +ruby ([0-9.]+)(p[0-9]+)?$/\1/p' Gemfile.lock)"

  if [ "$OLD_RUBY_VERSION" = "$NEW_RUBY_VERSION" ] \
    && [ "$(tr -d ' ' < .ruby-version)" = "$NEW_RUBY_VERSION" ]; then
    return
  fi

  echo "Updating .ruby-version file"
  echo "$NEW_RUBY_VERSION" > .ruby-version

  echo "Running 'bundle install' to update Gemfile.lock"
  bundle install > /dev/null

  git add .ruby-version
  git add Gemfile
  git add Gemfile.lock

  append_commit_msg "- Bumps Ruby from ${OLD_RUBY_VERSION} to ${NEW_RUBY_VERSION}"
}

# Versions of Alpine generally have only one version of Node.js in the repository at a time
get_new_nodejs_version () {
  docker run --rm "$DOCKER_BASE_IMAGE" sh -c 'apk update && apk search -x nodejs' \
    | sed -E -n 's/^nodejs-([0-9.]+).*$/\1/p'
}

update_nodejs_version () {
  if [ ! -f .nvmrc ]; then
    return
  fi

  local OLD_NODEJS_VERSION

  OLD_NODEJS_VERSION="$(tr -d ' ' < .nvmrc)"

  if [ "$OLD_NODEJS_VERSION" = "$NEW_NODEJS_VERSION" ]; then
    return
  fi

  echo "Updating .nvmrc file"
  echo "$NEW_NODEJS_VERSION" > .nvmrc

  echo "Running 'npm install' to update package-lock.json"
  npm install > /dev/null

  git add .nvmrc
  git add package.json
  git add package-lock.json

  append_commit_msg "- Bumps Node.js from $OLD_NODEJS_VERSION to $NEW_NODEJS_VERSION"
}

update_dockerfile_base_image () {
  local OLD_ALPINE_VERSION NEW_NODEJS_MAJOR_VERSION

  OLD_ALPINE_VERSION="$(sed -E -n 's/^ARG ALPINE_VERSION=(.*)$/\1/p' Dockerfile)"

  echo "Updating Dockerfile base image"
  sed -i '' "s/^ARG ALPINE_VERSION=.*$/ARG ALPINE_VERSION=${NEW_ALPINE_VERSION}/" Dockerfile
  sed -i '' "s/^ARG RUBY_VERSION=.*$/ARG RUBY_VERSION=${NEW_RUBY_VERSION}/" Dockerfile

  sed -i '' "s/^ARG DOCKER_IMAGE_DIGEST=.*$/ARG DOCKER_IMAGE_DIGEST=${NEW_DOCKER_IMAGE_DIGEST}/" Dockerfile

  NEW_NODEJS_MAJOR_VERSION="$(echo "$NEW_NODEJS_VERSION" | cut -d. -f 1)"
  sed -i '' "s/^ARG NODEJS_VERSION=.*$/ARG NODEJS_VERSION=${NEW_NODEJS_MAJOR_VERSION}/" Dockerfile

  git add Dockerfile

  if [ "$OLD_ALPINE_VERSION" != "$NEW_ALPINE_VERSION" ]; then
    append_commit_msg "- Bumps Alpine Linux from ${OLD_ALPINE_VERSION} to ${NEW_ALPINE_VERSION}"
  fi
}

commit_changes () {
  local NEW_COMMITS

  if git diff --cached --quiet; then
    echo "There are no changes to commit, perhaps you've already run this script?"
  else
    echo "Committing changes"
    git commit -S -m "${GIT_COMMIT_MSG}${GIT_COMMIT_MSG_APPEND}"
  fi

  # Push even if there was nothing new to commit, in case an earlier run
  # committed but failed to push
  NEW_COMMITS="$(git rev-list main..HEAD)"
  if [ -n "$NEW_COMMITS" ]; then
    git push -u origin "${GIT_BRANCH_NAME}"
  fi
}

# Main script begins here
check_no_uncommitted_changes
check_ruby_installed

NEW_DOCKER_IMAGE_DIGEST="$(get_new_docker_image_digest)"
DOCKER_BASE_IMAGE="${DOCKER_IMAGE_NAME}:${DOCKER_IMAGE_TAG}@${NEW_DOCKER_IMAGE_DIGEST}"

if [ -z "$NEW_DOCKER_IMAGE_DIGEST" ]; then
  echo 2>&1 "No Docker image found for ${DOCKER_IMAGE_NAME}:${DOCKER_IMAGE_TAG}, aborting"
  exit 1
fi

NEW_NODEJS_VERSION="$(get_new_nodejs_version)"

if [ -z "$NEW_NODEJS_VERSION" ]; then
  echo "Could not find the Node.js version for Alpine ${NEW_ALPINE_VERSION}, aborting" >&2
  exit 1
fi

echo "Updating to ${DOCKER_BASE_IMAGE}"
echo "ALPINE_VERSION=$NEW_ALPINE_VERSION"
echo "RUBY_VERSION=$NEW_RUBY_VERSION"
echo "NODEJS_VERSION=$NEW_NODEJS_VERSION"

for app in "${APPS[@]}"; do
  echo -e "\n\n****** BEGINNING UPDATE OF ${app} ********"
  cd "../../${app}"

  setup_git_branch

  update_ruby_version

  update_nodejs_version

  update_dockerfile_base_image

  commit_changes

  echo -e "****** FINISHED UPDATING ${app} ********\n\n"
  cd - > /dev/null
done

echo "Now raise a PR for each repo for the branches named ${GIT_BRANCH_NAME}"
