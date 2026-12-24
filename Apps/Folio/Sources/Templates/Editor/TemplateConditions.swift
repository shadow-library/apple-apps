import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A section being looked at, or one about to be added.
struct SectionDraft: Identifiable {
  let id = UUID()
  let section: TemplateSection?
}

/// The sections that stay only when their condition is met.
struct TemplateConditionsSection: View {
  let shown: TemplateModel.Shown
  let today: CivilDate
  let onEdit: (SectionDraft) -> Void

  var body: some View {
    Section {
      ForEach(shown.sections) { section in row(section) }
      Button {
        onEdit(SectionDraft(section: nil))
      } label: {
        Label(title: { Text("Add Section…", tableName: "Templates") }, icon: { Image(systemName: "plus") })
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.setupAddSection)
    } header: {
      Text("Sections with a condition", tableName: "Templates").setupHeader()
    } footer: {
      if shown.sections.isEmpty {
        Text("Its blocks stay in the page only when an answer or the day fits. In the content, type / to put a section anywhere.", tableName: "Templates")
      }
    }
  }

  private func row(_ section: TemplateSection) -> some View {
    Button {
      onEdit(SectionDraft(section: section))
    } label: {
      HStack(spacing: Spacing.space3) {
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: sentence(section)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).fixedSize(horizontal: false, vertical: true)
          Text(verbatim: section.excerpt.isEmpty ? String(localized: "Nothing in it yet", table: "Templates") : section.excerpt)
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
            .lineLimit(1)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
      }
      .padding(.leading, CGFloat(min(section.depth, 4)) * Spacing.space3)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(TemplatesAccessibilityID.section(section.id))
  }

  private func sentence(_ section: TemplateSection) -> String {
    if section.isUnreadable { return String(localized: "A condition from a newer version", table: "Templates") }
    return ConditionWords.sentence(section.condition, fields: shown.template.form, today: today)
  }
}

/// Changes what a section asks for, or adds one at the end of the content.
struct SectionSheet: View {
  let draft: SectionDraft
  let fields: [FormField]
  let onSave: (TemplateCondition?) -> Void
  let onShow: (TemplateSection) -> Void
  let onRemove: (TemplateSection) -> Void
  @State private var condition: TemplateCondition?
  @State private var isRemoving = false
  @Environment(\.dismiss) private var dismiss

  init(
    draft: SectionDraft, fields: [FormField], onSave: @escaping (TemplateCondition?) -> Void, onShow: @escaping (TemplateSection) -> Void,
    onRemove: @escaping (TemplateSection) -> Void
  ) {
    self.draft = draft
    self.fields = fields
    self.onSave = onSave
    self.onShow = onShow
    self.onRemove = onRemove
    _condition = State(initialValue: draft.section?.condition)
  }

  private var isNew: Bool { draft.section == nil }
  private var isUnreadable: Bool { draft.section?.isUnreadable == true }
  private var canSave: Bool {
    guard let condition else { return !isNew && draft.section?.condition != nil }
    return condition != draft.section?.condition && !ConditionWords.isUnfinished(condition, fields: fields)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if isUnreadable {
          ShadowCallout(
            Text("A newer version of Shadow Folio wrote this condition", tableName: "Templates"),
            message: Text("Until you update the app, the section always shows here.", tableName: "Templates"), identifier: TemplatesAccessibilityID.sectionUnreadable
          ) {
            EmptyView()
          }
        } else {
          ConditionEditor(condition: $condition, fields: fields)
          Text("The section stays in the page when this is so. Otherwise it goes, with everything in it.", tableName: "Templates")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
        }
        if let section = draft.section { actions(section) }
      }
      .padding(Spacing.space5)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    #if os(macOS)
      .frame(minWidth: 460, idealWidth: 500, minHeight: 240, idealHeight: 280)
    #endif
    .shadowSheetHeader(
      isNew ? Text("New Section", tableName: "Templates") : Text("Section", tableName: "Templates"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Templates"), identifier: TemplatesAccessibilityID.sectionCancel) { dismiss() },
      confirm: ShadowSheetConfirm(
        isNew ? Text("Add", tableName: "Templates") : Text("Save", tableName: "Templates"), isDisabled: !canSave,
        identifier: TemplatesAccessibilityID.sectionSave
      ) {
        onSave(condition)
        dismiss()
      }
    )
    .shadowSheetStyle(.form)
    .confirmationDialog(Text("Remove this section with everything in it?", tableName: "Templates"), isPresented: $isRemoving, titleVisibility: .visible, presenting: draft.section)
    {
      section in
      Button(role: .destructive) {
        onRemove(section)
        dismiss()
      } label: {
        Text("Remove Section", tableName: "Templates")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(TemplatesAccessibilityID.sectionRemoveConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Templates")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(TemplatesAccessibilityID.sectionRemoveCancel)
    }
  }

  private func actions(_ section: TemplateSection) -> some View {
    ShadowFlowLayout(spacing: Spacing.space3, lineSpacing: Spacing.space2) {
      Button {
        dismiss()
        onShow(section)
      } label: {
        Text("Show in Content", tableName: "Templates")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(TemplatesAccessibilityID.sectionShow)
      Button(role: .destructive) {
        isRemoving = true
      } label: {
        Text("Remove Section…", tableName: "Templates")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(TemplatesAccessibilityID.sectionRemove)
    }
  }
}
