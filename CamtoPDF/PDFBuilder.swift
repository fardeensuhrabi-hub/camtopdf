import UIKit

enum PDFBuilderError: Error {
    case noPages
    case couldNotCreateFile
}

/// A built PDF living in the temporary folder until it has been shared.
/// The app deletes it after sharing / when starting over — nothing is kept.
struct BuiltPDF: Identifiable {
    let url: URL
    let fileName: String
    let pageCount: Int
    let byteCount: Int

    var id: URL { url }

    var sizeDescription: String {
        ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
    }
}

enum PDFBuilder {
    /// Combines pages into one compressed PDF. Each page image is
    /// downscaled to at most 1600 px on its long edge and JPEG-compressed
    /// before being drawn, so the file stays small.
    ///
    /// Pages are drawn with UIGraphicsPDFRenderer in UIKit coordinates.
    /// (The previous CGContext version applied a manual vertical flip,
    /// which mirrored the pages horizontally in the finished PDF.)
    static func makePDF(from images: [UIImage]) throws -> BuiltPDF {
        guard !images.isEmpty else { throw PDFBuilderError.noPages }

        let fileName = "Scan_\(dateStamp()).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)

        // Prepare compressed, upright page images first.
        let pages: [(image: UIImage, size: CGSize)] = images.map { image in
            let resized = resized(image, maxDimension: 1600)
            let compressed = resized.jpegData(compressionQuality: 0.6)
                .flatMap { UIImage(data: $0) } ?? resized
            // Page sized to the image aspect, fitted inside US Letter bounds.
            let pixelSize = CGSize(width: compressed.size.width * compressed.scale,
                                   height: compressed.size.height * compressed.scale)
            let scale = min(612 / pixelSize.width, 792 / pixelSize.height)
            let pageSize = CGSize(width: pixelSize.width * scale,
                                  height: pixelSize.height * scale)
            return (compressed, pageSize)
        }

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pages[0].size))
        do {
            try renderer.writePDF(to: url) { context in
                for page in pages {
                    context.beginPage(withBounds: CGRect(origin: .zero, size: page.size),
                                      pageInfo: [:])
                    page.image.draw(in: CGRect(origin: .zero, size: page.size))
                }
            }
        } catch {
            throw PDFBuilderError.couldNotCreateFile
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let byteCount = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard byteCount > 0 else { throw PDFBuilderError.couldNotCreateFile }

        return BuiltPDF(url: url, fileName: fileName, pageCount: images.count, byteCount: byteCount)
    }

    /// Deletes a temporary PDF. Safe to call more than once.
    static func delete(_ pdf: BuiltPDF?) {
        guard let pdf else { return }
        try? FileManager.default.removeItem(at: pdf.url)
    }

    private static func dateStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMd" // e.g. Dec6
        return formatter.string(from: Date())
    }

    private static func resized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        // Work in pixels: camera images have scale 1, flattened pages too.
        let pixelSize = CGSize(width: image.size.width * image.scale,
                               height: image.size.height * image.scale)
        let longest = max(pixelSize.width, pixelSize.height)
        guard longest > maxDimension else { return image }
        let scale = maxDimension / longest
        let newSize = CGSize(width: (pixelSize.width * scale).rounded(),
                             height: (pixelSize.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
