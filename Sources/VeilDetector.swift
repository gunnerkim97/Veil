import Foundation
import Vision

struct VeilSuggestion: Identifiable, Sendable {
    enum Kind: Sendable {
        case email, phone, card, code
        var title: String {
            switch self {
            case .email: return V("Email address", "이메일")
            case .phone: return V("Phone number", "전화번호")
            case .card: return V("Long number", "긴 숫자")
            case .code: return V("QR or barcode", "QR 또는 바코드")
            }
        }
        var symbol: String {
            switch self {
            case .email: return "envelope"
            case .phone: return "phone"
            case .card: return "creditcard"
            case .code: return "qrcode"
            }
        }
    }

    let id = UUID()
    let kind: Kind
    let rect: CGRect
}

enum VeilDetector {
    private static let email = try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+\s*@\s*[A-Za-z0-9.-]+\s*\.\s*[A-Za-z]{2,}"#)
    private static let numeric = try! NSRegularExpression(pattern: #"(?<!\d)(?:\+?\d[\d ().-]{6,28}\d)(?!\d)"#)

    static func kind(_ candidate: String) -> VeilSuggestion.Kind? {
        let range = NSRange(candidate.startIndex..., in: candidate)
        if email.firstMatch(in: candidate, range: range) != nil { return .email }
        for match in numeric.matches(in: candidate, range: range) {
            let number = (candidate as NSString).substring(with: match.range)
            let count = number.filter(\.isNumber).count
            if (13...19).contains(count) { return .card }
            if (9...12).contains(count) || (count == 8 && number.contains("-")) { return .phone }
        }
        return nil
    }

    /// Vision supplies normalized bottom-left coordinates. Keep the full
    /// observation plus padding instead of trusting character-level OCR edges.
    static func projected(_ box: CGRect, size: CGSize) -> CGRect? {
        guard box.width > 0, box.height > 0 else { return nil }
        let baseline = CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                              width: box.width * size.width, height: box.height * size.height)
        let padding = max(4, min(24, baseline.height * 0.18))
        let rect = baseline.insetBy(dx: -padding, dy: -padding).integral.intersection(CGRect(origin: .zero, size: size))
        return rect.isEmpty ? nil : rect
    }

    final class Batch: @unchecked Sendable {
        private let lock = NSLock()
        private var requests: [VNRequest] = []
        func publish(_ value: [VNRequest]) { lock.withLock { requests = value } }
        func cancel() {
            let active = lock.withLock { requests }
            active.forEach { $0.cancel() }
        }
    }

    static func scan(_ image: VeilRaster, batch: Batch = Batch()) throws -> [VeilSuggestion] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let available = (try? request.supportedRecognitionLanguages()) ?? []
        let languages = ["ko-KR","en-US"].filter(available.contains)
        if !languages.isEmpty { request.recognitionLanguages = languages }
        let codes = VNDetectBarcodesRequest()
        batch.publish([request, codes])
        defer { batch.publish([]) }
        try Task.checkCancellation()
        do { try VNImageRequestHandler(cgImage: image.preview).perform([request, codes]) }
        catch { throw VeilIssue.scan }
        try Task.checkCancellation()
        var items = [VeilSuggestion]()
        for observation in request.results ?? [] {
            guard let value = observation.topCandidates(1).first?.string,
                  let category = kind(value),
                  let rect = projected(observation.boundingBox, size: image.size) else { continue }
            items.append(VeilSuggestion(kind: category, rect: rect))
        }
        for observation in codes.results ?? [] {
            guard let rect = projected(observation.boundingBox, size: image.size) else { continue }
            items.append(VeilSuggestion(kind: .code, rect: rect))
        }
        return items.sorted { $0.rect.minY == $1.rect.minY ? $0.rect.minX < $1.rect.minX : $0.rect.minY < $1.rect.minY }
    }
}
