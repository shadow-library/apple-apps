# Hardware checklist: Memoir on iPhone, iPad and Mac

Checks that need a signed build on real devices and cannot be simulated: onboarding with sync, the store routes on iCloud and on an unrestricted
provider, Apple Health, local notifications, the document camera and Vision, insights against a real provider, the export sheets, deleting the
vault, the exchange-rates service, and the money features (modules, budgets, refunds, savings and goals, the period closer and the schema floor)
across devices and on a large vault. The package suites (`MemoirKit`, `ShadowKit`) and the Memoir app tests cover the logic with fakes and in-memory stores; this list covers what
only the system does.

Sections 12 to 15 have a Flow column: the id of the UI-test flow that automates the row (`mise run uitest -- --app Memoir --flows <id>`, see the README's UI-test harness), or why none does. Flows run on the iPhone 17 simulator and the Mac with a pinned en_US locale and a launch clock, so a flow-checked row still needs this list for what the flow does not see, which the column names; "Not automated" rows are run by hand. "Needs two devices" rows cannot be done by one process; "not observable" ones show nothing a UI test can read.

Run the sections in order; each one leaves the devices ready for the next. Write the result of each check in its last column (pass, fail, or what
happened instead), and note anything unexpected below the table.

Timings to keep in mind: an app in front uploads 2 seconds after a write and downloads every 45 seconds; a device waiting for the vault's key looks
again every 30 seconds; a Health import reads the last 7 days (a new reader's first sample read reaches back up to a year); at most 60 reminders are
pending at once (iOS keeps 64); a receipt image is at most 3,000 pixels a side and 8 MiB; a blob nothing names is removed from storage 30 days after
it was last named.

The Mac keeps the vault under `~/Library/Containers/com.shadow.apps.memoir/Data/Library/Application Support/com.shadow.apps.memoir/Vaults/`:
`Default/` (main), `Default-activity/` and `Default-health/`.

| Run | Value |
| --- | ----- |
| Date | |
| Commit | |
| iPhone (model and iOS version) | |
| Second iPhone or iPad (model and version) | |
| Mac (model and macOS version) | |
| Sync storage for section 3.2 (S3 or folder) | |
| AI provider | |

## Record of runs

Add a row for every run, so a release can tell what was last checked on devices. No run has been recorded yet.

| Date | Commit | Sections run | Failed or skipped rows |
| ---- | ------ | ------------ | ---------------------- |
| | | | |

## 1. Signed build

Needs an Apple Developer team with HealthKit enabled for `com.shadow.apps.memoir`, the iCloud container `iCloud.com.shadow.apps.memoir`, an iPhone
with a week or more of Health data (steps, active energy, water, weight, resting heart rate, sleep, workouts), a second iOS device, and a Mac.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 1.1 | Export `TUIST_DEVELOPMENT_TEAM`, run `mise run bootstrap`, then build and install Memoir on the iPhone, the second device and the Mac. | Builds sign and install with no manual entitlement or Info.plist edits. | |
| 1.2 | Inspect the iPhone app's `Info.plist` (`plutil -p` on the built `.app`). | `UIBackgroundModes` holds only `remote-notification`; `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription` (the same read-only purpose) and `NSCameraUsageDescription` are there; `ShadowCapabilities` lists `CloudKitContainer`, `PushNotifications`, `SharedKeychainGroup` and `HealthKit` = `YES`. | |
| 1.3 | Inspect the iPhone app's entitlements (`codesign -d --entitlements - Memoir.app`). | `com.apple.developer.healthkit` is present; `com.apple.developer.healthkit.background-delivery` is not. | |
| 1.4 | Inspect the Mac app's `Info.plist` and entitlements. | `ShadowCapabilities.HealthKit` is `NO`; no HealthKit entitlement; the app sandbox is on. | |

## 2. First run and onboarding

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 2.1 | Launch Memoir on the iPhone for the first time, with no sync set up. | Onboarding shows instead of Today; nothing is written until the last step. | |
| 2.2 | Choose the purpose that covers both habits and spending on the first step, then walk the steps (day, home currency, first quest, schedule, strictness, Home's limit, ready); pick a home currency and a time zone other than the device's. | Each step refuses an invalid value inline (a sleep window under 3 or over 14 hours, an anchor without a time, a zero or malformed limit); Ready finishes; Today shows the first quest in the chosen zone's day and Money shows Home with the limit. | |
| 2.3 | Relaunch the app. | Today opens directly; onboarding never comes back. | |
| 2.4 | In Settings, check the home currency. | It is shown and cannot be changed. | |
| 2.5 | Turn sync on with iCloud on the iPhone (Settings, Sync). | The vault is created at iCloud; the indicator reads up to date. | |
| 2.6 | On the second device, launch Memoir for the first time with the same Apple Account. | iCloud attaches on its own; onboarding shows, but Ready waits while sync brings data or the vault's key ("waiting" state). | |
| 2.7 | Give the second device the key (recovery phrase, or the QR exchange with the iPhone). | The first device's data arrives and onboarding gives way to Today with the same quest, zone and home currency; no second first quest exists. | |
| 2.8 | On the Mac, launch and join the same way. | Same as 2.6 and 2.7; the Mac shows the sidebar (Day, Capture, Reflect, Hero, Settings). | |
| 2.9 | Before unlocking the iPhone after a restart, send it a silent push (write on the Mac). Then unlock and open the app. | Nothing crashes; the app opens the vault once the device is unlocked ("Unlock this device to open your data" until then). | |

## 3. Sync routes

### 3.1 iCloud

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 3.1.1 | With Activity off (the default), log a weight with a distinctive value (for example 87.65 kg) and a day of steps on the iPhone. | Both show on the iPhone only; the second device and the Mac never show them. | |
| 3.1.2 | On the Mac, log a weight with another distinctive value. Search the main store: `grep -c '<value>' Default/vault.sqlite*`, then `Default-health/health.sqlite*`. | Zero hits in the main store's files; hits in the health store. | |
| 3.1.3 | In CloudKit Console, list the vault zone's `VaultObject` records by `path`. | No path starts with `stores/health/` or `stores/activity/`. | |
| 3.1.4 | Turn Activity on in Sync Settings on the iPhone. | Steps and workout minutes reach the other devices within a minute; weight and every health-class metric do not. CloudKit now holds `stores/activity/` objects and still no `stores/health/`. | |
| 3.1.5 | Turn Activity off again while the iPhone has activity changes waiting (log steps in airplane mode, turn Activity off, then go online). | Sending activity stops at once (at most one upload in flight lands); the activity records stay on the iPhone; nothing more appears under `stores/activity/`. | |
| 3.1.6 | Check the activity and health store directories' backup flag on the iPhone (Finder or `xattr` on a device backup). | Both are excluded from device backups whether or not Activity syncs. | |

### 3.2 Unrestricted provider (S3 or a folder)

Use a fresh install on a Mac and an iPhone (delete and reinstall Memoir). A first launch attaches iCloud on its own, so either sign those devices
out of iCloud first or disconnect iCloud in Sync Settings before writing anything, and note what the page offers.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 3.2.1 | Turn sync on with S3 on the Mac, create the vault, and join it from the iPhone. | Both devices sync; the indicator reads up to date. | |
| 3.2.2 | Log a weight, steps and a journal entry on the iPhone. | All three reach the Mac. The bucket holds the primary's objects plus `stores/activity/` and `stores/health/` under the key prefix. | |
| 3.2.3 | Write on the Mac while the iPhone is offline, then bring it online. | Every store catches up; the indicator shows attention only for a store that has a problem, naming its data. | |

### 3.3 Moving a routed vault

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 3.3.1 | In Sync Settings on the Mac, look for Move to Another Storage. | It is not offered; the page says the vault syncs stores a move cannot carry yet. | |

## 4. Apple Health

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 4.1 | On the iPhone, open Body & health and turn on Steps. | The system asks for Steps only; the iPhone becomes the vault's reader ("<name> reads Apple Health for this vault"). | |
| 4.2 | Turn on each other metric in turn, allowing some and denying one. | Each asks for its own type; the denied one shows "No Health data yet" with a link to Health settings, and typing a value still works. | |
| 4.3 | Wait for the import, or tap Read Health now. | The last 7 days fill for every allowed metric, matching the Health app's daily totals (steps, energy, water) and latest values (weight, resting heart rate, waist); sleep and workouts in minutes. | |
| 4.4 | Type your own value for a day Health filled. | Your entry shows; after another import it still wins; clearing it brings the Health value back. | |
| 4.5 | Delete a sample in Health, then reopen Memoir. | That day's imported value updates or disappears. | |
| 4.6 | On the second iOS device, turn on a metric. | It asks before taking over ("Read Health on this device instead?"); after Read here instead, the iPhone stops importing at its next import and what it imported stays. | |
| 4.7 | On the Mac, open Body & health. | "Health data is read on your iPhone or iPad."; no prompt. | |
| 4.8 | Lock the reader and wait for a silent push from a write on the Mac. | No Health read happens in the background (background delivery is off); the next unlock and open imports. | |
| 4.9 | Turn every metric off on the reader. | It gives the role up; another device can turn a metric on without a takeover question. | |

## 5. Reminders

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 5.1 | In Settings, Reminders, on each device, check "Remind me on this device". | On by default on the iPhone only; off on the iPad and the Mac. | |
| 5.2 | Give a quest a reminder with a time and a lead on the iPhone. | Permission is asked once, only now (on, and the plan holds a reminder); denying it shows that in Settings. | |
| 5.3 | Allow it and wait for the reminder. | It fires at start minus lead to the minute, in the account's zone, with the quest's name; an untimed quest's reminder fires at the start of the wake window. | |
| 5.4 | Give a subscription a reminder. | It fires at the start of the wake window on the reminder day, with the amount in the subscription's currency. | |
| 5.5 | Run 5.3 across a daylight-saving change in the account's zone (a reminder the morning after, one inside a skipped hour, one inside a repeated hour). | Each fires at its wall-clock time; one in a skipped hour fires at the transition; one in a repeated hour fires at the earlier instant. | |
| 5.6 | Let a reminder fire, then complete that occurrence on the Mac; wait for the iPhone to sync. | The iPhone removes the delivered notification from Notification Center; a later reminder for an occurrence completed elsewhere is withdrawn before it fires. | |
| 5.7 | Reschedule an occurrence to a later minute on another device. | The iPhone's reminder moves to the new minute. | |
| 5.8 | Turn "Remind me on this device" off on the iPhone. | Every pending request is withdrawn; nothing more fires there. | |
| 5.9 | Create more than 60 reminders in the coming days. | At most 60 are pending; Settings says how many the limit leaves out. | |

## 6. Receipts

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 6.1 | On the iPhone, create an expense and add a receipt with the document camera. | VisionKit's document scanner opens; the scanned page is attached upright. | |
| 6.2 | Add one from the photo library and one from Files on the Mac. | Both attach; a large photo is reduced to at most 3,000 pixels a side; the attached file carries no location metadata (check with `exiftool` after exporting). | |
| 6.3 | Read a receipt with no AI provider connected. | Text is recognised on the device; structuring needs a provider and the receipt-text consent, and nothing is sent before both. | |
| 6.4 | Connect a provider (section 7.1), give the receipt-text consent, and read a receipt in the home currency. | Merchant, date, total and category are offered; the form fills only when you accept; only the recognised text was sent (check the provider's request log if it has one). | |
| 6.5 | Read a receipt in a currency the vault has not enabled. | No total is offered and the form's currency does not change. | |
| 6.6 | Save the expense; open it on the second device. | The receipt viewer downloads the photo (progress, then the image); zoom by pinch and double tap; share as `Receipt.jpg`. | |
| 6.7 | Open the receipt on a device that has not got the vault's key yet. | The viewer says this device lacks the key, not that the image is damaged. | |
| 6.8 | Delete the expense. | The receipt goes with it; Undo is not offered for an expense with a receipt. | |

## 7. Insights

### 7.1 Provider and consent

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 7.1.1 | Enter the AI provider key on the iPhone (Settings, AI). Wait a minute and open AI settings on the Mac. | The key reaches the Mac through iCloud Keychain; if not, enter it there and note it. | |
| 7.1.2 | Ask a question on the Ask screen. | The consent sheet asks for the call first; nothing is sent before it is given. | |
| 7.1.3 | With journal and health consent off, ask a question about your mood and your weight. | The answer uses no journal text and no activity or health data. | |
| 7.1.4 | Turn both consents on and ask again. | The answer may cite them; an answer that read health data is stored in the health store and never syncs over iCloud. | |
| 7.1.5 | Cancel a question while it runs, then Ask again. | It stops; asking again starts a new run; costs are listed per answer and against the caps. | |
| 7.1.6 | Tap a suggestion. | It opens the quest builder or the quest; nothing is applied until you save. | |

### 7.2 Nightly question

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 7.2.1 | Set the nightly question to a minute a few minutes ahead, then leave the app in the background past that minute. | Nothing runs in the background. | |
| 7.2.2 | Bring the app to the front. | The night's question runs once, on this device; another device opened later does not run it again. | |
| 7.2.3 | Set the minute to one already past today. | Setting it does not run tonight's question at once. | |

## 8. Export

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 8.1 | On the iPhone, open Settings, Data and privacy, Export, and build the archive. | The screen says the archive is not encrypted; the archive is offered once built. | |
| 8.2 | Tap Save, choose Files, and save it. | The save sheet saves the zip; returning from the sheet keeps the archive (Save and Share still work). | |
| 8.3 | Tap Share and send it to another app (AirDrop to the Mac). | The share sheet receives the zip whole; after it closes the screen still offers the archive. | |
| 8.4 | Unzip it on the Mac. | `memoir-export.json` (format `com.shadow.apps.memoir.export`, version 2, all three stores, this device's weekly review answers) and `receipts/<blob id>.<ext>` for each receipt image this device holds. | |
| 8.5 | Leave the screen, then check the app's temporary folder (Xcode, Devices, download the container). | No archive remains under `tmp/com.shadow.apps.memoir.exports/`. | |
| 8.6 | Build an archive, force-quit the app, restart the phone, and launch Memoir before unlocking (from a notification), then after unlocking. | The leftover archive is removed at the next launch that can reach it; nothing crashes before unlock. | |
| 8.7 | Save an archive with receipts, Health and Activity data to Files, delete the vault (section 9) with sync off, and on onboarding's welcome choose "Restore from an Export…" and pick the archive. | The sheet shows the export's date and version, each store's entries, the receipt images and the counts; nothing changes until Restore. | |
| 8.8 | Restore. | Today shows with the same quests, hero level, coins and streaks as before; Money shows the expenses with their receipt images; Body & health shows the weights and metrics; the journal entry shows its last text; last week's review answers are back. | |
| 8.9 | Turn sync on to new storage (a new folder or S3 prefix), then add this device's data on a second device. | Everything restored arrives on the second device, receipt images included. | |
| 8.10 | On a vault with data, and on a fresh install while sync is bringing another device's data or waiting for the key, look for the restore. | It is not offered; with sync up to date and nothing at the storage it is. | |
| 8.11 | Pick a zip that is not a Memoir export, and an export whose `memoir-export.json` was edited by hand. | Each is refused with a message and a code; the vault stays empty and onboarding stays. | |
| 8.12 | On a fresh install with iCloud signed in, open onboarding at once. | The restore is not offered until sync has looked at iCloud; with nothing there it is offered. | |
| 8.13 | Start a restore of a large export and force-quit the app while it runs; launch again. | Either nothing was restored and the offer is back, or onboarding says the restore didn't finish, holds Create and offers only the erase; after the erase the export restores. | |

## 9. Vault deletion

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 9.1 | On the iPhone, open Settings, Data and privacy, Delete vault. | Two statements, the typed word `DELETE` and a last answer are asked; Stop here clears the statements. | |
| 9.2 | Delete. | An alert says what happened; onboarding shows; every pending and delivered Memoir notification is gone; Settings shows sync off. | |
| 9.3 | Check the other devices and the storage. | They keep every record; iCloud (or S3) still holds the vault's objects, all three stores included; nothing at the provider was deleted. | |
| 9.4 | Check what stays on the iPhone. | The AI provider key, the vault's ring keys and sync credentials stay in the keychain; the Health and notification permissions stay; "Remind me on this device", the weight unit and the Health metric choices are reset. | |
| 9.5 | Turn sync on again to the same storage on the iPhone. | It finds the vault and joins it with the key already held; the data comes back and onboarding gives way. | |

## 10. Team-less build

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 10.1 | Unset `TUIST_DEVELOPMENT_TEAM`, run `mise run bootstrap`, and build the Mac app and the iOS Simulator app. | Both build with no signing team; no iCloud, push, keychain-sharing or HealthKit entitlement is emitted. | |
| 10.2 | Launch the Mac app and complete onboarding. | The vault opens and works on its own; the sync indicator says "Sync needs a signed build". | |
| 10.3 | Open Body & health in the iOS Simulator. | "This build of Memoir can’t read Apple Health. Type your metrics by hand." | |

## 11. Exchange rates

Needs a network and a home currency other than the expenses' (a euro vault spending in kroner, say). Compare each rate with the European Central
Bank's reference rates for that day (`https://api.frankfurter.dev/v2/providers/ecb/rates?date=<day>&base=NOK&quotes=EUR`).

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 11.1 | With Settings, Money, "Fetch exchange rates" on, add an expense in kroner dated a past weekday. | Within seconds its detail shows its euro amount at that day's rate (rounded to eight places) and it joins the month's total under "Show total in EUR"; "Rate pending" goes from its row, which shows only the kroner amount. | |
| 11.2 | Add one dated a Saturday, and one dated today before 16:00 in Frankfurt. | Saturday's converts at Friday's rate at once; today's stays "Rate pending" until the day's rate is published (asked again within the hour while the app is open). | |
| 11.3 | Watch the traffic with a proxy (Proxyman or Charles) while adding one. | Only `GET api.frankfurter.dev/v2/providers/ecb/rates` with `date`, `base` and `quotes` leaves; no amount, note, merchant or vault id. | |
| 11.4 | Turn "Fetch exchange rates" off on the iPhone; add another expense in kroner. | No request leaves; the expense stays "Rate pending". The setting is per device: the Mac still fills it if it is open with the setting on. | |
| 11.5 | Long-press the pending row (or open it and tap Enter the rate), type `0,0875` in a German locale and save. | It converts at the rate you entered, the detail says so and its history shows "Rate you entered added"; turning fetching on again never replaces it. | |
| 11.6 | Enter a rate on one device while the other, offline, has the same expense pending; bring the other online with fetching on. | Both converge on the rate you entered; the fetched rate is recorded for the day but not used for that expense. | |
| 11.7 | Add a subscription in kroner with no krone expense yet. | Its monthly cost shows "≈ … a month" within seconds, at yesterday's rate. | |
| 11.8 | Turn on airplane mode, add a krone expense, then turn it off with the app open. | Nothing blocks the form; the expense converts within a few minutes (the retry waits 1, 2, 4… minutes, at most an hour). | |
| 11.9 | Open the demo. | No request leaves (11.3's proxy stays quiet); the demo's Settings show no "Fetch exchange rates". | |

## 12. Purposes and Features

Start from a fresh vault on the iPhone for each purpose (Settings, Data and privacy, delete the vault, or reinstall). Each path ends in one write, so
a failure on the last step leaves nothing.

| # | Step | Expected | Flow | Result |
| - | ---- | -------- | ---- | ------ |
| 12.1 | On the first step choose the spending-only purpose (Money). Walk it, turning on one other currency on the currency step. | The steps are home currency, Home's limit, ready; there is no day or quest step, and the expense form later offers only the home currency and the one turned on. Ready finishes with Money and Reflect as the tabs; Settings is in Money's toolbar. | `memoir.onboarding.money-only` | |
| 12.2 | Repeat with the habits-only purpose (Hero and Quests). | The steps are day, home currency, the quest's three steps, ready; no limit step. Today, Plan, Reflect, Hero show; Money does not. | `memoir.onboarding.habits-only` | |
| 12.3 | Repeat with everything, leaving Home's limit empty. | Ready finishes; Money shows Home with no limit and asks for one; no period closes later because of it. | `memoir.onboarding.everything-no-limit`; that no period closes later is not checked | |
| 12.4 | Repeat with custom modules: Journal alone, then Hero alone, then Quests without Hero. | Journal alone is accepted; Hero alone and Quests without Hero are refused inline with the reason; an empty choice is refused. | `memoir.onboarding.custom-modules` | |
| 12.5 | In Settings, Features, turn Meals off, then on. | Meals leaves Reflect's logs, Log Something, History and Insights and returns with its data intact. | `memoir.features.meals-toggle`; Log Something and Insights are not checked | |
| 12.6 | Turn Quests off with active quests. | The confirmation says how many quests will pause ("Pause N quests?"); after confirming Today and Plan disappear, the quests are inactive in Quests' history, and turning Quests on again reactivates none. | `memoir.features.quests-off` | |
| 12.7 | With Hero and Quests on, turn Hero off; then turn Quests off and Hero off with Money on. | The first is refused (Quests need Hero); the second is accepted. With Hero off and Quests off, turning Quests on turns Hero on with it. | `memoir.features.hero-needs-quests` | |
| 12.8 | Turn Body off on the iPhone that reads Health. | The reader designation clears, Activity leaves iCloud (if it was on), Body & health and Weight disappear, and no Health import runs on foregrounding (check the Health app's sources for new reads). | `memoir.features.body-off`; Body & health and Weight are checked, the reader designation, Activity's upload and the Health import are not observable (they need Health) | |
| 12.9 | With Body off on the iPhone, open Sync Settings. | Activity's iCloud switch is off and not offered. Turn Body on again: the switch returns off. | `memoir.features.body-off` | |
| 12.10 | Turn Body off on the iPhone while the second device still shows it on and has not synced; then sync it. | The second device follows at its next foreground (`enforce`): its Health reader claim, if it held one, is cleared and Body is hidden. | Not automated: needs two devices | |
| 12.11 | With one module only, check the iPad's sidebar and the Mac. | The sidebar lists only visible sections; with Reflect the only tab the iPhone and compact iPad show no tab bar, Reflect's list being the root. The Mac's Settings window has a Features tab. | `memoir.features.one-module` (iPhone and Mac; the iPad's sidebar is not run) | |
| 12.12 | Turn Money off. | Money, Budgets and Weekly Review's money section disappear; no exchange-rate request leaves (watch with a proxy as in 11.3) and no period closes; subscription reminders stop. | `memoir.features.money-off`; the tabs, Budgets and the review's money section are checked, the exchange-rate request, the closes and the subscription reminders are not observable | |

## 13. Budgets, trips and refunds

Needs Money on, a home currency (euro), a second currency enabled (kroner) and a network for the rates.

| # | Step | Expected | Flow | Result |
| - | ---- | -------- | ---- | ------ |
| 13.1 | Set Home's limit in Money, Budgets. Raise it. | The form says the raise applies next month; this month's limit is unchanged. Lower it: it applies at once and the pending raise is dropped. | `memoir.budgets.limit-staging` | |
| 13.2 | Change Home's limit twice in one month in the direction that rewrites last month's limit. | The second change is refused with "This month’s limit has already changed. Raise it again next month." | `memoir.budgets.limit-refused` (the wording is not checked) | |
| 13.3 | Add a monthly budget in kroner, then try a second one in kroner. | The form offers no currency for a second monthly budget (it offers to turn one on) and Save stays disabled; there is no refusal to read. | `memoir.budgets.one-monthly-per-currency` | |
| 13.4 | Create a trip starting four days ago, then one starting three days ago. | The date picker disables the days before three days ago, so the first cannot be entered; the second is accepted. | `memoir.trips.start-window` (iPhone only) | |
| 13.5 | Create a second trip overlapping the first. | Refused, naming the trip it shares a day with. | `memoir.trips.no-overlap` | |
| 13.6 | With a trip in kroner, add an expense dated inside it in kroner, then one in euros. | The form starts in kroner, the trip's currency; the chip prefills the trip for the kroner one and Home for the euro one, since a trip counts only its own currency; the trip's total counts the kroner one, and Home counts the euro one. | `memoir.trips.expenses-and-deletion` | |
| 13.7 | Override the euro one's chip to the trip, save and reopen. | The override is kept and the trip counts it through the kroner rate of its day; opening and saving an expense whose override names a deleted budget never rewrites it. | `memoir.trips.expenses-and-deletion`; the override is checked, the deleted-budget half is not | |
| 13.8 | Delete the trip. | Its expenses count in the monthly budget of their currency or Home again; Home cannot be deleted or renamed. | `memoir.trips.expenses-and-deletion` | |
| 13.9 | Spend to 80 percent, then past the limit, of a monthly budget. | The pace moves from on track to at risk to over, shown by symbol and words, with "safe to spend a day" for the days left. | `memoir.budgets.pace`; the words are checked, the symbol is manual review | |
| 13.10 | Turn on the consolidated view with a kroner budget. | It adds the budgets in euros, labelled approximate; a budget whose rate is pending does not reduce what is left. | `memoir.budgets.consolidated` (iPhone only; the pending rate comes from `UITestRatesClient`) | |
| 13.11 | Refund part of an expense from its detail, then the rest from its row's menu. | Each is one history line "refunded"; the amount falls, the month's total falls with it; after the full refund the expense shows "Refunded" and offers no refund. | `memoir.refunds.part-and-rest` | |
| 13.12 | Refund more than the amount; refund zero. | Refused inline in the app's words. | `memoir.refunds.part-and-rest` (the wording is not checked) | |
| 13.13 | Refund the same expense on two devices while both are offline, then sync. | Both refunds appear in its history; the amount follows one of them and the history reads without error. | Not automated: needs two devices | |
| 13.14 | Confirm a subscription's cycle on one device while a second, which has not received that cycle's expense, confirms it too; delete the expense on the first before syncing. | After syncing the expense stays deleted and is not restored; edits made on the first device are not reverted. | Not automated: needs two devices | |
| 13.15 | Set a budget override on a subscription, then confirm a cycle. | The cycle's expense counts in that budget, also after the subscription is deleted. | `memoir.budgets.subscription-override` | |
| 13.16 | On Money, step back with ‹ under each of Week, Month and Year, then forward with ›. | The title reads "Week of Dec 7", "December 2026" or "2026" in the device's language; ‹ stops at the period holding the earliest expense and › at the one holding today; Spent, Average day, Budgets, Where it went and the expenses follow, while the money game, goals, savings and subscriptions stay as they are now. A past period's caption compares it with the whole period before it, the current one with the same days of the last. | Not automated | |
| 13.17 | In a month with expenses in euros and kroner, read Spent, then turn on "Show total in EUR". | Spent lists one exact total per currency, the larger in euros first once both convert; the toggle adds the month in euros, saying how many expenses wait for a rate. The expense rows show only the amount as spent; the euro value is on the detail. | `memoir.budgets.consolidated` turns the total on for its pending note; the order is not checked | |
| 13.18 | Step back to a month Home has closed, with a trip in it, under Month and then Week. | Home shows the spending and limit its close froze, "Closed within budget" or "Closed over by …", and "Reduced from … for N days on a trip" while that reduction still gives the frozen limit; the trip shows as it stands; a month not yet closed says how it finished; a past year says budgets are kept by month. | Not automated | |
| 13.19 | In a period with two currencies, open Where it went. | A segmented picker lists the period's currencies; each shows its categories in its own currency, exactly; a period with one currency has no picker. | Not automated | |
| 13.20 | Add an expense with a trip in kroner covering today, then with no trip after logging mostly kroner for a week, then change its date to a month ago; pick a currency by hand and change the date again. | It starts in the trip's kroner, then in the currency most used in the 30 days up to its date (home on a tie, home with nothing recent); changing the date re-applies the rule until a currency is picked by hand. | Unit tests only (`ExpenseDefaults`, `ExpenseForm`) | |
| 13.21 | With no trip running or starting within 30 days, tap "Plan a Trip" on Money's budgets; then change the dates and the currency. | The form opens as a trip from tomorrow for seven days, in a currency other than the one used most lately; with an earlier trip in that currency it says "Last trip: … a day." and "Use …" fills the limit with that times the days, and the hint follows the dates and currency and goes once taken; with no earlier trip there is no hint. The button is gone while a trip runs or starts within 30 days. | Unit tests only (`TripPlanning`, `BudgetForm`) | |
| 13.22 | Open a running trip's row on Money and on Budgets. | It says how many days are left and what it has spent a day so far, in the trip's currency. | Unit tests only (`BudgetRowContent`) | |
| 13.23 | From Money's Expenses card tap "See All"; open Filters and pick two currencies, a budget, a category, "At least" an amount in one currency and "Refunded"; apply, then remove chips one by one and clear. | The list, the summary and the day headers follow every change; each filter shows as a chip that removes it; only expenses in the amount's currency are compared; Cancel leaves the filters as they were; "Clear Filters" keeps the dates; leaving the screen forgets the filters. | Unit tests only (`ExpenseQuery`, `ExpenseListModel`, `ExpenseFiltersDraft`) | |
| 13.24 | On All Expenses, sort by Largest first, search a merchant, and turn on "Show total in …" with expenses in two currencies. | Largest first shows a header per currency with its rows largest first; the summary counts the expenses and gives one total per currency as spent, and the toggle adds an approximate total in the home currency with what waits for a rate. | Unit tests only (`ExpenseQuery`) | |
| 13.25 | On Money's "Last 12 months", pick each monthly budget, tap a bar, and read the chart with VoiceOver; tap a trip row. | Bars are the month's spending in the budget's currency against a dashed limit line (reduced in a month with trip days, frozen for a closed month); tapping a bar, or its VoiceOver action, moves Money to that month under Month; VoiceOver reads each bar's month, spent and limit; a trip row opens the trip. | Unit tests only (`BudgetTrend`, `MoneyModel`) | |
| 13.26 | In the weekly review's money step, tap "See the Week’s Expenses". | All Expenses opens on that week's days. | Not automated | |

## 14. Savings, goals and paying from savings

Needs a vault with at least three closed months of one monthly budget (the demo's seeded history shows the screens, but run the writes here on
the owner's vault after sections 13 and 15, or on a vault restored from an export that has them).

| # | Step | Expected | Flow | Result |
| - | ---- | -------- | ---- | ------ |
| 14.1 | Open Money's savings card in a vault with deposits. | "Saved under budget" shows what can be drawn, the pace, this month as it is going and the last months' deposits; nothing reads as a real balance. | `memoir.savings.card`; "nothing reads as a real balance" is manual review | |
| 14.2 | Create three goals, then a fourth. | The fourth is refused (at most three active); the goals list in fill order and a drag or the row's menu reorders them. | `memoir.goals.limit-and-order`; the row's menu is checked, the drag is manual review | |
| 14.3 | Open a goal with a pace. | The forecast says when, or what would help, in words that blame nothing; with VoiceOver the ring reads the goal's progress. | `memoir.goals.forecast`; the forecast and the ring's label are checked, "words that blame nothing" is manual review | |
| 14.4 | Set a goal's target date in the past. | The date picker disables the days before today, so a date in the past cannot be entered; today and later can. | `memoir.goals.date-in-future` (iPhone only) | |
| 14.5 | Add an expense of at least ten times the typical expense and use "Pay part from savings". | The form shows the most that can be drawn and the one-off threshold; saving writes the draw, the budget counts the expense without the part drawn, and the savings card falls by it. | `memoir.savings.pay-from-savings` | |
| 14.6 | Try to draw on a smaller expense. | Refused: only a one-off can draw on savings; a goal purchase is exempt. | `memoir.savings.pay-from-savings` | |
| 14.7 | Buy a goal created less than three days ago, dating the purchase ahead. | The expense's date picker disables the days after today, so the purchase cannot be dated ahead; buying today is refused with the date it can be bought from (three days after the goal was made). | `memoir.goals.cooling-off` (iPhone only) | |
| 14.8 | Name a goal on an expense after the cooling-off, then mark the goal bought from its screen. | The goal moves to bought and its reward shows once. The closer already paid the milestones its deposits reached when the app launched, and marking it bought does not pay them again. What its fill held beyond its draw returns to the savings pool for the other goals. | `memoir.goals.bought` | |
| 14.9 | Mark a goal bought with no expense naming it. | Refused: no expense buys it yet. | `memoir.goals.bought-needs-expense` | |
| 14.10 | Refund an expense that drew on savings. | The part that no longer fits returns to savings in the same write. | `memoir.savings.refund-returns` | |
| 14.11 | Set a category's Essential toggle and open a goal's forecast. | A lever never names an essential category; clearing the toggle returns the built-in default. | `memoir.savings.essential-category`; the toggle and its default are checked, the forecast's lever is not | |
| 14.12 | Create a goal below a quarter of Home's limit and cross 25 percent. | No milestone reward is issued for it; the goal screen says it earns no rewards. | `memoir.goals.no-rewards` | |
| 14.13 | Open the weekly review with an active goal. | The goal section shows its progress, pace and forecast. | `memoir.goals.weekly-review` | |

## 15. Closing a period and money in the game

Needs Hero and Money on, a Home limit, a vault whose `moneyScoredFrom` is set (turning Hero and Money on together sets it) and the ability to set the
device's date forward (or wait for a month end). Never run it against the demo, which has no closer.

| # | Step | Expected | Flow | Result |
| - | ---- | -------- | ---- | ------ |
| 15.1 | Log an expense or "No spend" for today, then for each of the two days before. | Each day reads as covered once; "No spend" is offered for the open day and the days the late window still takes, and refused for older days. | `memoir.close.no-spend-window` | |
| 15.2 | Log expenses on at least five days of a Monday-to-Sunday week and let the week settle (two days after it). | The money streak grows by one; a week with fewer days resets it; a gap week resets it. | `memoir.close.money-streak` | |
| 15.3 | Move the date past a month's end plus three days with the app in front. | Within seconds the closer closes the month: a result card shows the outcome and the reward or fine, the deposit shows in savings, and the card does not return after dismissing it. | `memoir.close.month-closes-in-front` | |
| 15.4 | Do the same with the app in the background, then bring it to the front. | Nothing closes in the background; the next foreground closes it. | `memoir.close.background-foreground`; that nothing closes while in the background is not observable, so the flow checks that nothing closed before midnight and that the next foreground closes it | |
| 15.5 | Leave a month with no logging and let it close. | It closes as unscored with the worst penalty and no deposit; coins never go below zero. | `memoir.close.unscored-month` | |
| 15.6 | Overspend by 5, 20 and 30 percent in three months. | Each closes as over by at most 10, 25 and more percent, with the stated fine and an XP multiplier for 7, 14 and 30 days; the badge on Hero shows the debuff. | `memoir.close.overspending` | |
| 15.7 | With an expense waiting for a rate at the close, close the period. | The close waits up to seven days for the rate, then closes without that expense. | `memoir.close.rate-pending` (iPhone only) | |
| 15.8 | Close a month in which a refund was entered afterwards. | The closed month's score and deposit do not change. | `memoir.close.refund-after-close` | |
| 15.9 | Turn Quests off and watch Hero's momentum and Today. | Momentum is not shown without an active quest; money activity keeps a former quest keeper from being treated as returning every day. | `memoir.close.quests-off-momentum` | |
| 15.10 | Delete the vault while the closer runs a close. | It stops before its next write; nothing is written to the deleted vault. | Not automated: not observable (nothing a UI test can read shows whether the closer stopped before its next write) | |
| 15.11 | Close the app during a run with two periods due. | The next launch finishes the remaining closes in order; none closes twice. | `memoir.close.interrupted-run`; the app is quit right after launch, not inside a run | |

### 15.A Two devices closing at once

| # | Step | Expected | Flow | Result |
| - | ---- | -------- | ---- | ------ |
| 15.12 | Take both devices offline with a period due; open both in the foreground so each closes it; then sync. | One close counts: the hero shows one reward or fine, one deposit record exists (the first writer's), and the other close shows as superseded. | Not automated: needs two devices | |
| 15.13 | Repeat with a milestone due on both. | The goal's milestone is paid once. | Not automated: needs two devices | |
| 15.14 | Repeat with a second device on the same close but a different outcome (an expense edited offline on one). | Replay keeps the earliest close by clock; savings read the deposit record, whose amount and frozen spending are the first writer's; the other device's result card shows once for its own key. | Not automated: needs two devices | |

## 16. Sync schema floor

Needs one device on a build before the money release (registry v5; keep an older signed build for this) and one on this build.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 16.1 | Sync the old device from a vault, then open this build on the other device and upload. | The old device stops syncing once it reads the floor; Sync Settings says "A newer version of Memoir wrote the vault here. Update Memoir to use it."; it keeps its local data. | |
| 16.2 | Update the old device. | Sync resumes and the money data arrives. | |
| 16.3 | On the old device, before updating, note what it shows of the new data. | It may show part of the first newer batch it applied before reading the floor, never uploads afterwards, and its Hero shows "A change from another device needs a newer version of Memoir. Your hero shows everything up to it until you update." at the new command types. | |
| 16.4 | On the new build, open a routed store (Activity on a folder or S3) beside the main one. | The routed store syncs without a floor; the floor applies to the main store. | |

## 17. Performance on a large vault

Several money observers (the overview, the browsed period, budget standings, the savings overview, the money game and the closer) re-read the ledger after every main-store
commit. The simulator budgets in `MemoirPerformanceTests` (see the README) say nothing about a device. Use a vault restored from an export with at least two years of daily expenses (thousands of records), several budgets and trips, and goals.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 17.1 | Open Money, Today and Hero cold on the iPhone. | Each shows its content within about a second; no screen waits on another's read. | |
| 17.2 | Save an expense and watch Money, Today and the savings card. | The screens update within about a second of the save; typing in a form stays smooth. | |
| 17.3 | Type in a note field while a sync download brings many records. | The UI stays responsive; no stall of more than a moment. | |
| 17.4 | Watch battery and temperature across ten minutes of foregrounding with sync on. | No sustained CPU use while idle. | |
| 17.5 | Record the time of the first launch after a ruleset move (a build that changed `Ruleset.current`). | The projection rebuilds once; note how long Today shows its loading state. | |

## 18. Key exchange camera and hidden words

Simulators have no camera and no app switcher worth trusting, so no test reaches these. Needs a device that holds the vault's key (A), an iPhone that does
not (B) and a Mac with a camera that does not (C). The screens are under Sync Settings, Keys and Devices.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 18.1 | On B, choose Scan from Another Device and reach the first scanning step for the first time. | Camera access is asked only now, with Memoir's usage text; after allowing, the live camera view shows. | |
| 18.2 | Walk the exchange between A and B, each scanning the code the other shows. | Each code is read once, however long it stays in front of the camera; B gets the key and the data follows. | |
| 18.3 | Repeat with C as the device that needs the key. | The Mac's camera reads the iPhone's code; the exchange completes. | |
| 18.4 | Deny camera access (or turn it off in Settings) on the iPhone and the Mac, then open a scanning step. | A note says camera access is off and where to turn it on; pasting the code's text still completes the exchange. | |
| 18.5 | Show the recovery words, then open the app switcher on the iPhone. | The switcher's card shows "Hidden while Memoir is not in front" and no word. | |
| 18.6 | With the words showing, record the screen, then mirror it. | The words are hidden for as long as the screen is captured. | |
| 18.7 | With the words showing, open Control Center or Notification Center; on the Mac, switch to another app. | The words are hidden while Memoir is not in front and return with it. | |
| 18.8 | Long-press (iPhone) and right-click (Mac) the words; try to select them. | No selection and no Copy menu. | |
| 18.9 | On the step that asks for a phrase, type some words, then open the app switcher. | The card shows none of them. | |

## 19. Expense presets

Presets are tapped from chips on Money, in the Log sheet, on Today and on a new expense form. Needs an iPhone and a Mac with at least two presets, one that
logs at once and one that asks how many.

| # | Step | Expected | Result |
| - | ---- | -------- | ------ |
| 19.1 | Open an expense's detail, choose Save as Preset from its menu, save, then open Money, Presets. | The form starts with the expense's note, amount, currency and category; the preset is listed with its price. | |
| 19.2 | On a real iPhone, open the Log sheet and tap a preset that logs at once. | The sheet closes, one expense is saved dated today, and a toast offers Undo; a second tap on the same chip within moments asks to confirm instead of logging again. | |
| 19.3 | Tap Undo on the toast, then log again and let the toast go. | Undo removes the expense and the month's total returns to what it was; left alone, the toast goes by itself. | |
| 19.4 | Tap a preset that asks how many; type a quantity with the hardware or on-screen keyboard and use the stepper. | The sheet's total follows the quantity; Log writes one expense noted "3 × Name" for the total; the keyboard does not hide the Log button. | |
| 19.5 | In Presets, reorder two with Move Up and Move Down (iPhone, Mac) and by dragging in Edit mode (iPhone). | The order holds after leaving and reopening, and chips follow it everywhere. | |
| 19.6 | Log a preset from the Log sheet, then switch tabs before the toast goes. | Note whether the new tab shows the toast again and whether its countdown restarts; Undo still works only while it shows. | |
| 19.7 | Log a quest action on Today (a skip, say), then within seconds a preset from the Log sheet. | Note whether the two toasts overlap, replace each other or queue; Undo on each undoes only its own change and Command-Z on Today still undoes only the quest. | |
| 19.8 | With VoiceOver on, move across the preset chips on Money, Today and the Log sheet. | Each chip reads "Name, price" (or "price each" for one that asks how many) with a pause and no spoken middle dot; the toast and its Undo are announced. | |

## Known follow-ups

Open behaviour that these checks may run into; none blocks these checks.

- A vault that syncs its activity and health stores cannot move to another storage yet: a move would carry only the main store.
- A build below the schema floor applies the first newer batch it downloads before it has read the floor, then never uploads.
- "No spend" has no confirmation or undo; a period of a budget with no logging closes as unscored; a first limit set mid-month blocks a raise until next month; the closer has no cap on rewarded closes per month across several budgets or trips.
- Stopping a route waits for a download pass in flight to finish; the engine's halt has no unit test of its own.
- Every write and each midnight rebuilds and compares all derived rows (about 2.8 s in a debug build for two years of data); an incremental diff and
  a release-build measurement are pending.
- The money reads and an expense's history decode the whole command log on each change they follow.
- `quest.deleteLog` names no expected log and replay never reverts the hero trail, so a synced Undo can delete another device's newer log and a
  re-completion grants XP twice.
- Replay accepts a `quest.update` schedule change on a locked day; a device that has not seen the lock can change today's plan.
- The home currency is first-writer only in the app; the settings record lets a later write replace it until a new registry version fixes it.
- Inactive quests cannot be reactivated from the app.
- Tapping a reminder opens the app without taking it to the quest or subscription.
- A delivered reminder stays when its quest's reminder was turned off before completion, when its subscription is deleted or paused, and for a missed
  occurrence; an overdue cycle left unconfirmed is never reminded again.
- A command that replay refuses after a merge shows no "changed on another device" notice, except a withdrawn purchase on the Hero screen.
- An insight run that iOS suspends in the background resumes at a later launch rather than finishing in the background; the hero trail is rewritten
  whole when it changes.
- A journal draft lives in memory only (kept across navigation and layout changes, lost when the app quits); quest thresholds are not shown in the metrics read; a side quest's stat is not on its record.
- Two iPhones both report the generic name "iPhone", so the Health reader's name can be ambiguous; a designation that arrives just after this device
  claimed the role can clear a metric just turned on.
- A blob part left half-written or a blob nothing names on this device is never swept locally; a large blob on a provider without put-if-absent
  restarts from its first part after a failure and holds text changes back meanwhile; a blob whose local file is permanently unreadable stays waiting.
- Releasing a blob compares peers' applied points without the base a peer adopted; that corner of the safety argument is still open.
- Key floors are recorded per store directory; key rotation will need to revisit them with routes.
- Coming back's choices push in place on iPhone rather than switching to the tab that owns them.
- The vault noun ("vault", "library") is passed to the shell untranslated.
- A restore is offered only on onboarding's welcome: Settings shows once the vault holds data, which a restore refuses. A vault that took AI
  consent or the Activity sync setting through the Mac's Settings window before onboarding is not empty, so it cannot restore.
- A restored vault keeps the exporting device as its Health reader and job worker, as exported, until this device claims the role.
- With sync files unavailable (no runtime at all), sync never counts as settled, so the restore is not offered.
- A version 1 export kept no clocks, so restoring one replays its commands in key order and gives its journal revisions new ids; where devices'
  commands interleaved, the hero can differ from the original. Version 2 keeps both.
- Subscription writes and category archiving live in the app rather than in `MemoirCore`; a deleted subscription is marked removed, never deleted outright.

## Needs a decision

These need the owner before release; the build works without them.

- HealthKit entitlement for the team and App ID, and on-device runs with a signing team.
- Purpose strings: the HealthKit and camera wording in `Apps/Memoir/Project.swift` is a draft.
- A privacy policy URL, which Health requires for distribution.
- Health background delivery: off now, so Health is read only when the app opens.
- The monthly entry-cap note (100 a month, shown from 80%), a leftover of plan tiers Memoir does not have.
- Onboarding stands in front of an empty vault; the plan opened on Today. Keep the gate, or make it a dismissable sheet.
- Deleting the vault removes it only from this device; deleting it at the provider needs a sync-kernel rule for deleting a whole vault. Also confirm
  that the AI settings, sync records and ring keys stay.
- AI provider keys for end-to-end insights and receipt structuring, and whether running the nightly question only at the next foreground is enough.
- Whether a timed quest's reminder should fire outside the wake window (it does now).
- The iCloud container `iCloud.com.shadow.apps.memoir` for the team.
