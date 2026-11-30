#!/usr/bin/env bash
#
# scripts/validate-skills.sh — assert the skill-format rules for every skills/*/,
# and that every plugins/*/ is registered (symlink, plugin.json, marketplace, README).
# Run by CI (.github/workflows/validate.yml) and by scripts/selftest.sh.

set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
shopt -s nullglob

# Antigravity enforces a per-rule size limit; keep every rule file well under it.
ANTIGRAVITY_MAX_BYTES=8192

dirs=(skills/*/)
[[ ${#dirs[@]} -gt 0 ]] || { echo "FAIL: no skills/*/ folders found"; exit 1; }

fail=0
for dir in "${dirs[@]}"; do
  name="$(basename "$dir")"
  skill="$dir/SKILL.md"

  # (a) SKILL.md exists with non-empty name and description frontmatter
  if [[ ! -f "$skill" ]]; then
    echo "FAIL $name: missing SKILL.md"; fail=1; continue
  fi
  fm="$(awk 'NR==1 { if ($0 != "---") exit } NR>1 { if ($0 == "---") exit; print }' "$skill")"
  fname="$(sed -n 's/^name:[[:space:]]*//p' <<<"$fm" | head -1)"
  fdesc="$(sed -n 's/^description:[[:space:]]*//p' <<<"$fm" | head -1)"
  [[ -n "${fname// /}" ]] || { echo "FAIL $name: empty or missing 'name' frontmatter"; fail=1; }
  [[ -n "${fdesc// /}" ]] || { echo "FAIL $name: empty or missing 'description' frontmatter"; fail=1; }
  [[ -z "${fname// /}" || "$fname" == "$name" ]] || { echo "FAIL $name: frontmatter name '$fname' does not match the folder name"; fail=1; }
  [[ -d "plugins/$name" ]] || { echo "FAIL $name: not shipped as a plugin (plugins/$name missing, see CONTRIBUTING.md)"; fail=1; }

  # (b) every relative .md reference in SKILL.md resolves to a file inside the skill.
  # Catches markdown links `](references/foo.md)` and backtick spans `` `references/foo.md` ``.
  refs="$(
    { grep -oE '\]\([^) ]+\)' "$skill" | sed 's/^](//; s/)$//'
      grep -oE '`[^`]+`'      "$skill" | sed 's/^`//;   s/`$//'
    } | sort -u
  )"
  while IFS= read -r ref; do
    p="${ref%%#*}" # drop anchor
    case "$p" in
      ""|/*|http:*|https:*|mailto:*) continue ;;
      *.md) ;;
      *) continue ;;
    esac
    case "$p" in
      *..*) echo "FAIL $name: reference escapes the skill dir: $p"; fail=1; continue ;;
    esac
    [[ -f "$dir/$p" ]] || { echo "FAIL $name: broken reference $p"; fail=1; }
  done <<<"$refs"

  # (c) each antigravity/*.md is below the size cap
  for rule in "$dir"/antigravity/*.md; do
    size="$(wc -c <"$rule")"
    if (( size > ANTIGRAVITY_MAX_BYTES )); then
      echo "FAIL $name: antigravity/$(basename "$rule") is $size bytes (cap ${ANTIGRAVITY_MAX_BYTES})"
      fail=1
    fi
  done
done

# (d) every plugin is registered in all the places a user or installer finds it
for pdir in plugins/*/; do
  name="$(basename "$pdir")"
  sdir="plugins/$name/skills/$name"
  [[ -f "$sdir/SKILL.md" ]] || { echo "FAIL $name: plugin has no $sdir/SKILL.md"; fail=1; }
  [[ "$(readlink "skills/$name")" == "../$sdir" ]] || { echo "FAIL $name: skills/$name must be a symlink to ../$sdir"; fail=1; }
  grep -qs "\"name\":[[:space:]]*\"$name\"" "${pdir}.claude-plugin/plugin.json" \
    || { echo "FAIL $name: ${pdir}.claude-plugin/plugin.json missing or its name is not \"$name\""; fail=1; }
  grep -q "\"source\":[[:space:]]*\"\./plugins/$name\"" .claude-plugin/marketplace.json \
    || { echo "FAIL $name: no entry in .claude-plugin/marketplace.json"; fail=1; }
  grep -qF "[\`$name\`](plugins/$name/skills/$name/)" README.md \
    || { echo "FAIL $name: no row in the README skills table"; fail=1; }
  # rule files are copied flat into one .agents/rules/ folder, so the prefix keeps them unique
  for rule in "$sdir"/antigravity/*.md; do
    [[ "$(basename "$rule")" == "$name-"* ]] || { echo "FAIL $name: antigravity/$(basename "$rule") must start with '$name-'"; fail=1; }
  done
done

# (e) every marketplace entry points at a real plugin
while IFS= read -r src; do
  [[ -d "$src" ]] || { echo "FAIL marketplace.json: source $src does not exist"; fail=1; }
done < <(sed -n 's/.*"source":[[:space:]]*"\(\.\/plugins\/[^"]*\)".*/\1/p' .claude-plugin/marketplace.json)

if (( fail == 0 )); then echo "validate-skills: all OK"; fi
exit "$fail"
