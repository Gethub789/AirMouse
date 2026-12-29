#!/usr/bin/env swift
// Generates 100% original AirMouse visual and audio assets.
// No files from AirPointer's Assets/ folder (excluded from its MIT license) are used.

import AppKit
import AVFoundation
import Foundation

let args = CommandLine.arguments
let outDir = URL(fileURLWithPath: args.count > 1 ? args[1] : "Resources/Generated", isDirectory: true)
let fm = FileManager.default
try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

// MARK: - Helpers

func savePNG(_ image: NSImage, size: Int, to url: URL) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "make-assets", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bitmap alloc failed"])
    }
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "make-assets", code: 2, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
    }
    try data.write(to: url, options: .atomic)
}

func drawOnCanvas(size: CGFloat, draw: (CGContext, CGFloat) -> Void) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    if let ctx = NSGraphicsContext.current?.cgContext {
        draw(ctx, size)
    }
    img.unlockFocus()
    return img
}

// MARK: - Original AppIcon.icns

func drawAppIcon(size: CGFloat) -> NSImage {
    drawOnCanvas(size: size) { ctx, s in
        let pad = s * 0.08
        let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
        let corner = s * 0.22
        let bgPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

        ctx.saveGState()
        ctx.addPath(bgPath)
        ctx.clip()

        let colors = [
            NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.16, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.10, green: 0.24, blue: 0.44, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.09, green: 0.48, blue: 0.72, alpha: 1).cgColor,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.58, 1]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: s * 0.15, y: s * 0.92),
                end: CGPoint(x: s * 0.85, y: s * 0.08),
                options: []
            )
        }
        ctx.restoreGState()

        // Subtle rim stroke
        ctx.saveGState()
        ctx.addPath(bgPath)
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.18).cgColor)
        ctx.setLineWidth(max(1, s * 0.012))
        ctx.strokePath()
        ctx.restoreGState()

        // Minimalist geometric case silhouette (original artwork)
        let caseW = s * 0.46
        let caseH = s * 0.34
        let caseX = s * 0.19
        let caseY = s * 0.22
        let caseRect = CGRect(x: caseX, y: caseY, width: caseW, height: caseH)
        let casePath = CGPath(roundedRect: caseRect, cornerWidth: s * 0.10, cornerHeight: s * 0.10, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.06, color: NSColor(white: 0, alpha: 0.35).cgColor)
        ctx.addPath(casePath)
        ctx.setFillColor(NSColor(calibratedWhite: 0.97, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Lid seam
        let seamY = caseY + caseH * 0.64
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.72, alpha: 1).cgColor)
        ctx.setLineWidth(max(1, s * 0.012))
        ctx.move(to: CGPoint(x: caseX + s * 0.02, y: seamY))
        ctx.addLine(to: CGPoint(x: caseX + caseW - s * 0.02, y: seamY))
        ctx.strokePath()

        // Status LED
        let ledR = s * 0.016
        ctx.setFillColor(NSColor(calibratedRed: 0.20, green: 0.92, blue: 0.60, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: caseRect.midX - ledR, y: seamY - s * 0.075, width: ledR * 2, height: ledR * 2))
        ctx.restoreGState()

        // Dynamic motion arcs above the case
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedRed: 0.52, green: 0.90, blue: 1.0, alpha: 0.78).cgColor)
        ctx.setLineWidth(max(1.2, s * 0.02))
        ctx.setLineCap(.round)
        for i in 1...2 {
            let r = s * (0.14 + CGFloat(i) * 0.065)
            ctx.addArc(center: CGPoint(x: caseRect.midX, y: caseRect.maxY + s * 0.01),
                       radius: r, startAngle: .pi * 0.24, endAngle: .pi * 0.76, clockwise: false)
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Crisp stylized pointer arrow overlapping bottom-right
        let tip = CGPoint(x: s * 0.57, y: s * 0.56)
        let arrow = CGMutablePath()
        arrow.move(to: tip)
        arrow.addLine(to: CGPoint(x: s * 0.57, y: s * 0.20))
        arrow.addLine(to: CGPoint(x: s * 0.66, y: s * 0.285))
        arrow.addLine(to: CGPoint(x: s * 0.73, y: s * 0.165))
        arrow.addLine(to: CGPoint(x: s * 0.785, y: s * 0.195))
        arrow.addLine(to: CGPoint(x: s * 0.715, y: s * 0.315))
        arrow.addLine(to: CGPoint(x: s * 0.835, y: s * 0.325))
        arrow.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.04, color: NSColor(white: 0, alpha: 0.45).cgColor)
        ctx.addPath(arrow)
        ctx.setFillColor(NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.16, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.addPath(arrow)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(max(1.5, s * 0.022))
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

let iconsetDir = outDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try? fm.removeItem(at: iconsetDir)
try fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let baseIcon = drawAppIcon(size: 1024)
let iconSizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]
for (name, px) in iconSizes {
    try savePNG(baseIcon, size: px, to: iconsetDir.appendingPathComponent(name))
}

let icnsURL = outDir.appendingPathComponent("AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetDir.path, "-o", icnsURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    throw NSError(domain: "make-assets", code: 3, userInfo: [NSLocalizedDescriptionKey: "iconutil failed"])
}
try? fm.removeItem(at: iconsetDir)

// MARK: - Original Schematic Case Art (CaseFront.png + CaseLid00..11.png)

func drawCaseFrame(size: CGFloat, openFraction: Double, upright: Bool) -> NSImage {
    drawOnCanvas(size: size) { ctx, s in
        ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))
        let bodyW = upright ? s * 0.42 : s * 0.56
        let bodyH = upright ? s * 0.56 : s * 0.30
        let bodyX = (s - bodyW) / 2
        let bodyY = upright ? s * 0.22 : s * 0.18
        let corner = s * 0.10

        // Soft floor shadow
        ctx.saveGState()
        ctx.setFillColor(NSColor(white: 0, alpha: 0.16).cgColor)
        ctx.fillEllipse(in: CGRect(x: bodyX + bodyW * 0.08, y: bodyY - s * 0.055, width: bodyW * 0.84, height: s * 0.07))
        ctx.restoreGState()

        // Inner dark cavity when lid is open
        if openFraction > 0.04 {
            let rim = CGRect(x: bodyX + bodyW * 0.06, y: bodyY + bodyH - s * 0.03, width: bodyW * 0.88, height: s * 0.07)
            ctx.setFillColor(NSColor(calibratedWhite: 0.18, alpha: 1).cgColor)
            ctx.addPath(CGPath(roundedRect: rim, cornerWidth: s * 0.03, cornerHeight: s * 0.03, transform: nil))
            ctx.fillPath()

            // Two minimalist bud silhouettes peeking inside
            let budW = bodyW * 0.19
            let budH = s * 0.10 * CGFloat(min(1, openFraction * 1.4))
            for bx in [bodyX + bodyW * 0.22, bodyX + bodyW * 0.59] {
                ctx.setFillColor(NSColor(calibratedWhite: 0.92, alpha: 1).cgColor)
                ctx.fillEllipse(in: CGRect(x: bx, y: bodyY + bodyH - s * 0.01, width: budW, height: budH))
            }
        }

        // Hinge-rotated lid schematic
        let lidH = upright ? bodyH * 0.30 : bodyH * 0.42
        let lidScaleY = CGFloat(max(0.18, cos(openFraction * .pi * 0.46)))
        let lidRise = CGFloat(openFraction) * s * 0.18
        let lidRect = CGRect(x: bodyX, y: bodyY + bodyH - lidH * 0.25 + lidRise, width: bodyW, height: lidH * lidScaleY + s * 0.05)
        let lidPath = CGPath(roundedRect: lidRect, cornerWidth: corner * 0.85, cornerHeight: corner * 0.85, transform: nil)
        ctx.saveGState()
        ctx.addPath(lidPath)
        ctx.setFillColor(NSColor(calibratedRed: 0.93, green: 0.95, blue: 0.98, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.addPath(lidPath)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.65, green: 0.70, blue: 0.78, alpha: 0.85).cgColor)
        ctx.setLineWidth(max(1.5, s * 0.010))
        ctx.strokePath()
        ctx.restoreGState()

        // Main case body
        let bodyRect = CGRect(x: bodyX, y: bodyY, width: bodyW, height: bodyH)
        let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.clip()
        let bodyColors = [
            NSColor(calibratedRed: 0.98, green: 0.99, blue: 1.0, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.86, green: 0.89, blue: 0.94, alpha: 1).cgColor,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bodyColors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: bodyX, y: bodyRect.maxY), end: CGPoint(x: bodyRect.maxX, y: bodyY), options: [])
        }
        ctx.restoreGState()

        ctx.addPath(bodyPath)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.58, green: 0.64, blue: 0.73, alpha: 0.9).cgColor)
        ctx.setLineWidth(max(1.5, s * 0.012))
        ctx.strokePath()

        // Seam line when closed
        if openFraction < 0.05 {
            let seamY = upright ? bodyY + bodyH * 0.70 : bodyY + bodyH * 0.62
            ctx.setStrokeColor(NSColor(calibratedRed: 0.64, green: 0.68, blue: 0.74, alpha: 0.9).cgColor)
            ctx.setLineWidth(max(1, s * 0.009))
            ctx.move(to: CGPoint(x: bodyX + s * 0.02, y: seamY))
            ctx.addLine(to: CGPoint(x: bodyRect.maxX - s * 0.02, y: seamY))
            ctx.strokePath()
        }

        // Front LED indicator
        let ledR = s * 0.016
        let ledY = upright ? bodyY + bodyH * 0.52 : bodyY + bodyH * 0.40
        ctx.setFillColor(openFraction > 0.05
            ? NSColor(calibratedRed: 0.15, green: 0.80, blue: 0.52, alpha: 1).cgColor
            : NSColor(calibratedRed: 0.20, green: 0.62, blue: 0.98, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: bodyRect.midX - ledR, y: ledY - ledR, width: ledR * 2, height: ledR * 2))

        // Subtle pointer highlight ring when upright
        if upright {
            let ringR = s * 0.045
            ctx.setStrokeColor(NSColor(calibratedRed: 0.20, green: 0.62, blue: 0.98, alpha: 0.45).cgColor)
            ctx.setLineWidth(max(1.5, s * 0.010))
            ctx.strokeEllipse(in: CGRect(x: bodyRect.midX - ringR, y: ledY - ringR, width: ringR * 2, height: ringR * 2))
        }
    }
}

try savePNG(drawCaseFrame(size: 512, openFraction: 0.0, upright: true), size: 512, to: outDir.appendingPathComponent("CaseFront.png"))
for i in 0...11 {
    let frac = 1.0 - Double(i) / 11.0  // 00 = open, 11 = closed
    let name = String(format: "CaseLid%02d.png", i)
    try savePNG(drawCaseFrame(size: 512, openFraction: frac, upright: false), size: 512, to: outDir.appendingPathComponent(name))
}

// MARK: - Original Procedural WAV Sounds

func writePCM16WAV(samples: [Float], sampleRate: Double, to url: URL) throws {
    let numSamples = samples.count
    let dataSize = UInt32(numSamples * 2)
    var data = Data()
    data.append(contentsOf: "RIFF".utf8)
    var chunkSize = UInt32(36 + dataSize).littleEndian
    data.append(Data(bytes: &chunkSize, count: 4))
    data.append(contentsOf: "WAVE".utf8)
    data.append(contentsOf: "fmt ".utf8)
    var fmtSize = UInt32(16).littleEndian
    var audioFormat = UInt16(1).littleEndian // PCM
    var numChannels = UInt16(1).littleEndian
    var sr = UInt32(sampleRate).littleEndian
    var byteRate = UInt32(sampleRate * 2).littleEndian
    var blockAlign = UInt16(2).littleEndian
    var bitsPerSample = UInt16(16).littleEndian
    data.append(Data(bytes: &fmtSize, count: 4))
    data.append(Data(bytes: &audioFormat, count: 2))
    data.append(Data(bytes: &numChannels, count: 2))
    data.append(Data(bytes: &sr, count: 4))
    data.append(Data(bytes: &byteRate, count: 4))
    data.append(Data(bytes: &blockAlign, count: 2))
    data.append(Data(bytes: &bitsPerSample, count: 2))
    data.append(contentsOf: "data".utf8)
    var ds = dataSize.littleEndian
    data.append(Data(bytes: &ds, count: 4))
    for s in samples {
        let clamped = max(-1.0, min(1.0, s))
        var pcm = Int16(clamped * 32767.0).littleEndian
        data.append(Data(bytes: &pcm, count: 2))
    }
    try data.write(to: url, options: .atomic)
}

let sr = 44100.0

// TapClick.wav: crisp synthetic 45 ms dual-transient click
let clickCount = Int(sr * 0.045)
var clickSamples = [Float](repeating: 0, count: clickCount)
for i in 0..<clickCount {
    let t = Double(i) / sr
    let env = exp(-t * 145.0)
    let tone = sin(2 * .pi * 1650.0 * t) * 0.55 + sin(2 * .pi * 3100.0 * t) * 0.25
    let pop = (i < 90) ? (Double(90 - i) / 90.0) * 0.35 : 0.0
    clickSamples[i] = Float((tone * env + pop) * 0.55)
}
try writePCM16WAV(samples: clickSamples, sampleRate: sr, to: outDir.appendingPathComponent("TapClick.wav"))

// NotchShimmer.wav: soft synthetic 320 ms chime
let chimeCount = Int(sr * 0.32)
var chimeSamples = [Float](repeating: 0, count: chimeCount)
for i in 0..<chimeCount {
    let t = Double(i) / sr
    let attack = min(1.0, t / 0.012)
    let env1 = attack * exp(-t * 10.5)
    let env2 = max(0.0, t - 0.055) > 0 ? min(1.0, (t - 0.055) / 0.012) * exp(-(t - 0.055) * 9.0) : 0.0
    let s1 = sin(2 * .pi * 587.33 * t) * env1 * 0.35  // D5
    let s2 = sin(2 * .pi * 880.00 * t) * env2 * 0.30  // A5
    chimeSamples[i] = Float(s1 + s2)
}
try writePCM16WAV(samples: chimeSamples, sampleRate: sr, to: outDir.appendingPathComponent("NotchShimmer.wav"))

print("Generated original AirMouse assets in \(outDir.path)")
