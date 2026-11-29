---
name: apta-skill-authoring
description: Add, edit or rename a skill in the Apta-Ai-Skills repo, keeping its registration and its Antigravity rules in tandem with SKILL.md. Use when creating a new skill or plugin here, changing an existing skill's SKILL.md, references, antigravity rules or description, or checking skill changes before a commit.
metadata:
  internal: true # hides it from `npx skills add`: it only makes sense inside this repo
---

# Apta skill authoring

[CONTRIBUTING.md](../../../CONTRIBUTING.md) is the source of truth for the skill format; read it before the first edit.

A skill's **registration** is the five places that must name it: `plugins/<name>/.claude-plugin/plugin.json`, the `SKILL.md` frontmatter, the `skills/<name>` symlink, `.claude-plugin/marketplace.json` and the README skills table. `scripts/validate-skills.sh` fails when any of them is missing or disagrees.

## New skill

1. Agree the name (lowercase kebab-case, `apta-` prefix for Apta standards) and a one-line description with the user. The description is the trigger: say what the skill does, then the cases that should fire it, in the words the team actually types.
2. Ask whether the skill should reach Antigravity users, then run:

   ```bash
   scripts/new-skill.sh <name> "<description>" [--antigravity]
   ```

   It writes the stubs, registers the skill and runs the validator. Done when it prints `validate-skills: all OK`.
3. Write the `SKILL.md` body: the ordered steps first, then the rules they need. Move detail only some cases reach into `references/<topic>.md`, linked by relative path. A skill reaches its own `scripts/` and `assets/` by relative path only, since installs copy the folder on its own.
4. With `--antigravity`, distill the same standard into `antigravity/<name>-*.md` rule files, each under 8192 bytes.
5. Replace the README row's one-liner with the fuller summary the other rows give. When the skill calls another skill, ship that skill here too or name it in the README row.

## Editing a skill

- **Tandem**: a change to `SKILL.md` or `references/` lands in the matching `antigravity/` rule in the same commit, and the reverse. Done when every changed rule reads the same in both renditions.
- **Description**: change it in `SKILL.md`, `plugin.json`, `marketplace.json` and the README row together. Lengths may differ; the meaning matches.
- **Rename**: move `plugins/<old>` to `plugins/<new>`, recreate the symlink, rename `<old>-*.md` rule files, and update the other three places. Tell the user first: projects that installed `<old>` keep the old copy.

## Before committing

Done when all three pass:

```bash
scripts/validate-skills.sh
scripts/test-validate-skills.sh
scripts/selftest.sh
```

After changing `plugin.json` or `marketplace.json`, also run the local plugin install from CONTRIBUTING.md.
