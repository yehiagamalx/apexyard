#!/bin/bash
# Non-blocking advisory hook: when a PHP file inside a WordPress plugin under
# workspace/<plugin>/ is edited, remind the agent of the mandatory plugin
# steps and point at /wp-plugin-check (see AgDR-0052).
#
# A WordPress plugin = workspace/<dir>/ that has a top-level *.php file with a
# "Plugin Name:" header. Anything else is silently ignored.
#
# Throttled: at most one reminder per plugin per 30 minutes (marker file under
# .claude/session/, which is gitignored), so a burst of edits is not noisy.
#
# Wired on PreToolUse for Edit|Write|MultiEdit. Exit 0 in every path.

set -u

INPUT=$(cat)

TOOL_NAME=$(printf '%s' "$INPUT" | jq -r '.tool_name // empty' 2>/dev/null)
case "$TOOL_NAME" in
  Edit|Write|MultiEdit) ;;
  *) exit 0 ;;
esac

FILE=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
[ -z "$FILE" ] && exit 0

case "$FILE" in
  *.php) ;;
  *) exit 0 ;;
esac

case "$FILE" in
  /*) ABS="$FILE" ;;
  *)  ABS="$PWD/$FILE" ;;
esac

# Must live under <ops-root>/workspace/<plugin>/...
case "$ABS" in
  */workspace/*/*) ;;
  *) exit 0 ;;
esac

OPS_ROOT="${ABS%%/workspace/*}"
REST="${ABS#*/workspace/}"
PLUGIN="${REST%%/*}"
PLUGIN_DIR="$OPS_ROOT/workspace/$PLUGIN"
[ -n "$PLUGIN" ] && [ -d "$PLUGIN_DIR" ] || exit 0

# Find the main plugin file (top-level PHP with a Plugin Name header).
MAIN=""
for f in "$PLUGIN_DIR"/*.php; do
  [ -f "$f" ] || continue
  if head -40 "$f" | grep -qE '^[[:space:]]*\*?[[:space:]]*Plugin Name:'; then MAIN="$f"; break; fi
done
[ -z "$MAIN" ] && exit 0

# Throttle: one reminder per plugin per 30 minutes.
MARKER_DIR="$OPS_ROOT/.claude/session"
MARKER="$MARKER_DIR/wp-reminder-$PLUGIN"
if [ -f "$MARKER" ] && [ -n "$(find "$MARKER" -mmin -30 2>/dev/null)" ]; then
  exit 0
fi
mkdir -p "$MARKER_DIR" 2>/dev/null && : > "$MARKER" 2>/dev/null

VER=$(head -40 "$MAIN" | sed -nE 's/^[[:space:]]*\*?[[:space:]]*Version:[[:space:]]*([0-9][^[:space:]]*).*/\1/p' | head -1)

printf 'WORDPRESS PLUGIN: editing %s (v%s). Before the PR: bump Version in the header AND the constant, add a CHANGELOG.md entry, sync readme.txt (Stable tag + changelog), rebuild the ZIP, then run /wp-plugin-check %s. Every plugin PR also needs /security-review. Rules: .claude/rules/wordpress-plugin-standards.md (AgDR-0052).\n' \
  "$PLUGIN" "${VER:-?}" "$PLUGIN" >&2

exit 0
