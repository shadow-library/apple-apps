#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly REPO_ROOT
readonly WORKSPACE="$REPO_ROOT/ShadowLibrary.xcworkspace"
readonly OUTPUT_ROOT="$REPO_ROOT/release-builds"
readonly ARCHIVES_ROOT="$HOME/Library/Developer/Xcode/Archives"
readonly SHIPPING_APPS="Reader Accrue NovelForge Folio"
readonly PROFILES_ROOT="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
readonly DEFAULT_TEAM=FT4G63DT7K
readonly TEAM_PATTERN='^[A-Z0-9]{10}$'
readonly VERSION_PATTERN='^[0-9]+(\.[0-9]+){0,2}$'

app=""
team="$DEFAULT_TEAM"
marketing_version="${TUIST_MARKETING_VERSION:-1.0.0}"
build_number="${TUIST_BUILD_NUMBER:-}"
encryption="${TUIST_USES_NON_EXEMPT_ENCRYPTION:-}"
upload=false
install=false
register_device=false
allow_dirty=false
dry_run=false
generated=false
bank_message_pilot=0

usage() {
  cat <<EOF
Archive an app's Release build for iPhone and iPad and export it signed for App Store Connect, ready for TestFlight, or install it on this Mac.

Usage: mise upload-<app>     Upload to TestFlight, declaring only exempt encryption
       mise install-<app>    Put the app in this Mac's Applications folder and open it
       mise run release:ios -- --app <App> [options]

The workspace is generated with the store-build variables (README, Store builds) for this one archive and generated again afterwards with the
environment you started with, so the development build comes back. The archive goes to Xcode's Archives folder, where Organizer lists it; the
exported .ipa goes to release-builds/<App>/<version>-<build>/.

Options:
  --app <App>                  Reader, Accrue, NovelForge or Folio
  --team <TEAM_ID>             The team that signs the build (default: $DEFAULT_TEAM; TUIST_DEVELOPMENT_TEAM is not read, so a team
                               exported for development builds never signs a store build)
  --version <x.y.z>            Marketing version App Store Connect shows (default: TUIST_MARKETING_VERSION, else 1.0.0)
  --build <n[.n[.n]]>          Build number, higher than every earlier upload of the version (default: TUIST_BUILD_NUMBER, else the UTC
                               date and minute of the day as YYYYMMDD.M, which only grows and has no leading zeros)
  --encryption true|false      Written as ITSAppUsesNonExemptEncryption (default: TUIST_USES_NON_EXEMPT_ENCRYPTION). Left out, App Store
                               Connect asks the export-compliance question before the build can be tested. It refuses true without the
                               compliance code Apple gives for approved documents, which no build carries yet
  --upload                     Upload to App Store Connect instead of only exporting the .ipa
  --install                    Build for this Mac instead, signed for development, and replace the copy in Applications. It uses iCloud's
                               production environment, as TestFlight builds do, and takes a checkout with uncommitted changes. The first
                               time, it builds once more to register this Mac with the team
  --bank-message-pilot         Include Accrue’s bank message import in an internal-only TestFlight build
  --register-device            First build once for the iPhone connected to this Mac, which registers it with the team. Automatic signing
                               archives with a development profile, which Apple issues only once the team has a registered device
  --allow-dirty                Build even when the checkout has uncommitted changes
  --dry-run                    Check the options and print the steps without running them
  -h, --help                   Show this help

Signing is automatic: the team's account must be signed in under Xcode > Settings > Accounts, or an App Store Connect API key given through
ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID. Uploading needs the app's record in App Store Connect first (Docs/release-checklist.md).
EOF
}

fail() {
  printf 'error: %s\n' "$1" >&2
  exit 1
}

step() {
  printf '\n==> %s\n' "$1"
}

run() {
  if $dry_run; then
    printf '  $'
    printf ' %q' "$@"
    printf '\n'
    return 0
  fi
  "$@"
}

parse() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --app) app="${2:-}"; shift 2 ;;
    --team) team="${2:-}"; shift 2 ;;
    --version) marketing_version="${2:-}"; shift 2 ;;
    --build) build_number="${2:-}"; shift 2 ;;
    --encryption) encryption="${2:-}"; shift 2 ;;
    --upload) upload=true; shift ;;
    --install) install=true; allow_dirty=true; shift ;;
    --bank-message-pilot) bank_message_pilot=1; shift ;;
    --register-device) register_device=true; shift ;;
    --allow-dirty) allow_dirty=true; shift ;;
    --dry-run) dry_run=true; shift ;;
    -h | --help) usage; exit 0 ;;
    *) fail "unknown option '$1' (see --help)" ;;
    esac
  done
}

validate() {
  [[ -n "$app" ]] || fail "--app is required: one of $SHIPPING_APPS"
  [[ " $SHIPPING_APPS " == *" $app "* ]] || fail "--app must be one of $SHIPPING_APPS, not '$app'"
  ! $install || ! $upload || fail "--install and --upload cannot be combined"
  ! $install || ! $register_device || fail "--register-device is for an iPhone build; --install registers this Mac by itself"
  [[ "$bank_message_pilot" == 0 || "$app" == Accrue ]] || fail "--bank-message-pilot requires --app Accrue"
  [[ "$team" =~ $TEAM_PATTERN ]] || fail "--team must be ten capital letters and digits, not '$team'"
  [[ -n "$build_number" ]] || build_number="$(date -u +%Y%m%d).$((10#$(date -u +%H) * 60 + 10#$(date -u +%M)))"
  [[ "$marketing_version" =~ $VERSION_PATTERN ]] || fail "--version must be one to three period-separated integers, not '$marketing_version'"
  [[ "$build_number" =~ $VERSION_PATTERN ]] || fail "--build must be one to three period-separated integers, not '$build_number'"
  case "$encryption" in
  "" | true | false) ;;
  *) fail "--encryption must be true or false, not '$encryption'" ;;
  esac
  if [[ -n "${ASC_KEY_PATH:-}${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}" ]]; then
    [[ -n "${ASC_KEY_PATH:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]] || fail "an API key needs all of ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID"
    [[ -f "$ASC_KEY_PATH" ]] || fail "ASC_KEY_PATH names no file: $ASC_KEY_PATH"
  fi
  [[ -z "${CONFIGURATION:-}${XCODE_XCCONFIG_FILE:-}" ]] || fail "CONFIGURATION or XCODE_XCCONFIG_FILE is set in the environment and would change the archive"
  command -v tuist >/dev/null || fail "tuist is not on the PATH; run this through mise (mise run release:ios)"
  command -v xcodebuild >/dev/null || fail "xcodebuild is not on the PATH"
  if ! $allow_dirty && [[ -n "$(git -C "$REPO_ROOT" status --porcelain)" ]]; then
    fail "the checkout has uncommitted changes, so the build would match no commit; commit them or pass --allow-dirty"
  fi
}

authentication() {
  [[ -n "${ASC_KEY_PATH:-}" ]] || return 0
  printf '%s\n' -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
}

logged() {
  local log="$1"
  shift
  if $dry_run; then
    run "$@"
    return 0
  fi
  "$@" >>"$log" 2>&1 || fail "$1 failed; see $log
$(grep -E 'error' "$log" | tail -n 15)
$(signing_hint "$log")"
}

restore_workspace() {
  local status=$?
  if $generated; then
    step "Generating the development workspace again"
    tuist generate --no-open >>"$output_dir/generate.log" 2>&1 ||
      printf 'warning: run mise run bootstrap to restore the development workspace (see %s)\n' "$output_dir/generate.log" >&2
  fi
  exit "$status"
}

generate() {
  step "Generating $app $marketing_version ($build_number) for team $team"
  run mkdir -p "$output_dir"
  $dry_run || generated=true
  local variables=(TUIST_DEVELOPMENT_TEAM="$team" TUIST_MARKETING_VERSION="$marketing_version" TUIST_BUILD_NUMBER="$build_number"
    TUIST_USES_NON_EXEMPT_ENCRYPTION="$encryption" TUIST_UNRESTRICTED= TUIST_ACCRUE_BANK_MESSAGES="$bank_message_pilot")
  logged "$output_dir/generate.log" env "${variables[@]}" tuist install
  logged "$output_dir/generate.log" env "${variables[@]}" tuist generate --no-open
}

signing_hint() {
  local log="$1"
  if grep -q 'App record with bundle identifier' "$log"; then
    printf '%s\n' "App Store Connect has no app with this bundle identifier yet. Create it under Apps > + > New App at https://appstoreconnect.apple.com
(platform iOS, the bundle ID $(plutil -extract CFBundleIdentifier raw -o - "$archive_path/Products/Applications/$app.app/Info.plist" 2>/dev/null || printf 'above'),
an App Store name nobody else uses), then run this again. The archive is kept and can also be uploaded from Xcode's Organizer."
  elif grep -q 'its private key is not installed in your keychain' "$log"; then
    printf '%s\n' "The team has an Apple Development certificate for this Mac whose private key is not in this keychain, so Xcode cannot make the
development profile. In Xcode > Settings > Accounts, select the team, click Manage Certificates, and revoke the one marked Not in Keychain
(or revoke it under Certificates at https://developer.apple.com/account/resources/certificates/list). Revoking a development certificate does
not touch TestFlight or App Store builds. Then run this again; Xcode makes a new one."
  elif grep -q 'Developer Mode disabled' "$log"; then
    printf '%s\n' "The iPhone has Developer Mode off, so Xcode cannot build for it. Turn it on under Settings > Privacy & Security > Developer Mode (the
iPhone restarts), or skip --register-device and add the iPhone's UDID under Devices at https://developer.apple.com/account/resources/devices/list."
  elif $install && grep -q 'has no devices from which to generate a provisioning profile' "$log"; then
    printf '%s\n' "The team has no registered Mac, and Xcode did not register this one. Add it as a macOS device, with the UDID $(mac_udid), at
https://developer.apple.com/account/resources/devices/list and run this again."
  elif grep -q 'has no devices from which to generate a provisioning profile' "$log"; then
    printf '%s\n' "The team has no registered device yet, and automatic signing needs one to make the development profile it archives with.
Connect and unlock your iPhone and run this again with --register-device, or add its UDID under Devices at
https://developer.apple.com/account/resources/devices/list."
  elif grep -qE 'No Accounts|not signed in|No account for team' "$log"; then
    printf '%s\n' "Sign in to the team's Apple ID under Xcode > Settings > Accounts, or give an App Store Connect API key (see --help)."
  fi
}

connected_iphone() {
  local list
  list="$(mktemp)"
  xcrun devicectl list devices --json-output "$list" >/dev/null 2>&1 || true
  local index=0 udid
  while udid="$(plutil -extract "result.devices.$index.hardwareProperties.udid" raw -o - "$list" 2>/dev/null)"; do
    local reality platform pairing
    reality="$(plutil -extract "result.devices.$index.hardwareProperties.reality" raw -o - "$list" 2>/dev/null || true)"
    platform="$(plutil -extract "result.devices.$index.hardwareProperties.platform" raw -o - "$list" 2>/dev/null || true)"
    pairing="$(plutil -extract "result.devices.$index.connectionProperties.pairingState" raw -o - "$list" 2>/dev/null || true)"
    if [[ "$reality" != simulated && "$platform" == iOS && "$pairing" == paired ]]; then
      rm -f "$list"
      printf '%s\n' "$udid"
      return 0
    fi
    index=$((index + 1))
  done
  rm -f "$list"
  return 1
}

mac_udid() {
  system_profiler SPHardwareDataType | awk -F': ' '/Provisioning UDID/ { print $2 }'
}

mac_is_registered() {
  local udid profile details
  udid="$(mac_udid)"
  [[ -n "$udid" ]] || return 1
  for profile in "$PROFILES_ROOT"/*.provisionprofile; do
    [[ -f "$profile" ]] || continue
    details="$(security cms -D -i "$profile" 2>/dev/null)" || continue
    [[ "$details" != *"<string>$team</string>"* || "$details" != *"<string>$udid</string>"* ]] || return 0
  done
  return 1
}

# Archiving builds for any Mac, so only a build for this one registers it.
register() {
  local destination
  if $install; then
    ! mac_is_registered || return 0
    step "Registering this Mac with team $team"
    destination="platform=macOS,arch=$(uname -m)"
  elif $register_device; then
    step "Registering the connected iPhone with team $team"
    local udid
    udid="$(connected_iphone)" || fail "no paired iPhone is connected; connect and unlock it, trust this Mac, and run again"
    printf '  %s\n' "$udid"
    destination="id=$udid"
  else
    return 0
  fi
  run rm -f "$output_dir/register.log"
  local auth=()
  while IFS= read -r line; do auth+=("$line"); done < <(authentication)
  logged "$output_dir/register.log" xcodebuild build -workspace "$WORKSPACE" -scheme "$app" -configuration Release -destination "$destination" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration ${auth[@]+"${auth[@]}"}
}

archive() {
  local destination='generic/platform=iOS' auth=()
  while IFS= read -r line; do auth+=("$line"); done < <(authentication)
  if $install; then
    destination="platform=macOS,arch=$(uname -m)"
    run rm -rf "$archive_path"
  fi
  step "Archiving $app for $destination (Release) to $archive_path"
  run mkdir -p "$(dirname "$archive_path")"
  if $dry_run; then
    run xcodebuild archive -workspace "$WORKSPACE" -scheme "$app" -configuration Release -destination "$destination" \
      -archivePath "$archive_path" -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}
    return 0
  fi
  xcodebuild archive -workspace "$WORKSPACE" -scheme "$app" -configuration Release -destination "$destination" \
    -archivePath "$archive_path" -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} >"$output_dir/archive.log" 2>&1 ||
    fail "the archive failed; the last lines of $output_dir/archive.log:
$(grep -E 'error:|BUILD FAILED|ARCHIVE FAILED' "$output_dir/archive.log" | tail -n 15)
$(signing_hint "$output_dir/archive.log")"
}

check_archive() {
  $dry_run && return 0
  step "Checking the archived app"
  local info="$archive_path/Products/Applications"
  local bundle
  bundle="$(find "$info" -maxdepth 1 -name '*.app' -print -quit)"
  [[ -n "$bundle" ]] || fail "the archive holds no app under $info"
  local plist="$bundle/Info.plist" id version build
  ! $install || plist="$bundle/Contents/Info.plist"
  id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")"
  version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
  build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
  [[ "$id" == com.shadow.apps.* ]] || fail "the archive is $id, not the Release com.shadow.apps.<app> id"
  [[ "$version" == "$marketing_version" && "$build" == "$build_number" ]] ||
    fail "the archive is $version ($build), not $marketing_version ($build_number); was the workspace generated with these variables?"
  printf '  %s %s (%s)\n' "$id" "$version" "$build"
}

export_archive() {
  local destination=export
  $upload && destination=upload
  if $install; then step "Signing for this Mac"; else step "Exporting for App Store Connect ($destination)"; fi
  local options="$output_dir/ExportOptions.plist"
  local internal_only=false
  [[ "$bank_message_pilot" == 0 ]] || internal_only=true
  local method="  <key>method</key>
  <string>app-store-connect</string>
  <key>testFlightInternalTestingOnly</key>
  <$internal_only/>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
  <key>uploadSymbols</key>
  <true/>"
  ! $install || method="  <key>method</key>
  <string>debugging</string>
  <key>iCloudContainerEnvironment</key>
  <string>Production</string>"
  if ! $dry_run; then
    cat >"$options" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
$method
  <key>destination</key>
  <string>$destination</string>
  <key>teamID</key>
  <string>$team</string>
  <key>signingStyle</key>
  <string>automatic</string>
</dict>
</plist>
EOF
  fi
  local auth=()
  while IFS= read -r line; do auth+=("$line"); done < <(authentication)
  if $dry_run; then
    run xcodebuild -exportArchive -archivePath "$archive_path" -exportOptionsPlist "$options" -exportPath "$output_dir" \
      -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}
    return 0
  fi
  xcodebuild -exportArchive -archivePath "$archive_path" -exportOptionsPlist "$options" -exportPath "$output_dir" \
    -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} >"$output_dir/export.log" 2>&1 ||
    fail "the export failed; the last lines of $output_dir/export.log:
$(grep -iE -A2 'error' "$output_dir/export.log" | grep -v 'IDEDistribution' | tail -n 15)
$(signing_hint "$output_dir/export.log")"
}

check_export() {
  $dry_run && return 0
  if $upload || $install; then return 0; fi
  step "Checking the exported entitlements"
  local ipa
  ipa="$(find "$output_dir" -maxdepth 1 -name '*.ipa' -print -quit)"
  [[ -n "$ipa" ]] || fail "the export wrote no .ipa to $output_dir"
  local unpacked
  unpacked="$(mktemp -d)"
  unzip -q "$ipa" -d "$unpacked"
  local entitlements
  entitlements="$(codesign -d --entitlements - --xml "$unpacked"/Payload/*.app 2>/dev/null || true)"
  rm -rf "$unpacked"
  if [[ "$entitlements" == *aps-environment* && "$entitlements" != *'<string>production</string>'* ]]; then
    fail "the exported app's aps-environment is not production; the distribution profile did not re-sign it (Docs/release-checklist.md, section 1)"
  fi
  printf '  %s\n' "$ipa"
}

fail_if_running() {
  ! pgrep -qf "^/Applications/[^/]+\.app/Contents/MacOS/$app( |\$)" || fail "quit $app first; it is open from the Applications folder"
}

install_app() {
  $install || return 0
  if $dry_run; then
    step "Replacing the app in Applications and opening it"
    return 0
  fi
  local bundle="$output_dir/$app.app" name target
  [[ -d "$bundle" ]] || fail "the export wrote no $app.app to $output_dir"
  codesign --verify --deep --strict -R="anchor apple generic and certificate leaf[subject.OU] = $team" "$bundle" || fail "the exported app is not signed by team $team"
  local environment
  environment="$(codesign -d --entitlements - --xml "$bundle" 2>/dev/null | plutil -extract 'com\.apple\.developer\.icloud-container-environment' raw -o - - 2>/dev/null || true)"
  [[ "$environment" == Production ]] || fail "the exported app would use iCloud's ${environment:-default} environment, not the one TestFlight builds sync through"
  name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$bundle/Contents/Info.plist")"
  target="/Applications/$name.app"
  if [[ -e "$target" ]]; then
    local held
    held="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)"
    [[ "$held" == com.shadow.apps.* ]] || fail "$target is another app (${held:-no bundle identifier}), so it was left alone"
  fi
  fail_if_running
  step "Installing $target"
  rm -rf "$target"
  ditto "$bundle" "$target"
  rm -rf "$archive_path" "$bundle"
  open "$target"
}

summary() {
  step "Done"
  if $dry_run; then
    printf 'Nothing was run.\n'
    return 0
  fi
  if $install; then
    printf 'Installed %s %s (%s).\n' "$app" "$marketing_version" "$build_number"
    return 0
  fi
  printf 'Archive: %s\n' "$archive_path"
  if $upload; then
    printf 'Uploaded %s %s (%s). App Store Connect processes it for a few minutes; then add it to an internal group under TestFlight.\n' \
      "$app" "$marketing_version" "$build_number"
  else
    printf 'Exported to %s\nUpload the .ipa with Transporter, or open Xcode > Window > Organizer, pick the archive and Distribute App, or run again\nwith --upload.\n' \
      "$output_dir"
  fi
  [[ -n "$encryption" ]] || printf 'ITSAppUsesNonExemptEncryption was left out: App Store Connect asks the export-compliance question before testing.\n'
}

main() {
  cd "$REPO_ROOT"
  parse "$@"
  validate
  output_dir="$OUTPUT_ROOT/$app/$marketing_version-$build_number"
  archive_path="$ARCHIVES_ROOT/$(date +%Y-%m-%d)/$app $marketing_version ($build_number).xcarchive"
  if $install; then
    output_dir="$OUTPUT_ROOT/$app/mac"
    archive_path="$output_dir/$app.xcarchive"
    $dry_run || fail_if_running
  elif [[ -e "$archive_path" ]] && ! $dry_run; then
    fail "an archive of $app $marketing_version ($build_number) already exists: $archive_path"
  fi
  trap restore_workspace EXIT
  generate
  register
  archive
  check_archive
  export_archive
  check_export
  install_app
  summary
}

main "$@"
