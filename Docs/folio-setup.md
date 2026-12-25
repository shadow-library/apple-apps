# Setting up Shadow Folio

How to run Shadow Folio on a Mac, and what each storage needs before it can sync. Local-only use needs none of the accounts below. Section 7 lists what has never run
outside this repository's tests.

## 1. Run it

Needs Xcode 27 and `mise`, like every app here (see Getting started in the README).

```sh
mise run bootstrap
open ShadowLibrary.xcworkspace
```

Pick the scheme `Folio`, then My Mac or a simulator. Without a team the app builds and runs with iCloud, push and the shared keychain group left out: everything
works on that device, and sync offers a folder, S3 and the drives registered in sections 3 and 4.

| Check | Command |
| ----- | ------- |
| Core tests, no workspace needed | `swift test --package-path Packages/FolioKit` |
| Shared modules | `swift test --package-path Packages/ShadowKit` |
| App tests on the Mac | `tuist test Folio --configuration UITest --platform macOS --no-selective-testing --skip-ui-tests` |
| UI flows (takes over mouse and keyboard on the Mac) | `mise run uitest -- --app Folio` |
| Everything static | `mise run lint && mise run lint:graph && mise run check:build-options` |

The icon files were drawn from `Scripts/generate-app-icons.swift` by a stand-in, since the script needs CoreGraphics. Run `mise run icons` once and commit what
changes.

## 2. iCloud

1. `export TUIST_DEVELOPMENT_TEAM=<team id>` and generate again. The iCloud, push, keychain and sandbox entitlements then come from `Project.app(capabilities:)`;
   nothing is added in Xcode.
2. Automatic signing registers the App IDs. Debug runs as `dev.shadow.apps.folio` with the container `iCloud.dev.shadow.apps.folio`, Release as
   `com.shadow.apps.folio` with `iCloud.com.shadow.apps.folio`.
3. A Debug build creates the `VaultObject` record type in its own Development container on the first save. The Release container needs it by hand, once: section 2
   of `release-checklist.md` lists its fields.

Both devices need the same Apple Account with iCloud Drive and iCloud Keychain on, or the recovery phrase to join.

The workspace is in the zone `vault-default` of the private database. One that moved away and came back is in `vault-default-2` (then `-3`, and so on), since
the old zone keeps the earlier copy. The app never deletes that copy; the CloudKit console shows it, and deleting the app's data in the iCloud settings removes
every zone, the one in use too.

## 3. OneDrive

The app signs in as a public client with PKCE. There is no client secret, and none may be created: a secret in an app is not a secret. The client id is public.

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), open App registrations and register an app. Account types: any organizational directory and
   personal Microsoft accounts.
2. Under Authentication, add the platform Mobile and desktop applications with the custom redirect URI `com.shadow.apps.folio://onedrive-sign-in`. Debug builds use
   the same one, since it follows the app's identity and not the running bundle id.
3. Under API permissions, add the delegated Microsoft Graph permissions `Files.ReadWrite.AppFolder` and `offline_access`. The app asks for nothing else, so it can
   only see its own folder, `Apps/<registration name>`.
4. Generate with the Application (client) ID:

   ```sh
   export TUIST_FOLIO_ONE_DRIVE_CLIENT_ID=<client id>
   mise run bootstrap
   ```

Work and school accounts are the uncertain part: an administrator may have to approve the permission, and whether Graph gives a change feed for a folder below the
drive's root has never been tried with one. Test with a personal account first.

Reference: [add a redirect URI](https://learn.microsoft.com/en-us/entra/identity-platform/how-to-add-redirect-uri),
[authorization code flow](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow).

## 4. Google Drive

Also a public client with PKCE and no secret.

1. In the [Google Cloud console](https://console.cloud.google.com), create a project and enable the Google Drive API.
2. Set up the consent screen with the user type External and the single scope `https://www.googleapis.com/auth/drive.appdata`: the hidden app folder and nothing
   else in the drive.
3. Create an OAuth client of type iOS with the bundle id `com.shadow.apps.folio`. The Mac app uses the same client.
4. Generate with its client id, which ends in `.apps.googleusercontent.com`:

   ```sh
   export TUIST_FOLIO_GOOGLE_DRIVE_CLIENT_ID=<client id>
   mise run bootstrap
   ```

While the consent screen is in Testing, only listed test users can sign in, and [Google ends each sign-in after seven days](https://developers.google.com/identity/protocols/oauth2#expiration).
The app then says that you need to sign in again; that is Google's rule and not a fault. Publish the consent screen to production before relying on it.

## 5. Background updates and windows

- **iPhone and iPad.** Leaving the app uploads what is unsent. After that iCloud wakes the app with silent pushes, and every storage is looked at in background
  refreshes (`AppCapability.backgroundRefresh`). iOS decides when those run, from how the app is used, the battery and the network: seldom sooner than 15 minutes
  after the last look, often hours later. It starts none with Background App Refresh turned off in the system settings, in Low Power Mode, or after the owner has
  closed the app in the app switcher. The Simulator refuses to schedule any. No account or team is needed, and Sync Settings says that the system decides.
- **Mac.** The app goes on running when its last window is closed, and goes on syncing as it does with a window open, though macOS slows the
  timers of an app that shows nothing (App Nap), so a change can take some minutes. Quitting ends that after a last upload.
- **iPad windows.** The app takes several windows (`multipleWindows: true` in `Project.swift`). iPhone has one, and shows none of the controls that open another.

Row 5.31 of `hardware-checklist-folio.md` says how to start a refresh from Xcode.

## 6. Build options

| Variable | Meaning when unset |
| -------- | ------------------ |
| `TUIST_DEVELOPMENT_TEAM` | No iCloud, push or shared keychain group |
| `TUIST_FOLIO_ONE_DRIVE_CLIENT_ID` | OneDrive is shown as not available in this build |
| `TUIST_FOLIO_GOOGLE_DRIVE_CLIENT_ID` | Google Drive is shown as not available in this build |

They are read when the workspace is generated, so set all of them every time. The client ids end up in the `ShadowCloudClients` dictionary of the app's Info.plist.
Tokens never do: they stay in this device's keychain, and storage keys and the encryption keys live there too.

## 7. What still needs a Mac, a device or an account

Shadow Folio was written on Linux. Its core and the shared sync modules were built and tested there. The app and its hosted tests were compiled for both platforms and
run there as well, but against hand-written stand-ins for SwiftUI, UIKit and AppKit. Those cannot show that a call exists in Apple's SDK, how a screen looks or how text
input behaves. The UI-test flows were compiled and have never run. `hardware-checklist-folio.md` lists the checks, in the order in which a failure would cost most:

1. The first Xcode build of both platforms, then the hosted app tests.
2. The block editor with a real keyboard, an input method (Japanese or Chinese), VoiceOver and undo.
3. A sync round trip between two devices for each storage you mean to use, then a move from one storage to another. No live account has been used.
