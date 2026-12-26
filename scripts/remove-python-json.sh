#!/usr/bin/env bash
# Remove all tracked Python and JSON-family files from juv4uk/sens main.
# Runs on GitHub Actions and updates main through the Git Data API.
set -euo pipefail

repo="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
branch="${GITHUB_REF_NAME:-}"
token="${GITHUB_TOKEN:?GITHUB_TOKEN is required}"
api="${GITHUB_API_URL:-https://api.github.com}"

if [[ "$branch" != "main" ]]; then
  echo "Refusing to run outside main (current ref: $branch)." >&2
  exit 2
fi

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

api_call() {
  curl --fail-with-body -sS \
    -H "Authorization: Bearer $token" \
    -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" \
    "$@"
}

for attempt in 1 2 3; do
  echo "Removal attempt $attempt/3"

  ref_json="$(api_call "$api/repos/$repo/git/ref/heads/main")"
  head_sha="$(jq -er '.object.sha' <<<"$ref_json")"

  commit_json="$(api_call "$api/repos/$repo/git/commits/$head_sha")"
  base_tree="$(jq -er '.tree.sha' <<<"$commit_json")"

  tree_json="$(api_call "$api/repos/$repo/git/trees/$head_sha?recursive=1")"
  if [[ "$(jq -r '.truncated' <<<"$tree_json")" == "true" ]]; then
    echo "GitHub returned a truncated tree; refusing partial deletion." >&2
    exit 3
  fi

  removals_file="$tmpdir/removals.json"
  jq -c '
    [
      .tree[]
      | select(
          .type == "blob"
          and (
            .path
            | ascii_downcase
            | test("\\.(py|pyi|pyc|pyo|ipynb|json|jsonl|json5|jsonc)$")
          )
        )
      | {path, mode, type, sha: null}
    ]
  ' <<<"$tree_json" > "$removals_file"

  count="$(jq -r 'length' "$removals_file")"
  echo "Found $count tracked Python/JSON-family files on main."

  if [[ "$count" == "0" ]]; then
    echo "Nothing to remove."
    exit 0
  fi

  tree_payload_file="$tmpdir/tree-payload.json"
  jq -cn --arg base_tree "$base_tree" --slurpfile removals "$removals_file" \
    '{base_tree: $base_tree, tree: $removals[0]}' > "$tree_payload_file"

  new_tree_json="$(api_call -X POST --data-binary "@$tree_payload_file" "$api/repos/$repo/git/trees")"
  new_tree_sha="$(jq -er '.sha' <<<"$new_tree_json")"

  commit_payload="$(jq -cn \
    --arg message "Remove Python and JSON files" \
    --arg tree "$new_tree_sha" \
    --arg parent "$head_sha" \
    '{message: $message, tree: $tree, parents: [$parent]}')"
  new_commit_json="$(api_call -X POST -d "$commit_payload" "$api/repos/$repo/git/commits")"
  new_commit_sha="$(jq -er '.sha' <<<"$new_commit_json")"

  update_payload="$(jq -cn --arg sha "$new_commit_sha" '{sha: $sha, force: false}')"
  if api_call -X PATCH -d "$update_payload" "$api/repos/$repo/git/refs/heads/main" >/dev/null; then
    echo "Committed deletion of $count files: $new_commit_sha"
    exit 0
  fi

  echo "main moved before the ref update; refreshing the tree and retrying." >&2
done

echo "Could not update main after three attempts." >&2
exit 1
