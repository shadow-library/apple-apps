import ShadowDesignSystem
import SwiftUI

/// Says what the reminders are for before the system asks, as after a restore, whose reminders this device was never asked about.
struct ReminderPermissionCard: View {
  let scheduler: ReminderScheduler

  var body: some View {
    ShadowCallout(
      Text("Your subscriptions have reminders", tableName: "Reminders"),
      message: Text("Allow notifications so this device can remind you before a subscription renews.", tableName: "Reminders"), intent: .neutral, systemImage: "bell"
    ) {
      ShadowButtonRow(spacing: Spacing.space3) {
        Button {
          scheduler.setOnThisDevice(false)
        } label: {
          Text("Don’t Remind Me Here", tableName: "Reminders")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(RemindersAccessibilityID.overviewTurnOff)
        Button {
          scheduler.askForPermission()
        } label: {
          Text("Allow Notifications…", tableName: "Reminders")
        }
        .buttonStyle(.shadowFilled)
        .accessibilityIdentifier(RemindersAccessibilityID.overviewAllow)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(RemindersAccessibilityID.overviewCard)
  }
}
