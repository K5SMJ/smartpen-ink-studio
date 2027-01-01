import AVFoundation
import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Output choices, kept with the page's sequence.
public struct InkExportSettings: Codable, Equatable, Sendable {
    public enum Format: String, Codable, CaseIterable, Sendable {
        case svg = "SVG", png = "PNG", pdf = "PDF", mp4 = "MP4 (H.264)", proRes = "ProRes 4444"
        public var fileExtension: String {
            switch self {
            case .svg: return "svg"
            case .png: return "png"
            case .pdf: return "pdf"
            case .mp4: return "mp4"
            case .proRes: return "mov"
            }
        }
        public var isVideo: Bool { self == .mp4 || self == .proRes }
        /// H.264 has no transparency.
        public var supportsTransparency: Bool { self != .mp4 }
    }
    public enum Bounds: String, Codable, CaseIterable, Sendable {
        case page = "Page", content = "Crop to ink", custom = "Custom"
    }
    public enum Background: String, Codable, CaseIterable, Sendable {
        case paper = "Paper", clean = "White", color = "Color", clear = "Transparent"
    }

    public var format = Format.png
    public var bounds = Bounds.page
    /// Custom bounds in page points.
    public var custom = CGRect.zero
    /// Width over height; zero follows the bounds.
    public var aspect = 0.0
    /// Pixels along the longer side of PNG and video.
    public var longEdge = 1920
    public var framesPerSecond = 30
    public var background = Background.paper
    public var color: UInt32 = 0xFF00_0000
    public var initialHold = 0.5
    public var finalHold = 2.0
    public var speed = 1.0
    /// Longest pen-up pause in video; nil keeps the recorded ones.
    public var maximumPause: Double? = 1

    public init() {}
}

/// One mark, in page points, with the moment it appears.
public struct InkShape: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case dot(CGPoint, diameter: Double)
        case line(CGPoint, CGPoint, width: Double)
        case polygon([CGPoint])
    }
    public let kind: Kind
    public let color: UInt32
    public let seconds: Double
}

/// Draws a page the same way for the preview and every export format.
public struct InkRenderer {
    public let settings: InkExportSettings
    public let timeline: InkPlaybackTimeline
    public let shapes: [InkShape]
    /// The part of the page shown, in page points.
    public let crop: CGRect
    /// Output size: pixels for PNG and video, points for SVG and PDF.
    public let size: CGSize
    private let pageSize: CGSize
    private let paper: CGImage?
    private let paperOpacity: Double
    private let geometry: PaperGeometry
    private let turn: PageTurn
    /// Recognized words laid invisibly over the ink in PDFs, so the handwriting can be searched and copied.
    public var words: [RecognizedWord] = []

    /// `omitted` is writing left out of this export; the pauses it leaves are shortened.
    /// `turn` turns the output; `paper` is then supplied already turned, and `custom` is in turned points.
    public init(page: InkPage, omitted: [InkStroke] = [], geometry: PaperGeometry, style: PageInkStyle,
                thickness: Double, lineStyle: InkLineStyle, settings: InkExportSettings,
                paper: CGImage? = nil, paperOpacity: Double = 1, turn: PageTurn = .portrait) {
        self.settings = settings
        self.paper = paper
        self.paperOpacity = paperOpacity
        self.geometry = geometry
        self.turn = turn
        let upright = CGSize(width: geometry.widthPoints, height: geometry.heightPoints)
        pageSize = turn.size(upright)
        func place(_ point: InkPoint) -> CGPoint {
            turn.point(geometry.location(dotX: point.coordinateX, dotY: point.coordinateY, zoom: 1), in: upright)
        }
        func turned(_ points: [CGPoint]) -> [CGPoint] { points.map { turn.point($0, in: upright) } }
        let video = settings.format.isVideo
        timeline = InkPlaybackTimeline(
            page: page,
            maximumGapMilliseconds: video ? settings.maximumPause.map { UInt64(max(0, $0) * 1000) } : nil,
            omitted: video ? omitted : [])

        var shapes: [InkShape] = []
        for entry in timeline.strokes {
            let own = style.style(for: entry.stroke.contentKey)
            let thickness = own.thickness ?? thickness, shape = own.shape ?? lineStyle
            var previous: (at: CGPoint, upright: CGPoint, width: Double)?
            for point in entry.stroke.points {
                let at = place(point)
                let width = InkRendering.width(thickness: thickness, pressure: point.pressure)
                let kind: InkShape.Kind?
                // Nib outlines are shaped upright and then turned, so they match the turned page on screen.
                if let previous {
                    kind = shape == .round ? .line(previous.at, at, width: width) : .polygon(turned(
                        InkRendering.calligraphyOutline(from: previous.upright, to: geometry.location(
                            dotX: point.coordinateX, dotY: point.coordinateY, zoom: 1),
                                                        startWidth: previous.width, endWidth: width)))
                } else if entry.stroke.points.count == 1 {
                    let start = geometry.location(dotX: point.coordinateX, dotY: point.coordinateY, zoom: 1)
                    kind = shape == .round ? .dot(at, diameter: width) : .polygon(turned(
                        InkRendering.calligraphyOutline(from: start, to: start, startWidth: width, endWidth: width)))
                } else {
                    kind = nil
                }
                if let kind {
                    shapes.append(InkShape(kind: kind, color: entry.stroke.color,
                                           seconds: entry.timeSeconds(for: point)))
                }
                previous = (at, geometry.location(dotX: point.coordinateX, dotY: point.coordinateY, zoom: 1), width)
            }
        }
        self.shapes = shapes.enumerated().sorted {
            $0.element.seconds == $1.element.seconds ? $0.offset < $1.offset : $0.element.seconds < $1.element.seconds
        }.map(\.element)

        let sheet = CGRect(origin: .zero, size: pageSize)
        var crop = sheet
        switch settings.bounds {
        case .page: break
        case .content:
            let points = timeline.strokes.flatMap { $0.stroke.points.map(place) }
            if let first = points.first {
                crop = points.reduce(CGRect(origin: first, size: .zero)) {
                    $0.union(CGRect(origin: $1, size: .zero))
                }.insetBy(dx: -8, dy: -8)
            }
        case .custom:
            let chosen = settings.custom.intersection(sheet)
            if chosen.width >= 1, chosen.height >= 1 { crop = chosen }
        }
        self.crop = crop

        let aspect = settings.aspect > 0 ? settings.aspect : crop.width / crop.height
        var size: CGSize
        if settings.format == .svg || settings.format == .pdf {
            // Physical size, widened or heightened to the chosen aspect.
            size = CGSize(width: max(crop.width, crop.height * aspect), height: max(crop.height, crop.width / aspect))
        } else {
            let long = Double(min(7680, max(16, settings.longEdge)))
            size = aspect >= 1 ? CGSize(width: long, height: long / aspect) : CGSize(width: long * aspect, height: long)
            // Video encoders need even sides.
            let step = video ? 2.0 : 1
            size = CGSize(width: max(step, (size.width / step).rounded() * step),
                          height: max(step, (size.height / step).rounded() * step))
        }
        self.size = size
    }

    private var scale: Double { min(Double(size.width / crop.width), Double(size.height / crop.height)) }
    /// Where the cropped page lands in the output.
    private var window: CGRect {
        let width = Double(crop.width) * scale, height = Double(crop.height) * scale
        return CGRect(x: (Double(size.width) - width) / 2, y: (Double(size.height) - height) / 2,
                      width: width, height: height)
    }
    private var fill: UInt32? {
        switch settings.background {
        case .paper, .clean: return 0xFFFF_FFFF
        case .color: return 0xFF00_0000 | settings.color
        case .clear: return settings.format.supportsTransparency ? nil : 0xFFFF_FFFF
        }
    }

    public var videoDuration: Double {
        settings.initialHold + timeline.durationSeconds / max(0.1, settings.speed) + settings.finalHold
    }

    /// The moment on the timeline shown `time` seconds into the video.
    public func timelineSeconds(atVideo time: Double) -> Double {
        time < settings.initialHold ? -1 : (time - settings.initialHold) * max(0.1, settings.speed)
    }

    // MARK: Bitmaps and PDF

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func color(_ argb: UInt32) -> CGColor {
        CGColor(colorSpace: space, components: [Double((argb >> 16) & 255) / 255, Double((argb >> 8) & 255) / 255,
                                                Double(argb & 255) / 255, 1])!
    }

    /// The context's origin must be top left.
    private func drawBackground(in context: CGContext) {
        guard let fill else { return }
        context.setFillColor(Self.color(fill))
        context.fill(CGRect(origin: .zero, size: size))
        guard settings.background == .paper, let paper else { return }
        context.saveGState()
        context.clip(to: window)
        context.translateBy(x: window.minX - crop.minX * scale,
                            y: window.minY - crop.minY * scale + pageSize.height * scale)
        context.scaleBy(x: 1, y: -1)
        context.setAlpha(paperOpacity)
        context.draw(paper, in: CGRect(x: 0, y: 0, width: pageSize.width * scale, height: pageSize.height * scale))
        context.restoreGState()
    }

    private func draw<Shapes: Sequence>(_ shapes: Shapes, in context: CGContext) where Shapes.Element == InkShape {
        context.saveGState()
        context.clip(to: window)
        context.translateBy(x: window.minX - crop.minX * scale, y: window.minY - crop.minY * scale)
        context.scaleBy(x: scale, y: scale)
        context.setLineCap(.round)
        for shape in shapes {
            let color = Self.color(shape.color)
            switch shape.kind {
            case .dot(let center, let diameter):
                context.setFillColor(color)
                context.fillEllipse(in: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2,
                                               width: diameter, height: diameter))
            case .line(let from, let to, let width):
                context.setStrokeColor(color)
                context.setLineWidth(width)
                context.move(to: from)
                context.addLine(to: to)
                context.strokePath()
            case .polygon(let points):
                context.setFillColor(color)
                context.addLines(between: points)
                context.closePath()
                context.fillPath()
            }
        }
        context.restoreGState()
    }

    private static func bitmap(_ width: Int, _ height: Int, data: UnsafeMutableRawPointer? = nil,
                               bytesPerRow: Int = 0) throws -> CGContext {
        guard let context = CGContext(data: data, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: bytesPerRow, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                        | CGBitmapInfo.byteOrder32Little.rawValue) else {
            throw LegacyError.invalidData("Not enough memory for a \(width) × \(height) image")
        }
        return context
    }

    /// The page as it stands `seconds` into the writing; finished when nil. `fitting` shrinks it for a preview.
    public func image(at seconds: Double? = nil, fitting limit: Double? = nil) throws -> CGImage {
        let reduce = min(1, (limit ?? .infinity) / max(size.width, size.height))
        let context = try Self.bitmap(max(1, Int((size.width * reduce).rounded())),
                                      max(1, Int((size.height * reduce).rounded())))
        context.translateBy(x: 0, y: Double(context.height))
        context.scaleBy(x: reduce, y: -reduce)
        drawBackground(in: context)
        draw(shapes.lazy.filter { seconds == nil || $0.seconds <= seconds! }, in: context)
        guard let image = context.makeImage() else { throw LegacyError.invalidData("Could not draw the page") }
        return image
    }

    public func png() throws -> Data {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw LegacyError.invalidData("PNG encoding is unavailable")
        }
        CGImageDestinationAddImage(target, try image(), nil)
        guard CGImageDestinationFinalize(target) else { throw LegacyError.invalidData("Could not encode the PNG") }
        return data as Data
    }

    /// One PDF page per renderer.
    public static func pdf(_ pages: [InkRenderer]) throws -> Data {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            throw LegacyError.invalidData("PDF writing is unavailable")
        }
        for page in pages {
            var box = CGRect(origin: .zero, size: page.size)
            context.beginPage(mediaBox: &box)
            context.translateBy(x: 0, y: page.size.height)
            context.scaleBy(x: 1, y: -1)
            page.drawBackground(in: context)
            page.draw(page.shapes, in: context)
            page.drawWords(in: context)
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }

    private func drawWords(in context: CGContext) {
        let upright = CGSize(width: geometry.widthPoints, height: geometry.heightPoints)
        let origin = turn.point(.zero, in: upright)
        let across = turn.point(CGPoint(x: 1, y: 0), in: upright), down = turn.point(CGPoint(x: 0, y: 1), in: upright)
        context.saveGState()
        context.clip(to: window)
        context.translateBy(x: window.minX - crop.minX * scale, y: window.minY - crop.minY * scale)
        context.scaleBy(x: scale, y: scale)
        // From here words are placed on the page as written; this turns them with the ink.
        context.concatenate(CGAffineTransform(a: across.x - origin.x, b: across.y - origin.y,
                                              c: down.x - origin.x, d: down.y - origin.y,
                                              tx: origin.x, ty: origin.y))
        context.setTextDrawingMode(.invisible)
        for word in words where !word.text.isEmpty {
            let from = geometry.location(dotX: word.box.minX, dotY: word.box.minY, zoom: 1)
            let to = geometry.location(dotX: word.box.maxX, dotY: word.box.maxY, zoom: 1)
            let font = CTFontCreateWithName("Helvetica" as CFString, max(1, to.y - from.y), nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: word.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            guard width > 0 else { continue }
            context.textMatrix = CGAffineTransform(scaleX: max(0.1, (to.x - from.x) / width), y: -1)
            context.textPosition = CGPoint(x: from.x, y: to.y - CTFontGetDescent(font))
            CTLineDraw(line, context)
        }
        context.restoreGState()
    }

    // MARK: SVG

    public func svg() -> String {
        func n(_ value: Double) -> String { String(format: "%.2f", value) }
        func hex(_ argb: UInt32) -> String { String(format: "#%06X", argb & 0xFFFFFF) }
        let window = window
        var lines = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
            "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(n(size.width))pt\" height=\"\(n(size.height))pt\" "
                + "viewBox=\"0 0 \(n(size.width)) \(n(size.height))\">",
        ]
        if let fill { lines.append("<rect width=\"100%\" height=\"100%\" fill=\"\(hex(fill))\"/>") }
        lines.append("<clipPath id=\"crop\"><rect x=\"\(n(crop.minX))\" y=\"\(n(crop.minY))\" "
                     + "width=\"\(n(crop.width))\" height=\"\(n(crop.height))\"/></clipPath>")
        lines.append("<g transform=\"translate(\(n(window.minX - crop.minX * scale)) "
                     + "\(n(window.minY - crop.minY * scale))) scale(\(scale))\" clip-path=\"url(#crop)\" "
                     + "stroke-linecap=\"round\">")
        if settings.background == .paper, let paper, let jpeg = Self.jpeg(paper) {
            lines.append("<image width=\"\(n(pageSize.width))\" height=\"\(n(pageSize.height))\" "
                         + "preserveAspectRatio=\"none\" opacity=\"\(n(paperOpacity))\" "
                         + "href=\"data:image/jpeg;base64,\(jpeg.base64EncodedString())\"/>")
        }
        for shape in shapes {
            switch shape.kind {
            case .dot(let center, let diameter):
                lines.append("<circle cx=\"\(n(center.x))\" cy=\"\(n(center.y))\" r=\"\(n(diameter / 2))\" "
                             + "fill=\"\(hex(shape.color))\"/>")
            case .line(let from, let to, let width):
                lines.append("<line x1=\"\(n(from.x))\" y1=\"\(n(from.y))\" x2=\"\(n(to.x))\" y2=\"\(n(to.y))\" "
                             + "stroke=\"\(hex(shape.color))\" stroke-width=\"\(n(width))\"/>")
            case .polygon(let points):
                lines.append("<polygon points=\"\(points.map { "\(n($0.x)),\(n($0.y))" }.joined(separator: " "))\" "
                             + "fill=\"\(hex(shape.color))\"/>")
            }
        }
        lines.append("</g>\n</svg>\n")
        return lines.joined(separator: "\n")
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, nil)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    // MARK: Video

    /// Writes H.264 or ProRes 4444. Blocks, so call away from the main thread.
    /// `progress` runs on that thread and cancels by returning false.
    public func writeVideo(to url: URL, progress: (Double) -> Bool) throws {
        let fps = Int32(min(120, max(1, settings.framesPerSecond)))
        let width = Int(size.width), height = Int(size.height)
        let proRes = settings.format == .proRes
        // Written beside nothing the user has, then moved into place.
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                 appropriateFor: url, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let temporary = folder.appendingPathComponent(url.lastPathComponent)
        let writer = try AVAssetWriter(outputURL: temporary, fileType: proRes ? .mov : .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: proRes ? AVVideoCodecType.proRes4444 : AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        func failure() -> Error { writer.error ?? LegacyError.invalidData("Video encoding failed") }
        guard writer.startWriting() else { throw failure() }
        writer.startSession(atSourceTime: .zero)

        func flipped() throws -> CGContext {
            let context = try Self.bitmap(width, height)
            context.translateBy(x: 0, y: Double(height))
            context.scaleBy(x: 1, y: -1)
            return context
        }
        let background = try flipped(), ink = try flipped()
        drawBackground(in: background)
        var drawn = 0
        let frames = max(1, Int((videoDuration * Double(fps)).rounded(.up)))
        for frame in 0..<frames {
            try autoreleasepool {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw failure() }
                    Thread.sleep(forTimeInterval: 0.002)
                }
                // The last frame always shows the finished writing.
                let now = frame == frames - 1 ? .infinity : timelineSeconds(atVideo: Double(frame) / Double(fps))
                var next = drawn
                while next < shapes.count, shapes[next].seconds <= now { next += 1 }
                draw(shapes[drawn..<next], in: ink)
                drawn = next

                var created: CVPixelBuffer?
                if let pool = adaptor.pixelBufferPool {
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &created)
                }
                guard let buffer = created else { throw failure() }
                CVBufferSetAttachment(buffer, kCVImageBufferAlphaChannelModeKey,
                                      kCVImageBufferAlphaChannelMode_PremultipliedAlpha, .shouldPropagate)
                CVPixelBufferLockBaseAddress(buffer, [])
                defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                let target = try Self.bitmap(width, height, data: CVPixelBufferGetBaseAddress(buffer),
                                             bytesPerRow: CVPixelBufferGetBytesPerRow(buffer))
                let all = CGRect(x: 0, y: 0, width: width, height: height)
                target.clear(all)
                for layer in [background, ink] {
                    if let image = layer.makeImage() { target.draw(image, in: all) }
                }
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: fps)) else {
                    throw failure()
                }
            }
            if !progress(Double(frame + 1) / Double(frames)) {
                writer.cancelWriting()
                throw CancellationError()
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: Int64(frames), timescale: fps))
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        finished.wait()
        guard writer.status == .completed else { throw failure() }
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: url)
        }
    }
}
