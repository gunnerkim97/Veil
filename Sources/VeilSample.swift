import AppKit
import CoreImage.CIFilterBuiltins

/// Generated example. No source file, contact book, network or real ticket.
@MainActor enum VeilSample {
    static let name = CGRect(x: 92, y: 429, width: 346, height: 66)

    static func create() throws -> VeilRaster {
        let w = 1400, h = 910
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4*w,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw VeilIssue.render }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        let night = NSColor(srgbRed: 0.10, green: 0.15, blue: 0.27, alpha: 1)
        let steel = NSColor(srgbRed: 0.36, green: 0.42, blue: 0.53, alpha: 1)
        let coral = NSColor(srgbRed: 1.0, green: 0.48, blue: 0.35, alpha: 1)
        let sky = NSColor(srgbRed: 0.78, green: 0.88, blue: 1, alpha: 1)
        let gray = NSColor(srgbRed: 0.91, green: 0.93, blue: 0.96, alpha: 1)
        func frame(_ x: CGFloat,_ top: CGFloat,_ width: CGFloat,_ height: CGFloat) -> CGRect {
            CGRect(x: x, y: CGFloat(h) - top - height, width: width, height: height)
        }
        func fill(_ color: NSColor,_ x: CGFloat,_ top: CGFloat,_ width: CGFloat,_ height: CGFloat) {
            c.setFillColor(color.cgColor)
            c.fill(frame(x,top,width,height))
        }
        func type(_ value: String,_ x: CGFloat,_ top: CGFloat,_ size: CGFloat,_ color: NSColor = .labelColor,
                  _ weight: NSFont.Weight = .medium, tracking: CGFloat = 0) {
            let text = NSAttributedString(string: value, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .kern: tracking
            ])
            text.draw(at: CGPoint(x: x, y: CGFloat(h) - top - text.size().height))
        }
        fill(.white, 0, 0, 1400, 910)
        fill(night, 0, 0, 1400, 288)
        for i in 0..<10 {
            let diameter = CGFloat(66 + 56*i)
            c.setStrokeColor(sky.withAlphaComponent(0.28).cgColor)
            c.setLineWidth(2)
            c.strokeEllipse(in: frame(1160-diameter/2, 150-diameter/2, diameter, diameter))
        }
        c.setFillColor(coral.cgColor)
        c.fillEllipse(in: frame(1096, 86, 128, 128))
        c.setFillColor(night.cgColor)
        c.fillEllipse(in: frame(1132, 122, 56, 56))
        fill(sky, 100, 74, 40, 7)
        type("NORTHLINE   /   STUDIO 08", 164, 58, 29, sky, .bold, tracking: 3)
        type(V("Day pass", "일일 이용권"), 94, 114, 94, .white, .bold)
        fill(.white, 0, 288, 1400, 622)
        type(V("MEMBER", "회원"), 100, 378, 25, steel, .semibold, tracking: 2)
        type("Jordan Rivera", 100, 434, 44, night, .semibold)
        type(V("EMAIL", "이메일"), 100, 536, 25, steel, .semibold, tracking: 2)
        type("jordan@example.com", 100, 588, 45, night)
        type(V("PHONE", "전화"), 100, 695, 25, steel, .semibold, tracking: 2)
        type("202-555-0147", 100, 748, 45, night)
        fill(gray, 855, 370, 3, 446)
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data("DEMO PASS ONLY".utf8)
        generator.correctionLevel = "M"
        if let output = generator.outputImage,
           let code = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(output, from: output.extent) {
            c.interpolationQuality = .none
            c.draw(code, in: frame(1002,402,278,278))
        }
        type(V("Sample only", "예제 전용"), 1031, 740, 36, steel)
        guard let output = c.makeImage() else { throw VeilIssue.render }
        return try VeilRaster(image: output)
    }
}
