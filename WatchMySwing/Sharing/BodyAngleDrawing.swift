// Draws body angles on a swing photo: the lines measured, a dashed upright or level line to measure from,
// and the name and degrees in a small tag. Cyan, so they stand apart from the yellow tracking lines.
import UIKit

enum BodyAngleDrawing {
    static func draw(_ angles: [BodyAngle], on picture: CGRect, in context: CGContext) {
        let width = picture.height / 300
        let font = UIFont.systemFont(ofSize: picture.height / 48, weight: .semibold)
        func place(_ point: CGPoint) -> CGPoint {
            CGPoint(x: picture.minX + point.x * picture.width, y: picture.minY + (1 - point.y) * picture.height)
        }
        context.saveGState()
        context.setLineCap(.round)
        context.setLineWidth(width)
        context.setStrokeColor(UIColor.cyan.cgColor)
        for angle in angles {
            let points = angle.points.map(place)
            guard points.count >= 2 else { continue }
            let path = CGMutablePath()
            var reference: CGMutablePath?
            let tagAt: CGPoint
            switch angle.kind {
            case .bend:
                guard points.count == 3 else { continue }
                path.move(to: points[0])
                path.addLine(to: points[1])
                path.addLine(to: points[2])
                tagAt = points[1]
            case .fromUpright, .fromLevel:
                path.move(to: points[0])
                path.addLine(to: points[1])
                let length = hypot(points[1].x - points[0].x, points[1].y - points[0].y)
                let line = CGMutablePath()
                line.move(to: points[0])
                line.addLine(to: angle.kind == .fromUpright
                             ? CGPoint(x: points[0].x, y: points[0].y - length)
                             : CGPoint(x: points[0].x + (points[1].x >= points[0].x ? length : -length), y: points[0].y))
                reference = line
                tagAt = CGPoint(x: (points[0].x + points[1].x) / 2, y: (points[0].y + points[1].y) / 2)
            }
            context.addPath(path)
            context.strokePath()
            if let reference {
                context.saveGState()
                context.setLineDash(phase: 0, lengths: [width * 3, width * 3])
                context.addPath(reference)
                context.strokePath()
                context.restoreGState()
            }
            let tag = NSAttributedString(string: " \(angle.name) \(Int(angle.degrees.rounded()))° ", attributes: [
                .font: font, .foregroundColor: UIColor.black, .backgroundColor: UIColor.cyan.withAlphaComponent(0.85),
            ])
            tag.draw(at: CGPoint(x: tagAt.x + width * 4, y: tagAt.y - font.lineHeight / 2))
        }
        context.restoreGState()
    }
}
