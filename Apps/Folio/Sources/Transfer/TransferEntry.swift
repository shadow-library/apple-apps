import FolioCore
import Foundation
import SwiftUI

struct RestoreSheet: View {
  let file: URL
  var onFinish: () -> Void = {}

  var body: some View { EmptyView() }
}

struct ExportSheet: View {
  let scope: ExportRequest

  var body: some View { EmptyView() }
}

struct BackupsView: View {
  var body: some View { EmptyView() }
}
