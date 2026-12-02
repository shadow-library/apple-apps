# Accessibility identifiers

Give a control an identifier so UI tests can reach it; the library never invents one.

## Overview

A component that has an `identifier` parameter leaves its control without an identifier while the parameter is nil.
The identifier lands on the control itself, or on a container that is already its own accessibility element (`.contain`).
Never put one on a container that is not its own element: SwiftUI hands it to the children that have none, replacing what a test looks for.

A compound control derives the identifier of its inner button from its own with ``ShadowIdentifier/child(_:_:)``: `<identifier>.dismiss` for a callout's dismiss button and `<identifier>.remove` for a removable tag's remove button.

A field's identifier goes through `shadowField(identifier:)`, not `.accessibilityIdentifier` after `.shadowField()`: the field and its validation message share a stack, so an identifier applied after the chrome would also replace the message's identifier from ``SwiftUI/View/shadowValidation(_:identifier:)``.

| Component | Identifier lands on |
| --- | --- |
| ``ShadowSheetCancel``, ``ShadowSheetConfirm`` | the toolbar button; confirm falls back to `shadow-sheet-confirm` only when a sheet passes none, and its hidden Command-Return twin (`submitShortcut`) takes the confirm's id plus `.shortcut` |
| ``ShadowCallout`` | the whole callout (its `.contain` element), and `.dismiss` on the dismiss button |
| ``ShadowTag`` | the tag; a removable tag's whole `.contain` element, and `.remove` on the remove button |
| ``ShadowContentUnavailable`` | its title, never the container, so the identifiers of its actions stay |
| ``ShadowToastButton`` | the toast's action button |
| ``SwiftUI/View/shadowField(isFocused:identifier:)`` | the text field only |
| ``SwiftUI/View/shadowValidation(_:identifier:)``, ``ShadowValidationMessage`` | the message |

A sheet passes its own identifier to its confirm and cancel buttons, built from the app's identifier enum. `shadow-sheet-confirm` is the library's fallback for a sheet that passes none, and it is the same on every sheet, so a flow that relies on it cannot tell two sheets apart; a flow uses it only for such a sheet.
