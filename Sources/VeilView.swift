import SwiftUI

private let cobalt = Color(red: 0.22, green: 0.29, blue: 0.84)
private let periwinkle = Color(red: 0.66, green: 0.72, blue: 1)
private let ember = Color(red: 0.82, green: 0.315, blue: 0.06)

private struct VeilButton: ButtonStyle {
    var primary = false
    var small = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        let fill = primary ? cobalt : Color.primary.opacity(scheme == .dark ? 0.085 : 0.053)
        configuration.label
            .font(.system(size: small ? 12 : 13, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, small ? 8 : 12)
            .frame(height: small ? 28 : 35)
            .foregroundStyle(primary ? Color.white : Color.primary)
            .background(fill, in: RoundedRectangle(cornerRadius: small ? 7 : 9))
            .overlay(RoundedRectangle(cornerRadius: small ? 7 : 9)
                .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : hover ? 0.075 : 0)))
            .opacity(enabled ? 1 : 0.39)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}

struct VeilView: View {
    @ObservedObject var model: VeilModel
    @Environment(\.colorScheme) private var scheme
    @State private var showGuide = false
    private var accent: Color { scheme == .dark ? periwinkle : cobalt }
    private var warning: Color { scheme == .dark ? .orange : ember }
    private var stage: Color { scheme == .dark ? Color(white: 0.125) : Color(red: 0.966, green: 0.971, blue: 0.981) }
    private var panel: Color { scheme == .dark ? Color(white: 0.168) : .white }
    var body: some View {
        VStack(spacing: 0) {
            titleBar.padding(.horizontal, 21).frame(height: 72)
            Divider()
            if let page = model.document {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        canvasTools(page)
                        Divider()
                        ZStack(alignment: .top) {
                            VeilCanvas(model: model)
                            if model.before {
                                Label(V("Original visible   /   Export paused", "원본 표시 중   /   내보내기 중단"),
                                      systemImage: "eye.fill")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.white).padding(.vertical, 7).padding(.horizontal, 12)
                                    .background(ember, in: Capsule()).padding(.top, 12)
                                    .allowsHitTesting(false)
                            }
                        }
                        Divider()
                        zoomBar(page)
                    }
                    Divider()
                    Group {
                        if let proof = model.proof { proofPanel(page, proof) }
                        else { inspector(page) }
                    }.frame(width: 275)
                }
            } else {
                welcome
            }
            Divider()
            footer
        }
        .background(panel)
        .tint(accent)
        .overlay {
            if model.target {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(.regularMaterial)
                    RoundedRectangle(cornerRadius: 14).strokeBorder(accent, style: StrokeStyle(lineWidth: 3, dash: [8,5]))
                    Label(V("Drop one image", "이미지 한 개 놓기"), systemImage: "photo.badge.arrow.down")
                        .font(.title2.weight(.medium)).foregroundStyle(accent)
                }
                .padding(14).allowsHitTesting(false)
            }
        }
    }

    private var titleBar: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(cobalt)
                Image(systemName: "eye.slash.fill").font(.system(size: 20, weight: .medium)).foregroundStyle(.white)
            }
            .frame(width: 38, height: 38).accessibilityHidden(true)
            Text("Veil").font(.system(size: 26, weight: .semibold, design: .rounded))
            Divider().frame(height: 23).padding(.horizontal, 7)
            Group {
                Button(action: model.open) { Label(V("Open…", "열기…"), systemImage: "folder") }
                    .keyboardShortcut("o", modifiers: .command)
                Button(action: model.paste) { Label(V("Paste", "붙여넣기"), systemImage: "doc.on.clipboard") }
                    .keyboardShortcut("v", modifiers: .command)
                    .help(V("Read an image on the clipboard", "클립보드에서 이미지 읽기"))
                Button(action: model.capture) {
                    HStack(spacing: 7) {
                        Label(V("Capture", "영역 캡처"), systemImage: "viewfinder")
                        if model.hotKeyAvailable { Text("⌃⇧R").foregroundStyle(.secondary) }
                    }
                }
                .help(V("Release Control before dragging to select an area", "Control 키를 놓고 드래그하여 영역 선택"))
            }
            .disabled(model.busy || model.dragging)
            Spacer()
            Button(action: model.copy) { Label(V("Copy PNG", "PNG 복사"), systemImage: "doc.on.doc") }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(!model.canExport).help(exportHint)
            Button(action: model.save) { Label(V("Save PNG…", "PNG 저장…"), systemImage: "square.and.arrow.down") }
                .buttonStyle(VeilButton(primary: true))
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!model.canExport).help(exportHint)
            Button { showGuide.toggle() } label: { Image(systemName: "questionmark.circle").font(.system(size: 17)) }
                .buttonStyle(.plain)
                .frame(width: 27)
                .accessibilityLabel(V("How to use Veil", "Veil 사용 안내"))
                .help(V("Shortcuts and privacy", "단축키 및 개인 정보"))
                .popover(isPresented: $showGuide) { guide }
        }
        .buttonStyle(VeilButton())
    }

    private var exportHint: String {
        if model.before { return V("Return to the covered view first", "가려진 화면으로 돌아가세요") }
        if model.document?.unresolved.isEmpty == false { return VeilIssue.needsReview.localizedDescription }
        if !model.canExport { return VeilIssue.noMasks.localizedDescription }
        return V("Export flattened pixels only. Inspect all other details first.", "픽셀을 병합해 내보냅니다. 나머지 내용도 미리 확인하세요.")
    }
    private var guide: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(V("Working with covers", "가림 영역 편집")).font(.headline)
            Text(V("Drag to cover. Drag a cover to move it, or a corner to resize. Shift-drag creates an overlapping cover.",
                   "드래그해서 가리고, 모서리를 끌어 크기를 바꾸세요. Shift 키를 누르고 드래그하면 겹쳐서 가릴 수 있습니다."))
            Text(V("Use the arrow keys to move, Option to resize and Shift for ten-pixel steps. Hold Space to pan while zoomed.",
                   "방향키로 이동하고 Option 키로 크기를 바꾸세요. Shift 키는 10픽셀 단위로 조정합니다. 확대 중에는 스페이스 바를 누르고 이동하세요."))
            Divider()
            Text(V("Only Capture requests screen access. Release Control before dragging. Scanning runs on this Mac and can miss private information.",
                   "영역 캡처만 화면 접근을 요청합니다. Control 키를 놓고 드래그하세요. 검색은 이 Mac에서 실행되며 개인 정보를 놓칠 수 있습니다."))
            Text(V("Export includes all visible pixels outside your covers. Clipboard contents may be available to other apps.",
                   "가림 영역 밖의 픽셀은 모두 내보내기에 포함됩니다. 다른 앱에서 클립보드에 접근할 수 있습니다."))
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 300).padding(20)
    }

    private var welcome: some View {
        HStack(spacing: 32) {
            ZStack {
                RoundedRectangle(cornerRadius: 20).fill(cobalt.opacity(0.16)).frame(width: 262,height: 202)
                    .rotationEffect(.degrees(-10)).offset(x: -10,y: 8)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Circle().fill(Color(red: 0.99, green: 0.54, blue: 0.38)).frame(width: 35,height: 35)
                        VStack(alignment: .leading, spacing: 6) {
                            Capsule().fill(cobalt).frame(width: 98,height: 8)
                            Capsule().fill(cobalt.opacity(0.24)).frame(width: 62,height: 6)
                        }
                    }
                    Capsule().fill(cobalt.opacity(0.15)).frame(width: 205,height: 7)
                    Rectangle().fill(Color(white: 0.06)).frame(width: 153,height: 23)
                        .overlay(Rectangle().stroke(cobalt, lineWidth: 2).padding(-3))
                    Capsule().fill(cobalt.opacity(0.15)).frame(width: 184,height: 7)
                    Capsule().fill(cobalt.opacity(0.15)).frame(width: 93,height: 7)
                }
                .padding(28).background(.white, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: cobalt.opacity(0.13), radius: 16, y: 10)
                .rotationEffect(.degrees(3))
                Image(systemName: "eye.slash.fill").font(.system(size: 27)).foregroundStyle(.white)
                    .frame(width: 62,height: 62).background(cobalt, in: RoundedRectangle(cornerRadius: 18))
                    .rotationEffect(.degrees(8)).offset(x: 103,y: 83)
            }
            .frame(width: 326, height: 260).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 15) {
                Text(V("Hide private details.", "개인 정보를 가리세요."))
                    .font(.system(size: 31, weight: .bold, design: .rounded))
                Text(V("Drop an image here. Draw opaque covers, check the rest and save a new PNG with the covered pixels replaced.",
                       "이미지를 놓고 가릴 곳을 드래그하세요. 나머지를 확인한 뒤 픽셀이 교체된 새 PNG로 저장하세요."))
                    .font(.system(size: 15)).lineSpacing(3).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(action: model.open) { Label(V("Choose image", "이미지 선택"), systemImage: "photo") }
                        .buttonStyle(VeilButton(primary: true))
                    Button(action: model.sample) { Label(V("Try a sample", "예제 체험"), systemImage: "ticket") }
                        .buttonStyle(VeilButton())
                }
                Label(V("One still image up to 64 MiB", "64 MiB 이하 정지 이미지 한 개"), systemImage: "arrow.down.doc")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .frame(width: 341,alignment: .leading)
        }
        .disabled(model.busy)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(stage)
    }

    private func canvasTools(_ page: VeilDocument) -> some View {
        HStack(spacing: 8) {
            Picker(V("Tool", "도구"), selection: $model.hand) {
                Label(V("Cover", "가리기"), systemImage: "rectangle.fill").tag(false)
                Label(V("Pan", "이동"), systemImage: "hand.raised").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 128,alignment: .leading)
            .disabled(model.before || model.dragging || model.proof != nil)
            Divider().frame(height: 18).padding(.horizontal, 4)
            Button { model.edit { $0.undo() } } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!model.editable || page.changes.isEmpty)
                .keyboardShortcut("z", modifiers: .command)
                .accessibilityLabel(V("Undo", "실행 취소"))
                .help(V("Undo", "실행 취소"))
            Button { model.edit { $0.redo() } } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!model.editable || page.redos.isEmpty)
                .keyboardShortcut("z", modifiers: [.command,.shift])
                .accessibilityLabel(V("Redo", "다시 실행"))
                .help(V("Redo", "다시 실행"))
            Spacer()
            Button { model.before.toggle() } label: {
                Label(model.before ? V("Show covers", "가림 보기") : V("View original", "원본 보기"),
                      systemImage: model.before ? "eye.slash" : "eye")
            }
            .keyboardShortcut("b", modifiers: .command)
            .disabled(model.dragging || model.proof != nil)
            Button(action: model.toggleProof) {
                Label(model.proof == nil ? V("Preview PNG", "PNG 미리보기") : V("Back to editing", "편집으로 돌아가기"),
                      systemImage: model.proof == nil ? "doc.viewfinder" : "pencil")
            }
            .keyboardShortcut("p", modifiers: .command)
            .disabled(!model.canExport).help(model.proof == nil ? exportHint : V("Edit covers", "가림 영역 편집"))
        }
        .buttonStyle(VeilButton(small: true))
        .padding(.horizontal, 16).frame(height: 53)
        .disabled(model.busy)
    }

    private func zoomBar(_ page: VeilDocument) -> some View {
        HStack(spacing: 8) {
            Label("\(page.image.width) × \(page.image.height) px", systemImage: "photo")
                .foregroundStyle(.secondary)
            Spacer()
            Button { model.scale(model.zoom / 1.35) } label: { Image(systemName: "minus") }
                .accessibilityLabel(V("Zoom out", "축소")).disabled(model.zoom <= 1)
                .keyboardShortcut("-", modifiers: .command)
            Text("\(Int((model.zoom*100).rounded()))%").frame(width: 47)
                .help(V("Relative to fit", "창 맞춤 기준"))
            Button { model.scale(model.zoom * 1.35) } label: { Image(systemName: "plus") }
                .accessibilityLabel(V("Zoom in", "확대")).disabled(model.zoom >= 12)
                .keyboardShortcut("=", modifiers: .command)
            Button(V("Fit", "맞춤"), action: model.fit).keyboardShortcut("0", modifiers: .command)
        }
        .buttonStyle(VeilButton(small: true))
        .font(.system(size: 12)).monospacedDigit()
        .padding(.horizontal,16).frame(height: 48)
        .disabled(model.dragging)
    }

    private func proofPanel(_ page: VeilDocument, _ proof: VeilProof) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(V("PNG preview", "PNG 미리보기"), systemImage: "doc.viewfinder")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(accent)
            Text(V("This view uses the encoded file. Zoom in to check edges and anything still visible.",
                   "출력할 파일을 표시하고 있습니다. 확대해서 경계와 보이는 정보를 확인하세요."))
                .foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 13) {
                GridRow {
                    Text(V("Pixels", "픽셀")).foregroundStyle(.secondary)
                    Text("\(proof.image.width) × \(proof.image.height)").gridColumnAlignment(.trailing)
                }
                GridRow {
                    Text(V("Covers", "가림 영역")).foregroundStyle(.secondary)
                    Text("\(page.masks.count)")
                }
                GridRow {
                    Text(V("File size", "파일 크기")).foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(proof.png.count), countStyle: .file))
                }
            }.monospacedDigit()
            Divider()
            Label(V("Opaque RGB pixels", "불투명 RGB 픽셀"), systemImage: "square.fill")
            Label(V("No editable layers", "편집 레이어 없음"), systemImage: "square.stack.3d.up.slash")
            Label(V("Metadata removed", "메타데이터 제거"), systemImage: "doc.plaintext")
            Spacer()
            Button(action: model.toggleProof) {
                Label(V("Edit covers", "가림 영역 편집"), systemImage: "pencil").frame(maxWidth: .infinity)
            }.buttonStyle(VeilButton())
        }
        .padding(18)
        .disabled(model.busy || model.dragging)
    }

    private func inspector(_ page: VeilDocument) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(V("Covers", "가림 영역")).font(.system(size: 16,weight: .semibold))
                    count(page.masks.count)
                    Spacer()
                    Button(action: model.addCenter) { Image(systemName: "plus") }
                        .accessibilityLabel(V("Add center cover", "중앙에 가림 영역 추가"))
                        .help(V("Add center cover", "중앙에 가림 영역 추가"))
                        .keyboardShortcut("n", modifiers: .command)
                }
                HStack(spacing: 11) {
                    ForEach(VeilInk.allCases, id: \.self) { ink in
                        Button { model.changeInk(ink) } label: {
                            Circle().fill(Color(cgColor: ink.cgColor))
                                .overlay(Circle().stroke(.gray.opacity(0.5)))
                                .overlay(Circle().stroke((page.active?.ink ?? model.ink) == ink ? accent : .clear, lineWidth: 2).padding(-3))
                                .frame(width: 21, height: 21)
                        }
                        .buttonStyle(.plain).help(ink.title).accessibilityLabel(ink.title)
                    }
                    Spacer()
                    Text(V("100% opaque", "불투명도 100%")).font(.callout).foregroundStyle(.secondary)
                }.padding(.horizontal, 3).frame(height: 28)
                HStack(spacing: 6) {
                    Button { model.cycle(-1) } label: { Image(systemName: "chevron.left") }
                        .disabled(page.masks.isEmpty).accessibilityLabel(V("Previous cover", "이전 가림 영역"))
                        .keyboardShortcut("[", modifiers: .command)
                    Button { model.cycle(1) } label: { Image(systemName: "chevron.right") }
                        .disabled(page.masks.isEmpty).accessibilityLabel(V("Next cover", "다음 가림 영역"))
                        .keyboardShortcut("]", modifiers: .command)
                    Spacer(minLength: 1)
                    if let cover = page.active {
                        Text("\(Int(cover.rect.width)) × \(Int(cover.rect.height))").monospacedDigit().font(.callout)
                            .help("px")
                    }
                    Spacer(minLength: 1)
                    Button { model.edit { $0.removeSelected() } } label: { Image(systemName: "trash") }
                        .disabled(page.active == nil).accessibilityLabel(V("Remove cover", "가림 영역 삭제"))
                        .help(V("Remove cover", "가림 영역 삭제"))
                }
                Text(page.active == nil
                     ? V("Drag to draw. Select a cover to move or resize it.", "드래그해서 가리세요. 영역을 선택하면 이동하거나 크기를 바꿀 수 있습니다.")
                     : V("Drag a corner to resize. Shift-drag to draw over a cover.", "모서리를 끌어 크기를 바꾸세요. Shift를 누르고 드래그하면 겹쳐서 가립니다."))
                    .font(.callout).foregroundStyle(.secondary).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 18).padding(.vertical, 13)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(V("Private details", "개인 정보")).font(.system(size: 16,weight: .semibold))
                    if page.suggestions != nil { count(page.unresolved.count) }
                    Spacer()
                    if page.suggestions != nil {
                        Button(action: model.scan) { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel(V("Rescan original", "원본 다시 검색"))
                            .help(V("Check the original again, including skipped items", "건너뛴 항목을 포함하여 원본 다시 검색"))
                    }
                }
                Text(V("Local scan can miss sensitive text and codes. Check the whole image.",
                       "기기 내 검색은 민감한 글자나 코드를 놓칠 수 있습니다. 전체 이미지를 확인하세요."))
                    .font(.callout).foregroundStyle(.secondary).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if page.suggestions == nil {
                    Button(action: model.scan) {
                        Label(V("Scan on this Mac", "이 Mac에서 검색"), systemImage: "viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(VeilButton(primary: true))
                    Spacer()
                } else if page.unresolved.isEmpty {
                    Label(V("No pending suggestions", "남은 제안 없음"), systemImage: "checkmark.circle")
                        .foregroundStyle(accent).font(.callout)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 7) {
                            ForEach(Array(page.unresolved.enumerated()), id: \.element.id) { index, item in
                                proposal(index: index, item: item, active: item.id == page.inspected)
                            }
                        }
                    }
                    Button {
                        let fill = model.ink
                        model.edit { $0.coverAll(fill) }
                    } label: {
                        Label(V("Cover all suggested", "모든 제안 가리기"), systemImage: "rectangle.stack.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(VeilButton(primary: true))
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 13)
        }
        .buttonStyle(VeilButton(small: true))
        .disabled(!model.editable)
    }

    private func count(_ number: Int) -> some View {
        Text("\(number)").font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .foregroundStyle(accent).padding(.horizontal, 7).padding(.vertical, 3)
            .background(accent.opacity(0.10), in: Capsule())
    }

    private func proposal(index: Int, item: VeilSuggestion, active: Bool) -> some View {
        HStack(spacing: 6) {
            Button { model.inspect(item) } label: {
                HStack(spacing: 7) {
                    Text("\(index+1)").monospacedDigit().font(.system(size: 11,weight: .bold))
                        .foregroundStyle(.white).frame(minWidth: 19, minHeight: 19)
                        .background(ember, in: Capsule())
                    Text(item.kind.title).font(.system(size: 12,weight: .medium))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(V("Zoom to this detail. Click again to fit.", "이 위치를 확대합니다. 다시 누르면 창에 맞춥니다."))
            Button {
                let fill = model.ink
                model.edit { $0.resolve(item, cover: true, ink: fill) }
            } label: { Image(systemName: "checkmark").foregroundStyle(accent) }
            .accessibilityLabel(V("Cover", "가리기")).help(V("Cover", "가리기"))
            Button { model.edit { $0.resolve(item, cover: false, ink: .black) } }
                label: { Image(systemName: "xmark") }
                .accessibilityLabel(V("Leave visible", "보이게 두기")).help(V("Skip and leave visible", "건너뛰고 보이게 두기"))
        }
        .padding(7)
        .background(active ? warning.opacity(0.13) : stage, in: RoundedRectangle(cornerRadius: 10))
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if model.busy {
                ProgressView().controlSize(.small)
                Text(model.message)
                if model.cancelable { Button(V("Cancel", "취소"), action: model.cancel).keyboardShortcut(.cancelAction) }
            } else if !model.message.isEmpty {
                Label(model.message, systemImage: model.warning ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(model.warning ? warning : accent)
            } else if model.document == nil {
                Label(V("Processed on this Mac", "이 Mac에서 처리"), systemImage: "lock")
            } else if model.document?.unresolved.isEmpty == false {
                Label(V("Review the orange suggestions to enable export.", "주황색 제안을 모두 검토하면 내보낼 수 있습니다."),
                      systemImage: "exclamationmark.circle").foregroundStyle(warning)
            } else {
                Label(V("Flattened PNG only. Check uncovered areas before sharing.",
                        "단일 레이어 PNG로 저장합니다. 공유 전에 가리지 않은 영역을 확인하세요."), systemImage: "lock")
            }
            Spacer()
            if model.document != nil {
                Button(action: model.clear) { Label(V("Clear image", "이미지 지우기"), systemImage: "xmark.circle") }
                    .buttonStyle(.plain).disabled(model.busy || model.dragging)
            }
        }
        .font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 20).frame(height: 41).background(stage)
    }
}
