#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_ROOT
readonly WORKSPACE="$REPO_ROOT/ShadowLibrary.xcworkspace"
readonly SCHEME="Catalog"
readonly BUNDLE_ID="com.shadow.apps.catalog"
readonly DERIVED_DATA="$REPO_ROOT/scratch-pad/derived-data"
readonly LOG_DIR="$DERIVED_DATA/logs"
readonly SIM_APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/Catalog.app"
readonly MAC_APP="$DERIVED_DATA/Build/Products/Debug/Catalog.app"
readonly SIM_RUNTIME="${CATALOG_SIM_RUNTIME:-iOS 27}"
readonly IPHONE_NAME="${CATALOG_IPHONE:-iPhone 17}"
readonly IPAD_NAME="${CATALOG_IPAD:-iPad Pro 13-inch (M5)}"
readonly MAC_TIMEOUT=30
readonly SIM_SETTLE=0.6
readonly UI_TEST_TARGET="CatalogUITests/CatalogShotTests"
readonly SIM_PRESENT_SETTLE=2.5
readonly SIM_POLL=0.3
readonly SIM_MAX_POLLS=10
readonly BLANK_ATTEMPTS=3
readonly REPORT_PACKAGE="$REPO_ROOT/Scripts/UITestReport"
readonly REPORT_BUILD="$DERIVED_DATA/report-tool"
readonly REPORT_TOOL="$REPORT_BUILD/release/uitest-report"
readonly GOLDEN_DIR="$REPO_ROOT/Apps/Catalog/Goldens/macos"
readonly GOLDEN_PAGES="Tokens,Button,Card,Glass,TabBar"
readonly GOLDEN_DIFFS="$REPO_ROOT/scratch-pad/shots/golden-diffs"

platforms="iphone,macos"
components="all"
appearances="both"
scrolls="0"
screens=""
orientation="portrait"
content_size="large"
out_dir="$REPO_ROOT/scratch-pad/shots/latest"
skip_build=false
keep_booted=false
present=false
golden=""

iphone_udid=""
ipad_udid=""
booted_by_us=()
created_ipad_udid=""
job_pids=()
run_dir=""

usage() {
  cat <<EOF
Capture Catalog pages as PNGs for visual verification.

Usage: mise run screenshots -- [options]
       Scripts/catalog-screenshots.sh [options]

Options:
  --platform iphone|ipad|macos|all     Platforms to capture, comma-separated (default: iphone,macos)
  --component <id>[,<id>...]|all       Page ids, case-insensitive (default: all). Ids come from the app: Catalog -list-components
  --appearance light|dark|both         Appearances to capture (default: both)
  --scroll <f>[,<f>...]                Scroll positions from 0 (top) to 1 (bottom) for scrolling pages (default: 0).
                                       Full-bleed pages ignore it. Example: --scroll 0,0.5,1
  --screen <name>[,<name>...]          Sub-screens of pages that have several (iPhoneScreens: library, today, stepup).
                                       Passed as -screen; pages without sub-screens are shot once. Default: each page's first screen
  --orientation portrait|landscape     iPad orientation (default: portrait). Landscape runs the shots through an iOS UI test that sets
                                       XCUIDevice.orientation and screenshots with XCUIScreen; files get a -landscape suffix
  --content-size <name>                Simulator Dynamic Type size for iPhone and iPad (default: large), for example
                                       accessibility-extra-extra-extra-large. Reset to large by the next default run
  --out <dir>                          Output directory (default: scratch-pad/shots/latest)
  --present                            Launch with -present so presentation pages open their primary sample (sheet, alert,
                                       popover, toast, palette) before the shot; files get a -presented suffix
  --golden check|accept                The Mac's golden snapshots: capture $GOLDEN_PAGES in light and dark, then compare
                                       them with the committed goldens in Apps/Catalog/Goldens/macos (check, exits 1 on a
                                       difference and writes diffs to scratch-pad/shots/golden-diffs) or replace those goldens
                                       (accept). Takes no other capture option but --skip-build
  --skip-build                         Reuse the last build in scratch-pad/derived-data
  --keep-booted                        Leave the iPhone simulator booted (faster reruns); otherwise one booted here is shut down.
                                       With the iPad it is still shut while the iPad runs, and booted again at the end.
                                       The temporary iPad is deleted either way
  -h, --help                           Show this help

Output: <out>/<platform>/<id>-<appearance>[-s<percent>][-<screen>][-presented][-landscape].png
        (-s<percent> for each non-zero --scroll position, -<screen> with --screen, -presented with --present, -landscape on iPad)

How each platform is captured:
  iphone  The existing $IPHONE_NAME simulator ($SIM_RUNTIME or a $SIM_RUNTIME.x runtime), portrait, via simctl io screenshot.
  ipad    A temporary $IPAD_NAME simulator on the newest $SIM_RUNTIME runtime, created for the run and deleted when it ends; no other
          simulator is created, erased or deleted. Portrait by default. iPadOS windowing refuses programmatic rotation, so --orientation landscape rotates the
          device from an iOS UI test (no Accessibility or Screen Recording permission involved).
          The grey arc at the bottom-right is the iPadOS window-resize grabber (system UI, also shown over Settings).
  macos   The app captures its own 1280x820 window (-snapshot <png>) with CGWindowListCreateImage, which needs no Screen
          Recording permission. The window is placed on the highest-resolution display, away from the pointer, and
          briefly takes focus so it renders in its active state.

Every shot is retaken until two consecutive frames match, so pages are captured once they have settled. A blank frame (one
colour below the status bar or title bar, as a simulator under load hands out before the page draws) never counts as
settled: the shot is launched again up to $BLANK_ATTEMPTS times and then fails rather than keep a blank PNG.

Goldens are shrunk to the window's 1x size (1280x820) so any display scale compares, and match when at most 0.3% of the
pixels move by more than 24 of 255 in a channel. They are the one committed capture: a change that moves them is reviewed
in the diffs and then accepted with --golden accept.
Simulators get a 9:41 status bar, full battery and wifi, default text size and the shot's appearance.

Environment overrides: CATALOG_SIM_RUNTIME (a runtime name such as "iOS 27" or "iOS 27.2"), CATALOG_IPHONE (an existing simulator's name),
CATALOG_IPAD (the device type of the temporary iPad).
simctl, xcodebuild and the Mac capture need the window server and CoreSimulator: run outside any command sandbox.
EOF
}

log() { printf '%s\n' "$*"; }
fail() {
  printf 'error: %s\n' "$*" >&2
  exit 2
}
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
elapsed() { perl -e 'printf "%.1f", $ARGV[1] - $ARGV[0]' "$1" "$(now)"; }
lowercase() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
regex_escape() { printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g'; }

parse_arguments() {
  while (($# > 0)); do
    case "$1" in
      --platform) platforms="${2:?--platform needs a value}"; shift 2 ;;
      --component) components="${2:?--component needs a value}"; shift 2 ;;
      --appearance) appearances="${2:?--appearance needs a value}"; shift 2 ;;
      --scroll) scrolls="${2:?--scroll needs a value}"; shift 2 ;;
      --screen) screens="${2:?--screen needs a value}"; shift 2 ;;
      --orientation) orientation="${2:?--orientation needs a value}"; shift 2 ;;
      --content-size) content_size="${2:?--content-size needs a value}"; shift 2 ;;
      --out) out_dir="${2:?--out needs a value}"; shift 2 ;;
      --skip-build) skip_build=true; shift ;;
      --keep-booted) keep_booted=true; shift ;;
      --present) present=true; shift ;;
      --golden) golden="${2:?--golden needs check or accept}"; shift 2 ;;
      -h | --help) usage; exit 0 ;;
      --) shift ;;
      *) fail "unknown option '$1' (see --help)" ;;
    esac
  done

  case "$golden" in
    "") ;;
    check | accept)
      platforms=macos
      components="$GOLDEN_PAGES"
      appearances=both
      scrolls=0
      screens=""
      present=false
      out_dir="$REPO_ROOT/scratch-pad/shots/golden"
      ;;
    *) fail "unknown --golden '$golden' (expected check or accept)" ;;
  esac

  local selected=() platform
  [[ "$platforms" == "all" ]] && platforms="iphone,ipad,macos"
  for platform in iphone ipad macos; do
    [[ ",$platforms," == *",$platform,"* ]] && selected+=("$platform")
  done
  for platform in ${platforms//,/ }; do
    case "$platform" in iphone | ipad | macos) ;; *) fail "unknown platform '$platform'" ;; esac
  done
  platforms="${selected[*]}"

  case "$orientation" in portrait | landscape) ;; *) fail "unknown orientation '$orientation'" ;; esac

  case "$appearances" in
    both) appearances="light dark" ;;
    light | dark) ;;
    *) fail "unknown appearance '$appearances'" ;;
  esac

  local fraction
  scrolls="${scrolls//,/ }"
  [[ -n "${scrolls// /}" ]] || fail "--scroll needs at least one position"
  for fraction in $scrolls; do
    [[ "$fraction" =~ ^(0|1|0?\.[0-9]+|1\.0+|0\.0+)$ ]] || fail "invalid --scroll position '$fraction' (expected a number from 0 to 1)"
  done

  [[ -z "$golden" ]] || rm -rf "$out_dir"
  mkdir -p "$out_dir"
  out_dir="$(cd "$out_dir" && pwd)"
}

wants() { [[ " $platforms " == *" $1 "* ]]; }
wants_simulator() { wants iphone || wants ipad; }

run_tuist() {
  if command -v tuist >/dev/null; then tuist "$@"; else mise exec -- tuist "$@"; fi
}

build() {
  mkdir -p "$LOG_DIR"
  local started
  started="$(now)"
  [[ -d "$WORKSPACE" ]] || run_tuist install >"$LOG_DIR/tuist-install.log" 2>&1 || fail "tuist install failed, see $LOG_DIR/tuist-install.log"
  run_tuist generate --no-open >"$LOG_DIR/tuist-generate.log" 2>&1 || fail "tuist generate failed, see $LOG_DIR/tuist-generate.log"
  if wants_simulator; then build_for "generic/platform=iOS Simulator" ios; fi
  if wants macos; then build_for "generic/platform=macOS" macos; fi
  build_frame_tool
  log "Built in $(elapsed "$started")s"
}

build_frame_tool() {
  log "Building the frame checker..."
  swift build -c release --package-path "$REPORT_PACKAGE" --scratch-path "$REPORT_BUILD" --product uitest-report >"$LOG_DIR/report-tool.log" 2>&1 ||
    fail "the frame checker did not build, see $LOG_DIR/report-tool.log"
}

is_blank() {
  local status=0
  "$REPORT_TOOL" blank --file "$1" 2>/dev/null || status=$?
  case "$status" in
    0) return 1 ;;
    1) return 0 ;;
    *) fail "the frame checker could not read $1" ;;
  esac
}

build_for() {
  local destination="$1" name="$2" log_file="$LOG_DIR/build-$2.log"
  log "Building $SCHEME for $name..."
  if ! xcodebuild -workspace "$WORKSPACE" -scheme "$SCHEME" -configuration Debug -destination "$destination" \
    -derivedDataPath "$DERIVED_DATA" build >"$log_file" 2>&1; then
    grep -E "error:" "$log_file" | head -20 >&2 || true
    fail "build for $name failed, see $log_file"
  fi
}

device_udid() {
  xcrun simctl list devices available | awk -v runtime="$SIM_RUNTIME" -v name="$1" '
    /^-- / {
      header = $0
      gsub(/^-- | --$/, "", header)
      in_runtime = (header == runtime || index(header, runtime ".") == 1)
      next
    }
    in_runtime {
      line = $0
      sub(/^ +/, "", line)
      if (index(line, name " (") == 1 && match(line, /\([0-9A-F-]{36}\)/)) { print substr(line, RSTART + 1, RLENGTH - 2); exit }
    }'
}

newest_runtime_identifier() {
  xcrun simctl list runtimes available | awk -v runtime="$SIM_RUNTIME" '
    index($0, runtime " (") == 1 || index($0, runtime ".") == 1 { identifier = $NF }
    END { if (identifier != "") print identifier }'
}

device_type_identifier() {
  xcrun simctl list devicetypes | awk -v name="$1" '
    index($0, name " (com.apple.") == 1 { identifier = substr($0, length(name) + 3); sub(/\)$/, "", identifier); print identifier; exit }'
}

create_ipad() {
  local runtime device_type
  runtime="$(newest_runtime_identifier)"
  [[ -n "$runtime" ]] || fail "no available $SIM_RUNTIME simulator runtime for the iPad"
  device_type="$(device_type_identifier "$IPAD_NAME")"
  [[ -n "$device_type" ]] || fail "no simulator device type named '$IPAD_NAME'"
  log "Creating a temporary $IPAD_NAME simulator..."
  created_ipad_udid="$(xcrun simctl create "Catalog Screenshots $IPAD_NAME $$" "$device_type" "$runtime")" || fail "could not create the $IPAD_NAME simulator"
  ipad_udid="$created_ipad_udid"
}

delete_created_ipad() {
  [[ -n "$created_ipad_udid" ]] || return 0
  xcrun simctl shutdown "$created_ipad_udid" >/dev/null 2>&1 || true
  xcrun simctl delete "$created_ipad_udid" >/dev/null 2>&1 || printf 'warning: could not delete the temporary iPad simulator %s\n' "$created_ipad_udid" >&2
}

is_booted() { xcrun simctl list devices | grep -F "($1)" | grep -q "(Booted)"; }

prepare_device() {
  local name="$1" udid="$2"
  if ! is_booted "$udid"; then
    log "Booting $name..."
    xcrun simctl boot "$udid"
  fi
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState discharging --batteryLevel 100 \
    --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --operatorName "" >/dev/null
  xcrun simctl ui "$udid" content_size "$content_size"
  xcrun simctl ui "$udid" increase_contrast disabled
  xcrun simctl install "$udid" "$SIM_APP"
}

simulator_page_ids() {
  xcrun simctl launch --console-pty --terminate-running-process "$1" "$BUNDLE_ID" -list-components | tr -d '\r' | grep -v "^$BUNDLE_ID:" || true
}

mac_page_ids() {
  [[ -x "$MAC_APP/Contents/MacOS/Catalog" ]] || fail "no macOS build at $MAC_APP; run without --skip-build"
  "$MAC_APP/Contents/MacOS/Catalog" -list-components || true
}

resolve_page_ids() {
  local available="$1" requested id match resolved=()
  if [[ "$components" == "all" ]]; then
    page_ids="$(printf '%s' "$available" | tr '\n' ' ')"
    return
  fi
  for requested in ${components//,/ }; do
    match=""
    for id in $available; do
      if [[ "$(lowercase "$id")" == "$(lowercase "$requested")" ]]; then match="$id"; fi
    done
    [[ -n "$match" ]] || fail "unknown component '$requested'. Known ids: $(printf '%s' "$available" | tr '\n' ' ')"
    resolved+=("$match")
  done
  page_ids="${resolved[*]}"
}

known_screens() {
  case "$(lowercase "$1")" in
    iphonescreens) printf 'library today stepup' ;;
    *) ;;
  esac
}

page_screens() {
  local requested="${screens//,/ }" name
  [[ -n "$(known_screens "$1")" ]] || return 0
  for name in $requested; do
    [[ " $(known_screens "$1") " == *" $name "* ]] && printf '%s ' "$name"
  done
  return 0
}

validate_screens() {
  local name id found
  for name in ${screens//,/ }; do
    found=false
    for id in $page_ids; do
      [[ " $(known_screens "$id") " == *" $name "* ]] && found=true
    done
    [[ "$found" == true ]] || fail "unknown screen '$name' for the selected pages (iPhoneScreens: $(known_screens iPhoneScreens))"
  done
}

shot_count() {
  local ids modes positions id names total=0
  read -ra ids <<<"$page_ids"
  read -ra modes <<<"$appearances"
  read -ra positions <<<"$scrolls"
  for id in "${ids[@]}"; do
    read -ra names <<<"$(page_screens "$id")"
    total=$((total + (${#names[@]} > 0 ? ${#names[@]} : 1) * ${#modes[@]} * ${#positions[@]}))
  done
  printf '%s' "$total"
}

scroll_suffix() {
  local percent
  percent="$(perl -e 'printf "%d", $ARGV[0] * 100 + 0.5' "$1")"
  ((percent == 0)) || printf -- '-s%d' "$percent"
}

screen_arguments() { if [[ -n "$screen" ]]; then printf '%s %s' "-screen" "$screen"; fi; }

is_rotated() { [[ "$1" == "$ipad_udid" && "$orientation" == landscape ]]; }

present_arguments() { if [[ "$present" == true ]]; then printf '%s' "-present"; fi; }

capture_simulator() {
  local udid="$1" id="$2" appearance="$3" file="$4" scroll="$5"
  local previous="$file.previous.png" current="$file.current.png" poll settle="$SIM_SETTLE"
  [[ "$present" == true ]] && settle="$SIM_PRESENT_SETTLE"
  rm -f "$file" "$previous" "$current"
  # shellcheck disable=SC2046
  xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" -component "$id" -appearance "$appearance" -scroll "$scroll" -capture-poll "$SIM_POLL" \
    $(screen_arguments) $(present_arguments) >/dev/null || return 1
  sleep "$settle"
  if ! xcrun simctl io "$udid" screenshot "$previous" >/dev/null 2>&1; then
    rm -f "$previous"
    return 1
  fi
  for ((poll = 0; poll < SIM_MAX_POLLS; poll++)); do
    sleep "$SIM_POLL"
    if ! xcrun simctl io "$udid" screenshot "$current" >/dev/null 2>&1; then
      rm -f "$previous" "$current"
      return 1
    fi
    if cmp -s "$previous" "$current" && ! is_blank "$current"; then
      mv "$current" "$file"
      rm -f "$previous"
      return 0
    fi
    mv "$current" "$previous"
  done
  mv "$previous" "$file"
  printf '  warning: %s did not settle after %d polls; kept the last frame\n' "$id" "$SIM_MAX_POLLS"
}

capture_mac() {
  local id="$1" appearance="$2" file="$3" scroll="$4" errors="$3.stderr" waited=0 pid
  rm -f "$file" "$errors"
  # shellcheck disable=SC2046
  open -n -W --stderr "$errors" -a "$MAC_APP" --args \
    -component "$id" -appearance "$appearance" -scroll "$scroll" -snapshot "$file" -ApplePersistenceIgnoreState YES $(screen_arguments) $(present_arguments) &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if ((waited >= MAC_TIMEOUT * 5)); then
      kill "$pid" 2>/dev/null || true
      pkill -f -- "-snapshot $(regex_escape "$file")" || true
      printf '  timed out after %ds\n' "$MAC_TIMEOUT"
      break
    fi
    sleep 0.2
    waited=$((waited + 1))
  done
  wait "$pid" 2>/dev/null || true
  if [[ -f "$errors" ]]; then
    grep "catalog-snapshot:" "$errors" | sed 's/^/  /' || true
    rm -f "$errors"
  fi
  [[ -s "$file" ]]
}

capture_rotated_plan() {
  local udid="$1" plan="$2" action="test" file
  [[ "$skip_build" == true ]] && action="test-without-building"
  mkdir -p "$LOG_DIR"
  TEST_RUNNER_CATALOG_SHOT_PLAN="$plan" xcodebuild "$action" -workspace "$WORKSPACE" -scheme "${SCHEME}UITests" -destination "id=$udid" \
    -derivedDataPath "$DERIVED_DATA" -only-testing:"$UI_TEST_TARGET" >"$LOG_DIR/landscape.log" 2>&1 || true
  while IFS=$'\t' read -r _ _ _ _ file; do
    if [[ -s "$file" ]]; then log "[ipad] $(basename "$file" .png) captured"; else
      log "[ipad] $(basename "$file" .png) FAILED, see $LOG_DIR/landscape.log"
      printf '%s\n' "ipad/$(basename "$file" .png)" >>"$run_dir/failures"
    fi
  done <"$plan"
}

capture() {
  local file="$4" attempt
  for ((attempt = 1; attempt <= BLANK_ATTEMPTS; attempt++)); do
    if [[ -n "$1" ]]; then capture_simulator "$@" || return 1; else capture_mac "${@:2}" || return 1; fi
    is_blank "$file" || return 0
    printf '  %s was blank (attempt %d of %d)\n' "$(basename "$file" .png)" "$attempt" "$BLANK_ATTEMPTS"
  done
  rm -f "$file"
  return 1
}

run_platform() {
  local platform="$1" udid="${2:-}" platform_dir="$out_dir/$1" total index=0 appearance id file started shot_started seconds screen screen_names plan
  total="$(shot_count)"
  mkdir -p "$platform_dir"
  plan="$run_dir/plan-$platform.tsv"
  : >"$plan"
  started="$(now)"
  for appearance in $appearances; do
    if [[ -n "$udid" ]]; then xcrun simctl ui "$udid" appearance "$appearance"; fi
    for id in $page_ids; do
      read -ra screen_names <<<"$(page_screens "$id")"
      ((${#screen_names[@]} > 0)) || screen_names=("")
      for screen in "${screen_names[@]}"; do
        for scroll in $scrolls; do
          index=$((index + 1))
          name="$id-$appearance$(scroll_suffix "$scroll")"
          [[ -n "$screen" ]] && name="$name-$screen"
          [[ "$present" == true ]] && name="$name-presented"
          is_rotated "$udid" && name="$name-landscape"
          file="$platform_dir/$name.png"
          shot_started="$(now)"
          if is_rotated "$udid"; then
            printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$appearance" "$scroll" "${screen:--}" "$file" >>"$plan"
          elif capture "$udid" "$id" "$appearance" "$file" "$scroll"; then
            log "[$platform $index/$total] $name $(elapsed "$shot_started")s"
          else
            log "[$platform $index/$total] $name FAILED"
            printf '%s\n' "$platform/$name" >>"$run_dir/failures"
          fi
        done
      done
    done
  done
  if [[ -s "$plan" ]]; then capture_rotated_plan "$udid" "$plan"; fi
  seconds="$(elapsed "$started")"
  printf '%s: %d shots in %ss (%ss per shot)\n' "$platform" "$total" "$seconds" "$(perl -e 'printf "%.1f", $ARGV[0] / $ARGV[1]' "$seconds" "$total")" \
    >>"$run_dir/summary"
}

udid_for() {
  case "$1" in
    iphone) printf '%s' "$iphone_udid" ;;
    ipad) printf '%s' "$ipad_udid" ;;
    *) ;;
  esac
}

device_name_for() {
  case "$1" in
    iphone) printf '%s' "$IPHONE_NAME" ;;
    ipad) printf '%s' "$IPAD_NAME" ;;
    *) ;;
  esac
}

prepare_platform() { prepare_device "$(device_name_for "$1")" "$(udid_for "$1")"; }
capture_platform() { run_platform "$1" "$(udid_for "$1")"; }

kill_tree() {
  local pid="$1" child
  kill -STOP "$pid" 2>/dev/null || return 0
  for child in $(pgrep -P "$pid"); do kill_tree "$child"; done
  kill -TERM "$pid" 2>/dev/null || true
  kill -CONT "$pid" 2>/dev/null || true
}

cleanup() {
  local udid pid
  for pid in "${job_pids[@]+"${job_pids[@]}"}"; do kill_tree "$pid"; done
  for pid in "${job_pids[@]+"${job_pids[@]}"}"; do wait "$pid" 2>/dev/null || true; done
  pkill -f -- "-snapshot $(regex_escape "$out_dir/macos/")" 2>/dev/null || true
  [[ -d "$out_dir" ]] && find "$out_dir" \( -name '*.previous.png' -o -name '*.current.png' -o -name '*.png.stderr' \) -delete
  [[ -n "$run_dir" ]] && rm -rf "$run_dir"
  delete_created_ipad
  [[ "$keep_booted" == true ]] && return
  for udid in "${booted_by_us[@]+"${booted_by_us[@]}"}"; do
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  done
}

# One booted simulator at a time keeps the run's memory to a single device; the Mac captures beside it.
prepare_simulator() {
  local platform="$1" udid
  if [[ "$platform" == ipad ]]; then
    free_iphone_for_ipad
    create_ipad
  fi
  udid="$(udid_for "$platform")"
  [[ -n "$udid" ]] || fail "no available '$(device_name_for "$platform")' simulator on $SIM_RUNTIME"
  is_booted "$udid" || booted_by_us+=("$udid")
  prepare_platform "$platform" || fail "could not prepare $(device_name_for "$platform")"
}

# The iPad boots only once the iPhone is down: one booted here was ours to shut (and comes back at the end with --keep-booted), one
# booted before the run belongs to something else, so the run stops rather than boot a second simulator beside it.
free_iphone_for_ipad() {
  [[ -n "$iphone_udid" ]] && is_booted "$iphone_udid" || return 0
  [[ " ${booted_by_us[*]-} " == *" $iphone_udid "* ]] ||
    fail "$IPHONE_NAME is booted by something else; shut it down or capture the iPad alone (--platform ipad), so only one simulator is booted"
  xcrun simctl shutdown "$iphone_udid" >/dev/null 2>&1 || true
}

reboot_kept_iphone() {
  [[ "$keep_booted" == true && -n "$iphone_udid" && " ${booted_by_us[*]-} " == *" $iphone_udid "* ]] || return 0
  is_booted "$iphone_udid" || xcrun simctl boot "$iphone_udid" >/dev/null 2>&1 || true
}

release_simulator() {
  local udid
  udid="$(udid_for "$1")"
  if [[ "$1" == ipad ]]; then
    delete_created_ipad
    created_ipad_udid=""
    return 0
  fi
  [[ "$keep_booted" == false && " ${booted_by_us[*]-} " == *" $udid "* ]] || return 0
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
}

check_goldens() {
  local action="$1" status=0
  if [[ "$action" == check ]]; then
    rm -rf "$GOLDEN_DIFFS"
    "$REPORT_TOOL" golden check --shots "$out_dir/macos" --goldens "$GOLDEN_DIR" --diffs "$GOLDEN_DIFFS" || status=$?
    ((status == 0)) || printf 'The goldens differ; the red pixels are in %s. Accept an intended change with --golden accept.\n' "$GOLDEN_DIFFS" >&2
  else
    "$REPORT_TOOL" golden accept --shots "$out_dir/macos" --goldens "$GOLDEN_DIR" || status=$?
    ((status == 0)) && log "Accepted the goldens in ${GOLDEN_DIR#"$REPO_ROOT/"}; review and commit them"
  fi
  return "$status"
}

main() {
  parse_arguments "$@"
  trap cleanup EXIT
  trap 'exit 130' INT TERM

  local run_started simulators=() platform available prepared=""
  run_started="$(now)"
  run_dir="$(mktemp -d "${TMPDIR:-/tmp}/catalog-screenshots.XXXXXX")"
  if [[ "$skip_build" == true ]]; then
    [[ -x "$REPORT_TOOL" ]] || build_frame_tool
  else
    build
  fi

  if wants iphone; then
    iphone_udid="$(device_udid "$IPHONE_NAME")"
    simulators+=(iphone)
  fi
  if wants ipad; then simulators+=(ipad); fi
  if ((${#simulators[@]} > 0)); then [[ -d "$SIM_APP" ]] || fail "no simulator build at $SIM_APP; run without --skip-build"; fi

  if wants macos; then
    available="$(mac_page_ids)"
  else
    prepared="${simulators[0]}"
    prepare_simulator "$prepared"
    available="$(simulator_page_ids "$(udid_for "$prepared")")"
  fi
  [[ -n "$available" ]] || fail "the app listed no pages"
  resolve_page_ids "$available"
  validate_screens
  log "Capturing $(shot_count) shots per platform ($platforms) into $out_dir"

  local capture_failed=0 mac_pid=""
  if wants macos; then
    capture_platform macos &
    mac_pid=$!
    job_pids=("$mac_pid")
  fi
  for platform in "${simulators[@]+"${simulators[@]}"}"; do
    [[ "$platform" == "$prepared" ]] || prepare_simulator "$platform"
    capture_platform "$platform" || capture_failed=1
    release_simulator "$platform"
  done
  if [[ -n "$mac_pid" ]]; then
    wait "$mac_pid" || capture_failed=1
    job_pids=()
  fi
  reboot_kept_iphone

  log ""
  [[ -f "$run_dir/summary" ]] && cat "$run_dir/summary"
  log "Total: $(elapsed "$run_started")s"
  if [[ -s "$run_dir/failures" ]]; then
    printf 'Failed shots (%d): %s\n' "$(wc -l <"$run_dir/failures" | tr -d ' ')" "$(tr '\n' ' ' <"$run_dir/failures")" >&2
    exit 1
  fi
  ((capture_failed == 0)) || return 1
  if [[ -n "$golden" ]]; then check_goldens "$golden"; fi
}

main "$@"
