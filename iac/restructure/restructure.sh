#!/usr/bin/env bash
# Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#         http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Moves and removes directories of a repository by a map file and rewrites the
# references to the moved paths.
#
#   restructure.sh [--check] <repo-dir> <map-file> <step>
#
# Map file, one entry per line, '#' starts a comment:
#   <step> mv <src> <dst>     git mv, then rewrite every reference to <src>
#   <step> rm <path>          git rm; references are only reported
#   exclude <pathspec>        never rewritten, never reported (all steps)
#
# --check changes nothing. It lists the references to the paths of <step>
# that are still in the repository. Without --check the step is applied and
# the same list follows. The list is a report: fix what breaks a build or a
# deployment, and leave a mention in prose for the one-time clean-up.
#
# A reference is a path, not a word: 'base-services/x' is rewritten,
# 'base services' is not. A top-level <src> without a slash matches only with
# a trailing slash and only at the start of a path (after a space, a quote,
# '(', '=', ':', ',', './', '../' or a GitHub '/tree/main/' link), so that
# a segment of a registry URL and a '[namespace/name]' of Workload Identity
# stay unchanged.
set -euo pipefail

check_only=0
if [ "${1:-}" = "--check" ]; then check_only=1; shift; fi
if [ $# -ne 3 ]; then
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
fi
repo=$1 map=$2 step=$3
[ -f "$map" ] || { echo "map file not found: $map" >&2; exit 2; }
map=$(cd "$(dirname "$map")" && pwd)/$(basename "$map")
cd "$repo"
git rev-parse --is-inside-work-tree >/dev/null

excludes=()
entries=()
while read -r a b c d; do
  case "$a" in ''|'#'*) continue ;; esac
  if [ "$a" = exclude ]; then excludes+=(":(exclude)$b"); continue; fi
  [ "$a" = "$step" ] || continue
  case "$b" in
    mv) [ -n "$c" ] && [ -n "$d" ] || { echo "bad entry: $a $b $c $d" >&2; exit 2; } ;;
    rm) [ -n "$c" ] || { echo "bad entry: $a $b $c" >&2; exit 2; } ;;
    *) echo "unknown operation: $b" >&2; exit 2 ;;
  esac
  entries+=("$b|$c|${d:-}")
done < "$map"
[ ${#entries[@]} -gt 0 ] || { echo "no entries for step '$step' in $map" >&2; exit 2; }

# ERE for git grep: the path, not part of a longer name. The report uses a
# wider pattern for a top-level <src>: it also lists a path after any '/',
# such as /workspace/<src>/ or a registry URL, which the rewrite leaves alone.
report_pattern() {
  case "$1" in
    */*) pattern "$1" ;;
    *)   printf '(^|[^A-Za-z0-9_.-])%s/' "$(printf '%s' "$1" | sed 's/[.[\*^$]/\\&/g')" ;;
  esac
}

pattern() {
  local esc
  esc=$(printf '%s' "$1" | sed 's/[.[\*^$]/\\&/g')
  case "$1" in
    */*) printf '(^|[^A-Za-z0-9_.-])%s([^A-Za-z0-9_-]|$)' "$esc" ;;
    *)   printf '(^|[[:space:]"'"'"'`(=:,]|\\./|\\.\\./|/(tree|blob)/main/)%s/' "$esc" ;;
  esac
}

rewrite() {
  local src=$1 dst=$2 files
  files=$(git grep -I -l -E "$(pattern "$src")" -- . "${excludes[@]}" || true)
  [ -n "$files" ] || return 0
  printf '%s\n' "$files" | while read -r f; do
    SRC=$src DST=$dst perl -pi -e '
      BEGIN { $s = $ENV{SRC}; $d = $ENV{DST}; }
      if ($s =~ m{/}) { s{(^|[^A-Za-z0-9_.-])\Q$s\E(?=[^A-Za-z0-9_-]|$)}{$1$d}g; }
      else            { s{(^|[\s"'"'"'`(=:,]|\.\./|\./|/(?:tree|blob)/main/)\Q$s\E/}{$1$d/}g; }
    ' "$f"
  done
  echo "  rewrote $(printf '%s\n' "$files" | wc -l | tr -d ' ') file(s): $src -> $dst"
}

if [ $check_only -eq 0 ]; then
  [ -z "$(git status --porcelain)" ] || { echo "working tree is not clean" >&2; exit 2; }
  branch=$(git branch --show-current)
  case "$branch" in main|master|'') echo "refusing to work on '$branch'" >&2; exit 2 ;; esac
  for e in "${entries[@]}"; do
    IFS='|' read -r op src dst <<<"$e"
    case "$op" in
      rm) git rm -r -q -- "$src"; echo "removed $src" ;;
      mv) mkdir -p "$(dirname "$dst")"
          git mv -- "$src" "$dst"; echo "moved $src -> $dst"
          rewrite "$src" "$dst" ;;
    esac
  done
fi

for e in "${entries[@]}"; do
  IFS='|' read -r op src dst <<<"$e"
  hits=$(git grep -I -n -E "$(report_pattern "$src")" -- . "${excludes[@]}" || true)
  if [ -n "$hits" ]; then
    echo "== references to $src ($op)"
    printf '%s\n' "$hits" | cut -c1-200
  fi
done
echo "check done for step '$step'"
