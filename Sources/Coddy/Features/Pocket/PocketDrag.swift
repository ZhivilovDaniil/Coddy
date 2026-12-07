import AppKit
import SwiftUI

/// Мышь на значке кармана (AppKit): клик — выбор, перетаскивание — несколько файлов сразу, правый клик — меню.
/// SwiftUI `.onDrag` умеет тащить только один файл и не сообщает, чем закончился бросок.
struct PocketTileMouse: NSViewRepresentable {
    var onClick: () -> Void
    var dragItems: () -> [(URL, NSImage)]
    var onDragStart: () -> Void
    /// true — файлы куда-то скопировали.
    var onDragEnd: (Bool) -> Void
    var menu: () -> NSMenu

    func makeNSView(context: Context) -> PocketTileMouseView { PocketTileMouseView() }

    func updateNSView(_ view: PocketTileMouseView, context: Context) {
        view.onClick = onClick
        view.dragItems = dragItems
        view.onDragStart = onDragStart
        view.onDragEnd = onDragEnd
        view.menuBuilder = menu
    }
}

final class PocketTileMouseView: NSView {
    var onClick: () -> Void = {}
    var dragItems: () -> [(URL, NSImage)] = { [] }
    var onDragStart: () -> Void = {}
    var onDragEnd: (Bool) -> Void = { _ in }
    var menuBuilder: () -> NSMenu = { NSMenu() }

    private var downPoint: NSPoint?
    private var dragging = false

    // Панель неактивная: первый же клик должен срабатывать.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downPoint = event.locationInWindow
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let start = downPoint else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 4 else { return }
        dragging = true
        let files = dragItems()
        guard !files.isEmpty else { return }
        let local = convert(start, from: nil)
        let items = files.enumerated().map { index, file -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: file.0 as NSURL)
            // Стопка: каждый следующий чуть сдвинут.
            let offset = CGFloat(min(index, 4)) * 4
            item.setDraggingFrame(NSRect(x: local.x - 20 + offset, y: local.y - 20 - offset, width: 40, height: 40),
                                  contents: file.1)
            return item
        }
        let source = PocketDragSource.shared
        let end = onDragEnd
        source.onEnd = { operation in end(operation != []) }
        let session = beginDraggingSession(with: items, event: event, source: source)
        session.animatesToStartingPositionsOnCancelOrFail = false
        // Чёлка сворачивается, чтобы файлы можно было бросить и в то, что под ней.
        let started = onDragStart
        DispatchQueue.main.async { started() }
    }

    override func mouseUp(with event: NSEvent) {
        if !dragging, downPoint != nil { onClick() }
        downPoint = nil
        dragging = false
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuBuilder() }
}

/// Подложка кармана (AppKit): тянешь по пустому месту — рамка выделения, клик — снять выбор.
/// Точки — в координатах окна с началом сверху слева (как `.global` у SwiftUI).
struct PocketMarqueeArea: NSViewRepresentable {
    var onChange: (CGPoint, CGPoint) -> Void
    var onEnd: () -> Void
    var onClick: () -> Void
    var menu: () -> NSMenu?

    func makeNSView(context: Context) -> PocketMarqueeView { PocketMarqueeView() }

    func updateNSView(_ view: PocketMarqueeView, context: Context) {
        view.onChange = onChange
        view.onEnd = onEnd
        view.onClick = onClick
        view.menuBuilder = menu
    }
}

final class PocketMarqueeView: NSView {
    var onChange: (CGPoint, CGPoint) -> Void = { _, _ in }
    var onEnd: () -> Void = {}
    var onClick: () -> Void = {}
    var menuBuilder: () -> NSMenu? = { nil }

    private var start: CGPoint?
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func point(_ event: NSEvent) -> CGPoint {
        let p = event.locationInWindow
        let height = window?.contentView?.bounds.height ?? 0
        return CGPoint(x: p.x, y: height - p.y)
    }

    override func mouseDown(with event: NSEvent) {
        start = point(event)
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let p = point(event)
        if !dragging, hypot(p.x - start.x, p.y - start.y) < 3 { return }
        dragging = true
        onChange(start, p)
    }

    override func mouseUp(with event: NSEvent) {
        if dragging { onEnd() } else if start != nil { onClick() }
        start = nil
        dragging = false
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuBuilder() }
}

/// Источник перетаскивания живёт отдельно от значка: значок исчезает, когда чёлка сворачивается.
@MainActor
final class PocketDragSource: NSObject, NSDraggingSource {
    static let shared = PocketDragSource()
    var onEnd: ((NSDragOperation) -> Void)?

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Наружу — только копия: оригинал остаётся на месте.
        context == .outsideApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onEnd?(operation)
        onEnd = nil
    }
}

/// Пункт меню с действием-замыканием.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
