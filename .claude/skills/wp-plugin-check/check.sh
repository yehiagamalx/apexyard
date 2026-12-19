#!/bin/bash
# Deterministic pre-PR checks for a WordPress plugin (used by /wp-plugin-check).
#
# Usage: check.sh <plugin-name | path-to-plugin-dir>
#   A bare name resolves to <ops-root>/workspace/<name>.
# Output: a PASS/WARN/FAIL table. Exit 1 if any FAIL, else 0.
# Never modifies the plugin. macOS bash 3.2 compatible.

set -u

ARG="${1:-}"
if [ -z "$ARG" ]; then
  echo "usage: check.sh <plugin-name | path-to-plugin-dir>" >&2
  exit 2
fi

if [ -d "$ARG" ]; then
  DIR=$(cd "$ARG" && pwd)
else
  ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
  DIR="$ROOT/workspace/$ARG"
fi
[ -d "$DIR" ] || { echo "plugin directory not found: $DIR" >&2; exit 2; }

SLUG=$(basename "$DIR")
PARENT=$(dirname "$DIR")
FAILS=0
WARNS=0
ROWS=""

row() { # status, check, detail
  ROWS="${ROWS}$1|$2|$3
"
  case "$1" in FAIL) FAILS=$((FAILS+1));; WARN) WARNS=$((WARNS+1));; esac
}

# --- main plugin file (top-level php with a "Plugin Name:" header) ----------
MAIN=""
for f in "$DIR"/*.php; do
  [ -f "$f" ] || continue
  if head -40 "$f" | grep -qE '^[[:space:]]*\*?[[:space:]]*Plugin Name:'; then MAIN="$f"; break; fi
done
if [ -z "$MAIN" ]; then
  row FAIL "Plugin header" "no top-level PHP file with a 'Plugin Name:' header in $DIR"
  printf '%s' "$ROWS" | awk -F'|' '{printf "%-5s %-28s %s\n",$1,$2,$3}'
  exit 1
fi
row PASS "Plugin header" "$(basename "$MAIN")"

HDR_VER=$(head -40 "$MAIN" | sed -nE 's/^[[:space:]]*\*?[[:space:]]*Version:[[:space:]]*([0-9][^[:space:]]*).*/\1/p' | head -1)
if [ -z "$HDR_VER" ]; then
  row FAIL "Version header" "no 'Version:' line in plugin header"
else
  row PASS "Version header" "$HDR_VER"
fi

# --- version consistency ------------------------------------------------------
CONST_VER=$(grep -hoE "define\([[:space:]]*['\"][A-Z0-9_]*VERSION['\"][[:space:]]*,[[:space:]]*['\"][0-9][^'\"]*['\"]" "$MAIN" | head -1 | sed -E "s/.*,[[:space:]]*['\"]([^'\"]*)['\"]/\1/")
if [ -z "$CONST_VER" ]; then
  row WARN "Version constant" "no define('..._VERSION', ...) in main file"
elif [ "$CONST_VER" = "$HDR_VER" ]; then
  row PASS "Version constant" "$CONST_VER matches header"
else
  row FAIL "Version constant" "constant $CONST_VER != header $HDR_VER"
fi

if [ -f "$DIR/readme.txt" ]; then
  STABLE=$(sed -nE 's/^Stable tag:[[:space:]]*([^[:space:]]+).*/\1/p' "$DIR/readme.txt" | head -1)
  RCHG=$(sed -nE 's/^=[[:space:]]*([0-9][^[:space:]=]*)[[:space:]]*=.*/\1/p' "$DIR/readme.txt" | head -1)
  [ "$STABLE" = "$HDR_VER" ] && row PASS "readme Stable tag" "$STABLE" || row FAIL "readme Stable tag" "'$STABLE' != header $HDR_VER"
  [ "$RCHG" = "$HDR_VER" ] && row PASS "readme changelog" "top entry $RCHG" || row FAIL "readme changelog" "top entry '$RCHG' != header $HDR_VER"
else
  row FAIL "readme.txt" "missing (mandatory)"
fi

if [ -f "$DIR/CHANGELOG.md" ]; then
  CHG=$(sed -nE 's/^##[[:space:]]*\[([0-9][^]]*)\].*/\1/p' "$DIR/CHANGELOG.md" | head -1)
  [ "$CHG" = "$HDR_VER" ] && row PASS "CHANGELOG.md" "top entry $CHG" || row FAIL "CHANGELOG.md" "top entry '$CHG' != header $HDR_VER"
else
  row FAIL "CHANGELOG.md" "missing (mandatory)"
fi

# --- required pieces ------------------------------------------------------------
[ -f "$DIR/uninstall.php" ] && row PASS "uninstall.php" "present" || row WARN "uninstall.php" "missing: options/meta may be left behind"
if grep -rqiE "tab=about|tab'[[:space:]]*=>[[:space:]]*'about'|['\"]about['\"]" --include=*.php "$DIR" 2>/dev/null; then
  row PASS "About tab" "found"
else
  row WARN "About tab" "no 'about' tab detected in settings page"
fi
if [ -d "$DIR/lib/plugin-update-checker" ] && grep -rq "enableReleaseAssets" --include=*.php "$DIR" --exclude-dir=lib 2>/dev/null; then
  row PASS "GitHub updater" "plugin-update-checker + enableReleaseAssets"
else
  row WARN "GitHub updater" "plugin-update-checker / enableReleaseAssets not wired"
fi
if [ -f "$DIR/.github/workflows/ci.yml" ] && [ -f "$DIR/.github/workflows/release.yml" ]; then
  row PASS "CI + release workflows" "present"
else
  row WARN "CI + release workflows" ".github/workflows/ci.yml and release.yml expected"
fi

# --- syntax -------------------------------------------------------------------
if command -v php >/dev/null 2>&1; then
  BAD=""
  while IFS= read -r f; do
    php -l "$f" >/dev/null 2>&1 || BAD="$BAD ${f#$DIR/}"
  done <<EOF
$(find "$DIR" -name '*.php' -not -path '*/lib/*' -not -path '*/vendor/*' -not -path '*/node_modules/*')
EOF
  [ -z "$BAD" ] && row PASS "php -l" "all files parse" || row FAIL "php -l" "syntax error in:$BAD"
else
  row WARN "php -l" "php not installed"
fi

# --- PHPCS (optional) -----------------------------------------------------------
PHPCS=""
[ -x "$DIR/vendor/bin/phpcs" ] && PHPCS="$DIR/vendor/bin/phpcs"
[ -z "$PHPCS" ] && command -v phpcs >/dev/null 2>&1 && PHPCS=$(command -v phpcs)
if [ -z "$PHPCS" ]; then
  row WARN "PHPCS (WordPress)" "phpcs not installed; skipped"
elif ! "$PHPCS" -i 2>/dev/null | grep -q WordPress; then
  row WARN "PHPCS (WordPress)" "WordPress standard not installed; skipped"
else
  OUT=$("$PHPCS" --standard=WordPress --extensions=php --ignore='*/lib/*,*/vendor/*,*/node_modules/*' --report=summary "$DIR" 2>&1)
  if [ $? -eq 0 ]; then row PASS "PHPCS (WordPress)" "clean"; else row WARN "PHPCS (WordPress)" "$(printf '%s' "$OUT" | grep -E 'ERRORS|WARNINGS' | head -1)"; fi
fi

# --- security heuristics (see handbooks/language/php/wordpress-plugin-security.md) --
PHPFILES=$(find "$DIR" -name '*.php' -not -path '*/lib/*' -not -path '*/vendor/*' -not -path '*/node_modules/*' -not -path '*/tests/*' -not -name 'index.php')
NOGUARD=""
for f in $PHPFILES; do
  grep -qE 'ABSPATH|WP_UNINSTALL_PLUGIN' "$f" || NOGUARD="$NOGUARD ${f#$DIR/}"
done
[ -z "$NOGUARD" ] && row PASS "ABSPATH guard" "every file guarded" || row WARN "ABSPATH guard" "missing in:$NOGUARD"

if [ -n "$PHPFILES" ] && grep -nE '\b(eval|create_function)[[:space:]]*\(' $PHPFILES >/dev/null 2>&1; then
  row FAIL "eval / create_function" "$(grep -nE '\b(eval|create_function)[[:space:]]*\(' $PHPFILES | head -2 | tr '\n' ' ')"
else
  row PASS "eval / create_function" "none"
fi

if [ -n "$PHPFILES" ] && grep -lE '\$_(POST|GET|REQUEST)\b' $PHPFILES >/dev/null 2>&1; then
  if grep -qE 'check_admin_referer|wp_verify_nonce|check_ajax_referer|wp_nonce_field' $PHPFILES 2>/dev/null; then
    row PASS "Nonce on input" "superglobals used and nonce checks present"
  else
    row FAIL "Nonce on input" "\$_POST/\$_GET used but no nonce verification found"
  fi
else
  row PASS "Nonce on input" "no request superglobals"
fi

if [ -n "$PHPFILES" ] && grep -qE 'add_(menu|options|submenu|management)_page|admin_post_|wp_ajax_' $PHPFILES 2>/dev/null; then
  grep -qE 'current_user_can' $PHPFILES 2>/dev/null && row PASS "Capability check" "current_user_can used" || row FAIL "Capability check" "admin pages/actions registered but no current_user_can()"
fi

RAWSQL=""
[ -n "$PHPFILES" ] && RAWSQL=$(grep -nE '\$wpdb->(query|get_results|get_var|get_row|get_col)[[:space:]]*\([^)]*\$' $PHPFILES 2>/dev/null | grep -v 'prepare' | head -3)
[ -z "$RAWSQL" ] && row PASS "\$wpdb->prepare" "no unprepared dynamic SQL found" || row WARN "\$wpdb->prepare" "review: $(printf '%s' "$RAWSQL" | head -1 | cut -c1-80)"

if [ -n "$PHPFILES" ] && grep -nE "type=[\"']text[\"'][^>]*(token|secret|api_key)|value=[\"']<\?php echo[^>]*(token|secret)" $PHPFILES >/dev/null 2>&1; then
  row WARN "Secret in HTML" "a token/secret field may be pre-filled; use type=password and never echo the value"
fi

# --- ZIP ---------------------------------------------------------------------------
ZIP="$PARENT/$SLUG.zip"
if [ ! -f "$ZIP" ]; then
  row WARN "ZIP" "$ZIP not found (rebuild per the rules file)"
elif ! command -v unzip >/dev/null 2>&1; then
  row WARN "ZIP" "unzip not installed"
else
  TOPS=$(unzip -Z1 "$ZIP" | awk -F/ '{print $1}' | sort -u)
  if [ "$TOPS" != "$SLUG" ]; then
    row FAIL "ZIP layout" "top-level entries: $(printf '%s' "$TOPS" | tr '\n' ' ') (want only $SLUG/)"
  elif unzip -Z1 "$ZIP" | grep -qE "(^|/)(\.git|\.claude)/"; then
    row FAIL "ZIP layout" "contains .git/ or .claude/"
  else
    ZVER=$(unzip -p "$ZIP" "$SLUG/$(basename "$MAIN")" 2>/dev/null | head -40 | sed -nE 's/^[[:space:]]*\*?[[:space:]]*Version:[[:space:]]*([0-9][^[:space:]]*).*/\1/p' | head -1)
    if [ "$ZVER" = "$HDR_VER" ]; then
      NEWER=$(find "$DIR" -type f -newer "$ZIP" -not -path '*/.git/*' -not -path '*/.claude/*' 2>/dev/null | head -1)
      [ -z "$NEWER" ] && row PASS "ZIP" "layout ok, version $ZVER, up to date" || row WARN "ZIP" "stale: ${NEWER#$DIR/} is newer than the zip; rebuild"
    else
      row FAIL "ZIP version" "zip has '$ZVER', source has $HDR_VER; rebuild"
    fi
  fi
fi

# --- report ---------------------------------------------------------------------------
echo "wp-plugin-check: $SLUG ($HDR_VER)"
printf '%s' "$ROWS" | awk -F'|' '{printf "%-5s %-26s %s\n",$1,$2,$3}'
echo "---"
echo "FAIL: $FAILS  WARN: $WARNS"
[ "$FAILS" -eq 0 ]
