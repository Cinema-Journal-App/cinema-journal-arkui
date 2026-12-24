import Foundation
import CoreGraphics
import ImageIO

// 只读样票像素。二维码与 Code 128 的位置取自 fixtures/tickets 两张合成票。
func check(_ path: String, masked: Bool) -> Bool {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width == (masked ? 1600 : 2000),
          abs(Double(image.height) / Double(image.width) - 2050 / 3200.0) < 0.001,
          let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
          let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let scale = Double(image.width) / 1600
    for (left, top, right, bottom) in [(1130, 389, 1468, 729), (196, 758, 881, 910)] {
        var dark = 0, light = 0
        for y in stride(from: top, through: bottom, by: 7) {
            for x in stride(from: left, through: right, by: 7) {
                let value = pixels[Int(Double(y) * scale) * image.width + Int(Double(x) * scale)]
                if masked && value >= 20 {
                    print("票码未完整遮盖 (\(x), \(y))，灰度 \(value)")
                    return false
                }
                if value < 25 { dark += 1 }
                if value > 230 { light += 1 }
            }
        }
        if !masked && (dark < 100 || light < 100) { return false }
    }
    return pixels[0] > 240
}

if !check(CommandLine.arguments[1], masked: CommandLine.arguments[2] == "masked") {
    print("样票尺寸、方向或码区像素不符")
    exit(1)
}
