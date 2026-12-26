#!/usr/bin/env bash
# Remove every tracked Python and JSON-family file from the repository.
# This script is intended to run from the GitHub Actions runner on main.
set -euo pipefail

if [[ "${GITHUB_REF_NAME:-main}" != "main" ]]; then
  echo "Refusing to run outside main." >&2
  exit 2
fi

mapfile -d '' -t targets < <(
  git ls-files -z |
    grep -zEi '\.(py|pyi|pyc|pyo|ipynb|json|jsonl|json5|jsonc)$' || true
)

printf 'Matched %d tracked Python/JSON-family files.\n' "${#targets[@]}"

if (("${#targets[@]}" == 0)); then
  echo "Nothing to remove."
  exit 0
fi

git rm -f -- "${targets[@]}"
echo "Removal staged."
