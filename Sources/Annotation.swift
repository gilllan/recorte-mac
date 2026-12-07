import AppKit

enum Tool: Int, CaseIterable {
    case pencil, line, arrow, rect, ellipse, marker, text

    var symbol: String {
        switch self {
        case .pencil: return "pencil"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .marker: return "highlighter"
        case .text: return "textformat"
        }
    }

    var tip: String {
        switch self {
        case .pencil: return "Lápiz (P)"
        case .line: return "Línea (L)"
        case .arrow: return "Flecha (A)"
        case .rect: return "Rectángulo (R)"
        case .ellipse: return "Elipse (E)"
        case .marker: return "Marcador (M)"
        case .text: return "Texto (T)"
        }
    }

    var key: String {
        switch self {
        case .pencil: return "p"
        case .line: return "l"
        case .arrow: return "a"
        case .rect: return "r"
        case .ellipse: return "e"
        case .marker: return "m"
        case .text: return "t"
        }
    }
}

struct Annotation {
    var tool: Tool
    var color: NSColor
    var points: [NSPoint]
    var text = ""

    static let font = NSFont.systemFont(ofSize: 20, weight: .semibold)
    static let lineWidth: CGFloat = 3

    var start: NSPoint { points.first ?? .zero }
    var end: NSPoint { points.last ?? .zero }
    var box: NSRect {
        NSRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    /// Dibuja en el contexto actual (coordenadas de vista volteada, origen arriba-izquierda).
    func draw() {
        switch tool {
        case .pencil, .marker:
            let p = NSBezierPath()
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            p.lineWidth = tool == .marker ? 18 : Annotation.lineWidth
            p.move(to: start)
            for q in points.dropFirst() { p.line(to: q) }
            if points.count == 1 { p.line(to: NSPoint(x: start.x + 0.1, y: start.y)) }
            (tool == .marker ? color.withAlphaComponent(0.4) : color).setStroke()
            p.stroke()

        case .line:
            let p = NSBezierPath()
            p.lineWidth = Annotation.lineWidth
            p.lineCapStyle = .round
            p.move(to: start); p.line(to: end)
            color.setStroke(); p.stroke()

        case .arrow:
            let dx = end.x - start.x, dy = end.y - start.y
            let len = hypot(dx, dy)
            guard len > 2 else { return }
            let ang = atan2(dy, dx)
            let head = min(20, max(10, len * 0.35))
            let spread: CGFloat = 0.45
            let base = NSPoint(x: end.x - cos(ang) * head * 0.8, y: end.y - sin(ang) * head * 0.8)
            let shaft = NSBezierPath()
            shaft.lineWidth = Annotation.lineWidth
            shaft.lineCapStyle = .round
            shaft.move(to: start); shaft.line(to: base)
            color.setStroke(); shaft.stroke()
            let tri = NSBezierPath()
            tri.move(to: end)
            tri.line(to: NSPoint(x: end.x - cos(ang - spread) * head, y: end.y - sin(ang - spread) * head))
            tri.line(to: NSPoint(x: end.x - cos(ang + spread) * head, y: end.y - sin(ang + spread) * head))
            tri.close()
            color.setFill(); tri.fill()

        case .rect:
            let p = NSBezierPath(rect: box)
            p.lineWidth = Annotation.lineWidth
            p.lineJoinStyle = .miter
            color.setStroke(); p.stroke()

        case .ellipse:
            let p = NSBezierPath(ovalIn: box)
            p.lineWidth = Annotation.lineWidth
            color.setStroke(); p.stroke()

        case .text:
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 2
            shadow.shadowOffset = .zero
            NSAttributedString(string: text, attributes: [
                .font: Annotation.font, .foregroundColor: color, .shadow: shadow,
            ]).draw(at: start)
        }
    }
}
