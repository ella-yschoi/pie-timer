import AppKit
import SwiftUI

enum DialShape: String, CaseIterable {
    case pie, cat, catFace, sleepyCat

    var name: String {
        switch self {
        case .pie: "Pie"
        case .cat: "Cat"
        case .catFace: "Cat Face"
        case .sleepyCat: "Sleepy Cat"
        }
    }

    var isCat: Bool { self != .pie }
    /// The resting hand shows where the sector starts; faces show the face instead.
    var showsIdleHand: Bool { self == .pie || self == .cat }
}

/// Round British Shorthair head and face in a 16x16 box, y up (AppKit). SwiftUI flips it with `UnitPath`.
enum CatGeometry {
    static let box: CGFloat = 16
    static let center = CGPoint(x: 8, y: 6.8)  // where the sector starts and the drag is measured from
    static let lineWidth: CGFloat = 0.9         // outline in the menu bar icon

    static let head: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 8, y: 0.6))
        p.addCurve(to: CGPoint(x: 14.24, y: 9.6), control1: CGPoint(x: 12.6, y: 0.6), control2: CGPoint(x: 15.9, y: 4.6))
        p.addCurve(to: CGPoint(x: 13.3, y: 14.3), control1: CGPoint(x: 14.6, y: 11.4), control2: CGPoint(x: 14.2, y: 14.1))
        p.addCurve(to: CGPoint(x: 10.9, y: 12.1), control1: CGPoint(x: 12.6, y: 14.5), control2: CGPoint(x: 11.6, y: 13.0))
        p.addCurve(to: CGPoint(x: 5.1, y: 12.1), control1: CGPoint(x: 9.2, y: 12.8), control2: CGPoint(x: 6.8, y: 12.8))
        p.addCurve(to: CGPoint(x: 2.7, y: 14.3), control1: CGPoint(x: 4.4, y: 13.0), control2: CGPoint(x: 3.4, y: 14.5))
        p.addCurve(to: CGPoint(x: 1.76, y: 9.6), control1: CGPoint(x: 1.8, y: 14.1), control2: CGPoint(x: 1.4, y: 11.4))
        p.addCurve(to: CGPoint(x: 8, y: 0.6), control1: CGPoint(x: 0.1, y: 4.6), control2: CGPoint(x: 3.4, y: 0.6))
        p.closeSubpath()
        return p
    }()

    /// Filled parts of the face: round nose, plus round eyes when awake. Small, low eyes look gentle.
    static func faceFill(sleepy: Bool) -> CGPath {
        let p = CGMutablePath()
        if !sleepy {
            p.addEllipse(in: CGRect(x: 4.2, y: 5.9, width: 1.6, height: 1.8))
            p.addEllipse(in: CGRect(x: 10.2, y: 5.9, width: 1.6, height: 1.8))
        }
        p.addEllipse(in: CGRect(x: 7.25, y: 4.55, width: 1.5, height: 1.05))
        return p
    }

    /// Closed, smiling eyes (stroked).
    static let sleepyEyes: CGPath = {
        let p = CGMutablePath()
        for x in [5.25, 10.75] {
            // Start a new subpath, or addArc joins the two eyes with a line.
            p.move(to: CGPoint(x: x + 1.1 * cos(200 * .pi / 180), y: 7.6 + 1.1 * sin(200 * .pi / 180)))
            p.addArc(center: CGPoint(x: x, y: 7.6), radius: 1.1,
                     startAngle: 200 * .pi / 180, endAngle: 340 * .pi / 180, clockwise: false)
        }
        return p
    }()

    /// Small "w" mouth under the nose (stroked).
    static let mouth: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 8, y: 4.6))
        p.addArc(center: CGPoint(x: 7.35, y: 4.35), radius: 0.65, startAngle: 0, endAngle: .pi * 1.1, clockwise: true)
        p.move(to: CGPoint(x: 8, y: 4.6))
        p.addArc(center: CGPoint(x: 8.65, y: 4.35), radius: 0.65, startAngle: .pi, endAngle: -0.1 * .pi, clockwise: false)
        return p
    }()
    static let mouthWidth: CGFloat = 0.5
    static let sleepyEyeWidth: CGFloat = 0.9
}

let menuBarIconSize: CGFloat = 16

/// Menu bar icon: colored sector from 12 o'clock, counter-clockwise, on a 60-minute dial.
func menuBarImage(shape: DialShape, fraction: Double, color: NSColor, paused: Bool) -> NSImage {
    let size = menuBarIconSize
    let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        let fill = color.withAlphaComponent(paused ? 0.45 : 1)
        let ink = NSColor.labelColor.withAlphaComponent(0.75)

        if !shape.isCat {
            let inset = rect.insetBy(dx: 1, dy: 1)
            let center = NSPoint(x: rect.midX, y: rect.midY)
            if fraction > 0 {
                fill.setFill()
                sectorPath(center: center, radius: inset.width / 2 - 1.5, fraction: fraction).fill()
            } else {
                drawHand(center: center, length: 5, color: color)
            }
            let ring = NSBezierPath(ovalIn: inset)
            ring.lineWidth = 1.2
            ink.setStroke()
            ring.stroke()
            return true
        }

        guard let cg = NSGraphicsContext.current?.cgContext else { return false }
        cg.scaleBy(x: rect.width / CatGeometry.box, y: rect.height / CatGeometry.box)
        if fraction > 0 {
            cg.saveGState()
            cg.addPath(CatGeometry.head)
            cg.clip()
            fill.setFill()
            sectorPath(center: CatGeometry.center, radius: CatGeometry.box, fraction: fraction).fill()
            cg.restoreGState()
        } else if shape.showsIdleHand {
            drawHand(center: CatGeometry.center, length: 4.2, color: color)
        }
        if shape != .cat {
            // One layer, faded once: drawn one by one, the semi-transparent nose and mouth darken where they overlap.
            cg.saveGState()
            cg.setAlpha(0.75)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
            cg.setFillColor(NSColor.labelColor.cgColor)
            cg.setStrokeColor(NSColor.labelColor.cgColor)
            cg.setLineCap(.round)
            cg.addPath(CatGeometry.faceFill(sleepy: shape == .sleepyCat))
            cg.fillPath()
            cg.setLineWidth(CatGeometry.mouthWidth)
            cg.addPath(CatGeometry.mouth)
            cg.strokePath()
            if shape == .sleepyCat {
                cg.setLineWidth(CatGeometry.sleepyEyeWidth)
                cg.addPath(CatGeometry.sleepyEyes)
                cg.strokePath()
            }
            cg.endTransparencyLayer()
            cg.restoreGState()
        }
        cg.setStrokeColor(ink.cgColor)
        cg.setLineWidth(CatGeometry.lineWidth)
        cg.setLineJoin(.round)
        cg.addPath(CatGeometry.head)
        cg.strokePath()
        return true
    }
    image.isTemplate = false  // keep the chosen color
    return image
}

/// Icon and text as one image. The text sits in a slot as wide as "88m", with digits of equal width:
/// the menu bar keeps an item's right edge in place, so any change in width would move the icon.
/// Now it only moves when the text appears, disappears or turns into "Done" (no slack kept for that).
func statusImage(icon: NSImage, text: String) -> NSImage {
    guard !text.isEmpty else { return icon }
    let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
    func width(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: attrs).width) }
    let gap: CGFloat = 4
    let textSize = (text as NSString).size(withAttributes: attrs)
    let size = NSSize(width: icon.size.width + gap + max(width("88m"), width(text)),
                      height: max(icon.size.height, ceil(textSize.height)))
    let image = NSImage(size: size, flipped: false) { _ in
        icon.draw(in: NSRect(x: 0, y: (size.height - icon.size.height) / 2,
                             width: icon.size.width, height: icon.size.height))
        (text as NSString).draw(at: NSPoint(x: icon.size.width + gap, y: (size.height - textSize.height) / 2),
                                withAttributes: attrs)
        return true
    }
    image.isTemplate = false
    return image
}

private func sectorPath(center: NSPoint, radius: CGFloat, fraction: Double) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: center)
    p.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 + 360 * fraction, clockwise: false)
    p.close()
    return p
}

/// Idle/done: a hand resting at 12, where the sector will start. Sizes are for a 16pt icon.
private func drawHand(center: NSPoint, length: CGFloat, color: NSColor) {
    let hand = NSBezierPath()
    hand.move(to: center)
    hand.line(to: NSPoint(x: center.x, y: center.y + length))
    hand.lineWidth = 1.6
    hand.lineCapStyle = .round
    color.setStroke()
    hand.stroke()
    color.setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - 1.4, y: center.y - 1.4, width: 2.8, height: 2.8)).fill()
}

/// A `CatGeometry` path (16x16 box, y up) scaled into a SwiftUI frame (y down).
struct UnitPath: Shape {
    private let path: Path  // Path, not CGPath: Shape must be Sendable
    init(path: CGPath) { self.path = Path(path) }

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / CatGeometry.box
        let t = CGAffineTransform(translationX: rect.minX, y: rect.minY + CatGeometry.box * s).scaledBy(x: s, y: -s)
        return path.applying(t)
    }
}
