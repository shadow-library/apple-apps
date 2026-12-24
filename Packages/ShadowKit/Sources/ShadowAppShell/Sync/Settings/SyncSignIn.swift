import AuthenticationServices
import ShadowCore
import ShadowDesignSystem
import ShadowSync
import ShadowSyncRuntime
import SwiftUI

extension SyncStatus {
  /// The account of the storage is signed out, refused or another one.
  var needsAccount: Bool {
    switch self {
    case .attentionNeeded(.accountUnavailable), .attentionNeeded(.accountChanged): true
    default: false
    }
  }
}

extension WebAuthenticationSession {
  /// Shares the browser's own sign-ins unless the page is to be private, so an owner signed in there only confirms.
  var syncSheet: SyncSignInSheet {
    { page async throws(SyncSignInSheetError) in
      let browser: BrowserSession? = page.isPrivate ? .ephemeral : nil
      do {
        return try await authenticate(using: page.url, callback: .customScheme(page.callbackScheme), preferredBrowserSession: browser, additionalHeaderFields: [:])
      } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
        throw .closed
      } catch let error as URLError {
        throw .offline(error)
      } catch is CancellationError {
        throw .closed
      } catch {
        throw .unavailable
      }
    }
  }
}

/// Says who sees what before the drive's page opens, and lets an owner who is signed in already go on or choose another account.
struct SyncSignInStep: View {
  @Environment(\.appIdentity) private var app
  @Environment(\.webAuthenticationSession) private var session
  let model: SyncConnectModel
  let kind: SyncProviderKind

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      if case .follow = model.purpose {
        Text("Your \(app.vaultNoun) moved to \(drive). Sign in with the account your other device moved it to.", tableName: "SyncSettings", bundle: .module)
          .foregroundStyle(ShadowColor.textPrimary)
      }
      if let account = model.account {
        SignedInAccount(account: account, kind: kind)
      } else {
        explanation.foregroundStyle(ShadowColor.textSecondary)
      }
      SyncActionRow {
        if model.account != nil {
          Button {
            Task { await model.signIn(asAnother: true, through: session.syncSheet) }
          } label: {
            Text("Use Another Account", tableName: "SyncSettings", bundle: .module)
          }
          .buttonStyle(.shadowBordered)
          .shellID(.syncConnectOtherAccount)
          Button {
            Task { await model.continueSignedIn() }
          } label: {
            Text("Continue", tableName: "SyncSettings", bundle: .module)
          }
          .buttonStyle(.shadowFilled)
          .shellID(.syncConnectContinueSignedIn)
        } else {
          Button {
            Task { await model.signIn(through: session.syncSheet) }
          } label: {
            Text("Sign In to \(drive)", tableName: "SyncSettings", bundle: .module)
          }
          .buttonStyle(.shadowFilled)
          .shellID(.syncConnectSignIn)
        }
      }
    }
  }

  private var drive: String { SyncProviderOption.name(of: kind) }

  private var explanation: Text {
    kind == .googleDrive
      ? Text(
        "Google’s own page asks you to sign in. \(app.displayName) never sees your password, and it can use only its own hidden folder in your Google Drive, none of your files.",
        tableName: "SyncSettings", bundle: .module)
      : Text(
        "Microsoft’s own page asks you to sign in. \(app.displayName) never sees your password, and it can use only its own folder in your OneDrive, none of your other files.",
        tableName: "SyncSettings", bundle: .module)
  }
}

struct SignedInAccount: View {
  let account: StorageAccount
  let kind: SyncProviderKind

  var body: some View {
    Group {
      if let label = account.label {
        Text("Signed in as \(label)", tableName: "SyncSettings", bundle: .module)
      } else {
        Text("Signed in to \(SyncProviderOption.name(of: kind))", tableName: "SyncSettings", bundle: .module)
      }
    }
    .foregroundStyle(ShadowColor.textPrimary)
    .textSelection(.enabled)
  }
}

/// The wait for a sign-in page, which the owner may have closed without the app hearing of it, as a browser tab on the Mac.
struct SigningInRow: View {
  let kind: SyncProviderKind
  let id: ShellAccessibilityID
  let stop: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      WorkingRow(text: Text("Waiting for you to sign in to \(SyncProviderOption.name(of: kind))…", tableName: "SyncSettings", bundle: .module))
      SyncActionRow {
        Button(action: stop) {
          Text("Stop Signing In", tableName: "SyncSettings", bundle: .module)
        }
        .buttonStyle(.shadowBordered)
        .shellID(id)
      }
    }
  }
}

/// The buttons a step ends in, at its trailing edge; one under the other where they do not fit beside each other.
struct SyncActionRow<Actions: View>: View {
  @ViewBuilder let actions: Actions

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Spacing.space2) { actions }
      VStack(alignment: .trailing, spacing: Spacing.space2) { actions }
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
  }
}
