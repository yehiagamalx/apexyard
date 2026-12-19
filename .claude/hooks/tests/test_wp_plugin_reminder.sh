#!/bin/bash
# Tests for .claude/hooks/wp-plugin-reminder.sh (AgDR-0052).
# Builds a throwaway ops root with a fake WordPress plugin and a non-plugin
# folder, feeds the hook PreToolUse JSON, and asserts banner / silence / exit 0.

set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/wp-plugin-reminder.sh"
PASS=0
FAIL=0
FAILED=""

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/workspace/my-plugin/includes" "$TMP/workspace/not-a-plugin" "$TMP/.claude/session"
cat > "$TMP/workspace/my-plugin/my-plugin.php" <<'EOF'
<?php
/**
 * Plugin Name: My Plugin
 * Version:     1.2.3
 */
EOF
echo '<?php // helper' > "$TMP/workspace/my-plugin/includes/helper.php"
echo '<?php // not a plugin' > "$TMP/workspace/not-a-plugin/foo.php"

run() { # tool, file ; echoes "<exit>|<stderr>"
  local out rc
  out=$(printf '{"hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{"file_path":"%s"}}' "$1" "$2" | bash "$HOOK" 2>&1 >/dev/null)
  rc=$?
  printf '%s|%s' "$rc" "$out"
}

reset_throttle() { rm -f "$TMP"/.claude/session/wp-reminder-*; }

check() { # name, expected (banner|silent), result
  local name="$1" want="$2" res="$3" rc out
  rc="${res%%|*}"; out="${res#*|}"
  local ok=1
  [ "$rc" = "0" ] || ok=0
  if [ "$want" = "banner" ]; then
    case "$out" in *"WORDPRESS PLUGIN: editing my-plugin (v1.2.3)"*"/wp-plugin-check my-plugin"*) ;; *) ok=0 ;; esac
  else
    [ -z "$out" ] || ok=0
  fi
  if [ "$ok" = "1" ]; then PASS=$((PASS+1)); echo "ok   - $name"; else FAIL=$((FAIL+1)); FAILED="$FAILED\n  $name (rc=$rc out=$out)"; echo "FAIL - $name"; fi
}

reset_throttle
check "edit of plugin main file fires banner (exit 0)"    banner "$(run Edit  "$TMP/workspace/my-plugin/my-plugin.php")"
reset_throttle
check "write of nested plugin PHP fires banner"           banner "$(run Write "$TMP/workspace/my-plugin/includes/helper.php")"
reset_throttle
check "MultiEdit fires banner"                            banner "$(run MultiEdit "$TMP/workspace/my-plugin/my-plugin.php")"

# Throttle: second edit right after the first stays silent.
reset_throttle
run Edit "$TMP/workspace/my-plugin/my-plugin.php" >/dev/null
check "second edit within 30 min is throttled"            silent "$(run Edit "$TMP/workspace/my-plugin/my-plugin.php")"

reset_throttle
check "non-PHP file in plugin is silent"                  silent "$(run Edit "$TMP/workspace/my-plugin/readme.txt")"
check "PHP in workspace dir without Plugin Name silent"   silent "$(run Edit "$TMP/workspace/not-a-plugin/foo.php")"
check "PHP outside workspace/ is silent"                  silent "$(run Edit "$TMP/some/other/file.php")"
check "non-edit tool (Bash) is silent"                    silent "$(run Bash "$TMP/workspace/my-plugin/my-plugin.php")"

# Malformed / empty input must still exit 0 and stay silent.
out=$(printf '' | bash "$HOOK" 2>&1); rc=$?
if [ "$rc" = "0" ] && [ -z "$out" ]; then PASS=$((PASS+1)); echo "ok   - empty input exits 0 silently"; else FAIL=$((FAIL+1)); FAILED="$FAILED\n  empty input"; echo "FAIL - empty input"; fi

echo
echo "passed: $PASS  failed: $FAIL"
if [ "$FAIL" -ne 0 ]; then printf 'failures:%b\n' "$FAILED"; exit 1; fi
exit 0
