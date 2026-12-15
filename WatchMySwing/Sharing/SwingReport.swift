// The swing report as a PDF for sharing: the swing's name and date, the one-line summary, the photos at
// address, top, impact and follow-through, then each measure with its reading and tip. A4 pages.
import UIKit

enum SwingReport {
    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let margin = 40.0

    static func pdf(title: String, subtitle: String, headline: String, photos: [(title: String, image: UIImage)],
                    angles: AngleTable? = nil, notes: [MeasureNote]) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { pdf in
            pdf.beginPage()
            var y = margin
            let width = page.width - 2 * margin
            y = draw(title, font: .systemFont(ofSize: 22, weight: .bold), at: y, width: width)
            y = draw(subtitle, font: .systemFont(ofSize: 12), colour: .darkGray, at: y + 2, width: width)
            y = draw(headline, font: .systemFont(ofSize: 15, weight: .semibold), at: y + 12, width: width)
            y = drawPhotos(photos, at: y + 14, width: width)
            if let angles, !angles.sections.isEmpty {
                y = drawTable(angles, at: y + 16, width: width) {
                    pdf.beginPage()
                    return margin
                }
            }
            y += 12

            for note in notes {
                let text = noteText(note)
                let height = text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                               options: .usesLineFragmentOrigin, context: nil).height
                if y + height > page.height - margin {
                    pdf.beginPage()
                    y = margin
                }
                text.draw(in: CGRect(x: margin, y: y, width: width, height: height))
                y += height + 12
            }
            let footer = "Measured by body tracking on each video by WatchMySwing. A guide, not a coach."
            if y + 20 > page.height - margin {
                pdf.beginPage()
                y = margin
            }
            _ = draw(footer, font: .italicSystemFont(ofSize: 10), colour: .darkGray, at: y + 4, width: width)
        }
    }

    /// The photos in a grid two across, each fitted to its cell.
    private static func drawPhotos(_ photos: [(title: String, image: UIImage)], at top: Double, width: Double) -> Double {
        guard !photos.isEmpty else { return top }
        let gap = 10.0
        let cellWidth = (width - gap) / 2
        let rows = (photos.count + 1) / 2
        let available = page.height - margin - top - 40
        let cellHeight = min(cellWidth * 0.95, (available - gap * Double(rows - 1)) / Double(rows))
        for (index, photo) in photos.enumerated() {
            let cell = CGRect(x: margin + Double(index % 2) * (cellWidth + gap),
                              y: top + Double(index / 2) * (cellHeight + gap), width: cellWidth, height: cellHeight)
            let size = photo.image.size
            let scale = min(cell.width / size.width, cell.height / size.height)
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            photo.image.draw(in: CGRect(x: cell.midX - fitted.width / 2, y: cell.minY, width: fitted.width,
                                        height: fitted.height))
        }
        return top + Double(rows) * cellHeight + Double(rows - 1) * gap
    }

    /// Body angles: a heading row of moments, then each view's rows. Starts a new page when one is full.
    private static func drawTable(_ table: AngleTable, at top: Double, width: Double,
                                  newPage: () -> Double) -> Double {
        let rowHeight = 17.0
        let nameWidth = width * 0.34
        let columnWidth = (width - nameWidth) / Double(max(table.columns.count, 1))
        let regular: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10.5)]
        let bold: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10.5, weight: .bold)]
        var y = top
        func room(for rows: Int) {
            if y + rowHeight * Double(rows) > page.height - margin { y = newPage() }
        }
        func row(_ name: String, _ cells: [String], attributes: [NSAttributedString.Key: Any]) {
            room(for: 1)
            NSAttributedString(string: name, attributes: attributes).draw(at: CGPoint(x: margin, y: y))
            for (index, cell) in cells.enumerated() {
                NSAttributedString(string: cell, attributes: attributes)
                    .draw(at: CGPoint(x: margin + nameWidth + Double(index) * columnWidth, y: y))
            }
            y += rowHeight
        }
        room(for: 4)
        y = draw("Body angles", font: .systemFont(ofSize: 14, weight: .bold), at: y, width: width) + 2
        y = draw("Measured in each camera's flat picture, so best for comparing your own swings. A camera low or at an "
                 + "angle changes them. \u{2013} means not tracked clearly.",
                 font: .systemFont(ofSize: 9), colour: .darkGray, at: y, width: width) + 4
        for section in table.sections {
            room(for: 3)
            row(section.title, table.columns, attributes: bold)
            for item in section.rows {
                row(item.name, item.degrees.map { $0.map { "\(Int($0.rounded()))°" } ?? "\u{2013}" }, attributes: regular)
            }
            y += 6
        }
        return y
    }

    private static func noteText(_ note: MeasureNote) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let flag = note.worthAWatch ? " (worth a look)" : ""
        text.append(NSAttributedString(string: note.title + flag + "\n",
                                       attributes: [.font: UIFont.systemFont(ofSize: 13, weight: .bold)]))
        text.append(NSAttributedString(string: note.reading + "\n", attributes: [.font: UIFont.systemFont(ofSize: 12)]))
        if !note.tip.isEmpty {
            text.append(NSAttributedString(string: note.tip + "\n", attributes: [.font: UIFont.systemFont(ofSize: 11),
                                                                                 .foregroundColor: UIColor.darkGray]))
        }
        text.append(NSAttributedString(string: note.evidence, attributes: [.font: UIFont.systemFont(ofSize: 9),
                                                                           .foregroundColor: UIColor.gray]))
        return text
    }

    /// Draws wrapped text and returns where the next line starts.
    private static func draw(_ string: String, font: UIFont, colour: UIColor = .black, at y: Double,
                             width: Double) -> Double {
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: colour])
        let height = text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                       options: .usesLineFragmentOrigin, context: nil).height
        text.draw(in: CGRect(x: margin, y: y, width: width, height: height))
        return y + height
    }
}
