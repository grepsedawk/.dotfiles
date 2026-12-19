#!/bin/bash

set -euo pipefail

STATUSLINE="${BASH_SOURCE[0]%/*}/../.config/i3wm-osx/statusline"
# shellcheck disable=SC1090
source "$STATUSLINE"

# macOS /bin/bash 3.2 does not exit on a failed top-level [[ ]] under
# set -e, so every assertion fails explicitly.
fail() {
  printf 'assertion failed at line %s\n' "$1" >&2
  exit 1
}

assert_delta() {
  local expected=$1 used=$2 now=$3
  local reset=1700604800 actual
  actual=$(usage_weekly_delta "$used" 604800 "$reset" "$now")
  [[ $actual == "$expected" ]] || {
    printf 'expected %s, got %s\n' "$expected" "$actual" >&2
    return 1
  }
}

assert_no_delta() {
  if usage_weekly_delta "$@" >/dev/null; then
    printf 'expected no delta for: %s\n' "$*" >&2
    return 1
  fi
}

window_start=1700000000

assert_delta "-4" 10 "$window_start"
assert_delta "+6" 20 "$window_start"
assert_delta "-29" 14 "$(( window_start + 2 * 86400 ))"
assert_delta "0" 29 "$(( window_start + 86400 ))"
assert_delta "-15" 14 "$(( window_start + 2 * 86400 - 1 ))"
assert_delta "-15" 85 "$(( window_start + 6 * 86400 ))"

assert_no_delta 10 604800 invalid "$window_start"
assert_no_delta 10 604800 1700604800 "$(( window_start - 1 ))"
assert_no_delta 10 604800 1700604800 1700604800
assert_no_delta 10 18000 1700604800 "$window_start"

[[ $(usage_delta_color "+1") == "$C_ALERT" ]] || fail "$LINENO"
[[ $(usage_delta_color "-1") == "$C_OK" ]] || fail "$LINENO"
[[ $(usage_delta_color "0") == "$C_FG" ]] || fail "$LINENO"

rendered=$(printf '604800\t13\t1700604800\n' | usage_blocks "🤖" "$window_start")
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "🤖|13%|▼1%|07:00:00" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[1].color') == "$C_OK" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[2].color') == "$C_OK" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -c '[.[].separator]') == '[false,false,false,null]' ]] || fail "$LINENO"

rendered=$(printf '604800\t30\t1700604800\n' | usage_blocks "🤖" "$window_start")
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[2] | .full_text + " " + .color') == "▲16% $C_ALERT" ]] || fail "$LINENO"

[[ -z $(printf '' | usage_blocks "🤖" "$window_start") ]] || fail "$LINENO"

[[ $(format_countdown 1700604800 "$(( 1700604800 - 2 * 86400 - 3 * 3600 - 4 * 60 - 59 ))") == "02:03:04" ]] || fail "$LINENO"
[[ $(format_countdown 1700604800 1700604900) == "00:00:00" ]] || fail "$LINENO"
[[ $(format_countdown "2023-11-21T22:13:20.845087+00:00" 1700604800) == "00:00:00" ]] || fail "$LINENO"
[[ $(format_countdown "2023-11-21T22:13:20+00:00" 1700518400) == "01:00:00" ]] || fail "$LINENO"
[[ $(format_countdown 1700010000 1700000000 18000) == "02:46" ]] || fail "$LINENO"

rendered=$(printf '18000\t42\t1700010000\n' | usage_blocks "🤖" 1700000000)
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "🤖|42%|02:46" ]] || fail "$LINENO"

# block_agy: Gemini Models (5h + weekly), ignores 3P group, converts remaining_fraction -> used %
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
AGY_CACHE="$tmpdir/agy-usage.json"
AGY_CACHE_TTL=999999999

cat >"$AGY_CACHE" <<'EOF'
{
  "status": "SUCCESS",
  "command": {
    "name": "usage",
    "data": {
      "groups": [
        {
          "name": "Gemini Models",
          "buckets": [
            {
              "id": "gemini-weekly",
              "window": "weekly",
              "remaining_fraction": 0.87,
              "reset_time": "2023-11-21T22:13:20Z"
            },
            {
              "id": "gemini-5h",
              "window": "5h",
              "remaining_fraction": 0.58,
              "reset_time": "2023-11-15T00:59:59Z"
            }
          ]
        },
        {
          "name": "Claude and GPT models",
          "buckets": [
            {"id": "3p-weekly", "window": "weekly", "remaining_fraction": 0.1},
            {"id": "3p-5h", "window": "5h", "remaining_fraction": 0.2}
          ]
        }
      ]
    }
  }
}
EOF

rendered=$(block_agy "$window_start")
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].icon') == "$STATUS_ICONS_DIR/antigravity.png" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "|42%|02:46|13%|▼1%|07:00:00" ]] || fail "$LINENO"

# Missing 5h bucket and omitted remaining_fraction (proto3 zero -> 100% used) without reset_time
cat >"$AGY_CACHE" <<'EOF'
{
  "status": "SUCCESS",
  "command": {
    "name": "usage",
    "data": {
      "groups": [
        {
          "name": "Gemini Models",
          "buckets": [
            {"id": "gemini-weekly", "window": "weekly"}
          ]
        }
      ]
    }
  }
}
EOF

rendered=$(block_agy "$window_start")
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].icon') == "$STATUS_ICONS_DIR/antigravity.png" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "|100%" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[1].color') == "$C_ALERT" ]] || fail "$LINENO"

# Fallback to emoji when icon asset is absent
rendered=$(STATUS_ICONS_DIR="$tmpdir/no-icons" block_agy "$window_start")
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].icon // ""') == "" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "🚀|100%" ]] || fail "$LINENO"

# block_claude uses the Claude logo icon when present
CLAUDE_CACHE="$tmpdir/claude-usage.json"
CLAUDE_CACHE_TTL=999999999
cat >"$CLAUDE_CACHE" <<'EOF'
{
  "five_hour": {"utilization": 42, "resets_at": "2023-11-15T00:59:59Z"},
  "seven_day": {"utilization": 13, "resets_at": "2023-11-21T22:13:20Z"}
}
EOF
rendered=$(block_claude)
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].icon') == "$STATUS_ICONS_DIR/claude.png" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].full_text') == "" ]] || fail "$LINENO"

# agy_refresh writes cache via AGY_BIN and respects cooldown lock
AGY_CACHE="$tmpdir/refreshed.json"
AGY_REFRESH_COOLDOWN=60
fake_agy="$tmpdir/fake-agy"
cat >"$fake_agy" <<'EOF'
#!/bin/bash
printf '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.75}]}]}}}\n'
EOF
chmod +x "$fake_agy"
AGY_BIN="$fake_agy"

agy_refresh
[[ -f $AGY_CACHE ]] || fail "$LINENO"
rendered=$(block_agy "$window_start")
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].icon') == "$STATUS_ICONS_DIR/antigravity.png" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "|25%" ]] || fail "$LINENO"

# Cooldown prevents immediate overwrite
cat >"$fake_agy" <<'EOF'
#!/bin/bash
printf '{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.5}]}]}}}\n'
EOF
agy_refresh
rendered=$(block_agy "$window_start")
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "|25%" ]] || fail "$LINENO"

# emit order: claude, agy
order=$(
  block_gh() { :; }
  block_claude() { block "🤖"; }
  block_agy() { block "🚀"; }
  block_volume() { :; }
  block_mem() { :; }
  block_load() { :; }
  block_disk() { :; }
  block_wifi() { :; }
  block_battery() { :; }
  block_time() { :; }
  emit | jq -r '[.[].full_text] | join("|")'
)
[[ $order == "🤖|🚀" ]] || fail "$LINENO"

# iso_to_epoch preserves explicit offsets regardless of local TZ
[[ $(TZ=UTC iso_to_epoch "2026-12-15T00:00:00+02:00") == 1797285600 ]] || fail "$LINENO"

# usage_weekly_delta and usage_blocks honor subscription end_at
end_short=$(( window_start + 2 * 86400 + 18 * 3600 ))
[[ $(usage_weekly_delta 33 604800 1700604800 "$window_start" "$end_short") == "0" ]] || fail "$LINENO"
[[ $(usage_weekly_delta 27 604800 1700604800 "$(( window_start + 86400 ))" "$end_short") == "-40" ]] || fail "$LINENO"
[[ $(usage_weekly_delta 85 604800 1700604800 "$(( window_start + 2 * 86400 ))" "$end_short") == "-15" ]] || fail "$LINENO"
[[ $(usage_weekly_delta 70 604800 1700604800 "$(( end_short + 3600 ))" "$end_short") == "-30" ]] || fail "$LINENO"

for ignored_end in 1700604800 1700700000 "$window_start" "$(( window_start - 10 ))" "not-a-date"; do
  [[ $(usage_weekly_delta 10 604800 1700604800 "$window_start" "$ignored_end") == "-4" ]] || fail "$LINENO"
done

rendered=$(printf '604800\t27\t1700604800\n' | usage_blocks "🤖" "$(( window_start + 86400 ))" "$end_short")
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "🤖|27%|▼40%|01:18:00" ]] || fail "$LINENO"

rendered=$(printf '604800\t70\t1700604800\n' | usage_blocks "🤖" "$(( end_short + 3600 ))" "$end_short")
[[ $(printf '[%s]\n' "$rendered" | jq -r '[.[].full_text] | join("|")') == "🤖|70%|▼30%|00:00:00" ]] || fail "$LINENO"

# icon_block uses PNG assets when present and falls back cleanly when absent
for asset in \
  antigravity.png claude.png github.png load.png memory.png disk.png clock.png \
  wifi.png hotspot.png wifi-off.png \
  volume-muted.png volume-off.png volume-low.png volume-high.png \
  battery.png battery-low.png battery-charging.png; do
  [[ -f "$STATUS_ICONS_DIR/$asset" ]] || fail "$LINENO"
done

rendered=$(icon_block github.png "3" "$C_WARN" "GH 🐙")
[[ $(printf '%s\n' "$rendered" | jq -r '.icon') == "$STATUS_ICONS_DIR/github.png" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.full_text') == "3" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.color') == "$C_WARN" ]] || fail "$LINENO"

rendered=$(STATUS_ICONS_DIR="$tmpdir/no-icons" icon_block github.png "3" "$C_WARN" "GH 🐙")
[[ $(printf '%s\n' "$rendered" | jq -r '.icon // ""') == "" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.full_text') == "GH 🐙 3" ]] || fail "$LINENO"

rendered=$(STATUS_ICONS_DIR="$tmpdir/no-icons" icon_block wifi.png "" "$C_FG" "📶")
[[ $(printf '%s\n' "$rendered" | jq -r '.full_text') == "📶" ]] || fail "$LINENO"

rendered=$(STATUS_ICONS_DIR="$tmpdir/no-icons" icon_block clock.png "Wed Dec 16  16:20:00" "$C_FG")
[[ $(printf '%s\n' "$rendered" | jq -r '.full_text') == "Wed Dec 16  16:20:00" ]] || fail "$LINENO"

# block_gh emits github.png icon when cached notifications exist
GH_CACHE="$tmpdir/gh-notif"
GH_CACHE_TTL=999999999
printf '4\n' >"$GH_CACHE"
rendered=$(block_gh)
[[ $(printf '%s\n' "$rendered" | jq -r '.icon') == "$STATUS_ICONS_DIR/github.png" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.full_text') == "4" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.color') == "$C_WARN" ]] || fail "$LINENO"

# block_time emits clock.png icon
rendered=$(block_time)
[[ $(printf '%s\n' "$rendered" | jq -r '.icon') == "$STATUS_ICONS_DIR/clock.png" ]] || fail "$LINENO"
[[ -n $(printf '%s\n' "$rendered" | jq -r '.full_text') ]] || fail "$LINENO"

# block_disk emits disk.png icon, percentage, and free GB (with text fallback when absent)
rendered=$(block_disk)
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].icon') == "$STATUS_ICONS_DIR/disk.png" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].full_text') =~ ^[0-9]+%$ ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[1].full_text') =~ ^[0-9]+(\.[0-9])?GB$ ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[1].color') == "$C_DIM" ]] || fail "$LINENO"

rendered=$(STATUS_ICONS_DIR="$tmpdir/no-icons" block_disk)
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].icon // ""') == "" ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[0].full_text') =~ ^disk\ [0-9]+%$ ]] || fail "$LINENO"
[[ $(printf '[%s]\n' "$rendered" | jq -r '.[1].full_text') =~ ^[0-9]+(\.[0-9])?GB$ ]] || fail "$LINENO"

# block_volume keeps the number purple next to the cyan speaker icon
printf '64\tfalse\n' >"$tmpdir/volume"
rendered=$(VOLUME_CACHE="$tmpdir/volume" block_volume)
[[ $(printf '%s\n' "$rendered" | jq -r '.icon') == "$STATUS_ICONS_DIR/volume-high.png" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.full_text') == "64%" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.color') == "$C_PURPLE" ]] || fail "$LINENO"

printf '30\ttrue\n' >"$tmpdir/volume"
rendered=$(VOLUME_CACHE="$tmpdir/volume" block_volume)
[[ $(printf '%s\n' "$rendered" | jq -r '.icon') == "$STATUS_ICONS_DIR/volume-muted.png" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.color') == "$C_DIM" ]] || fail "$LINENO"

# block_wifi hides SSID and IP unless STATUS_SHOW_NETWORK_DETAILS=1
fake_wifi() {
  ipconfig() {
    case $1 in
      getsummary) printf 'LinkStatusActive : TRUE\n' ;;
      getifaddr)  printf '192.0.2.10\n' ;;
    esac
  }
  WIFI_DEV=en0
  STATUS_SHOW_NETWORK_DETAILS=$1
  block_wifi
}
rendered=$(fake_wifi 0)
[[ $(printf '%s\n' "$rendered" | jq -r '.full_text') == "" ]] || fail "$LINENO"
[[ $(printf '%s\n' "$rendered" | jq -r '.icon') =~ /(wifi|hotspot)\.png$ ]] || fail "$LINENO"

rendered=$(fake_wifi 1)
[[ $(printf '%s\n' "$rendered" | jq -r '.full_text') == *"(192.0.2.10)" ]] || fail "$LINENO"
