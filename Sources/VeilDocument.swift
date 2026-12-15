import Foundation

struct VeilViewport {
    let canvas: CGSize
    let image: CGSize
    let zoom: CGFloat
    let scale: CGFloat
    let offset: CGPoint
    let frame: CGRect

    init(_ image: CGSize, canvas: CGSize, zoom: CGFloat = 1, offset: CGPoint = .zero) {
        self.image = image
        self.canvas = canvas
        self.zoom = min(12, max(1, zoom))
        let fit = min(max(1, canvas.width - 56) / image.width, max(1, canvas.height - 56) / image.height)
        scale = fit * self.zoom
        let width = image.width * scale, height = image.height * scale
        let maxX = max(0, (width - canvas.width + 56) / 2)
        let maxY = max(0, (height - canvas.height + 56) / 2)
        self.offset = CGPoint(x: min(maxX,max(-maxX,offset.x)), y: min(maxY,max(-maxY,offset.y)))
        frame = CGRect(x: (canvas.width - width)/2 + self.offset.x,
                       y: (canvas.height - height)/2 + self.offset.y, width: width, height: height)
    }

    func source(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(image.width, max(0, (point.x - frame.minX) / scale)),
                y: min(image.height, max(0, (point.y - frame.minY) / scale)))
    }

    func view(_ rect: CGRect) -> CGRect {
        CGRect(x: frame.minX + rect.minX * scale, y: frame.minY + rect.minY * scale,
               width: rect.width * scale, height: rect.height * scale)
    }

    func drawing(_ a: CGPoint, _ b: CGPoint) -> CGRect? {
        guard frame.contains(a), abs(b.x-a.x) >= 1, abs(b.y-a.y) >= 1 else { return nil }
        let left = source(a), right = source(b)
        let bounds = CGRect(origin: .zero, size: image)
        let x = floor(min(left.x,right.x)), y = floor(min(left.y,right.y))
        let rect = CGRect(x: x, y: y, width: ceil(max(left.x,right.x))-x,
                          height: ceil(max(left.y,right.y))-y).intersection(bounds)
        return rect.isEmpty ? nil : rect
    }

    func moved(_ rect: CGRect, dx: CGFloat, dy: CGFloat) -> CGRect {
        CGRect(x: min(image.width - rect.width, max(0, rect.minX + dx.rounded())),
               y: min(image.height - rect.height, max(0, rect.minY + dy.rounded())),
               width: rect.width, height: rect.height)
    }

    func zoomed(_ amount: CGFloat, anchor: CGPoint) -> VeilViewport {
        let next = min(12,max(1,amount))
        let factor = next / zoom
        let dx = anchor.x - canvas.width / 2, dy = anchor.y - canvas.height / 2
        let newOffset = CGPoint(x: dx + (offset.x - dx) * factor, y: dy + (offset.y - dy) * factor)
        return VeilViewport(image, canvas: canvas, zoom: next, offset: newOffset)
    }
}

struct VeilDocument {
    struct Revision: Equatable {
        var masks: [VeilCover] = []
        var dismissed = Set<UUID>()
    }
    let id = UUID()
    let image: VeilRaster
    let ephemeral: Bool
    private(set) var revision = Revision()
    private(set) var saved: [VeilCover]?
    private(set) var changes: [Revision] = []
    private(set) var redos: [Revision] = []
    private(set) var suggestions: [VeilSuggestion]?
    var selected: UUID?
    var inspected: UUID?

    init(_ image: VeilRaster, ephemeral: Bool = false) {
        self.image = image
        self.ephemeral = ephemeral
    }

    var masks: [VeilCover] { revision.masks }
    var active: VeilCover? { masks.first { $0.id == selected } }
    var dirty: Bool { saved.map { $0 != masks } ?? (ephemeral || !masks.isEmpty) }
    var unresolved: [VeilSuggestion] {
        (suggestions ?? []).filter { proposal in
            !revision.dismissed.contains(proposal.id) && !masks.contains { $0.rect.contains(proposal.rect) }
        }
    }
    var canExport: Bool { !masks.isEmpty && unresolved.isEmpty }

    private mutating func commit(_ revision: Revision, selected id: UUID?) {
        guard revision != self.revision else { return }
        changes.append(self.revision)
        if changes.count > 80 { changes.removeFirst() }
        redos.removeAll()
        self.revision = revision
        selected = id
        inspected = nil
    }
    mutating func append(_ cover: VeilCover) {
        guard !cover.rect.isEmpty, cover.rect == cover.rect.integral,
              image.bounds.contains(cover.rect), !masks.contains(where: { $0.id == cover.id }) else { return }
        var next = revision
        next.masks.append(cover)
        commit(next, selected: cover.id)
    }
    mutating func update(_ cover: VeilCover) {
        guard let index = masks.firstIndex(where: { $0.id == cover.id }),
              !cover.rect.isEmpty, cover.rect == cover.rect.integral, image.bounds.contains(cover.rect) else { return }
        var next = revision
        next.masks[index] = cover
        commit(next, selected: cover.id)
    }
    mutating func removeSelected() {
        guard let selected else { return }
        var next = revision
        next.masks.removeAll { $0.id == selected }
        commit(next, selected: nil)
    }
    mutating func undo() {
        guard let previous = changes.popLast() else { return }
        redos.append(revision)
        revision = previous
        selected = nil
        inspected = nil
    }
    mutating func redo() {
        guard let newer = redos.popLast() else { return }
        changes.append(revision)
        revision = newer
        selected = nil
        inspected = nil
    }
    mutating func found(_ items: [VeilSuggestion]) {
        suggestions = items
        inspected = nil
        selected = nil
        revision.dismissed = []
    }
    mutating func resolve(_ item: VeilSuggestion, cover: Bool, ink: VeilInk) {
        guard unresolved.contains(where: { $0.id == item.id }) else { return }
        if cover { append(VeilCover(item.rect, ink: ink)) }
        else {
            var next = revision
            next.dismissed.insert(item.id)
            commit(next, selected: nil)
        }
    }
    mutating func coverAll(_ ink: VeilInk) {
        var next = revision
        next.masks += unresolved.map { VeilCover($0.rect, ink: ink) }
        commit(next, selected: nil)
    }
    mutating func exported() { saved = masks }

    func png() throws -> Data {
        guard unresolved.isEmpty else { throw VeilIssue.needsReview }
        return try image.png(covers: masks)
    }
}
