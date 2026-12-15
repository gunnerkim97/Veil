import AppKit
import SwiftUI

struct VeilCanvas: NSViewRepresentable {
    @ObservedObject var model: VeilModel
    func makeNSView(context: Context) -> VeilBoard { VeilBoard(model) }
    func updateNSView(_ view: VeilBoard, context: Context) {
        view.needsDisplay = true
        view.window?.invalidateCursorRects(for: view)
    }
}

@MainActor final class VeilBoard: NSView {
    private let model: VeilModel
    private var start = CGPoint.zero
    private var port: VeilViewport?
    private var change: VeilCover?
    private var prior: VeilCover?
    private var fixed: CGPoint?
    private var panning = false
    private var heldSpace = false
    private var hasDragged = false
    private var stage: VeilViewport? {
        guard let image = model.document?.image else { return nil }
        return VeilViewport(image.size, canvas: bounds.size, zoom: model.zoom, offset: model.offset)
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    init(_ model: VeilModel) {
        self.model = model
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(V("Redaction canvas", "가림 영역 편집"))
        setAccessibilityHelp(V("Drag to draw a cover or use the Add cover button. Arrow keys move the selection. Option resizes.",
                               "드래그하거나 가리기 추가 버튼으로 영역을 만드세요. 방향키로 이동하고 Option 키로 크기를 조정하세요."))
    }
    required init?(coder: NSCoder) { fatalError("Use init(_:)") }

    private func corners(_ rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext, let doc = model.document, let stage else { return }
        let frame = stage.frame
        let dark = effectiveAppearance.bestMatch(from: [.aqua,.darkAqua]) == .darkAqua
        let bg = dark ? NSColor(srgbRed: 0.115, green: 0.13, blue: 0.17, alpha: 1)
                      : NSColor(srgbRed: 0.925, green: 0.935, blue: 0.954, alpha: 1)
        cg.setFillColor(bg.cgColor)
        cg.fill(bounds)
        cg.setFillColor(NSColor.labelColor.withAlphaComponent(0.13).cgColor)
        for x in stride(from: CGFloat(12), to: bounds.width, by: 18) {
            for y in stride(from: CGFloat(12), to: bounds.height, by: 18) where !frame.contains(CGPoint(x: x, y: y)) {
                cg.fillEllipse(in: CGRect(x: x, y: y, width: 1.5, height: 1.5))
            }
        }
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -3), blur: 14, color: NSColor.black.withAlphaComponent(0.16).cgColor)
        cg.setFillColor(NSColor.white.cgColor)
        cg.fill(frame)
        cg.restoreGState()
        cg.saveGState()
        cg.translateBy(x: frame.minX, y: frame.maxY)
        cg.scaleBy(x: stage.scale, y: -stage.scale)
        cg.interpolationQuality = stage.scale > 1 ? .none : .high
        cg.draw(model.proof?.image.preview ?? doc.image.preview, in: doc.image.bounds)
        cg.restoreGState()
        guard !model.before, model.proof == nil else { return }
        var masks = doc.masks
        if let change {
            if let index = masks.firstIndex(where: { $0.id == change.id }) { masks[index] = change }
            else { masks.append(change) }
        }
        cg.saveGState()
        cg.clip(to: frame)
        cg.setShouldAntialias(false)
        for mask in masks {
            cg.setFillColor(mask.ink.cgColor)
            cg.fill(stage.view(mask.rect))
        }
        cg.restoreGState()
        let accent = NSColor(srgbRed: 0.24, green: 0.33, blue: 0.94, alpha: 1)
        for (i, item) in doc.unresolved.enumerated() {
            let rect = stage.view(item.rect)
            let inspecting = item.id == doc.inspected
            let amber = NSColor(srgbRed: 0.84, green: 0.35, blue: 0.035, alpha: 1)
            cg.saveGState()
            cg.setFillColor(amber.withAlphaComponent(inspecting ? 0.17 : 0.055).cgColor)
            cg.fill(rect)
            cg.setLineWidth(inspecting ? 3 : 1.5)
            if !inspecting { cg.setLineDash(phase: 0, lengths: [5,3]) }
            cg.setStrokeColor(amber.cgColor)
            cg.stroke(rect)
            cg.restoreGState()
            let badge = CGRect(x: rect.minX - 23, y: rect.midY - 9, width: 18, height: 18)
            cg.setFillColor(amber.cgColor)
            cg.fillEllipse(in: badge)
            let text = NSAttributedString(string: String(i+1), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: i < 9 ? 10 : 8, weight: .bold),
                .foregroundColor: NSColor.white
            ])
            text.draw(at: CGPoint(x: badge.midX - text.size().width/2, y: badge.midY - text.size().height/2))
        }
        if let active = change ?? doc.active {
            let rect = stage.view(active.rect)
            cg.setStrokeColor(accent.cgColor)
            cg.setLineWidth(1.5)
            cg.stroke(rect.insetBy(dx: -1, dy: -1))
            for point in corners(rect) {
                cg.setFillColor(NSColor.white.cgColor)
                let handle = CGRect(x: point.x-3.5, y: point.y-3.5, width: 7, height: 7)
                cg.fill(handle)
                cg.stroke(handle)
            }
        }
    }

    override func resetCursorRects() {
        let cursor: NSCursor = model.hand || heldSpace || model.before || model.proof != nil ? .openHand : .crosshair
        addCursorRect(bounds, cursor: cursor)
        guard !model.hand, !heldSpace, !model.before, model.proof == nil, let doc = model.document, let stage else { return }
        for mask in doc.masks {
            let rect = stage.view(mask.rect).intersection(bounds)
            if !rect.isEmpty { addCursorRect(rect, cursor: .openHand) }
        }
    }

    func reveal(_ rect: CGRect) {
        guard let image = model.document?.image else { return }
        let base = VeilViewport(image.size, canvas: bounds.size)
        let fitScale = min(bounds.width * 0.73 / rect.width, bounds.height * 0.59 / rect.height)
        let zoom = min(12, max(1, fitScale / base.scale))
        let delta = CGPoint(x: (CGFloat(image.width)/2 - rect.midX) * base.scale * zoom,
                            y: (CGFloat(image.height)/2 - rect.midY) * base.scale * zoom)
        model.zoom = zoom
        model.offset = VeilViewport(image.size, canvas: bounds.size, zoom: zoom, offset: delta).offset
    }

    func begin(at point: CGPoint, forceDraw: Bool = false) {
        guard !model.busy, !model.dragging, let stage, let doc = model.document else { return }
        window?.makeFirstResponder(self)
        start = point
        port = stage
        hasDragged = false
        prior = nil
        change = nil
        fixed = nil
        panning = model.hand || heldSpace || model.before || model.proof != nil
        if !panning {
            if !forceDraw, let active = doc.active {
                let handles = corners(stage.view(active.rect))
                if let index = handles.firstIndex(where: { abs($0.x - point.x) <= 7 && abs($0.y - point.y) <= 7 }) {
                    fixed = corners(active.rect)[(index + 2) % 4]
                    prior = active
                }
            }
            if prior == nil, !forceDraw {
                prior = doc.masks.reversed().first { stage.view($0.rect).contains(point) }
            }
            if prior == nil && !stage.frame.contains(point) { port = nil; return }
            model.document?.selected = prior?.id
            model.document?.inspected = nil
            if let prior { model.ink = prior.ink }
        }
        model.dragging = true
    }

    func update(to point: CGPoint) {
        guard model.dragging, let port else { return }
        let dx = point.x-start.x, dy = point.y-start.y
        if !hasDragged && hypot(dx,dy) < 1 { return }
        hasDragged = true
        if panning {
            let shifted = VeilViewport(port.image, canvas: port.canvas, zoom: port.zoom,
                                       offset: CGPoint(x: port.offset.x+dx, y: port.offset.y+dy))
            model.offset = shifted.offset
        } else if var previous = prior {
            if let fixed {
                let src = fixed, dest = port.source(point)
                let rect = CGRect(x: min(src.x,dest.x), y: min(src.y,dest.y), width: abs(src.x-dest.x),
                                  height: abs(src.y-dest.y)).integral.intersection(CGRect(origin: .zero, size: port.image))
                if !rect.isEmpty { previous.rect = rect }
            } else {
                previous.rect = port.moved(previous.rect, dx: dx / port.scale, dy: dy / port.scale)
            }
            change = previous
        } else {
            change = port.drawing(start, point).map { VeilCover($0, ink: model.ink) }
        }
        needsDisplay = true
    }

    func end(cancelled: Bool = false) {
        guard model.dragging else { return }
        model.dragging = false
        if !cancelled, let change {
            if prior == nil { model.edit { $0.append(change) } }
            else { model.edit { $0.update(change) } }
        }
        port = nil
        change = nil
        prior = nil
        fixed = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        begin(at: convert(event.locationInWindow, from: nil), forceDraw: event.modifierFlags.contains(.shift))
    }
    override func mouseDragged(with event: NSEvent) { update(to: convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) {
        update(to: convert(event.locationInWindow, from: nil))
        end()
    }
    override func magnify(with event: NSEvent) {
        guard let stage, !model.dragging else { return }
        let changed = stage.zoomed(stage.zoom * (1 + event.magnification), anchor: convert(event.locationInWindow, from: nil))
        model.zoom = changed.zoom
        model.offset = changed.offset
    }
    override func scrollWheel(with event: NSEvent) {
        guard let stage, !model.dragging else { return }
        let point = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.command) {
            let next = stage.zoomed(stage.zoom * exp(event.scrollingDeltaY / 120), anchor: point)
            model.zoom = next.zoom
            model.offset = next.offset
        } else {
            let delta = CGPoint(x: stage.offset.x + event.scrollingDeltaX, y: stage.offset.y + event.scrollingDeltaY)
            model.offset = VeilViewport(stage.image, canvas: stage.canvas, zoom: stage.zoom, offset: delta).offset
        }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49: heldSpace = true; window?.invalidateCursorRects(for: self)
        case 53:
            end(cancelled: true)
            if model.proof != nil { model.toggleProof() }
            model.before = false
            model.document?.selected = nil
        case 51, 117: model.edit { $0.removeSelected() }
        case 123...126:
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            model.nudge(dx: event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0,
                        dy: event.keyCode == 125 ? step : event.keyCode == 126 ? -step : 0,
                        resize: event.modifierFlags.contains(.option))
        default: super.keyDown(with: event)
        }
    }
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { heldSpace = false; window?.invalidateCursorRects(for: self) }
        else { super.keyUp(with: event) }
    }
    override func resignFirstResponder() -> Bool {
        heldSpace = false
        return super.resignFirstResponder()
    }
}
