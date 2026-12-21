#!/usr/bin/env bash

set -euo pipefail

export GIT_EDITOR=vim
export GIT_SEQUENCE_EDITOR=vim
GPG_TTY="$(tty)"
export GPG_TTY

# Signing configuration:
signing_key='10493450+drew1kun@users.noreply.github.com'

# Switch to repository root:
repo_root="$(git rev-parse --show-toplevel)"
cd "${repo_root}"

# Ensure working tree is clean:
working_tree="$(git status --porcelain)"

if [[ -n "${working_tree}" ]]; then
    echo "ERROR: Working tree is not clean." >&2
    exit 1
fi

# Fetch remote branches and tags:
git fetch origin --tags

# Capture remote dev commit before rewriting history:
remote_dev="$(git rev-parse origin/dev)"

# Ensure local dev contains all remote commits:
if ! git merge-base --is-ancestor "${remote_dev}" dev; then
    echo "ERROR: Local dev is missing remote commits." >&2
    exit 1
fi

# Update main:
git checkout main
git merge --ff-only origin/main

# Ensure main matches origin/main:
if [[ "$(git rev-parse main)" != "$(git rev-parse origin/main)" ]]; then
    echo "ERROR: Local main contains unpublished commits." >&2
    exit 1
fi

# Switch to dev:
git checkout dev

# Read collection metadata:
namespace="$(yq -er '.namespace' galaxy.yml)"
collection="$(yq -er '.name' galaxy.yml)"
release_tag="$(yq -er '.version' galaxy.yml)"

artifact="${namespace}-${collection}-${release_tag}"

# Validate collection metadata:
if [[ -z "${namespace}" || -z "${collection}" || -z "${release_tag}" ]]; then
    echo "ERROR: Invalid collection metadata." >&2
    exit 1
fi

# Ensure release tag does not already exist:
if git show-ref --verify --quiet "refs/tags/v${release_tag}"; then
    echo "ERROR: Release tag v${release_tag} already exists." >&2
    exit 1
fi

# Ensure there are commits to release:
if [[ "$(git rev-list --count main..dev)" -eq 0 ]]; then
    echo "ERROR: No development commits to release." >&2
    exit 1
fi

# Squash development commits:
# Leave the first commit as 'pick'
# Change all subsequent commits to 'squash'
# Edit the resulting commit message
git rebase -i --force-rebase --gpg-sign main

# Ensure rebase completed:
if [[ "$(git branch --show-current)" != "dev" ]]; then
    echo "ERROR: Interactive rebase has not completed." >&2
    exit 1
fi

# Ensure all development commits were squashed:
if [[ "$(git rev-list --count main..dev)" -ne 1 ]]; then
    echo "ERROR: Expected exactly one squashed release commit." >&2
    exit 1
fi

# Validate collection metadata after rebase:
if [[ "$(yq -er '.namespace' galaxy.yml)" != "${namespace}" ||
      "$(yq -er '.name' galaxy.yml)" != "${collection}" ||
      "$(yq -er '.version' galaxy.yml)" != "${release_tag}" ]]; then
    echo "ERROR: Collection metadata changed during rebase." >&2
    exit 1
fi

# Verify release commit signature:
git verify-commit dev

# Merge into main:
git checkout main
git merge --ff-only dev

# Create and verify signed release tag:
git tag -s "v${release_tag}" -m "Release v${release_tag}"
git verify-tag "v${release_tag}"

# Prepare temporary release directory:
release_dir="$(mktemp -d)"
echo "Release directory: ${release_dir}"

# Create isolated worktree from signed tag:
git worktree add --detach \
    "${release_dir}/source" \
    "v${release_tag}"

# Validate role README files:
for role in "${release_dir}/source/roles/"*/; do
    [[ -d "${role}" ]] || continue

    if [[ ! -s "${role}README.md" ]]; then
        echo "ERROR: Missing or empty ${role}README.md" >&2
        exit 1
    fi
done

echo "All role README files validated successfully."

# Build collection:
ansible-galaxy collection build \
    "${release_dir}/source" \
    --output-path "${release_dir}"

# Sign collection manifest:
tar -Oxzf "${release_dir}/${artifact}.tar.gz" MANIFEST.json \
    | gpg \
        --output "${release_dir}/${artifact}.asc" \
        --detach-sign \
        --armor \
        --local-user "${signing_key}" \
        -

# Verify collection signature:
tar -Oxzf "${release_dir}/${artifact}.tar.gz" MANIFEST.json \
    | gpg --verify "${release_dir}/${artifact}.asc" -

# Remove temporary worktree:
git worktree remove "${release_dir}/source"

# Store collection signature in Git:
mkdir -p signatures

cp "${release_dir}/${artifact}.asc" \
    "signatures/${artifact}.asc"

git add "signatures/${artifact}.asc"
git commit -S -m "Add collection signature for v${release_tag}"

# Synchronize dev with main:
git checkout dev
git merge --ff-only main
git checkout main

# Display release summary:
echo
echo "========== RELEASE SUMMARY =========="
echo "Collection: ${namespace}.${collection}"
echo "Version:    ${release_tag}"
echo "Tag:        v${release_tag}"
echo "Commit:     $(git rev-parse "v${release_tag}^{commit}")"
echo "Artifact:   ${artifact}.tar.gz"
echo "Signature:  ${artifact}.asc"
echo "====================================="
echo

# Confirm publication:
read -r -p "Push and publish release? [y/N] " confirmation

case "${confirmation}" in
    y|Y|yes|YES)
        ;;
    *)
        echo "Publication cancelled."
        echo "Release artifacts retained in ${release_dir}"
        exit 1
        ;;
esac

# Push branches and release tag atomically:
git push --atomic \
    --force-with-lease="refs/heads/dev:${remote_dev}" \
    origin main dev "refs/tags/v${release_tag}"

# Publish collection on Ansible Galaxy:
ansible-galaxy collection publish \
    "${release_dir}/${artifact}.tar.gz"

# Create GitHub Release:
gh release create "v${release_tag}" \
    "${release_dir}/${artifact}.tar.gz" \
    "${release_dir}/${artifact}.asc" \
    --verify-tag \
    --title "v${release_tag}" \
    --generate-notes

# Clean up temporary release artifacts:
rm -f "${release_dir}/${artifact}.tar.gz"
rm -f "${release_dir}/${artifact}.asc"
rmdir "${release_dir}"

# Switch back to dev:
git checkout dev

echo "Successfully released ${namespace}.${collection} v${release_tag}"
