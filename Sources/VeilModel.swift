import AppKit
import SwiftUI
import UniformTypeIdentifiers

private actor VeilWorker {
    func read(file: URL) throws -> VeilRaster {
        try Task.checkCancellation()
        return try .load(file)
    }
    func read(bytes: Data, generated: Bool = false) throws -> VeilRaster {
        try Task.checkCancellation()
        return try VeilRaster(data: bytes, generated: generated)
    }
    func scan(_ image: VeilRaster) async throws -> [VeilSuggestion] {
        let batch = VeilDetector.Batch()
        return try await withTaskCancellationHandler {
            try VeilDetector.scan(image, batch: batch)
        } onCancel: {
            batch.cancel()
        }
    }
    func flattened(_ page: VeilDocument) throws -> Data {
        try Task.checkCancellation()
        return try page.png()
    }
}

struct VeilProof {
    let image: VeilRaster
    let png: Data
    let source: UUID
    let revision: VeilDocument.Revision
}

@MainActor final class VeilModel: ObservableObject {
    let testing: Bool
    @Published var document: VeilDocument?
    @Published var ink = VeilInk.black
    @Published var before = false
    @Published private(set) var proof: VeilProof?
    var focusCanvas: (CGRect?) -> Void = { _ in }
    @Published var hand = false
    @Published var zoom: CGFloat = 1
    @Published var offset = CGPoint.zero
    @Published var message = ""
    @Published var warning = false
    @Published var busy = false
    @Published var dragging = false
    @Published var target = false
    @Published var hotKeyAvailable = true
    private var operation: Task<Void,Never>?
    private var generation = UUID()
    private var captured: URL?
    private let worker = VeilWorker()
    var show: () -> Void = {}
    var hide: () -> Void = {}
    var visible: () -> Bool = { false }
    var lastTestPNG: Data?
    var testChange = 0

    init(testing: Bool) { self.testing = testing }
    var editable: Bool { !busy && !before && !dragging && proof == nil && document != nil }
    var canExport: Bool { !busy && !before && !dragging && document?.canExport == true }
    var cancelable: Bool { operation != nil }

    func note(_ text: String = "", error: Bool = false) {
        message = text
        warning = error
    }
    private func failed(_ error: Error) {
        note((error as? VeilIssue)?.localizedDescription ?? VeilIssue.render.localizedDescription, error: true)
        show()
    }

    func canReplace() -> Bool {
        guard !busy, !dragging else { return false }
        guard document?.dirty == true else { return true }
        guard !testing else { return false }
        show()
        let prompt = NSAlert()
        prompt.messageText = V("Discard the current image?", "현재 이미지를 지울까요?")
        prompt.informativeText = V("Your unsaved work will be cleared from Veil. The source file will stay intact.",
                                   "저장하지 않은 작업이 Veil에서 지워집니다. 원본 파일은 유지됩니다.")
        prompt.addButton(withTitle: V("Keep editing", "계속 편집"))
        prompt.addButton(withTitle: V("Discard", "지우기"))
        return prompt.runModal() == .alertSecondButtonReturn
    }
    func clear() {
        guard canReplace() else { return }
        document = nil
        proof = nil
        fit()
        before = false
        note()
    }
    func fit() {
        hand = false
        zoom = 1
        offset = .zero
    }
    func scale(_ amount: CGFloat) {
        guard !dragging else { return }
        let next = min(12, max(1, amount))
        offset = CGPoint(x: offset.x * next/zoom, y: offset.y * next/zoom)
        zoom = next
        if next == 1 { fit() }
    }
    func edit(_ change: (inout VeilDocument) -> Void) {
        guard editable, var current = document else { return }
        change(&current)
        document = current
        note()
    }
    func changeInk(_ new: VeilInk) {
        ink = new
        if var selected = document?.active {
            selected.ink = new
            edit { $0.update(selected) }
        }
    }
    func addCenter() {
        guard let bounds = document?.image.bounds else { return }
        let rect = CGRect(x: bounds.width * 0.35, y: bounds.height * 0.45,
                          width: bounds.width * 0.3, height: bounds.height * 0.1).integral.intersection(bounds)
        hand = false
        fit()
        edit { $0.append(VeilCover(rect, ink: ink)) }
        focusCanvas(nil)
    }
    func nudge(dx: CGFloat, dy: CGFloat, resize: Bool) {
        guard let image = document?.image, var mask = document?.active else { return }
        if resize {
            mask.rect.size = CGSize(width: max(1, min(mask.rect.width + dx, CGFloat(image.width) - mask.rect.minX)),
                                    height: max(1, min(mask.rect.height + dy, CGFloat(image.height) - mask.rect.minY)))
        } else {
            mask.rect = VeilViewport(image.size, canvas: image.size).moved(mask.rect, dx: dx, dy: dy)
        }
        edit { $0.update(mask) }
    }
    func cycle(_ direction: Int) {
        guard let doc = document, !doc.masks.isEmpty else { return }
        let index = doc.masks.firstIndex(where: { $0.id == doc.selected }) ?? (direction > 0 ? -1 : 0)
        let chosen = doc.masks[(index + direction + doc.masks.count) % doc.masks.count]
        ink = chosen.ink
        edit { $0.selected = chosen.id; $0.inspected = nil }
        fit()
        focusCanvas(nil)
    }
    func inspect(_ item: VeilSuggestion) {
        let alreadyShowing = document?.inspected == item.id
        edit { $0.inspected = alreadyShowing ? nil : item.id; $0.selected = nil }
        fit()
        focusCanvas(alreadyShowing ? nil : item.rect)
    }

    func sample() {
        guard canReplace() else { return }
        do {
            var sample = VeilDocument(try VeilSample.create())
            sample.append(VeilCover(VeilSample.name))
            load(sample)
            scan()
        } catch { failed(error) }
    }

    func open() {
        guard !testing, !busy else { return }
        show()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = V("Choose one still image up to 64 MiB.", "64 MiB 이하의 정지 이미지 한 개를 선택하세요.")
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }
    func open(_ url: URL) {
        guard url.isFileURL, canReplace() else { return }
        show()
        read(url)
    }
    func paste() {
        guard !testing, !busy else { return }
        _ = receive(.general)
    }
    enum Transfer {
        case file(URL), bytes(Data)
        static func parse(_ items: [NSPasteboardItem]) throws -> Transfer {
            guard items.count == 1, let item = items.first,
                  !item.types.contains(where: { type in
                      let key = type.rawValue.lowercased()
                      return ["concealedtype","transienttype","passwordmanager","onepassword","promise"].contains(where: key.contains)
                  }) else { throw VeilIssue.selection }
            if let value = item.string(forType: .fileURL) {
                guard let url = URL(string: value), url.isFileURL, (url.host ?? "").isEmpty,
                      url.path.hasPrefix("/"), !url.path.contains("\0") else { throw VeilIssue.selection }
                return .file(url)
            }
            guard let data = item.data(forType: .png) ?? item.data(forType: .tiff) else { throw VeilIssue.selection }
            guard data.count <= VeilRaster.maxBytes else { throw VeilIssue.image }
            return .bytes(data)
        }
    }
    func receive(_ board: NSPasteboard) -> Bool {
        guard !busy else { return false }
        let change = board.changeCount
        do {
            let received = try Transfer.parse(board.pasteboardItems ?? [])
            guard board.changeCount == change else { throw VeilIssue.selection }
            switch received {
            case .file(let url):
                open(url)
                return busy
            case .bytes(let data):
                guard canReplace() else { return false }
                show()
                start(V("Opening image…", "이미지 여는 중…")) { model, token in
                    let image = try await model.worker.read(bytes: data)
                    guard model.current(token) else { return }
                    model.load(VeilDocument(image, ephemeral: true))
                }
                return true
            }
        } catch {
            failed(error)
            return false
        }
    }

    func capture() {
        guard !testing, canReplace() else { return }
        let restore = visible()
        busy = true
        hide()
        SystemCapture.region { [weak self] result in
            DispatchQueue.main.async {
                guard let self else {
                    if case .success(let file?) = result { SystemCapture.cleanup(file) }
                    return
                }
                self.busy = false
                switch result {
                case .success(let file?):
                    self.captured = file
                    self.show()
                    self.read(file, ephemeral: true)
                case .success(nil):
                    if restore { self.show() }
                case .failure:
                    self.note(V("Release Control before dragging. Check screen recording access in System Settings.",
                                "Control 키를 놓고 드래그하세요. 시스템 설정에서 화면 기록 권한을 확인하세요."), error: true)
                    self.show()
                }
            }
        }
    }
    private func read(_ file: URL, ephemeral: Bool = false) {
        start(V("Opening image…", "이미지 여는 중…")) { model, token in
            defer { if ephemeral { SystemCapture.cleanup(file) } }
            let raster = try await model.worker.read(file: file)
            guard model.current(token) else { return }
            model.load(VeilDocument(raster, ephemeral: ephemeral))
        }
    }
    func load(_ page: VeilDocument) {
        document = page
        proof = nil
        ink = .black
        before = false
        fit()
        note()
    }

    func scan() {
        guard editable, let current = document else { return }
        start(V("Checking locally with Vision…", "Vision으로 기기에서 확인 중…")) { model, token in
            let items = try await model.worker.scan(current.image)
            guard model.current(token), model.document?.id == current.id else { return }
            model.document?.found(items)
            model.fit()
            model.note()
        }
    }
    func toggleProof() {
        guard !busy && !dragging else { return }
        if proof != nil {
            proof = nil
            fit()
            note()
            return
        }
        guard canExport, let current = document else { return }
        start(V("Preparing a PNG preview…", "PNG 미리보기 준비 중…")) { model, token in
            let png = try await model.worker.flattened(current)
            guard model.current(token) else { return }
            let decoded = try await model.worker.read(bytes: png, generated: true)
            guard model.current(token), model.document?.id == current.id,
                  model.document?.revision == current.revision, !model.before else { return }
            guard decoded.size == current.image.size else { throw VeilIssue.render }
            model.proof = VeilProof(image: decoded, png: png, source: current.id, revision: current.revision)
            model.fit()
            model.note()
        }
    }

    func copy() {
        guard canExport else { return }
        let stamp = testing ? testChange : NSPasteboard.general.changeCount
        export { model, data in
            guard (model.testing ? model.testChange : NSPasteboard.general.changeCount) == stamp else {
                model.note(V("Clipboard changed. Choose Copy PNG again to replace it.",
                             "클립보드가 바뀌었습니다. PNG 복사를 다시 선택해 바꾸세요."), error: true)
                return false
            }
            if model.testing {
                model.lastTestPNG = data
            } else {
                let item = NSPasteboardItem()
                guard item.setData(data, forType: .png) else { throw VeilIssue.writing }
                let board = NSPasteboard.general
                guard board.changeCount == stamp else { throw VeilIssue.writing }
                let own = board.clearContents()
                guard own == board.changeCount, board.writeObjects([item]) else { throw VeilIssue.writing }
            }
            model.note(V("Flattened PNG copied", "단일 레이어 PNG 복사 완료"))
            return true
        }
    }
    func save() {
        guard !testing, canExport else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Veiled.png"
        panel.message = V("Save a new flattened PNG. Choose an unused filename.", "새 단일 레이어 PNG로 저장합니다. 사용하지 않은 이름을 선택하세요.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        export { model, data in
            try VeilRaster.write(data, to: url)
            model.note(V("Saved a new flattened PNG", "새 단일 레이어 PNG 저장 완료"))
            return true
        }
    }
    private func export(_ send: @escaping (VeilModel, Data) throws -> Bool) {
        guard canExport, let current = document else { return }
        if let proof, proof.source == current.id, proof.revision == current.revision {
            do {
                if try send(self, proof.png) { document?.exported() }
            } catch { failed(error) }
            return
        }
        start(V("Flattening pixels…", "픽셀 병합 중…")) { model, token in
            let png = try await model.worker.flattened(current)
            guard model.current(token), model.document?.id == current.id,
                  model.document?.revision == current.revision, !model.before else { return }
            if try send(model, png) { model.document?.exported() }
        }
    }

    private func current(_ id: UUID) -> Bool { generation == id && !Task.isCancelled }
    private func start(_ title: String, task: @escaping @MainActor (VeilModel, UUID) async throws -> Void) {
        let token = UUID()
        generation = token
        busy = true
        note(title)
        operation = Task { @MainActor [weak self] in
            guard let self, self.current(token) else { return }
            defer { if self.generation == token { self.finish() } }
            do { try await task(self, token) }
            catch { if self.current(token) { self.failed(error) } }
        }
    }
    private func finish() {
        if let captured { SystemCapture.cleanup(captured) }
        captured = nil
        operation = nil
        busy = false
    }
    func cancel() {
        guard let operation else { return }
        generation = UUID()
        operation.cancel()
        finish()
        note(V("Cancelled", "취소됨"))
    }
}
