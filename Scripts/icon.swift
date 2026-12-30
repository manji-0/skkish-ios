// アプリアイコンを描く。使い方: swift Scripts/icon.swift
import AppKit

let size = 1024
let directory = URL(filePath: "App/Assets.xcassets/AppIcon.appiconset")

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

/// SKKで変換の開始を示す「▽」の中に「あ」を置く。
func draw(_ name: String, top: Int, bottom: Int, triangle: Int, letter: Int) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // App Storeのアイコンは透過を許さないので、アルファなしで描く。
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    let gradient = CGGradient(colorsSpace: space, colors: [color(bottom), color(top)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size), options: [])

    // 角は、同じ色の太い線を重ねて丸める。
    let path = CGMutablePath()
    path.addLines(between: [CGPoint(x: 212, y: 760), CGPoint(x: 812, y: 760), CGPoint(x: 512, y: 240)])
    path.closeSubpath()
    context.setFillColor(color(triangle))
    context.setStrokeColor(color(triangle))
    context.setLineWidth(130)
    context.setLineJoin(.round)
    context.addPath(path)
    context.drawPath(using: .fillStroke)

    let font = NSFont(name: "HiraginoSans-W7", size: 370)!
    let line = CTLineCreateWithAttributedString(NSAttributedString(
        string: "あ", attributes: [.font: font, .foregroundColor: NSColor(cgColor: color(letter))!]
    ))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.textPosition = CGPoint(x: 512 - bounds.midX, y: 612 - bounds.midY)
    CTLineDraw(line, context)

    let image = NSBitmapImageRep(cgImage: context.makeImage()!)
    try image.representation(using: .png, properties: [:])!.write(to: directory.appending(path: "\(name).png"))
}

try draw("light", top: 0x4B6BFB, bottom: 0x2A3FC4, triangle: 0xFFFFFF, letter: 0x2A3FC4)
try draw("dark", top: 0x23283F, bottom: 0x12141F, triangle: 0x7C93FF, letter: 0x12141F)
try draw("tinted", top: 0x2A2A2A, bottom: 0x141414, triangle: 0xE6E6E6, letter: 0x141414)
