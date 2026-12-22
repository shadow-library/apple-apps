import Foundation

/// A small landscape painted from three colours, so UI-test scenarios can hold pictures without shipping files. The PNG's data is stored, not
/// compressed: a compressor's output may change with the system, and scenarios are fingerprinted.
public struct UITestPicture: Sendable {
  public struct Color: Sendable {
    let red: UInt8
    let green: UInt8
    let blue: UInt8

    public init(_ red: UInt8, _ green: UInt8, _ blue: UInt8) {
      self.red = red
      self.green = green
      self.blue = blue
    }

    func mixed(with other: Color, by share: Double) -> Color {
      func mix(_ first: UInt8, _ second: UInt8) -> UInt8 { UInt8(Double(first) + (Double(second) - Double(first)) * share) }
      return Color(mix(red, other.red), mix(green, other.green), mix(blue, other.blue))
    }
  }

  let width: Int
  let height: Int
  let sky: Color
  let horizon: Color
  let land: Color

  public init(width: Int, height: Int, sky: Color, horizon: Color, land: Color) {
    self.width = width
    self.height = height
    self.sky = sky
    self.horizon = horizon
    self.land = land
  }

  public var png: Data {
    var header = Data()
    header.append(bigEndian: UInt32(width))
    header.append(bigEndian: UInt32(height))
    header.append(contentsOf: [8, 2, 0, 0, 0])
    var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    png.append(chunk: "IHDR", header)
    png.append(chunk: "IDAT", Self.stored(pixels))
    png.append(chunk: "IEND", Data())
    return png
  }

  private var pixels: Data {
    var rows = Data(capacity: (width * 3 + 1) * height)
    let radius = Double(min(width, height)) * 0.12
    let sun = (x: Double(width) * 0.7, y: Double(height) * 0.3)
    for y in 0..<height {
      rows.append(0)
      for x in 0..<width {
        let slope = Double(x) / Double(width)
        let hill = Double(height) * (0.62 + 0.18 * abs(slope - 0.35))
        let distance = ((Double(x) - sun.x) * (Double(x) - sun.x) + (Double(y) - sun.y) * (Double(y) - sun.y)).squareRoot()
        let color = Double(y) > hill ? land : distance < radius ? horizon : sky.mixed(with: horizon, by: Double(y) / hill * 0.7)
        rows.append(contentsOf: [color.red, color.green, color.blue])
      }
    }
    return rows
  }

  private static func stored(_ data: Data) -> Data {
    let blockSize = 65_535
    var stream = Data([0x78, 0x01])
    var offset = 0
    while offset < data.count {
      let count = min(blockSize, data.count - offset)
      let length = UInt16(count)
      stream.append(offset + count == data.count ? 1 : 0)
      stream.append(contentsOf: [UInt8(length & 0xFF), UInt8(length >> 8), UInt8(~length & 0xFF), UInt8(~length >> 8)])
      stream.append(data.subdata(in: offset..<(offset + count)))
      offset += count
    }
    var low: UInt32 = 1
    var high: UInt32 = 0
    for byte in data {
      low = (low + UInt32(byte)) % 65_521
      high = (high + low) % 65_521
    }
    stream.append(bigEndian: high << 16 | low)
    return stream
  }
}

extension Data {
  fileprivate mutating func append(bigEndian value: UInt32) {
    append(contentsOf: [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
  }

  fileprivate mutating func append(chunk name: String, _ contents: Data) {
    let body = Data(name.utf8) + contents
    append(bigEndian: UInt32(contents.count))
    append(body)
    append(bigEndian: CRC32.checksum(body))
  }
}
