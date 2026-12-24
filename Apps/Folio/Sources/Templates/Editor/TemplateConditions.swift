import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A section being looked at, or one about to be added.
struct SectionDraft: Identifiable {
  let id = UUID()
  let section: TemplateSection?

  var start: StoredDraft<TemplateCondition> { StoredDraft(section?.condition, isNewer: section?.isUnreadable == true) }

  /// Taking a condition away is a change too, except of a section that has none this version could show.
  func canSave(_ condition: StoredDraft<TemplateCondition>, _ fields: [FormField]) -> Bool {
    guard let chosen = condition.value else { return section?.condition != nil }
    return chosen != section?.condition && !ConditionWords.isUnfinished(chosen, fields: fields)
  }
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
    if section.isUnreadable { return String(localized: NewerVersion.name) }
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
  @State private var condition: StoredDraft<TemplateCondition>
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
    _condition = State(initialValue: draft.start)
  }

  private var isNew: Bool { draft.section == nil }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        StoredConditionEditor(condition: $condition, fields: fields)
        if !condition.isNewer {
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
        isNew ? Text("Add", tableName: "Templates") : Text("Save", tableName: "Templates"), isDisabled: !draft.canSave(condition, fields),
        identifier: TemplatesAccessibilityID.sectionSave
      ) {
        onSave(condition.value)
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
