import Foundation

public enum ReadingManifestError: Error, Equatable, Sendable {
  case malformed
  case wrongFormat(String?)
  case newerVersion(Int)
  case invalidVersion(Int)
}

extension ReadingManifest {
  private struct Header: Decodable {
    let format: String?
    let version: Int?
  }

  public static func decode(from data: Data) throws(ReadingManifestError) -> ReadingManifest {
    let decoder = JSONDecoder()
    let header: Header
    do {
      header = try decoder.decode(Header.self, from: data)
    } catch {
      throw .malformed
    }
    guard header.format == format else { throw .wrongFormat(header.format) }
    guard let version = header.version else { throw .malformed }
    guard version >= 1 else { throw .invalidVersion(version) }
    guard version <= currentVersion else { throw .newerVersion(version) }
    do {
      return try decoder.decode(ReadingManifest.self, from: data)
    } catch {
      throw .malformed
    }
  }
}
