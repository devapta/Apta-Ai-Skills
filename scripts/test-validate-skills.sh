#!/usr/bin/env bash
#
# scripts/test-validate-skills.sh — tests scripts/new-skill.sh and the
# registration checks in scripts/validate-skills.sh. Every case runs on its own
# throwaway copy of the repo; the repo tree itself stays untouched. Needs jq.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "TEST FAIL: $*" >&2; exit 1; }

# A bare copy of the repo (enough for both scripts); prints its path.
copy() {
  local c
  c="$(mktemp -d "$tmp/repo.XXXX")"
  cp -a "$REPO/.claude-plugin" "$REPO/plugins" "$REPO/skills" "$REPO/scripts" "$REPO/README.md" "$c/"
  echo "$c"
}

# A copy with demo-skill scaffolded through new-skill.sh; prints its path.
fresh() {
  local c
  c="$(copy)"
  "$c/scripts/new-skill.sh" demo-skill "Demo skill for tests." --antigravity >/dev/null \
    || fail "new-skill.sh failed on a clean copy"
  echo "$c"
}

# expect_fail <copy> <message>: the validator must fail and print <message>.
expect_fail() {
  local out
  if out="$("$1/scripts/validate-skills.sh" 2>&1)"; then fail "validator passed, expected: $2"; fi
  grep -qF -- "$2" <<<"$out" || fail "expected '$2' in validator output: $out"
}

S=plugins/demo-skill/skills/demo-skill

echo "== the repo itself validates =="
"$REPO/scripts/validate-skills.sh" >/dev/null || fail "validate-skills.sh fails on the repo"

echo "== new-skill.sh scaffolds and registers a skill =="
c="$(fresh)"
for f in plugins/demo-skill/.claude-plugin/plugin.json "$S/SKILL.md" "$S/antigravity/demo-skill-rules.md"; do
  [[ -f "$c/$f" ]] || fail "missing $f"
done
[[ "$(readlink "$c/skills/demo-skill")" == "../$S" ]] || fail "wrong skills/demo-skill symlink"
jq empty "$c/.claude-plugin/marketplace.json" "$c/plugins/demo-skill/.claude-plugin/plugin.json" \
  || fail "invalid JSON after scaffolding"
[[ "$(jq -r '.plugins[-1].source' "$c/.claude-plugin/marketplace.json")" == "./plugins/demo-skill" ]] \
  || fail "marketplace entry not appended"
grep -B1 -F '[`demo-skill`]' "$c/README.md" | head -1 | grep -q '^|' || fail "README row not inside the skills table"
"$c/scripts/validate-skills.sh" >/dev/null || fail "validator fails right after scaffolding"

echo "== new-skill.sh refuses bad input =="
"$c/scripts/new-skill.sh" demo-skill "Again." >/dev/null 2>&1 && fail "accepted an existing name"
"$c/scripts/new-skill.sh" Bad_Name "Desc." >/dev/null 2>&1 && fail "accepted a non-kebab-case name"
"$c/scripts/new-skill.sh" quote-skill 'Has a " quote.' >/dev/null 2>&1 && fail "accepted a double quote"
"$c/scripts/new-skill.sh" pipe-skill 'Has a | pipe.' >/dev/null 2>&1 && fail "accepted a pipe"
"$c/scripts/new-skill.sh" no-desc >/dev/null 2>&1 && fail "accepted a missing description"

echo "== new-skill.sh writes nothing when marketplace.json has an unexpected layout =="
c="$(copy)"
sed -i 's/^  \]$/]/' "$c/.claude-plugin/marketplace.json"
before="$(md5sum "$c/.claude-plugin/marketplace.json" "$c/README.md")"
"$c/scripts/new-skill.sh" other-skill "Desc." >/dev/null 2>&1 && fail "accepted an unexpected layout"
[[ ! -e "$c/plugins/other-skill" && ! -L "$c/skills/other-skill" ]] || fail "left files behind after refusing"
[[ "$(md5sum "$c/.claude-plugin/marketplace.json" "$c/README.md")" == "$before" ]] || fail "edited files after refusing"

echo "== validator catches each missing or wrong registration =="
c="$(fresh)"; rm "$c/skills/demo-skill"
expect_fail "$c" "skills/demo-skill must be a symlink"

c="$(fresh)"; sed -i '/\[`demo-skill`\]/d' "$c/README.md"
expect_fail "$c" "demo-skill: no row in the README skills table"

c="$(fresh)"; sed -i 's|"\./plugins/demo-skill"|"./plugins/gone"|' "$c/.claude-plugin/marketplace.json"
expect_fail "$c" "demo-skill: no entry in .claude-plugin/marketplace.json"
expect_fail "$c" "source ./plugins/gone does not exist"

c="$(fresh)"; sed -i 's/"name": "demo-skill"/"name": "other"/' "$c/plugins/demo-skill/.claude-plugin/plugin.json"
expect_fail "$c" "its name is not \"demo-skill\""

c="$(fresh)"; sed -i 's/^name: demo-skill$/name: other/' "$c/$S/SKILL.md"
expect_fail "$c" "frontmatter name 'other' does not match the folder name"

c="$(fresh)"; mv "$c/$S/antigravity/demo-skill-rules.md" "$c/$S/antigravity/rules.md"
expect_fail "$c" "antigravity/rules.md must start with 'demo-skill-'"

c="$(copy)"; mkdir "$c/skills/loose"; printf -- '---\nname: loose\ndescription: d\n---\n' >"$c/skills/loose/SKILL.md"
expect_fail "$c" "loose: not shipped as a plugin"

echo "TEST-VALIDATE-SKILLS PASSED"
