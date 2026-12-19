# AgDR-0052 — `/wp-plugin-check` skill + advisory WordPress-plugin reminder hook

> In the context of every WordPress plugin in this portfolio having to follow `.claude/rules/wordpress-plugin-standards.md` (version bump in two places, CHANGELOG, readme.txt, ZIP structure, security baseline) with nothing but memory to enforce it, facing the risk that a plugin ships with a stale version, a missing changelog entry, a malformed ZIP or an unguarded file, I decided to add a manual `/wp-plugin-check` skill backed by a deterministic shell script, plus a non-blocking PreToolUse hook that reminds the agent when it edits plugin PHP, to achieve a repeatable pre-PR gate with low noise, accepting that PHPCS and the security sweep are best-effort until a stricter CI gate is added later.

**Metadata** — Status: ACCEPTED · Category: process · Supersedes: none · Related: `.claude/rules/wordpress-plugin-standards.md`, `handbooks/language/php/wordpress-plugin-security.md`, `.claude/hooks/detect-role-trigger.sh` (hook shape reused) · Tracked by [yehiagamalx/apexyard#7](https://github.com/yehiagamalx/apexyard/issues/7)

## Context

The plugin rules are mandatory but only enforced by the agent remembering them. Plugin repos are private, small and numerous, so a heavyweight per-repo toolchain is not justified yet. The framework already has two relevant patterns: skills for manual gates (`/seo-audit`) and advisory hooks (`detect-role-trigger.sh`, always `exit 0`).

## Options Considered

| Option | Pros | Cons |
|--------|------|------|
| Skill + shell script (manual) and advisory hook (automatic) | Deterministic checks, testable, no new dependencies, no false blocks | The skill must be invoked; the hook only reminds |
| Blocking hook (version/changelog/readme must match before `gh pr create` or push) | Fully mechanical | Blocks legitimate WIP pushes, needs per-repo exceptions; premature before the checks are proven |
| Sub-agent only | Isolated context, read-only tools | Slower, non-deterministic for mechanical checks, overkill for the first version |
| Per-plugin CI only (PHPCS + Plugin Check in `ci.yml`) | Runs for everyone, even without Claude | Does not help while editing; to be added per plugin as a follow-up |

## Decision

Chosen: **skill with a shell script plus an advisory hook**, because mechanical checks belong in a script (same result every run, unit-testable) and the model is only needed for the judgement part of the security sweep. The hook never blocks (`exit 0`), is silent outside WordPress plugins (detected by a `Plugin Name:` header in a top-level PHP file under `workspace/<plugin>/`), and is throttled to once per plugin per 30 minutes to avoid noise.

- PHPCS with the WordPress standard runs only if installed; otherwise the row is WARN, not FAIL. No new dependency is added by this change.
- A blocking gate and a reviewer sub-agent are deferred until the skill has been run on real PRs.

## Consequences

- Plugin PRs get a single table (PASS/WARN/FAIL) before review; Rex and `/security-review` remain the authoritative reviewers.
- Adds one skill, one script, one hook, one test; `settings.json` gains one hook entry.
- Follow-ups (not in this change): PHPCS + Plugin Check in each plugin's `ci.yml`, PHP version matrix, optional blocking version-sync hook.

## Artifacts

- Ticket: https://github.com/yehiagamalx/apexyard/issues/7
