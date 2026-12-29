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

// MARK: - Original 3D Liquid Glass AppIcon.icns

func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func drawGlassSpecularHighlight(_ ctx: CGContext, path: CGPath, bounds: CGRect, alpha: CGFloat = 0.55) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let colors = [
        NSColor(white: 1.0, alpha: alpha).cgColor,
        NSColor(white: 1.0, alpha: alpha * 0.25).cgColor,
        NSColor(white: 1.0, alpha: 0.0).cgColor,
    ] as CFArray
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.42, 1]) {
        ctx.drawLinearGradient(
            g,
            start: CGPoint(x: bounds.midX, y: bounds.maxY),
            end: CGPoint(x: bounds.midX, y: bounds.minY + bounds.height * 0.35),
            options: []
        )
    }
    ctx.restoreGState()
}

func drawAppIcon(size: CGFloat) -> NSImage {
    drawOnCanvas(size: size) { ctx, s in
        ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Layer 0: Deep soft ambient drop shadow beneath the glass tile
        let pad = s * 0.095
        let tileRect = CGRect(x: pad, y: pad - s * 0.008, width: s - pad * 2, height: s - pad * 2)
        let tileCorner = s * 0.225
        let tilePath = roundedRectPath(tileRect, radius: tileCorner)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.028), blur: s * 0.065,
                      color: NSColor(calibratedRed: 0.02, green: 0.05, blue: 0.14, alpha: 0.55).cgColor)
        ctx.addPath(tilePath)
        ctx.setFillColor(NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.13, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Layer 1: Dark obsidian translucent base with internal radial caustic pools
        ctx.saveGState()
        ctx.addPath(tilePath)
        ctx.clip()

        let baseColors = [
            NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.18, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.09, alpha: 1).cgColor,
        ] as CFArray
        if let baseGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: baseColors, locations: [0, 1]) {
            ctx.drawLinearGradient(baseGrad,
                                   start: CGPoint(x: tileRect.minX, y: tileRect.maxY),
                                   end: CGPoint(x: tileRect.maxX, y: tileRect.minY),
                                   options: [])
        }

        // Cool sapphire & ice-cyan caustic light refractions inside the glass
        func drawGlow(center: CGPoint, radius: CGFloat, color: NSColor) {
            let glowColors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: radius, options: [])
            }
        }
        drawGlow(center: CGPoint(x: s * 0.28, y: s * 0.72), radius: s * 0.46,
                 color: NSColor(calibratedRed: 0.26, green: 0.62, blue: 1.0, alpha: 0.36))
        drawGlow(center: CGPoint(x: s * 0.76, y: s * 0.26), radius: s * 0.44,
                 color: NSColor(calibratedRed: 0.14, green: 0.85, blue: 0.78, alpha: 0.26))
        drawGlow(center: CGPoint(x: s * 0.68, y: s * 0.78), radius: s * 0.30,
                 color: NSColor(calibratedRed: 0.68, green: 0.74, blue: 1.0, alpha: 0.22))

        // Subtle curved refraction ribbon across the back glass layer
        let ribbon = CGMutablePath()
        ribbon.move(to: CGPoint(x: tileRect.minX - s * 0.05, y: s * 0.62))
        ribbon.addCurve(to: CGPoint(x: tileRect.maxX + s * 0.05, y: s * 0.40),
                        control1: CGPoint(x: s * 0.36, y: s * 0.84),
                        control2: CGPoint(x: s * 0.64, y: s * 0.22))
        ribbon.addLine(to: CGPoint(x: tileRect.maxX + s * 0.05, y: tileRect.maxY + s * 0.05))
        ribbon.addLine(to: CGPoint(x: tileRect.minX - s * 0.05, y: tileRect.maxY + s * 0.05))
        ribbon.closeSubpath()
        ctx.saveGState()
        ctx.addPath(ribbon)
        ctx.clip()
        let ribColors = [
            NSColor(white: 1, alpha: 0.14).cgColor,
            NSColor(white: 1, alpha: 0.02).cgColor,
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: ribColors, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: s * 0.2, y: s * 0.88), end: CGPoint(x: s * 0.7, y: s * 0.32), options: [])
        }
        ctx.restoreGState()
        ctx.restoreGState()

        // Rim refraction stroke on outer glass tile (bright top-left, subtle cool bottom-right)
        ctx.saveGState()
        ctx.addPath(tilePath)
        ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.32).cgColor)
        ctx.setLineWidth(max(1.5, s * 0.012))
        ctx.strokePath()
        let innerTile = tileRect.insetBy(dx: s * 0.012, dy: s * 0.012)
        ctx.addPath(roundedRectPath(innerTile, radius: tileCorner - s * 0.012))
        ctx.setStrokeColor(NSColor(calibratedRed: 0.55, green: 0.84, blue: 1.0, alpha: 0.22).cgColor)
        ctx.setLineWidth(max(1.0, s * 0.008))
        ctx.strokePath()
        ctx.restoreGState()

        // Layer 2: Back translucent floating glass disc (adds strong 3D parallax depth)
        let haloRect = CGRect(x: s * 0.18, y: s * 0.22, width: s * 0.54, height: s * 0.54)
        let haloPath = CGPath(ellipseIn: haloRect, transform: nil)
        ctx.saveGState()
        ctx.addPath(haloPath)
        ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
        ctx.setLineWidth(max(1.0, s * 0.008))
        ctx.strokePath()
        ctx.addPath(haloPath)
        ctx.clip()
        let haloColors = [
            NSColor(white: 1, alpha: 0.13).cgColor,
            NSColor(calibratedRed: 0.45, green: 0.78, blue: 1.0, alpha: 0.04).cgColor,
            NSColor(white: 0, alpha: 0.0).cgColor,
        ] as CFArray
        if let hg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: haloColors, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(hg, start: CGPoint(x: haloRect.minX, y: haloRect.maxY),
                                   end: CGPoint(x: haloRect.maxX, y: haloRect.minY), options: [])
        }
        ctx.restoreGState()

        // Layer 3: Sculpted 3D frosted-ceramic AirPods case body (slightly tilted for depth)
        ctx.saveGState()
        let pivot = CGPoint(x: s * 0.43, y: s * 0.44)
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: 0.10)
        ctx.translateBy(x: -pivot.x, y: -pivot.y)

        let caseW = s * 0.46
        let caseH = s * 0.37
        let caseRect = CGRect(x: pivot.x - caseW / 2, y: pivot.y - caseH / 2, width: caseW, height: caseH)
        let caseCorner = s * 0.115
        let casePath = roundedRectPath(caseRect, radius: caseCorner)

        // Heavy layered 3D shadow cast onto glass backplate
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: s * 0.015, height: -s * 0.036), blur: s * 0.075,
                      color: NSColor(calibratedRed: 0.0, green: 0.04, blue: 0.14, alpha: 0.62).cgColor)
        ctx.addPath(casePath)
        ctx.setFillColor(NSColor(white: 0.96, alpha: 0.92).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Multi-stop translucent frosted glass/ceramic body shading
        ctx.saveGState()
        ctx.addPath(casePath)
        ctx.clip()
        let bodyGradColors = [
            NSColor(calibratedRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.96).cgColor,
            NSColor(calibratedRed: 0.90, green: 0.94, blue: 0.99, alpha: 0.88).cgColor,
            NSColor(calibratedRed: 0.72, green: 0.80, blue: 0.91, alpha: 0.82).cgColor,
            NSColor(calibratedRed: 0.86, green: 0.93, blue: 1.0, alpha: 0.90).cgColor,
        ] as CFArray
        if let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bodyGradColors, locations: [0, 0.48, 0.82, 1]) {
            ctx.drawLinearGradient(bg, start: CGPoint(x: caseRect.minX, y: caseRect.maxY),
                                   end: CGPoint(x: caseRect.maxX, y: caseRect.minY), options: [])
        }

        // Specular top dome reflection (makes it read as curved 3D glass!)
        let domeRect = CGRect(x: caseRect.minX - caseW * 0.06, y: caseRect.midY + caseH * 0.04,
                              width: caseW * 1.12, height: caseH * 0.54)
        let domePath = CGPath(ellipseIn: domeRect, transform: nil)
        ctx.saveGState()
        ctx.addPath(domePath)
        ctx.clip()
        let domeColors = [
            NSColor(white: 1, alpha: 0.72).cgColor,
            NSColor(white: 1, alpha: 0.08).cgColor,
        ] as CFArray
        if let dg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: domeColors, locations: [0, 1]) {
            ctx.drawLinearGradient(dg, start: CGPoint(x: domeRect.midX, y: domeRect.maxY),
                                   end: CGPoint(x: domeRect.midX, y: domeRect.minY), options: [])
        }
        ctx.restoreGState()

        // Inner bottom cyan bounce light
        let bounceCenter = CGPoint(x: caseRect.midX + caseW * 0.14, y: caseRect.minY + caseH * 0.08)
        let bounceColors = [
            NSColor(calibratedRed: 0.30, green: 0.88, blue: 0.98, alpha: 0.38).cgColor,
            NSColor(calibratedRed: 0.30, green: 0.88, blue: 0.98, alpha: 0.0).cgColor,
        ] as CFArray
        if let bng = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bounceColors, locations: [0, 1]) {
            ctx.drawRadialGradient(bng, startCenter: bounceCenter, startRadius: 0,
                                   endCenter: bounceCenter, endRadius: caseW * 0.45, options: [])
        }

        // Recessed lid groove seam (dark shadow line + crisp bottom white lip)
        let seamY = caseRect.minY + caseH * 0.61
        ctx.setStrokeColor(NSColor(calibratedRed: 0.35, green: 0.44, blue: 0.58, alpha: 0.38).cgColor)
        ctx.setLineWidth(max(1.2, s * 0.011))
        ctx.move(to: CGPoint(x: caseRect.minX, y: seamY))
        ctx.addLine(to: CGPoint(x: caseRect.maxX, y: seamY))
        ctx.strokePath()
        ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.72).cgColor)
        ctx.setLineWidth(max(1.0, s * 0.007))
        ctx.move(to: CGPoint(x: caseRect.minX, y: seamY - s * 0.010))
        ctx.addLine(to: CGPoint(x: caseRect.maxX, y: seamY - s * 0.010))
        ctx.strokePath()
        ctx.restoreGState()

        // Crisp 3D rim edge highlight around the case
        ctx.addPath(casePath)
        ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.85).cgColor)
        ctx.setLineWidth(max(1.5, s * 0.012))
        ctx.strokePath()

        // Luminous recessed status LED jewel
        let ledCenter = CGPoint(x: caseRect.midX, y: seamY - s * 0.078)
        let ledHalo = CGPath(ellipseIn: CGRect(x: ledCenter.x - s * 0.042, y: ledCenter.y - s * 0.042,
                                               width: s * 0.084, height: s * 0.084), transform: nil)
        ctx.saveGState()
        ctx.addPath(ledHalo)
        ctx.clip()
        let ledGlowColors = [
            NSColor(calibratedRed: 0.16, green: 0.96, blue: 0.68, alpha: 0.75).cgColor,
            NSColor(calibratedRed: 0.16, green: 0.96, blue: 0.68, alpha: 0.0).cgColor,
        ] as CFArray
        if let lg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: ledGlowColors, locations: [0, 1]) {
            ctx.drawRadialGradient(lg, startCenter: ledCenter, startRadius: 0,
                                   endCenter: ledCenter, endRadius: s * 0.042, options: [])
        }
        ctx.restoreGState()
        let ledR = s * 0.016
        ctx.setFillColor(NSColor(calibratedRed: 0.14, green: 0.96, blue: 0.66, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: ledCenter.x - ledR, y: ledCenter.y - ledR, width: ledR * 2, height: ledR * 2))
        ctx.setFillColor(NSColor(white: 1, alpha: 0.85).cgColor)
        ctx.fillEllipse(in: CGRect(x: ledCenter.x - ledR * 0.45, y: ledCenter.y + ledR * 0.1,
                                   width: ledR * 0.7, height: ledR * 0.7))
        ctx.restoreGState()

        // Layer 4: Floating translucent liquid-glass motion waves above the case
        ctx.saveGState()
        ctx.setLineCap(.round)
        for i in 0..<2 {
            let r = s * (0.195 + CGFloat(i) * 0.068)
            let center = CGPoint(x: s * 0.40, y: s * 0.56)
            ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.025,
                          color: NSColor(calibratedRed: 0.25, green: 0.82, blue: 1.0, alpha: 0.45).cgColor)
            ctx.setStrokeColor(NSColor(calibratedRed: 0.62, green: 0.93, blue: 1.0, alpha: i == 0 ? 0.88 : 0.46).cgColor)
            ctx.setLineWidth(max(2.0, s * (i == 0 ? 0.028 : 0.020)))
            ctx.addArc(center: center, radius: r, startAngle: .pi * 0.30, endAngle: .pi * 0.74, clockwise: false)
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Layer 5: Floating 3D liquid-glass cursor prism overlapping front-right
        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: s * 0.56, y: s * 0.57))
        arrow.addLine(to: CGPoint(x: s * 0.56, y: s * 0.21))
        arrow.addLine(to: CGPoint(x: s * 0.65, y: s * 0.295))
        arrow.addLine(to: CGPoint(x: s * 0.72, y: s * 0.175))
        arrow.addLine(to: CGPoint(x: s * 0.778, y: s * 0.205))
        arrow.addLine(to: CGPoint(x: s * 0.708, y: s * 0.325))
        arrow.addLine(to: CGPoint(x: s * 0.835, y: s * 0.335))
        arrow.closeSubpath()

        // Strong floating shadow cast onto the case below
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: -s * 0.015, height: -s * 0.032), blur: s * 0.055,
                      color: NSColor(calibratedRed: 0.0, green: 0.05, blue: 0.16, alpha: 0.62).cgColor)
        ctx.addPath(arrow)
        ctx.setFillColor(NSColor(calibratedRed: 0.12, green: 0.68, blue: 0.98, alpha: 0.85).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Liquid glass cyan-to-sapphire translucent body inside the cursor
        ctx.saveGState()
        ctx.addPath(arrow)
        ctx.clip()
        let curColors = [
            NSColor(calibratedRed: 0.66, green: 0.95, blue: 1.0, alpha: 0.95).cgColor,
            NSColor(calibratedRed: 0.14, green: 0.58, blue: 0.98, alpha: 0.90).cgColor,
            NSColor(calibratedRed: 0.06, green: 0.30, blue: 0.74, alpha: 0.92).cgColor,
        ] as CFArray
        if let cg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: curColors, locations: [0, 0.52, 1]) {
            ctx.drawLinearGradient(cg, start: CGPoint(x: s * 0.56, y: s * 0.57),
                                   end: CGPoint(x: s * 0.82, y: s * 0.18), options: [])
        }
        drawGlassSpecularHighlight(ctx, path: arrow, bounds: CGRect(x: s * 0.55, y: s * 0.17, width: s * 0.30, height: s * 0.42), alpha: 0.62)
        ctx.restoreGState()

        // Beveled bright white glass outline around cursor
        ctx.saveGState()
        ctx.addPath(arrow)
        ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.92).cgColor)
        ctx.setLineWidth(max(1.8, s * 0.019))
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()

        // Layer 6: Subtle top-edge global glass sheen on the entire app tile
        let sheenRect = CGRect(x: tileRect.minX, y: tileRect.midY + tileRect.height * 0.06,
                               width: tileRect.width, height: tileRect.height * 0.46)
        ctx.saveGState()
        ctx.addPath(tilePath)
        ctx.clip()
        let sheenColors = [
            NSColor(white: 1.0, alpha: 0.22).cgColor,
            NSColor(white: 1.0, alpha: 0.04).cgColor,
            NSColor(white: 1.0, alpha: 0.0).cgColor,
        ] as CFArray
        if let sg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sheenColors, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(sg, start: CGPoint(x: sheenRect.midX, y: tileRect.maxY),
                                   end: CGPoint(x: sheenRect.midX, y: sheenRect.minY), options: [])
        }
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
