# Hardware checklist: Shadow Accrue on iPhone, iPad and Mac

Checks that need a signed build on real devices. The UI-test flows in `Apps/Accrue/UITests` run on simulators against in-memory or temporary vaults
with sync off and scripted answers, so they replace no row below. The app's tests (`tuist test Accrue`) cover its models with fakes and `AccrueKit`
covers the core. Rows marked "two devices" cannot be done by one.

Write the result of each check in its last column (pass, fail, or what happened instead), and note anything unexpected below the table.

| Run | Value |
| --- | ----- |
| Date | |
| Commit | |
| iPhone (model and iOS version) | |
| iPad (model and iPadOS version) | |
| Mac (model and macOS version) | |

## Record of runs

No run has been recorded yet.

| Date | Commit | Sections run | Failed or skipped rows |
| ---- | ------ | ------------ | ---------------------- |
| | | | |

## 1. Signed build

Needs an Apple Developer team with iCloud for `com.shadow.apps.accrue`, the container `iCloud.com.shadow.apps.accrue` with the `VaultObject` record
type (see `release-checklist.md`), and two devices on one Apple Account.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 1.1 | Export `TUIST_DEVELOPMENT_TEAM`, run `mise run bootstrap`, build and install on each device. | Builds sign and install with no manual entitlement or Info.plist edits. | |
| 1.2 | Look at the icon and name on the home screen (light, dark, tinted) and in the Mac's Dock. | Stacks of coins on indigo; "Shadow Accrue". | |

## 2. First run

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 2.1 | Launch, read the welcome, tap Try the Demo, then Leave Demo. | The demo opens sample months; leaving returns to setup with nothing kept. | |
| 2.2 | Set up: Continue Without Sync, a currency, a monthly limit. | Overview opens with that currency's budget at that limit. | |
| 2.3 | Relaunch. | Setup does not come back. | |

## 3. Money

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 3.1 | On the iPhone, log an expense from the round button on Overview and Expenses, and hold it to log a preset. | One toast above the tab bar of that tab, with Undo; the button and the tab bar hide on a pushed screen. | |
| 3.2 | Add a budget in a second currency, log an expense in it, then one in airplane mode. | Both save at the amount typed, and Overview shows both currencies. | |
| 3.3 | Add a subscription due today, then confirm its charge from Overview. | It leaves "Waiting for you", appears as an expense, and the next due date moves on. | |
| 3.4 | Leave the app open past midnight, then past the end of a month. | Today and the month change without a relaunch; the ended month closes once and what was left becomes savings. | |
| 3.5 | Change the device's time zone. | Today follows the device; expenses already logged keep their dates. | |
| 3.6 | On the Mac, use ⌘1 to ⌘5 and ⌥⌘E, ⌥⌘B, ⌥⌘U, ⌥⌘G with two windows open. | Only the front window moves; adds open in it. | |
| 3.7 | Rotate and resize the iPad between a wide and a narrow window while a detail is open. | The place is kept between the sidebar and the tabs. | |
| 3.8 | Delete an expense that has a refund, then undo. Confirm a subscription's charge, then undo. | The expense returns with its refund and history; the charge's expense is gone and the charge is due again. | |
| 3.9 | On the iPad, open an expense, then choose each other section in the sidebar. | Every section shows its content at once, never a lasting spinner. | |

## 4. Sync (two devices)

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 4.1 | Turn on iCloud sync on one device and join from the other on setup's first step. | The second device receives the vault and skips the budget steps. | |
| 4.2 | Log on each device, and edit one expense on both while offline. | Both arrive; the later edit of each field wins. | |
| 4.3 | Let a month end with both devices offline, open both, then go online. | One close and one savings deposit remain. | |
| 4.4 | Show the vault key's QR code on one device and scan it with the other's camera. | The key is accepted; the words are hidden while the app is inactive. | |

## 5. Receipts, Ask and reminders

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 5.1 | Photograph a receipt without a provider connected, then with one. | The photo attaches either way; with a provider and consent the form is filled in for review. | |
| 5.2 | Ask a question, deny consent, then ask again and allow it. | Nothing is sent before consent; the answer then arrives. | |
| 5.3 | Set a nightly question and open the app the next day. | One answer for the night, on one device only. | |
| 5.4 | Turn on reminders and set one on a subscription due tomorrow. | One notification at 9 in the morning, and none on a device where reminders are off. | |
| 5.5 | On a new install, save a subscription due within a week with Remind Me on. | No system prompt appears by itself; Overview shows a card, and the system asks only from its button. | |

## 6. Data

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 6.1 | Export everything, then restore it on a freshly installed device. | Expenses, budgets, savings and receipt photos match. | |
| 6.2 | Export the CSV and open it in Numbers. | Amounts, dates and accents are right. | |
| 6.3 | Delete the vault on one synced device. | It returns to setup; the other device keeps its data. | |

## 7. Accessibility

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 7.1 | Walk every screen with VoiceOver and at the largest text size. | Nothing is cut off or unlabelled; charts read as values. | |
