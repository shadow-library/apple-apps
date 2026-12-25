import Foundation
import NovelForgeCore
import Observation
import ShadowAppShell
import ShadowStore
import UniformTypeIdentifiers

@MainActor
@Observable
final class ExportModel {
  enum Kind: Equatable {
    case manuscript
    case package
    case project
  }

  struct Options: Equatable {
    let kind: Kind
    let title: String
    let count: ExportChapterCount
    var includesDrafts = true

    var chapters: Int { count.total(includingDrafts: includesDrafts) }
  }

  struct Prepared: Equatable {
    let document: ExportDocument
    let type: UTType
    let filename: String
  }

  var isExporting = false
  var isShowingOptions = false
  var options: Options?
  private(set) var prepared: Prepared?
  private(set) var isPreparing = false
  private(set) var failure: PresentedError?
  @ObservationIgnored private var optionsFailure: PresentedError?
  @ObservationIgnored private let context: NovelContext

  init(context: NovelContext) {
    self.context = context
  }

  func choose(_ kind: Kind, title: String) async {
    guard kind != .project else { return await prepare(kind, title: title) }
    guard !isPreparing else { return }
    isPreparing = true
    defer { isPreparing = false }
    do {
      let count = try await context.store.exportChapterCount(novel: context.novel)
      guard count.total(includingDrafts: true) > 0 else { throw ExportError.noChapters }
      options = Options(kind: kind, title: title, count: count)
      isShowingOptions = true
    } catch {
      failure = ExportErrors.presented(error)
    }
  }

  /// Leaves the save panel to `optionsClosed`: a panel presented while the options sheet is still up never shows.
  func confirmOptions(at date: Date = Date()) async {
    guard let options, !isPreparing else { return }
    isPreparing = true
    defer { isPreparing = false }
    do {
      prepared = try await build(options.kind, title: options.title, includingDrafts: options.includesDrafts, at: date)
    } catch {
      optionsFailure = ExportErrors.presented(error)
    }
    isShowingOptions = false
  }

  func optionsClosed() {
    failure = optionsFailure
    optionsFailure = nil
    isExporting = prepared != nil
  }

  private func prepare(_ kind: Kind, title: String, at date: Date = Date()) async {
    guard !isPreparing else { return }
    isPreparing = true
    defer { isPreparing = false }
    do {
      prepared = try await build(kind, title: title, includingDrafts: true, at: date)
      isExporting = true
    } catch {
      failure = ExportErrors.presented(error)
    }
  }

  func finish() {
    isExporting = false
    prepared = nil
  }

  func dismissFailure() { failure = nil }

  private func build(_ kind: Kind, title: String, includingDrafts: Bool, at date: Date) async throws -> Prepared {
    switch kind {
    case .manuscript:
      let text = try await context.store.exportManuscript(novel: context.novel, includingDrafts: includingDrafts)
      guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ExportError.noChapters }
      return Prepared(document: ExportDocument(data: Data(text.utf8)), type: ExportDocument.markdown, filename: Self.filename(title, extension: "md"))
    case .package:
      let package = try await context.store.exportPackage(novel: context.novel, includingDrafts: includingDrafts, at: date)
      return Prepared(document: ExportDocument(data: package.bytes), type: ExportDocument.novelPackage, filename: package.filename)
    case .project:
      let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
      let archive = try await context.store.exportProject(novel: context.novel, appVersion: version, at: date)
      return Prepared(document: ExportDocument(data: archive.bytes), type: ExportDocument.projectArchive, filename: archive.filename)
    }
  }

  nonisolated static func filename(_ title: String, extension pathExtension: String) -> String {
    let cleaned = title.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)).joined(separator: " ")
    let name = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return "\(name.isEmpty ? "Novel" : name).\(pathExtension)"
  }
}

extension ExportDocument: Equatable {
  static func == (left: ExportDocument, right: ExportDocument) -> Bool { left.data == right.data }
}
