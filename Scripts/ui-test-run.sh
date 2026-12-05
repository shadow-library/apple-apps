#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly REPO_ROOT
# Results live in the main checkout so every worktree shares one lock on the one simulator; one derived-data folder built from two checkouts fails to resolve modules.
RESULTS_ROOT="$(cd "$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd -P)/ui-test-results"
readonly RESULTS_ROOT
CHECKOUT_KEY="$(printf '%s' "$REPO_ROOT" | shasum | cut -c1-8)"
readonly CHECKOUT_KEY
readonly WORKSPACE="$REPO_ROOT/ShadowLibrary.xcworkspace"
readonly REPORTS_ROOT="$RESULTS_ROOT/reports"
readonly DERIVED_DATA="$RESULTS_ROOT/build/derived-data-$CHECKOUT_KEY"
readonly REPORT_PACKAGE="$REPO_ROOT/Scripts/UITestReport"
readonly REPORT_BUILD="$RESULTS_ROOT/build/report-tool-$CHECKOUT_KEY"
readonly LOCK_FILE="$RESULTS_ROOT/run.lock"
readonly BUILD_CONFIGURATION=UITest
readonly CONFIGURATION_RULE="UI tests run only in $BUILD_CONFIGURATION: Release has none of the UI-test isolation, and Debug runs as the developer's dev.shadow.apps.<app>"
readonly SIMULATOR_NAME="iPhone 17"
readonly PAD_DEVICE_TYPE="${SHADOW_UITEST_IPAD:-iPad Pro 11-inch (M5)}"
readonly PAD_NAME_PREFIX="ShadowUITest iPad"
readonly SIMULATOR_RUNTIME_MAJOR=27
readonly MINIMUM_XCODE_MAJOR=27
readonly KEEP_RUNS=10
readonly MAC_COUNTDOWN=10
readonly CANCEL_GRACE=30
readonly TIMED_OUT=142
readonly RUN_ID_PATTERN='^[0-9]{8}-[0-9]{6}-[0-9a-f]{7}$'
readonly TEST_ID_PATTERN='^[A-Z][A-Za-z0-9_]*(/[A-Za-z_][A-Za-z0-9_]*)?$'
readonly FLOW_PATTERN='^[a-z0-9][a-z0-9.-]*$'
readonly CONTENT_SIZES="extra-small small medium large extra-large extra-extra-large extra-extra-extra-large accessibility-medium accessibility-large accessibility-extra-large accessibility-extra-extra-large accessibility-extra-extra-extra-large"
readonly DEFAULT_CONTENT_SIZE=large
readonly AUDIT_BASELINE_PREFIX=audit-baseline

mode="run"
app=""
devices="both"
flows=""
sync="inert"
accept=false
accept_id=""
accept_audit_id=""
appearance=light
content_size="$DEFAULT_CONTENT_SIZE"
against=""
report_run=""
open_report=true
skip_generate=false
timeout=10800
workers=3

app_dir=""
run_dir=""
run_id=""
info_file=""
phone_udid=""
pad_udid=""
booted_here=false
current_device=""
test_status=0
finished=false

usage() {
  cat <<EOF
Run an app's UI-test flows on the iPhone 17 simulator (iOS $SIMULATOR_RUNTIME_MAJOR), a temporary iPad simulator and this Mac, then build a
review report.

Usage: mise run uitest -- --app <App> [options]
       mise run uitest -- --app <App> --accept <run-id>
       mise run uitest -- --app <App> --accept-audit <run-id>
       mise run uitest:report -- --app <App> [--run <run-id>] [--against <run-id>] [--no-open]

Runs always build the $BUILD_CONFIGURATION configuration: Debug, with the app running as test.shadow.apps.<app> so it never shares the owner's container,
defaults or keychain groups. There is no option to change it, and CONFIGURATION or XCODE_XCCONFIG_FILE set in the environment is refused.

Options:
  --app <App>                  App whose <App>UITests (iPhone) and <App>MacUITests (Mac) schemes run, e.g. Memoir
  --device phone|pad|mac|both|all
                               Devices to run on (default: both, the iPhone then the Mac; all adds the iPad between them; one
                               device at a time, never in parallel). The iPad runs only the flows that name it (devices: [.pad])
  --flows <id|tag>[,...]       Run only some flows. An entry that starts with a capital letter is a test identifier
                               (Suite or Suite/testName) and becomes -only-testing:<scheme>/<entry>; any other entry is a
                               flow id or tag, passed to the flows as SHADOW_UITEST_FLOWS
  --sync inert                 Sync mode (default: inert). cloudkit arrives with task C1
  --appearance light|dark      The run's appearance (default: light): the simulators' setting, and every flow whose launch names
                               none. A dark run is compared with, and accepted as, its own baseline (accepted-dark)
  --content-size <size>        The simulators' text size (default: $DEFAULT_CONTENT_SIZE), such as
                               accessibility-extra-extra-extra-large; the Mac has none. Another size is compared with, and
                               accepted as, its own baseline
  --accept [<run-id>]          Without an id: make this run the accepted run once it has finished.
                               With an id: make that existing run the accepted run and exit without testing. A run in
                               another appearance or text size becomes that variant's accepted run
  --accept-audit <run-id>      Record the accessibility-audit issues of every flow that run audited in the app's audit baseline
                               (Apps/<App>/UITests/${AUDIT_BASELINE_PREFIX}[-<variant>].json, committed), keeping the flows it did not
                               run, and exit without testing
  --against <run-id>           Compare with this run instead of the accepted one
  --run <run-id>               uitest:report only: the run to rebuild (default: latest)
  --skip-generate              Reuse the generated workspace instead of running mise run bootstrap first
  --workers <n>                iPhone flows run on n temporary clones of the simulator at once (default: $workers; 1 runs
                               them one at a time on the simulator itself). Xcode hands out whole suites, deletes the
                               clones afterwards, and the Mac always runs one flow at a time
  --timeout <seconds>          Limit for each device's xcodebuild run (default: $timeout). On expiry xcodebuild is
                               interrupted, given ${CANCEL_GRACE}s to write its result bundle, then killed
  --no-open                    Do not open the report when it is built
  -h, --help                   Show this help

Output (contract K4): ui-test-results/reports/<app>/<run-id>/ with index.html, manifest.json, shots/, video/,
result-<device>.xcresult and logs/, plus the accepted and latest links. A run id is YYYYMMDD-HHMMSS-<sha7>; a dirty tree
is recorded in the report. An app's first whole run that passed becomes its accepted run by itself: it finished setup, was
not interrupted, ran every flow (no --flows) on every device it asked for and none failed; any other run is accepted only
with --accept. The last $KEEP_RUNS runs and every accepted one are kept; older runs listed in runs.txt are deleted. When
Apps/<App>/UITests/$AUDIT_BASELINE_PREFIX.json (or the variant's file) exists, an audit issue it does not accept fails the run
(the audit gate) once the report is built. The report is built even when the build or a test fails, and the script exits
with the tests' status. Runs take turns through a lock on ui-test-results/run.lock, since they share the simulator.
ui-test-results/ is gitignored and sits in the main checkout, shared by its worktrees. Each checkout (worktree) builds
into its own ui-test-results/build/derived-data-<checkout key> and build/report-tool-<checkout key>, the key being the
first 8 hex digits of the SHA-1 of the checkout's physical path ($CHECKOUT_KEY here).

The $SIMULATOR_NAME simulator is erased at the start of every inert run, so anything on it is lost. A run refuses to start
while it is booted (something else is using it). It is booted with a 9:41 status bar, full battery, Wi-Fi, the run's
appearance and text size, and shut down afterwards. The iPad is a new $PAD_DEVICE_TYPE simulator (SHADOW_UITEST_IPAD
names another device type) on the newest iOS $SIMULATOR_RUNTIME_MAJOR runtime, booted only after the iPhone is shut down, run
with one worker and deleted when its run ends; one a killed run left is deleted at the next run's start. The Mac run takes
over the mouse and keyboard and needs UI automation authorised once:
sudo automationmodetool enable-automationmode-without-authentication
simctl, xcodebuild and the Mac run need the window server and CoreSimulator: run outside any command sandbox.
EOF
}

log() { printf '%s\n' "$*"; }
fail() {
  printf 'error: %s\n' "$*" >&2
  exit 2
}
utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
info() { printf '%s=%s\n' "$1" "$2" >>"$info_file"; }

refuse_other_configurations() {
  local name
  for name in CONFIGURATION XCODE_XCCONFIG_FILE; do
    [[ -z "${!name:-}" ]] || fail "$name is set, which could change the build configuration. $CONFIGURATION_RULE. Unset it and try again"
  done
}

parse_arguments() {
  refuse_other_configurations
  if (($# > 0)); then
    case "$1" in
      run | report) mode="$1"; shift ;;
    esac
  fi
  while (($# > 0)); do
    case "$1" in
      --app) app="${2:?--app needs a value}"; shift 2 ;;
      --device) devices="${2:?--device needs a value}"; shift 2 ;;
      --flows) flows="${2:?--flows needs a value}"; shift 2 ;;
      --sync) sync="${2:?--sync needs a value}"; shift 2 ;;
      --accept)
        accept=true
        if (($# > 1)) && [[ "$2" != --* ]]; then accept_id="$2"; shift; fi
        shift
        ;;
      --accept-audit) accept_audit_id="${2:?--accept-audit needs a run id}"; shift 2 ;;
      --appearance) appearance="${2:?--appearance needs a value}"; shift 2 ;;
      --content-size) content_size="${2:?--content-size needs a value}"; shift 2 ;;
      --against) against="${2:?--against needs a value}"; shift 2 ;;
      --run) report_run="${2:?--run needs a value}"; shift 2 ;;
      --skip-generate) skip_generate=true; shift ;;
      --timeout) timeout="${2:?--timeout needs a value}"; shift 2 ;;
      --workers) workers="${2:?--workers needs a value}"; shift 2 ;;
      --no-open) open_report=false; shift ;;
      -h | --help) usage; exit 0 ;;
      -configuration | --configuration | --configuration=* | -configuration=*) fail "$CONFIGURATION_RULE" ;;
      --) shift ;;
      *) fail "unknown option '$1' (see --help)" ;;
    esac
  done

  [[ -n "$app" ]] || fail "--app is required (see --help)"
  [[ "$app" =~ ^[A-Z][A-Za-z0-9]*$ ]] || fail "invalid app name '$app' (expected PascalCase, e.g. Memoir)"
  case "$devices" in
    phone | pad | mac) ;;
    both) devices="phone mac" ;;
    all) devices="phone pad mac" ;;
    *) fail "unknown device '$devices' (expected phone, pad, mac, both or all)" ;;
  esac
  case "$appearance" in
    light | dark) ;;
    *) fail "unknown appearance '$appearance' (expected light or dark)" ;;
  esac
  [[ " $CONTENT_SIZES " == *" $content_size "* ]] || fail "unknown text size '$content_size' (expected one of: $CONTENT_SIZES)"
  case "$sync" in
    inert) ;;
    cloudkit | cloudkit-paused) fail "--sync $sync is not available yet: CloudKit runs arrive with task C1" ;;
    *) fail "unknown sync mode '$sync' (expected inert)" ;;
  esac
  [[ "$timeout" =~ ^[1-9][0-9]*$ ]] || fail "--timeout needs a whole number of seconds"
  [[ "$workers" =~ ^[1-9][0-9]?$ ]] || fail "--workers needs a whole number from 1 to 99"
  local id
  for id in "$accept_id" "$accept_audit_id" "$against" "$report_run"; do
    [[ -z "$id" || "$id" =~ $RUN_ID_PATTERN || "$id" == latest ]] || fail "'$id' is not a run id (YYYYMMDD-HHMMSS-<sha7>)"
  done
  local entry
  while IFS= read -r entry; do
    [[ "$entry" =~ $TEST_ID_PATTERN || "$entry" =~ $FLOW_PATTERN ]] || fail "invalid --flows entry '$entry' (a flow id, a tag or Suite/testName)"
  done < <(flow_entries)
  app_dir="$REPORTS_ROOT/$(printf '%s' "$app" | tr '[:upper:]' '[:lower:]')"
}

flow_entries() {
  local -a entries=()
  [[ -n "$flows" ]] || return 0
  IFS=, read -ra entries <<<"$flows"
  ((${#entries[@]} > 0)) || return 0
  printf '%s\n' "${entries[@]}"
}

wants() { [[ " $devices " == *" $1 "* ]]; }

link_target() { if [[ -L "$1" ]]; then basename "$(readlink "$1")"; fi; }

# The default light, large run has no variant; any other appearance or text size is compared with and accepted as its own.
variant_of() {
  local look="$1" size="$2" parts=()
  [[ "$look" == light || -z "$look" ]] || parts+=("$look")
  [[ "$size" == "$DEFAULT_CONTENT_SIZE" || -z "$size" ]] || parts+=("$size")
  local IFS=-
  printf '%s' "${parts[*]-}"
}

suffixed() { if [[ -n "$2" ]]; then printf '%s-%s' "$1" "$2"; else printf '%s' "$1"; fi; }

run_variant() {
  local look size
  look="$(sed -n 's/^appearance=//p' "$app_dir/$1/run-info.txt" 2>/dev/null | tail -1)"
  size="$(sed -n 's/^contentSize=//p' "$app_dir/$1/run-info.txt" 2>/dev/null | tail -1)"
  variant_of "$look" "$size"
}

audit_baseline() { printf '%s/Apps/%s/UITests/%s.json' "$REPO_ROOT" "$app" "$(suffixed "$AUDIT_BASELINE_PREFIX" "$1")"; }

existing_run() {
  local id="$1"
  [[ "$id" == latest ]] && id="$(link_target "$app_dir/latest")"
  [[ -n "$id" ]] || fail "no runs yet for $app"
  [[ "$id" =~ $RUN_ID_PATTERN ]] || fail "'$id' is not a run id"
  [[ -d "$app_dir/$id" && ! -L "$app_dir/$id" ]] || fail "no run $id in ${app_dir#"$REPO_ROOT/"}"
  printf '%s' "$id"
}

build_report_tool() {
  log "Building the report tool..."
  mkdir -p "$REPORT_BUILD"
  swift build -c release --package-path "$REPORT_PACKAGE" --scratch-path "$REPORT_BUILD" --product uitest-report >"$REPORT_BUILD/build.log" 2>&1 ||
    fail "the report tool did not build, see ${REPORT_BUILD#"$REPO_ROOT/"}/build.log"
}

report_tool() { "$REPORT_BUILD/release/uitest-report" "$@"; }

hold_lock() {
  [[ "${SHADOW_UITEST_RUNNER_LOCKED:-}" != 1 ]] || return 0
  mkdir -p "$(dirname "$LOCK_FILE")"
  if ! lockf -s -t 0 "$LOCK_FILE" true; then log "Another UI-test run holds ${LOCK_FILE#"$REPO_ROOT/"}; waiting for it to end..."; fi
  SHADOW_UITEST_RUNNER_LOCKED=1 exec lockf -k "$LOCK_FILE" "${BASH_SOURCE[0]}" "$@"
}

build_report() {
  local id="$1" baseline="${2:-}" accept_first="${3:-false}" page link
  link="$(suffixed accepted "$(run_variant "$id")")"
  if ! page="$(report_tool build --run-dir "$app_dir/$id" ${baseline:+--against "$baseline"} --accept-first "$accept_first" --accepted-link "$link")"; then
    printf 'error: the report for %s could not be built\n' "$id" >&2
    return 1
  fi
  log "Report: $page"
  if [[ "$open_report" == true ]]; then open "$page"; fi
}

accept_run() {
  local id="$1" link filter
  link="$(suffixed accepted "$(run_variant "$id")")"
  filter="$(sed -n 's/^flows=//p' "$app_dir/$id/run-info.txt" 2>/dev/null | tail -1)"
  if [[ -n "$filter" ]]; then printf 'warning: %s ran only %s, so later runs compare with those flows alone\n' "$id" "$filter" >&2; fi
  ln -sfn "$id" "$app_dir/$link"
  log "Accepted run for $app ($link): $id"
}

accept_audit() {
  local id baseline
  id="$(existing_run "$1")"
  baseline="$(audit_baseline "$(run_variant "$id")")"
  [[ -f "$app_dir/$id/manifest.json" ]] || fail "run $id has no manifest.json; rebuild its report first (mise run uitest:report -- --app $app --run $id)"
  report_tool audit accept --run-dir "$app_dir/$id" --baseline "$baseline" --app "$app" || fail "could not record run $id in ${baseline#"$REPO_ROOT/"}"
  log "Recorded the audit issues of run $id in ${baseline#"$REPO_ROOT/"}; review and commit it"
}

# The audit gate: an issue the committed baseline does not accept fails the run, so accessibility regressions stop accumulating.
check_audit() {
  local baseline output status=0
  baseline="$(audit_baseline "$(run_variant "$run_id")")"
  if [[ ! -f "$baseline" ]]; then
    log "No audit baseline at ${baseline#"$REPO_ROOT/"}: the audit is not gated (record one with --accept-audit <run-id>)"
    return 0
  fi
  [[ -f "$run_dir/manifest.json" ]] || return 0
  output="$(report_tool audit check --run-dir "$run_dir" --baseline "$baseline")" || status=$?
  [[ -z "$output" ]] || printf '%s\n' "$output" | sed 's/^/  audit: /'
  if ((status == 1)); then
    info auditGate failed
    printf 'error: the accessibility audit found issues %s does not accept (lines marked new); fix them, or record the run with --accept-audit %s\n' \
      "${baseline#"$REPO_ROOT/"}" "$run_id" >&2
    return 1
  fi
  ((status == 0)) || printf 'error: the audit gate could not read the run or %s\n' "${baseline#"$REPO_ROOT/"}" >&2
  return "$status"
}

check_tools() {
  command -v xcodebuild >/dev/null || fail "xcodebuild not found; install Xcode $MINIMUM_XCODE_MAJOR"
  local version major
  version="$(xcodebuild -version | awk 'NR == 1 { print $2 }')"
  major="${version%%.*}"
  if ! [[ "$major" =~ ^[0-9]+$ ]] || ((major < MINIMUM_XCODE_MAJOR)); then fail "Xcode $MINIMUM_XCODE_MAJOR or later is required (found ${version:-none})"; fi
  if wants phone; then resolve_simulator; fi
  if wants pad; then check_pad_type; fi
  if wants mac; then check_mac_automation; fi
}

resolve_simulator() {
  phone_udid="$(xcrun simctl list devices available | awk -v name="$SIMULATOR_NAME" -v major="$SIMULATOR_RUNTIME_MAJOR" '
    /^-- / { in_runtime = ($0 ~ ("^-- iOS " major "\\.")); next }
    in_runtime {
      line = $0
      sub(/^ +/, "", line)
      if (index(line, name " (") == 1 && match(line, /\([0-9A-F-]{36}\)/)) { print substr(line, RSTART + 1, RLENGTH - 2); exit }
    }')"
  [[ -n "$phone_udid" ]] || fail "no '$SIMULATOR_NAME' simulator on an iOS $SIMULATOR_RUNTIME_MAJOR runtime." \
    "Install the runtime (xcodebuild -downloadPlatform iOS) and create the device in Xcode; this script never creates simulators"
  if is_booted; then
    fail "$SIMULATOR_NAME ($phone_udid) is booted, so something else is using it. A run erases it: shut it down yourself" \
      "(xcrun simctl shutdown $phone_udid) once nothing needs it, then try again"
  fi
}

newest_runtime() {
  xcrun simctl list runtimes available | awk -v major="$SIMULATOR_RUNTIME_MAJOR" '
    index($0, "iOS " major ".") == 1 { identifier = $NF }
    END { if (identifier != "") print identifier }'
}

pad_type_identifier() {
  xcrun simctl list devicetypes | awk -v name="$PAD_DEVICE_TYPE" '
    index($0, name " (com.apple.") == 1 { identifier = substr($0, length(name) + 3); sub(/\)$/, "", identifier); print identifier; exit }'
}

check_pad_type() {
  [[ -n "$(pad_type_identifier)" ]] || fail "no simulator device type named '$PAD_DEVICE_TYPE' (SHADOW_UITEST_IPAD)"
  [[ -n "$(newest_runtime)" ]] || fail "no iOS $SIMULATOR_RUNTIME_MAJOR simulator runtime for the iPad"
}

# Only this runner names simulators so, and runs take turns through the lock, so any such simulator is a killed run's leftover.
delete_leftover_pads() {
  local udid
  while IFS= read -r udid; do
    [[ -n "$udid" ]] || continue
    log "Deleting the iPad simulator a killed run left ($udid)..."
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
    xcrun simctl delete "$udid" >/dev/null 2>&1 || true
  done < <(xcrun simctl list devices | awk -v prefix="$PAD_NAME_PREFIX " '
    { line = $0; sub(/^ +/, "", line) }
    index(line, prefix) == 1 && match(line, /\([0-9A-F-]{36}\)/) { print substr(line, RSTART + 1, RLENGTH - 2) }')
}

create_pad() {
  log "Creating and booting a temporary $PAD_DEVICE_TYPE..."
  pad_udid="$(xcrun simctl create "$PAD_NAME_PREFIX $run_id" "$(pad_type_identifier)" "$(newest_runtime)")" || fail "could not create the $PAD_DEVICE_TYPE simulator"
  info pad.simulator "$PAD_DEVICE_TYPE"
  boot_configured "$pad_udid"
}

delete_pad() {
  [[ -n "$pad_udid" ]] || return 0
  xcrun simctl shutdown "$pad_udid" >/dev/null 2>&1 || true
  xcrun simctl delete "$pad_udid" >/dev/null 2>&1 || printf 'warning: could not delete the temporary iPad simulator %s\n' "$pad_udid" >&2
  pad_udid=""
}

check_mac_automation() {
  local status
  local folded
  status="$(automationmodetool 2>&1 || true)"
  folded="$(printf '%s' "$status" | tr '[:upper:]' '[:lower:]')"
  if [[ "$folded" == *"automation mode is enabled"* || "$folded" == *"does not require user authentication"* ]]; then return 0; fi
  printf 'error: macOS UI automation is not authorised for unattended runs:\n%s\n' "$status" >&2
  printf 'Run this once yourself, then try again:\n  sudo automationmodetool enable-automationmode-without-authentication\n' >&2
  exit 2
}

check_schemes() {
  local schemes
  schemes="$(xcodebuild -list -workspace "$WORKSPACE" 2>/dev/null)" || fail "could not list the schemes of $WORKSPACE"
  if wants phone || wants pad; then grep -qx "[[:space:]]*${app}UITests" <<<"$schemes" || fail "no ${app}UITests scheme in the workspace"; fi
  if wants mac; then grep -qx "[[:space:]]*${app}MacUITests" <<<"$schemes" || fail "no ${app}MacUITests scheme in the workspace (Project.app(macUITests: true))"; fi
}

check_against() {
  [[ -n "$against" ]] || return 0
  against="$(existing_run "$against")"
  [[ -f "$app_dir/$against/manifest.json" ]] || fail "run $against has no manifest.json to compare with"
}

create_run() {
  local sha dirty=false id
  sha="$(git -C "$REPO_ROOT" rev-parse HEAD)"
  [[ -z "$(git -C "$REPO_ROOT" status --porcelain)" ]] || dirty=true
  id="$(date +%Y%m%d-%H%M%S)-${sha:0:7}"
  mkdir -p "$app_dir"
  [[ ! -e "$app_dir/$id" ]] || fail "run $id already exists; wait a second and retry"
  mkdir -p "$app_dir/$id/logs"
  printf '%s\n' "$id" >>"$app_dir/runs.txt"
  : >"$app_dir/$id/run-info.txt"
  run_id="$id"
  run_dir="$app_dir/$id"
  info_file="$run_dir/run-info.txt"
  info app "$app"
  info runID "$run_id"
  info sha "$sha"
  info dirty "$dirty"
  info xcode "$(xcodebuild -version | paste -sd ' ' -)"
  info macos "$(sw_vers -productVersion) ($(sw_vers -buildVersion))"
  info startedAt "$(utc_now)"
  info sync "$sync"
  info flows "$flows"
  info devices "${devices// /,}"
  if [[ -n "$(variant_of "$appearance" "$content_size")" ]]; then
    info appearance "$appearance"
    info contentSize "$content_size"
  fi
  if [[ "$dirty" == true ]]; then log "Run $run_id (dirty tree)"; else log "Run $run_id"; fi
}

generate_workspace() {
  [[ "$skip_generate" == true && -d "$WORKSPACE" ]] && return 0
  log "Generating the workspace (mise run bootstrap)..."
  if ! (cd "$REPO_ROOT" && mise run bootstrap) >"$run_dir/logs/bootstrap.log" 2>&1; then
    info setupFailure "mise run bootstrap failed, see logs/bootstrap.log"
    fail "mise run bootstrap failed, see ${run_dir#"$REPO_ROOT/"}/logs/bootstrap.log"
  fi
}

filter_arguments() {
  local scheme="$1" entry
  while IFS= read -r entry; do
    if [[ "$entry" =~ $TEST_ID_PATTERN ]]; then printf '%s\n' "-only-testing:$scheme/$entry"; fi
  done < <(flow_entries)
}

flow_filter() {
  local entry selected=()
  while IFS= read -r entry; do
    if ! [[ "$entry" =~ $TEST_ID_PATTERN ]]; then selected+=("$entry"); fi
  done < <(flow_entries)
  local IFS=,
  printf '%s' "${selected[*]-}"
}

is_booted() { xcrun simctl list devices | grep -F "($phone_udid)" | grep -q "(Booted)"; }

shutdown_simulator() {
  [[ "$booted_here" == true ]] || return 0
  if is_booted; then xcrun simctl shutdown "$phone_udid" >/dev/null 2>&1 || true; fi
  booted_here=false
}

prepare_simulator() {
  log "Erasing and booting $SIMULATOR_NAME..."
  xcrun simctl erase "$phone_udid"
  booted_here=true
  boot_configured "$phone_udid"
}

boot_configured() {
  local udid="$1"
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 \
    --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --operatorName "" >/dev/null
  xcrun simctl ui "$udid" appearance "$appearance"
  xcrun simctl ui "$udid" content_size "$content_size"
  xcrun simctl ui "$udid" increase_contrast disabled
}

warn_mac_takeover() {
  local remaining
  printf '\n%s\n%s\n' "WARNING: the Mac run takes over this Mac's mouse and keyboard until it ends. Leave them alone, and expect" \
    "a notification or another app taking focus to fail a step. Press Ctrl-C now to stop."
  for ((remaining = MAC_COUNTDOWN; remaining > 0; remaining--)); do
    printf '\rStarting in %2ds ' "$remaining"
    sleep 1
  done
  printf '\n'
}

# Own process group: a timeout or Ctrl-C sends SIGINT so xcodebuild cancels and writes its result bundle; SIGKILL follows the grace.
run_bounded() {
  perl -e '
    my ($limit, $grace, $timed_out_status, @command) = @ARGV;
    my $child = fork() // die "fork: $!\n";
    if ($child == 0) { setpgrp(0, 0); exec { $command[0] } @command or exit 127; }
    my $timed_out = 0;
    $SIG{INT} = $SIG{TERM} = sub { kill "INT", -$child };
    $SIG{ALRM} = sub {
      if ($timed_out) { kill "KILL", -$child; return; }
      $timed_out = 1;
      kill "INT", -$child;
      alarm $grace;
    };
    alarm $limit;
    waitpid($child, 0);
    my $status = $?;
    alarm 0;
    exit $timed_out_status if $timed_out;
    exit(($status & 127) ? 128 + ($status & 127) : $status >> 8);
  ' "$@"
}

run_device() {
  local device="$1" scheme destination status filter selected
  local -a only_testing=() parallel=(-parallel-testing-enabled NO)
  local -a environment=(TEST_RUNNER_SHADOW_UITEST_RUN=1 "TEST_RUNNER_SHADOW_UITEST_RUN_ID=$run_id" "TEST_RUNNER_SHADOW_UITEST_APPEARANCE=$appearance")
  [[ "$device" == mac ]] || environment+=("TEST_RUNNER_SHADOW_UITEST_CONTENT_SIZE=$content_size")
  case "$device" in
    phone)
      scheme="${app}UITests"
      destination="platform=iOS Simulator,id=$phone_udid"
      ((workers == 1)) || parallel=(-parallel-testing-enabled YES -parallel-testing-worker-count "$workers")
      ;;
    pad) scheme="${app}UITests"; destination="platform=iOS Simulator,id=$pad_udid" ;;
    mac) scheme="${app}MacUITests"; destination="platform=macOS" ;;
  esac
  while IFS= read -r filter; do only_testing+=("$filter"); done < <(filter_arguments "$scheme")
  selected="$(flow_filter)"
  [[ -z "$selected" ]] || environment+=("TEST_RUNNER_SHADOW_UITEST_FLOWS=$selected")
  current_device="$device"
  info "$device.state" running
  log "Testing $scheme on $device (log: ${run_dir#"$REPO_ROOT/"}/logs/$device-xcodebuild.log)..."
  set +e
  run_bounded "$timeout" "$CANCEL_GRACE" "$TIMED_OUT" env "${environment[@]}" \
    xcodebuild test -workspace "$WORKSPACE" -scheme "$scheme" -configuration "$BUILD_CONFIGURATION" -destination "$destination" -derivedDataPath "$DERIVED_DATA" \
    -resultBundlePath "$run_dir/result-$device.xcresult" "${parallel[@]}" "${only_testing[@]+"${only_testing[@]}"}" 2>&1 |
    {
      trap '' INT
      tee "$run_dir/logs/$device-xcodebuild.log"
    } | {
      trap '' INT
      grep --line-buffered -E "^Test [Cc]ase .* (passed|failed|skipped)|error:|^\*\* " || true
    }
  status="${PIPESTATUS[0]}"
  set -e
  current_device=""
  if [[ "$device" == mac ]] && grep -q "F-launch-no-window" "$run_dir/logs/$device-xcodebuild.log" 2>/dev/null; then
    printf 'error: the app opened no window on the Mac (F-launch-no-window): the flows that failed with it never reached their first step\n' >&2
  fi
  if ((status == TIMED_OUT)); then
    info "$device.state" timed-out
    printf 'error: %s timed out after %ss\n' "$device" "$timeout" >&2
  else
    info "$device.state" finished
    info "$device.exit" "$status"
  fi
  ((test_status != 0)) || test_status="$status"
}

on_interrupt() {
  if [[ -n "$info_file" ]]; then info interrupted true; fi
  if [[ -n "$current_device" && -n "$info_file" ]]; then info "$current_device.state" interrupted; fi
  test_status=130
  exit 130
}

finish() {
  local status=$?
  [[ "$finished" == false ]] || return 0
  finished=true
  trap - INT TERM
  ((test_status != 0)) || test_status="$status"
  shutdown_simulator
  delete_pad
  [[ -n "$run_dir" ]] || exit "$test_status"
  info endedAt "$(utc_now)"
  local had_accepted=false accepted_link
  accepted_link="$app_dir/$(suffixed accepted "$(variant_of "$appearance" "$content_size")")"
  [[ ! -L "$accepted_link" ]] || had_accepted=true
  build_report "$run_id" "$against" true || ((test_status != 0)) || test_status=1
  check_audit || ((test_status != 0)) || test_status=1
  ln -sfn "$run_id" "$app_dir/latest"
  if [[ "$accept" == true ]]; then
    accept_run "$run_id"
  elif [[ "$had_accepted" == false && "$(link_target "$accepted_link")" == "$run_id" ]]; then
    log "Accepted run for $app: $run_id (its first whole run that passed)"
  elif [[ "$had_accepted" == false ]]; then
    log "Not accepted: only a whole run that passed (every flow and device, no failure) becomes the first baseline; accept one with --accept <run-id>"
  fi
  local deleted
  if deleted="$(report_tool prune --app-dir "$app_dir" --keep "$KEEP_RUNS")"; then
    [[ -z "$deleted" ]] || log "Deleted old runs: $(printf '%s' "$deleted" | paste -sd ' ' -)"
  fi
  exit "$test_status"
}

run_tests() {
  if [[ -n "$accept_id" ]]; then
    local id
    id="$(existing_run "$accept_id")"
    accept_run "$id"
    return 0
  fi
  if [[ -n "$accept_audit_id" ]]; then
    build_report_tool
    accept_audit "$accept_audit_id"
    return 0
  fi
  check_tools
  check_against
  build_report_tool
  trap finish EXIT
  trap on_interrupt INT TERM
  create_run
  generate_workspace
  check_schemes
  delete_leftover_pads
  if wants phone; then
    prepare_simulator
    run_device phone
    shutdown_simulator
  fi
  if wants pad; then
    create_pad
    run_device pad
    delete_pad
  fi
  if wants mac; then
    warn_mac_takeover
    run_device mac
  fi
}

rebuild_report() {
  local id
  id="$(existing_run "${report_run:-latest}")"
  check_against
  build_report_tool
  build_report "$id" "$against"
}

parse_arguments "$@"
hold_lock "$@"
case "$mode" in
  run) run_tests ;;
  report) rebuild_report ;;
esac
