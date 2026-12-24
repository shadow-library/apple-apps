import Accessibility
import AccrueCore
import Foundation
import ImageIO
import ShadowAI
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The expense form's receipt: a photo to add, read on request; an expense that already has one only says so.
struct ReceiptFormSection: View {
  let form: ExpenseForm

  var body: some View {
    if let draft = form.receipt {
      ReceiptDraftSection(form: form, draft: draft)
    } else if case .edit = form.mode {
      Section {
        LabeledContent {
          Text("Receipt attached", tableName: "Receipts").foregroundStyle(ShadowColor.textSecondary)
        } label: {
          Text("Receipt Photo", tableName: "Receipts")
        }
        .accessibilityIdentifier(ReceiptsAccessibilityID.formStatus)
      } footer: {
        ShadowSectionFooter(Text("A saved receipt photo stays with its expense.", tableName: "Receipts"))
      }
    }
  }
}

private struct ReceiptDraftSection: View {
  let form: ExpenseForm
  @Bindable var draft: ReceiptDraft
  @Environment(MoneyFormScroller.self) private var scroller: MoneyFormScroller?

  var body: some View {
    Section {
      switch draft.photo {
      case .none:
        ReceiptPickers(draft: draft)
      case .preparing:
        HStack(spacing: Spacing.space2) {
          ProgressView()
          Text("Preparing the photo…", tableName: "Receipts").foregroundStyle(ShadowColor.textSecondary)
          Spacer(minLength: Spacing.space2)
          Button {
            draft.remove()
          } label: {
            Text("Cancel", tableName: "Receipts")
          }
          .buttonStyle(.borderless)
          .accessibilityIdentifier(ReceiptsAccessibilityID.formPreparingCancel)
        }
      case .ready(let photo):
        ReceiptPhotoRow(photo: photo) { draft.remove() }
        reading
      case .failed(let error):
        ShadowValidationMessage(Text(verbatim: ReceiptCopy.photoIssue(error)), identifier: ReceiptsAccessibilityID.formPhotoIssue)
        Button(role: .destructive) {
          draft.remove()
        } label: {
          Text("Remove Photo", tableName: "Receipts").dangerLabel()
        }
        .accessibilityIdentifier(ReceiptsAccessibilityID.formRemoveFailed)
      }
    } header: {
      Text("Receipt Photo", tableName: "Receipts").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      ShadowSectionFooter(
        Text("The photo is kept with this expense once you save it. Reading it suggests values under it, for you to check and use.", tableName: "Receipts"))
    }
    .onChange(of: draft.reading) { _, reading in
      guard case .read = reading else { return }
      scroller?.scroll(to: ReceiptSuggestionSection.anchor)
      AccessibilityNotification.Announcement(String(localized: "The receipt was read. Check its values under Receipt review.", table: "Receipts")).post()
    }
    if case .read(let reading) = draft.reading {
      ReceiptSuggestionSection(suggestion: form.suggestion(from: reading), form: form) {
        form.use(form.suggestion(from: reading))
        draft.dismissReading()
      } dismiss: {
        draft.dismissReading()
      }
    }
  }

  @ViewBuilder private var reading: some View {
    switch draft.reading {
    case .idle, .read:
      if draft.reader != nil {
        Button {
          Task { await draft.read() }
        } label: {
          Label(title: { Text("Read Receipt", tableName: "Receipts") }, icon: { Image(systemName: "text.viewfinder") })
        }
        .disabled(!draft.canRead)
        .accessibilityIdentifier(ReceiptsAccessibilityID.formRead)
      }
    case .recognizing:
      progress(Text("Reading the text on this device…", tableName: "Receipts"))
    case .structuring:
      progress(Text("Filling in the details…", tableName: "Receipts"))
    case .failed(let failure):
      ShadowValidationMessage(failure.text, identifier: ReceiptsAccessibilityID.formReadIssue)
      Button {
        Task { await draft.read() }
      } label: {
        Text("Try Again", tableName: "Receipts")
      }
      .disabled(!draft.canRead)
      .accessibilityIdentifier(ReceiptsAccessibilityID.formTryAgain)
    }
  }

  private func progress(_ text: Text) -> some View {
    HStack(spacing: Spacing.space2) {
      ProgressView()
      text.foregroundStyle(ShadowColor.textSecondary)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(ReceiptsAccessibilityID.formReading)
  }
}

private struct ReceiptPhotoRow: View {
  let photo: ReceiptPhoto
  let remove: () -> Void
  @State private var preview: CGImage?

  var body: some View {
    HStack(spacing: Spacing.space3) {
      Group {
        if let preview {
          Image(decorative: preview, scale: 1).resizable().scaledToFill()
        } else {
          Image(systemName: "doc.text.image").foregroundStyle(ShadowColor.textSecondary)
        }
      }
      .frame(width: Spacing.space10, height: Spacing.space10)
      .clipShape(RoundedRectangle(cornerRadius: Radius.sm))
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text("Receipt Photo", tableName: "Receipts").foregroundStyle(ShadowColor.textPrimary)
        Text(verbatim: photo.data.count.formatted(.byteCount(style: .file))).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
      }
      Spacer(minLength: Spacing.space2)
      Button(role: .destructive, action: remove) {
        Label(title: { Text("Remove Photo", tableName: "Receipts") }, icon: { Image(systemName: "trash") }).labelStyle(.iconOnly)
      }
      .buttonStyle(.borderless)
      .accessibilityIdentifier(ReceiptsAccessibilityID.formRemove)
    }
    .task(id: photo.data) { preview = ReceiptImages.decode(photo.data, longestSide: 240) }
  }
}

private struct ReceiptSuggestionSection: View {
  static let anchor = "receipt-review"

  let suggestion: ReceiptSuggestion
  let form: ExpenseForm
  let use: () -> Void
  let dismiss: () -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    Section {
      if suggestion.isEmpty {
        Text("Nothing read from this receipt fits this expense.", tableName: "Receipts").foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(ReceiptsAccessibilityID.suggestionEmpty)
      }
      switch suggestion.total {
      case .amount(let amount):
        row(Text("Amount", tableName: "Receipts"), MoneyText.formatted(amount, locale: locale), identifier: ReceiptsAccessibilityID.suggestionAmount)
      case .unreadable:
        leftOut(
          Text("The receipt’s total couldn’t be read, so it is left out. Type it yourself.", tableName: "Receipts"),
          identifier: ReceiptsAccessibilityID.suggestionAmountUnreadable)
      case .unusableCurrency(let currency):
        leftOut(
          Text("The receipt is in \(currency.code), which this expense can’t use, so its total is left out.", tableName: "Receipts"),
          identifier: ReceiptsAccessibilityID.suggestionAmountUnusableCurrency)
      case .tooPrecise(let currency):
        leftOut(
          Text("The receipt’s total has more decimal places than \(currency.code) uses, so it is left out.", tableName: "Receipts"),
          identifier: ReceiptsAccessibilityID.suggestionAmountTooPrecise)
      case .aboveMaximum:
        leftOut(
          Text("The receipt’s total is larger than Shadow Accrue tracks, so it is left out.", tableName: "Receipts"),
          identifier: ReceiptsAccessibilityID.suggestionAmountAboveMaximum)
      }
      if let merchant = suggestion.merchant { row(Text("Merchant", tableName: "Receipts"), merchant, identifier: ReceiptsAccessibilityID.suggestionMerchant) }
      if let date = suggestion.occurredOn {
        row(Text("Date", tableName: "Receipts"), MoneyDates.text(date, locale: locale), identifier: ReceiptsAccessibilityID.suggestionDate)
      }
      if let category = suggestion.category {
        row(Text("Category", tableName: "Receipts"), form.options.name(of: category), identifier: ReceiptsAccessibilityID.suggestionCategory)
      }
      ShadowButtonRow(fillsWidth: true) {
        Button(action: dismiss) { Text("Dismiss", tableName: "Receipts").frame(maxWidth: .infinity) }
          .buttonStyle(.shadowBordered)
          .accessibilityIdentifier(ReceiptsAccessibilityID.suggestionDismiss)
        Button(action: use) { Text("Use These Values", tableName: "Receipts").frame(maxWidth: .infinity) }
          .buttonStyle(.shadowFilled)
          .disabled(suggestion.isEmpty)
          .accessibilityIdentifier(ReceiptsAccessibilityID.suggestionUse)
      }
    } header: {
      Text("Receipt review", tableName: "Receipts").foregroundStyle(ShadowColor.textSecondary).id(Self.anchor)
    } footer: {
      ShadowSectionFooter(
        suggestion.needsReview
          ? Text("Read from the photo, nothing saved yet. The reading is unsure — check every value before you save.", tableName: "Receipts")
          : Text("Read from the photo, nothing saved yet. Correct anything and save.", tableName: "Receipts"))
    }
  }

  private func leftOut(_ reason: Text, identifier: String) -> some View {
    reason.foregroundStyle(ShadowColor.warningText).accessibilityIdentifier(identifier)
  }

  private func row(_ label: Text, _ value: String, identifier: String) -> some View {
    LabeledContent {
      HStack(spacing: Spacing.space1) {
        Text(verbatim: value).foregroundStyle(ShadowColor.textSecondary)
        if suggestion.needsReview { ShadowBadge(Text("check", tableName: "Receipts"), intent: .warning) }
      }
    } label: {
      label
    }
    .accessibilityIdentifier(identifier)
  }
}

extension View {
  /// Goes on the form, not on the receipt's section, whose rows change in the update that asks: a sheet attached to them is lost.
  @ViewBuilder
  func receiptConsentPrompt(for draft: ReceiptDraft?) -> some View {
    if let draft { modifier(ReceiptConsentPrompt(draft: draft)) } else { self }
  }
}

/// Asks for the receipt-text consent the structuring call is missing, then reads again; without AI services there is no reading to ask for.
private struct ReceiptConsentPrompt: ViewModifier {
  @Bindable var draft: ReceiptDraft
  @Environment(AIServices.self) private var services: AIServices?

  func body(content: Content) -> some View {
    if let services, let store = draft.reader?.store {
      content.aiConsentSheet($draft.consentRequest, services: services, store: store) { Task { await draft.read() } }
    } else {
      content
    }
  }
}

/// Images decoded for the screen, shrunk to what it shows.
nonisolated enum ReceiptImages {
  static func decode(_ data: Data, longestSide: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return thumbnail(source, longestSide: longestSide)
  }

  static func decode(contentsOf url: URL, longestSide: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return thumbnail(source, longestSide: longestSide)
  }

  private static func thumbnail(_ source: CGImageSource, longestSide: Int) -> CGImage? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: longestSide,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }
}
