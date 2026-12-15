import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

func V(_ english: String, _ korean: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("ko") == true ? korean : english
}

enum VeilIssue: Error, LocalizedError {
    case local, image, bounds, render, noMasks, existing, writing, scan, selection, needsReview
    var errorDescription: String? {
        switch self {
        case .local: return V("Choose a downloaded local image file.", "다운로드한 로컬 이미지 파일을 선택하세요.")
        case .image: return V("Use a single still image up to 64 MiB, 32 megapixels and 16,384 pixels per side.",
                              "64 MiB, 3,200만 화소, 각 변 16,384픽셀 이하의 정지 이미지를 사용하세요.")
        case .bounds: return V("A cover is outside the image. Check the selection.", "가림 영역이 이미지를 벗어났습니다. 선택을 확인하세요.")
        case .render: return V("Could not prepare a flattened PNG.", "단일 레이어 PNG를 만들지 못했습니다.")
        case .noMasks: return V("Draw at least one cover before exporting.", "내보내기 전에 한 곳 이상 가리세요.")
        case .existing: return V("Choose a new filename. Veil keeps existing files intact.", "기존 파일을 보호합니다. 다른 이름을 선택하세요.")
        case .writing: return V("Unable to write the PNG. Choose another location.", "PNG를 저장할 수 없습니다. 다른 위치를 선택하세요.")
        case .scan: return V("Scan unavailable. Check the image and draw covers manually.", "검색할 수 없습니다. 이미지를 확인하고 직접 가리세요.")
        case .selection: return V("Choose one local image, PNG or TIFF.", "로컬 이미지 파일 한 개 또는 PNG, TIFF를 선택하세요.")
        case .needsReview: return V("Review each suggestion before exporting.", "내보내기 전에 제안된 위치를 모두 검토하세요.")
        }
    }
}

enum VeilInk: String, CaseIterable, Sendable {
    case black, ivory, indigo
    var title: String {
        switch self {
        case .black: return V("Black", "검정")
        case .ivory: return V("White", "흰색")
        case .indigo: return V("Indigo", "남색")
        }
    }
    var bytes: (UInt8, UInt8, UInt8) {
        switch self {
        case .black: return (12, 14, 19)
        case .ivory: return (255, 255, 255)
        case .indigo: return (42, 51, 144)
        }
    }
    var cgColor: CGColor {
        let (r,g,b) = bytes
        return CGColor(srgbRed: CGFloat(r)/255, green: CGFloat(g)/255, blue: CGFloat(b)/255, alpha: 1)
    }
}

/// All covers live in oriented source pixels, with the origin at the top left.
/// The exclusive right and bottom edges are rounded outward at the first edit.
struct VeilCover: Identifiable, Equatable, Sendable {
    let id: UUID
    var rect: CGRect
    var ink: VeilInk
    init(_ rect: CGRect, ink: VeilInk = .black, id: UUID = UUID()) {
        self.id = id
        self.rect = rect
        self.ink = ink
    }
}

struct VeilRaster: @unchecked Sendable {
    static let maxBytes = 64 * 1_024 * 1_024
    private static let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private let pixels: Data
    let preview: CGImage
    var width: Int { preview.width }
    var height: Int { preview.height }
    var size: CGSize { CGSize(width: width, height: height) }
    var bounds: CGRect { CGRect(origin: .zero, size: size) }

    static func valid(_ w: Int, _ h: Int) -> Bool {
        (1...16_384).contains(w) && (1...16_384).contains(h) && w <= 32_000_000 / h
    }

    static func load(_ url: URL) throws -> VeilRaster {
        guard url.isFileURL, (url.host ?? "").isEmpty, !url.path.contains("\0") else { throw VeilIssue.local }
        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            var entry = stat()
            guard lstat(path, &entry) == 0, entry.st_mode & S_IFMT == S_IFREG,
                  entry.st_flags & UInt32(SF_DATALESS) == 0 else { return -1 }
            return Darwin.open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        }
        guard fd >= 0 else { throw VeilIssue.local }
        defer { Darwin.close(fd) }
        var entry = stat()
        guard fstat(fd, &entry) == 0, entry.st_mode & S_IFMT == S_IFREG,
              entry.st_flags & UInt32(SF_DATALESS) == 0 else { throw VeilIssue.local }
        guard entry.st_size > 0, entry.st_size <= maxBytes else { throw VeilIssue.image }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        var bytes = Data()
        bytes.reserveCapacity(Int(entry.st_size))
        while true {
            try Task.checkCancellation()
            guard let chunk = try? file.read(upToCount: min(1 << 20, maxBytes - bytes.count + 1)), !chunk.isEmpty else { break }
            bytes.append(chunk)
            guard bytes.count <= maxBytes else { throw VeilIssue.image }
        }
        guard bytes.count == entry.st_size else { throw VeilIssue.local }
        return try VeilRaster(data: bytes)
    }

    init(data: Data, generated: Bool = false) throws {
        let decode = [kCGImageSourceShouldCache: false] as CFDictionary
        guard data.count <= (generated ? 128 * 1_024 * 1_024 : Self.maxBytes),
              let source = CGImageSourceCreateWithData(data as CFData, decode),
              CGImageSourceGetCount(source) == 1,
              let identifier = CGImageSourceGetType(source) as String?,
              let type = UTType(identifier), type.conforms(to: .image),
              let dict = CGImageSourceCopyPropertiesAtIndex(source, 0, decode) as? [CFString: Any],
              let w = dict[kCGImagePropertyPixelWidth] as? Int, let h = dict[kCGImagePropertyPixelHeight] as? Int,
              Self.valid(w, h) else { throw VeilIssue.image }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w,h)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width * image.height == w * h else { throw VeilIssue.image }
        try self.init(image: image)
    }

    init(image: CGImage) throws {
        let w = image.width, h = image.height
        guard Self.valid(w, h) else { throw VeilIssue.image }
        var buffer = Data(count: w * h * 4)
        try buffer.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: 4*w, space: Self.space, bitmapInfo: Self.info) else { throw VeilIssue.render }
            let frame = CGRect(x: 0, y: 0, width: w, height: h)
            // Composite transparency at import so invisible layers cannot reappear.
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(frame)
            context.interpolationQuality = .none
            context.draw(image, in: frame)
        }
        pixels = buffer
        preview = try Self.image(buffer, w, h)
    }

    private static func image(_ pixels: Data, _ w: Int, _ h: Int) throws -> CGImage {
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: 4*w, space: Self.space, bitmapInfo: CGBitmapInfo(rawValue: Self.info),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw VeilIssue.render
        }
        return image
    }

    /// The export path never serializes the source image or the editable state.
    /// Replace actual RGB pixels before constructing a new image and a new PNG.
    func png(covers: [VeilCover]) throws -> Data {
        guard !covers.isEmpty else { throw VeilIssue.noMasks }
        var flattened = pixels
        try flattened.withUnsafeMutableBytes { raw in
            let target = raw.bindMemory(to: UInt32.self)
            for cover in covers {
                try Task.checkCancellation()
                let rect = cover.rect
                guard rect.width >= 1, rect.height >= 1, bounds.contains(rect), rect == rect.integral else {
                    throw VeilIssue.bounds
                }
                let (r,g,b) = cover.ink.bytes
                let packed = (UInt32(r) << 24 | UInt32(g) << 16 | UInt32(b) << 8 | 255).bigEndian
                for y in Int(rect.minY)..<Int(rect.maxY) {
                    let start = y*width + Int(rect.minX)
                    target.baseAddress!.advanced(by: start).update(repeating: packed, count: Int(rect.width))
                }
            }
        }
        let image = try Self.image(flattened, width, height)
        let blob = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(blob, UTType.png.identifier as CFString, 1, nil) else {
            throw VeilIssue.render
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw VeilIssue.render }
        return try Self.criticalPNG(blob as Data)
    }

    // Whitelist the mandatory chunks of a single 8-bit RGB PNG. This discards
    // textual comments, color profiles, physical dimensions and thumbnails.
    private static func criticalPNG(_ bytes: Data) throws -> Data {
        let header = Data([137,80,78,71,13,10,26,10])
        guard bytes.starts(with: header) else { throw VeilIssue.render }
        var clean = header
        var offset = 8, hasImage = false
        while offset <= bytes.count - 12 {
            let count = bytes[offset..<(offset + 4)].reduce(0) { $0 * 256 + Int($1) }
            let end = offset + 12 + count
            guard end <= bytes.count else { throw VeilIssue.render }
            let name = String(decoding: bytes[(offset+4)..<(offset+8)], as: UTF8.self)
            switch name {
            case "IHDR":
                guard offset == 8, count == 13, bytes[offset+16] == 8, bytes[offset+17] == 2 else { throw VeilIssue.render }
                clean.append(bytes[offset..<end])
            case "IDAT":
                hasImage = true
                clean.append(bytes[offset..<end])
            case "IEND":
                guard count == 0, hasImage else { throw VeilIssue.render }
                clean.append(bytes[offset..<end])
                return clean
            default: break
            }
            offset = end
        }
        throw VeilIssue.render
    }

    static func write(_ png: Data, to url: URL) throws {
        guard url.isFileURL, (url.host ?? "").isEmpty, url.pathExtension.lowercased() == "png" else {
            throw VeilIssue.writing
        }
        do { try png.write(to: url, options: .withoutOverwriting) }
        catch {
            if FileManager.default.fileExists(atPath: url.path) { throw VeilIssue.existing }
            throw VeilIssue.writing
        }
    }
}
