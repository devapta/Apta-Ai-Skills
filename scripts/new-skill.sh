#!/usr/bin/env bash
#
# scripts/new-skill.sh — scaffold a new skill and register it everywhere:
# plugins/<name>/ (plugin.json + SKILL.md stub), the skills/<name> symlink,
# .claude-plugin/marketplace.json and the README skills table.
#
#   scripts/new-skill.sh <name> "<one-line description>" [--antigravity]
#
# --antigravity also creates antigravity/<name>-rules.md. Nothing is written
# unless every edit can be made; finishes by running validate-skills.sh.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

die() { echo "new-skill: $*" >&2; exit 1; }

usage='usage: scripts/new-skill.sh <name> "<one-line description>" [--antigravity]'
[[ $# -ge 2 && $# -le 3 ]] || die "$usage"
name="$1" desc="$2" antigravity=0
if [[ $# -eq 3 ]]; then
  [[ "$3" == "--antigravity" ]] || die "$usage"
  antigravity=1
fi

[[ "$name" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "name must be lowercase kebab-case: $name"
[[ -n "${desc// /}" ]] || die "description is empty"
# the description goes into JSON strings, YAML frontmatter and a markdown table row
[[ "$desc" != *[\"\\\|]* && "$desc" != *$'\n'* ]] || die 'description must be one line without " \ or |'
[[ ! -e "plugins/$name" && ! -e "skills/$name" && ! -L "skills/$name" ]] || die "$name already exists"

market=.claude-plugin/marketplace.json
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Prepare both file edits first, so a layout surprise leaves the repo untouched.
awk -v name="$name" -v desc="$desc" '
  { line[NR] = $0 }
  /^  \]$/ { close_at = NR }
  END {
    if (!close_at || line[close_at - 1] !~ /^    }$/) exit 1
    for (i = 1; i < close_at - 1; i++) print line[i]
    print "    },"
    print "    {"
    print "      \"name\": \"" name "\","
    print "      \"source\": \"./plugins/" name "\","
    print "      \"description\": \"" desc "\","
    print "      \"category\": \"development\""
    print "    }"
    for (i = close_at; i <= NR; i++) print line[i]
  }' "$market" >"$tmp/marketplace.json" \
  || die "unexpected $market layout (plugins array must end with '    }' then '  ]'); add the entry by hand"

awk -v row="| [\`$name\`](plugins/$name/skills/$name/) | $desc |" '
  /^## Skills$/ { in_skills = 1 }
  in_skills && /^\|/ { in_table = 1 }
  in_table && !/^\|/ { print row; in_table = in_skills = 0; done = 1 }
  { print }
  END { if (!done) exit 1 }' README.md >"$tmp/README.md" \
  || die "could not find the table under '## Skills' in README.md; add the row by hand"

sdir="plugins/$name/skills/$name"
mkdir -p "plugins/$name/.claude-plugin" "$sdir"

cat >"plugins/$name/.claude-plugin/plugin.json" <<EOF
{
  "name": "$name",
  "description": "$desc",
  "author": { "name": "Apta" },
  "repository": "https://github.com/devapta/Apta-Ai-Skills",
  "license": "MIT"
}
EOF

cat >"$sdir/SKILL.md" <<EOF
---
name: $name
description: $desc
---

# $name

TODO: the instructions. Keep this file lean: put detail in references/<topic>.md
and link it by relative path so agents load it only when needed.
EOF

if (( antigravity )); then
  mkdir -p "$sdir/antigravity"
  cat >"$sdir/antigravity/$name-rules.md" <<EOF
# $name

TODO: the same standard as SKILL.md, distilled into terse rules (8192-byte cap).
EOF
fi

ln -s "../$sdir" "skills/$name"
cp "$tmp/marketplace.json" "$market"
cp "$tmp/README.md" README.md

echo "new-skill: created $sdir and registered it in skills/, $market and README.md"
scripts/validate-skills.sh
