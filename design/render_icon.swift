// Renders the macOS AppIcon and DockIcon assets from vector drawing code.
// 从矢量绘制代码渲染 macOS AppIcon 与 DockIcon 全尺寸资源。
//
// Usage / 用法（在仓库根目录运行）:
//   swift design/render_icon.swift [assets-dir]
// Default assets-dir: macos/Runner/Assets.xcassets
// Writes AppIcon.appiconset/app_icon_{16..1024}.png and
// DockIcon.imageset/dock_icon_{512,1024}.png.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let assetsDirectory =
  CommandLine.arguments.count > 1
  ? CommandLine.arguments[1] : "macos/Runner/Assets.xcassets"
let appIconDirectory = "\(assetsDirectory)/AppIcon.appiconset"
let dockIconDirectory = "\(assetsDirectory)/DockIcon.imageset"
let fm = FileManager.default
try fm.createDirectory(atPath: appIconDirectory, withIntermediateDirectories: true)
try fm.createDirectory(atPath: dockIconDirectory, withIntermediateDirectories: true)

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    red: CGFloat((hex >> 16) & 0xFF) / 255,
    green: CGFloat((hex >> 8) & 0xFF) / 255,
    blue: CGFloat(hex & 0xFF) / 255,
    alpha: alpha)
}

/// Draws the icon into a `size`-pixel bitmap using a 1024pt top-left canvas.
/// 在 1024pt、左上角为原点的画布上绘制图标，并输出 `size` 像素位图。
func drawIcon(size: Int) -> CGImage? {
  guard
    let context = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8,
      bytesPerRow: size * 4, space: sRGB,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  else { return nil }
  let scale = CGFloat(size) / 1024
  context.scaleBy(x: scale, y: scale)
  context.translateBy(x: 0, y: 1024)
  context.scaleBy(x: 1, y: -1)

  // macOS icon grid: 824pt rounded tile centered in the 1024pt canvas, so the
  // transparent margin matches neighbouring system icons in Finder and Dock.
  let bounds = CGRect(x: 100, y: 100, width: 824, height: 824)
  let surface = CGPath(
    roundedRect: bounds, cornerWidth: 185, cornerHeight: 185, transform: nil)

  context.saveGState()
  context.setShadow(
    offset: CGSize(width: 0, height: 14), blur: 28, color: rgb(0x000000, 0.4))
  context.setFillColor(rgb(0x0C0E14))
  context.addPath(surface)
  context.fillPath()
  context.restoreGState()

  let cyan = rgb(0x22D3EE)
  let violet = rgb(0xA855F7)
  let pink = rgb(0xF472B6)
  let nodeCenter = rgb(0x10131B)

  // Dark ink tile with a soft violet glow behind the mark.
  context.saveGState()
  context.addPath(surface)
  context.clip()
  context.drawLinearGradient(
    CGGradient(
      colorsSpace: sRGB,
      colors: [rgb(0x262C3A), rgb(0x161A24), rgb(0x0C0E14)] as CFArray,
      locations: [0, 0.55, 1])!,
    start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
  context.drawRadialGradient(
    CGGradient(
      colorsSpace: sRGB,
      colors: [violet.copy(alpha: 0.22)!, violet.copy(alpha: 0)!] as CFArray,
      locations: [0, 1])!,
    startCenter: CGPoint(x: 512, y: 512), startRadius: 0,
    endCenter: CGPoint(x: 512, y: 512), endRadius: 420, options: [])
  context.restoreGState()

  // Original "branch out" mark: a main line with two commits and a feature
  // branch leaving it with vertical tangents. The main line is visually heavier
  // than the branch, so the mark sits 28pt right of its geometric center.
  // 主线比分支更重，因此图形相对几何中心右移 28pt，以视觉居中。
  let opticalOffset: CGFloat = 28
  let mainX: CGFloat = 400 + opticalOffset
  let branchX: CGFloat = 624 + opticalOffset
  let top = CGPoint(x: mainX, y: 300)
  let bottom = CGPoint(x: mainX, y: 724)
  let tip = CGPoint(x: branchX, y: 400)
  let forkStart = CGPoint(x: mainX, y: 660)

  /// Strokes `path` with a neon gradient plus a wider translucent halo.
  /// 以霓虹渐变描边 `path`，并在外侧叠加更宽的半透明光晕。
  func neonStroke(_ path: CGPath, from: CGPoint, to: CGPoint, colors: [CGColor]) {
    let gradient = CGGradient(
      colorsSpace: sRGB, colors: colors as CFArray, locations: nil)!
    for (width, alpha) in [(CGFloat(106), CGFloat(0.16)), (56, 1)] {
      context.saveGState()
      context.addPath(path)
      context.setLineWidth(width)
      context.setLineCap(.round)
      context.setLineJoin(.round)
      context.replacePathWithStrokedPath()
      context.clip()
      context.setAlpha(alpha)
      context.drawLinearGradient(
        gradient, start: from, end: to,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      context.restoreGState()
    }
  }

  let branch = CGMutablePath()
  branch.move(to: forkStart)
  branch.addCurve(
    to: CGPoint(x: branchX, y: 470),
    control1: CGPoint(x: mainX, y: 560),
    control2: CGPoint(x: branchX, y: 580))
  neonStroke(branch, from: forkStart, to: tip, colors: [violet, pink])

  let main = CGMutablePath()
  main.move(to: top)
  main.addLine(to: bottom)
  neonStroke(main, from: top, to: bottom, colors: [cyan, violet])

  // Commit nodes: glowing lane-colored ring around a dark center.
  func node(_ center: CGPoint, _ color: CGColor) {
    let radius: CGFloat = 72
    let outer = CGRect(
      x: center.x - radius, y: center.y - radius,
      width: radius * 2, height: radius * 2)
    context.saveGState()
    context.setShadow(offset: .zero, blur: 36, color: color.copy(alpha: 0.75)!)
    context.setFillColor(color)
    context.fillEllipse(in: outer)
    context.restoreGState()
    context.setFillColor(nodeCenter)
    context.fillEllipse(in: outer.insetBy(dx: radius - 38, dy: radius - 38))
  }
  node(top, cyan)
  node(bottom, violet)
  node(tip, pink)

  // Hairline rim highlight.
  context.setStrokeColor(rgb(0xFFFFFF, 0.10))
  context.setLineWidth(4)
  context.addPath(
    CGPath(
      roundedRect: bounds.insetBy(dx: 2, dy: 2),
      cornerWidth: 183, cornerHeight: 183, transform: nil))
  context.strokePath()

  // Keep at least one fully transparent pixel even in the 16 px rendition;
  // the soft tile shadow must never become an opaque canvas matte.
  context.clear(CGRect(x: 0, y: 0, width: 1024, height: 56))
  context.clear(CGRect(x: 0, y: 968, width: 1024, height: 56))
  context.clear(CGRect(x: 0, y: 0, width: 56, height: 1024))
  context.clear(CGRect(x: 968, y: 0, width: 56, height: 1024))
  return context.makeImage()
}

/// Writes one PNG rendition to `path`.
/// 将单个尺寸的 PNG 写入 `path`。
func write(size: Int, to path: String) {
  guard let image = drawIcon(size: size),
    let destination = CGImageDestinationCreateWithURL(
      URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
  else {
    fputs("failed to render \(path)\n", stderr)
    exit(1)
  }
  CGImageDestinationAddImage(destination, image, nil)
  guard CGImageDestinationFinalize(destination) else {
    fputs("failed to write \(path)\n", stderr)
    exit(1)
  }
  print("wrote \(path)")
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
  write(size: size, to: "\(appIconDirectory)/app_icon_\(size).png")
}
for size in [512, 1024] {
  write(size: size, to: "\(dockIconDirectory)/dock_icon_\(size).png")
}
