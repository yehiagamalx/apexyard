---
name: wp-plugin-check
description: Pre-PR gate for a WordPress plugin — version/CHANGELOG/readme sync, php -l, PHPCS (if installed), security heuristics, ZIP layout. Reports PASS/WARN/FAIL.
disable-model-invocation: false
argument-hint: "[plugin-name | path]"
allowed-tools: Bash, Read, Grep, Glob
effort: medium
---

# /wp-plugin-check — WordPress plugin pre-PR gate

Run before opening a PR on any plugin under `workspace/<plugin>/`. It mechanises the checklist in `.claude/rules/wordpress-plugin-standards.md` and adds a short, judgement-based security sweep. It never edits the plugin; it only reports.

It does not replace Rex or `/security-review` (Hakim). Those stay mandatory on every plugin PR.

## Usage

```
/wp-plugin-check ari-share-utm
/wp-plugin-check /path/to/plugin
```

If no argument is given, use the plugin whose files were edited in this session, or ask which one.

## Process

### 1. Run the deterministic checks

```bash
bash "$(git rev-parse --show-toplevel)/.claude/skills/wp-plugin-check/check.sh" "<plugin-name-or-path>"
```

The script prints a table and exits 1 on any FAIL. It checks:

| Check | FAIL when | WARN when |
|-------|-----------|-----------|
| Version header / constant | constant differs from header | no constant found |
| readme `Stable tag` + readme changelog | differs from header, or file missing | — |
| `CHANGELOG.md` top entry | differs from header, or file missing | — |
| `uninstall.php`, About tab, updater wiring, CI + release workflows | — | missing |
| `php -l` | any syntax error | php not installed |
| PHPCS (WordPress standard) | — | violations, or phpcs not installed |
| `ABSPATH` guard | — | file lacks it |
| `eval` / `create_function` | present | — |
| Nonce on `$_POST/$_GET` | superglobals used with no nonce check anywhere | — |
| Capability check | admin pages/actions registered with no `current_user_can` | — |
| `$wpdb` dynamic SQL without `prepare` | — | suspected |
| ZIP layout and version | wrong top-level folder, `.git`/`.claude` inside, version differs | missing or stale |

### 2. Security sweep (judgement part)

The script is heuristic. Then read the changed PHP (`git diff` of the plugin repo, or the whole plugin if it is new) against the blocking handbook `handbooks/language/php/wordpress-plugin-security.md` (if that file is absent, use the baseline list in `.claude/rules/wordpress-plugin-standards.md`). Look specifically for:

- Input not sanitised, output not escaped (`esc_html`, `esc_attr`, `esc_url`, `wp_kses_post`)
- A nonce checked but no capability check, or the reverse, on each admin action, form, AJAX and REST handler
- Secrets echoed into HTML, logs or JS; token fields not `type="password"`
- File or URL handling taken from user input; remote code loading

Add any finding as an extra row (`FAIL` for Critical/High, `WARN` for Medium).

### 3. Report

Print the script's table plus any extra rows, then one line:

```
Verdict: READY for PR | NOT READY (n FAIL) — fix the FAIL rows first
```

WARN rows do not block, but each needs a ticket or a one-line reason in the PR description (Medium findings rule in the plugin standards).

### 4. Next steps

- Fix FAIL rows, rebuild the ZIP if flagged, re-run.
- Open the PR, then Rex and `/security-review`.
- Testing on the live site comes after local testing; keep auto-updates off.

## Notes

- Needs only `bash`, `grep`, `sed`, `awk`. `php`, `unzip` and `phpcs` are used when present.
- The advisory hook `.claude/hooks/wp-plugin-reminder.sh` reminds you to run this skill while you edit plugin PHP.
- Decision record: `docs/agdr/AgDR-0052-wp-plugin-check-skill-and-advisory-hook.md`.

---

*Part of [ApexYard](https://github.com/me2resh/apexyard) — multi-project SDLC framework for Claude Code · MIT.*
