import ImageIO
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
    /// downscaled to at most 1600 px on its long edge and JPEG-compressed,
    /// and the JPEG data is embedded directly so the file stays small.
    static func makePDF(from images: [UIImage]) throws -> BuiltPDF {
        guard !images.isEmpty else { throw PDFBuilderError.noPages }

        let fileName = "Scan_\(dateStamp()).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)

        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            throw PDFBuilderError.couldNotCreateFile
        }

        for image in images {
            let pageImage = resized(image, maxDimension: 1600)
            guard let jpegData = pageImage.jpegData(compressionQuality: 0.6),
                  let source = CGImageSourceCreateWithData(jpegData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                continue
            }

            // Page sized to the image aspect, fitted inside US Letter bounds.
            let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
            let scale = min(612 / imageSize.width, 792 / imageSize.height)
            let pageSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
            var pageBox = CGRect(origin: .zero, size: pageSize)

            context.beginPage(mediaBox: &pageBox)
            context.saveGState()
            // Flip so the image is not upside down in PDF coordinates.
            context.translateBy(x: 0, y: pageSize.height)
            context.scaleBy(x: 1, y: -1)
            context.draw(cgImage, in: CGRect(origin: .zero, size: pageSize))
            context.restoreGState()
            context.endPage()
        }
        context.closePDF()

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
