import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor enum VeilChecks {
    private final class Hidden: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    static func require(_ passed: Bool, _ why: String) throws {
        if !passed { throw NSError(domain: "Veil.Tests", code: 1, userInfo: [NSLocalizedDescriptionKey: why]) }
    }
    static func rejects(_ why: String, _ f: () throws -> Void) throws {
        do { try f() }
        catch { return }
        try require(false, why)
    }

    static func run(_ folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let m = VeilModel(testing: true)
        let frame = NSRect(origin: .init(x: -19000, y: -19000), size: VeilHost.normalSize)
        let window = Hidden(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.alphaValue = 0
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let host = VeilHost(m)
        window.contentView = host
        window.setContentSize(frame.size)
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        func snapshot(_ name: String) async throws {
            try await Task.sleep(nanoseconds: 250_000_000)
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let rect = host.bounds
            try require(rect.size == window.frame.size, "Host size mismatch")
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: rect) else { throw VeilIssue.render }
            host.cacheDisplay(in: rect, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]), png.count > 6000 else { throw VeilIssue.render }
            try png.write(to: folder.appendingPathComponent(name), options: .atomic)
        }
        func wait() async throws {
            let deadline = Date().addingTimeInterval(120)
            while m.busy && Date() < deadline { try await Task.sleep(nanoseconds: 50_000_000) }
            try require(!m.busy, "Timed out")
        }
        func board(in view: NSView) -> VeilBoard? {
            if let result = view as? VeilBoard { return result }
            for child in view.subviews {
                if let result = board(in: child) { return result }
            }
            return nil
        }

        try await snapshot("empty.png")
        m.sample()
        try await wait()
        guard let sample = m.document else { throw VeilIssue.image }
        try require(!m.warning, "Sample recognition failed. \(m.message)")
        let kinds = sample.suggestions?.map(\.kind) ?? []
        print("Local Vision candidates", kinds)
        m.document?.selected = sample.masks.last?.id
        try await snapshot("preview.png")
        window.appearance = NSAppearance(named: .darkAqua)
        try await snapshot("dark.png")
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(VeilHost.minimum)
        try await snapshot("compact.png")
        try require(kinds.contains(.email) && kinds.contains(.phone) && kinds.contains(.code), "Missing sample email, phone or QR")
        if let item = sample.unresolved.first {
            var trial = sample
            trial.resolve(item, cover: true, ink: .black)
            try require(!trial.unresolved.contains(where: { $0.id == item.id }), "Cover did not resolve a suggestion")
            trial.removeSelected()
            try require(trial.unresolved.contains(where: { $0.id == item.id }), "Removed cover did not reopen review")
            trial.resolve(item, cover: false, ink: .black)
            try require(!trial.unresolved.contains(where: { $0.id == item.id }), "Skip not recorded")
            trial.undo()
            try require(trial.unresolved.contains(where: { $0.id == item.id }), "Undo skip")
        }
        try require(!m.canExport, "Exported with unresolved suggestions")
        try rejects("Unresolved document exported") { _ = try sample.png() }
        if let proposal = sample.unresolved.first {
            m.inspect(proposal)
            try require(m.zoom > 1, "Suggestion zoom")
            m.inspect(proposal)
            try require(m.zoom == 1, "Suggestion fit")
        }
        m.edit { $0.coverAll(.black) }
        try require(m.canExport, "Cover all failed")
        try await snapshot("reviewed.png")
        m.toggleProof()
        try await wait()
        try require(m.proof != nil && m.canExport && !m.editable, "Flattened proof preparation")
        try await snapshot("proof.png")
        m.copy()
        try require(m.proof?.png == m.lastTestPNG, "Preview bytes differed from copy")
        m.lastTestPNG = nil
        m.toggleProof()
        m.before = true
        try require(!m.canExport && !m.editable, "Original mode allowed export")
        m.before = false
        m.edit { $0.undo() }
        try require(!m.canExport, "Undo skipped suggestion review")
        m.edit { $0.redo() }
        try require(m.canExport, "Redo failed")
        guard let canvas = board(in: host), let document = m.document else { throw VeilIssue.image }
        let stage = VeilViewport(document.image.size, canvas: canvas.bounds.size)
        let intended = CGRect(x: 160.25, y: 90.5, width: 220.5, height: 94.15)
        let viewRect = stage.view(intended)
        canvas.begin(at: CGPoint(x: viewRect.maxX, y: viewRect.maxY))
        canvas.update(to: CGPoint(x: viewRect.minX, y: viewRect.minY))
        canvas.end()
        try require(m.document?.active?.rect == intended.integral, "Outward rounding in native canvas")
        let selectedRect = stage.view(intended.integral)
        canvas.begin(at: .init(x: selectedRect.midX, y: selectedRect.midY))
        canvas.update(to: .init(x: -900, y: -800))
        canvas.end()
        try require(m.document?.active?.rect.origin == .zero, "Move clipped beyond top-left")
        guard let originMask = m.document?.active else { throw VeilIssue.bounds }
        let corner = stage.view(originMask.rect)
        canvas.begin(at: .init(x: corner.maxX,y: corner.maxY))
        canvas.update(to: .init(x: corner.maxX + 15, y: corner.maxY + 9))
        canvas.end()
        try require(m.document?.active?.rect.width ?? 0 > originMask.rect.width, "Corner drag failed")
        m.edit { $0.undo() }
        m.document?.selected = originMask.id
        canvas.begin(at: .init(x: corner.midX, y: corner.midY), forceDraw: true)
        canvas.update(to: .init(x: corner.maxX+12, y: corner.maxY+12))
        canvas.end()
        try require(m.document?.masks.count == document.masks.count+2, "Overlapping cover")
        m.edit { $0.undo() }
        m.document?.selected = originMask.id
        m.nudge(dx: 50,dy: 20,resize: true)
        try require(m.document?.active?.rect.width == intended.integral.width + 50, "Resize")
        m.edit { $0.removeSelected() }
        try require(m.document?.masks == document.masks, "Remove selected")
        m.copy()
        m.testChange += 1
        try await wait()
        try require(m.lastTestPNG == nil && m.warning, "Overwrote newer clipboard")
        m.copy()
        try await wait()
        guard let clean = m.lastTestPNG, let final = m.document else { throw VeilIssue.render }
        try verify(clean, source: final.image, masks: final.masks)
        let again = try await Task.detached { try VeilDetector.scan(VeilRaster(data: clean)) }.value
        try require(again.isEmpty, "Sample contact or QR remained detectable after covering")
        m.scan()
        m.cancel()
        try await Task.sleep(nanoseconds: 120_000_000)
        try require(!m.busy && m.document?.revision == final.revision && m.document?.suggestions?.first?.id == final.suggestions?.first?.id,
                    "Cancelled scan changed document")
        try require(!final.dirty, "Export state")
        let new = folder.appendingPathComponent("result-" + UUID().uuidString + ".png")
        try VeilRaster.write(clean, to: new)
        defer { try? FileManager.default.removeItem(at: new) }
        try rejects("Overwrote existing file") { try VeilRaster.write(Data([1,2,3]), to: new) }
        try require(try Data(contentsOf: new) == clean, "Overwrote existing bytes")
        let fileItem = NSPasteboardItem()
        fileItem.setString(new.absoluteString, forType: .fileURL)
        guard case .file(let received) = try VeilModel.Transfer.parse([fileItem]) else { throw VeilIssue.selection }
        try require(received == new, "File transfer URL")
        let bitmapItem = NSPasteboardItem()
        bitmapItem.setData(clean, forType: .png)
        guard case .bytes(let png) = try VeilModel.Transfer.parse([bitmapItem]) else { throw VeilIssue.selection }
        try require(png == clean, "PNG transfer bytes")
        try rejects("Multiple transfer items accepted") { _ = try VeilModel.Transfer.parse([bitmapItem, fileItem]) }
        bitmapItem.setString("private", forType: .init("org.nspasteboard.ConcealedType"))
        try rejects("Concealed image accepted") { _ = try VeilModel.Transfer.parse([bitmapItem]) }
        let remote = NSPasteboardItem()
        remote.setString("https://example.invalid/image.png", forType: .fileURL)
        try rejects("Network URL accepted") { _ = try VeilModel.Transfer.parse([remote]) }
        let fileImage = try VeilRaster.load(new)
        try require(fileImage.size == final.image.size, "Export changed image size")
        m.clear()
        try require(m.document == nil, "Clear failed")
        m.open(new)
        m.cancel()
        try await Task.sleep(nanoseconds: 120_000_000)
        try require(m.document == nil && !m.busy, "Stale import replaced document")
        try geometry()
        try fixtures()
        print("Veil passed native edits, review, pixel, metadata, scaling and cancellation checks.")
    }

    private static func geometry() throws {
        let size = CGSize(width: 2401, height: 1203)
        let canvas = CGSize(width: 747, height: 421)
        for zoom in [1.0, 1.75, 4.33, 9.0] {
            let view = VeilViewport(size, canvas: canvas, zoom: zoom, offset: .init(x: -165,y: 48))
            let target = CGRect(x: 400.1, y: 77.85, width: 800.325, height: 330.16)
            let rect = view.view(target)
            try require(view.drawing(.init(x: rect.minX,y: rect.maxY), .init(x: rect.maxX,y: rect.minY)) == target.integral,
                        "Scaled drag mapping \(zoom)")
            let whole = view.drawing(.init(x: view.frame.minX, y: view.frame.minY), .init(x: 1e6, y: 1e6))
            try require(whole == CGRect(origin: .zero,size: size), "Drag clipping")
            try require(view.drawing(.init(x: view.frame.minX-30,y: 0), .zero) == nil, "Off-image start")
        }
        let actual = VeilDetector.projected(CGRect(x: 0.2,y: 0.8,width: 0.3,height: 0.1), size: CGSize(width:1000,height:500))
        try require(actual?.contains(CGRect(x: 200,y: 50,width: 300,height: 50)) == true, "Vision vertical flip")
        try require(VeilDetector.kind("문의 help@example.com") == .email, "Email")
        try require(VeilDetector.kind("연락 010-1234-1234") == .phone, "Phone")
        try require(VeilDetector.kind("4111 1111 1111 1111") == .card, "Long number")
        try require(VeilDetector.kind("Studio 08") == nil, "Spurious detection")
    }

    private static func verify(_ png: Data, source: VeilRaster, masks: [VeilCover]) throws {
        guard let input = source.preview.dataProvider?.data,
              let result = try VeilRaster(data: png).preview.dataProvider?.data,
              let a = CFDataGetBytePtr(input), let b = CFDataGetBytePtr(result) else { throw VeilIssue.render }
        try require(CFDataGetLength(input) == CFDataGetLength(result), "Changed pixel count")
        var expected = Data(input as Data)
        expected.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            let raw = bytes.bindMemory(to: UInt8.self)
            for mask in masks {
                let ink = mask.ink.bytes
                for y in Int(mask.rect.minY)..<Int(mask.rect.maxY) {
                    for x in Int(mask.rect.minX)..<Int(mask.rect.maxX) {
                        let index = 4*(y * source.width + x)
                        raw[index] = ink.0
                        raw[index+1] = ink.1
                        raw[index+2] = ink.2
                    }
                }
            }
        }
        try expected.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            let raw = bytes.bindMemory(to: UInt8.self)
            for i in stride(from: 0, to: raw.count, by: 4) {
                for k in 0..<3 where raw[i+k] != b[i+k] {
                    try require(false, "Pixel \(i/4) channel \(k) expected \(raw[i+k]), got \(b[i+k]), original \(a[i+k])")
                }
            }
        }
        var offset = 8
        while offset < png.count {
            let length = png[offset..<(offset + 4)].reduce(0) { $0 * 256 + Int($1) }
            let chunk = String(decoding: png[(offset+4)..<(offset+8)], as: UTF8.self)
            try require(["IHDR", "IDAT", "IEND"].contains(chunk), "Ancillary metadata \(chunk)")
            if chunk == "IHDR" { try require(png[offset+17] == 2, "Hidden alpha") }
            offset += 12 + length
        }
        try require(offset == png.count, "Trailing payload")
    }

    private static func fixtures() throws {
        guard let c = CGContext(data: nil, width: 17, height: 11, bitsPerComponent: 8, bytesPerRow: 68,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw VeilIssue.image }
        c.clear(CGRect(x: 0,y: 0,width: 17,height: 11))
        c.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        c.fill(CGRect(x: 0,y: 8,width: 6,height: 3))
        guard let raw = c.makeImage() else { throw VeilIssue.image }
        let image = try VeilRaster(image: raw)
        guard let source = image.preview.dataProvider?.data, let data = CFDataGetBytePtr(source) else { throw VeilIssue.render }
        try require(data[0] == 255 && data[1] == 0 && data[2] == 0, "Top-left source did not map to top-left bytes")
        try require(data[4 * 170] == 255 && data[4 * 170 + 1] == 255 && data[4 * 170 + 2] == 255, "Transparency not flattened to white")
        let masks = [VeilCover(CGRect(x: 0,y: 0,width: 3,height: 2)),
                     VeilCover(CGRect(x: 1,y: 1,width: 5,height: 4), ink: .indigo),
                     VeilCover(CGRect(x: 16,y: 10,width: 1,height: 1))]
        try verify(image.png(covers: masks), source: image, masks: masks)
        try rejects("Allowed uncovered export") { _ = try image.png(covers: []) }
        try rejects("Allowed invalid cover") { _ = try image.png(covers: [VeilCover(CGRect(x: -1,y: 0,width: 8,height: 3))]) }
        try rejects("Accepted invalid image") { _ = try VeilRaster(data: Data([5,6,7])) }
        try require(!VeilRaster.valid(16_385,1) && !VeilRaster.valid(8000,8000), "Image limits")
        let sensitive = "VEIL_PRIVATE_EXIF_FIXTURE"
        let original = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(original, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw VeilIssue.image
        }
        let metadata: [CFString: Any] = [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: sensitive],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 0.0, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 0.0, kCGImagePropertyGPSLongitudeRef: "E"]
        ]
        CGImageDestinationAddImage(out, raw, metadata as CFDictionary)
        try require(CGImageDestinationFinalize(out), "Encode rotated JPEG fixture")
        let jpeg = original as Data
        try require(jpeg.range(of: Data(sensitive.utf8)) != nil, "Missing embedded fixture string")
        let oriented = try VeilRaster(data: jpeg)
        try require(oriented.width == 11 && oriented.height == 17, "Ignored EXIF orientation")
        let top = VeilCover(CGRect(x: 0,y: 0,width: 11,height: 5), ink: .indigo)
        let safe = try oriented.png(covers: [top])
        try verify(safe, source: oriented, masks: [top])
        try require(safe.range(of: Data(sensitive.utf8)) == nil, "Source metadata in flattened output")
        guard let tile = raw.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)) else { throw VeilIssue.image }
        let single = try VeilRaster(image: tile)
        let one = VeilCover(single.bounds)
        try verify(single.png(covers: [one]), source: single, masks: [one])
    }
}
