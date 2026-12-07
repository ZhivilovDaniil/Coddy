import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Карточка «Карман» в раскрытой панели.
struct PocketCard: View {
    let pocket: PocketStore
    /// Над чёлкой держат файлы.
    var dropTarget = false
    /// Файл потащили из кармана наружу.
    var onDragOut: () -> Void = {}
    /// Сколько значков помещается без прокрутки.
    static let visibleTiles = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.coddyOrange)
                if pocket.selected.isEmpty {
                    Text("Карман")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                } else {
                    // Как в «Фото»: пока что-то выбрано, заголовок — сколько выбрано.
                    Text("Выбрано \(pocket.selected.count)")
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.selectionBlue)
                        .fixedSize()
                }
                Spacer(minLength: 4)
                if !pocket.selected.isEmpty {
                    selectionBar
                } else if !pocket.items.isEmpty {
                    Text("\(pocket.items.count)")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .frame(height: 18)
            Spacer(minLength: 0)
            if pocket.items.isEmpty || dropTarget {
                hint
            } else {
                tiles
            }
            Spacer(minLength: 0)
        }
        // Рамка выделения: зажал мышь на пустом месте карточки и потянул; клик по пустому — снять выбор.
        // Жесты SwiftUI в неактивной панели не срабатывают — мышь ловит подложка AppKit
        // (значки ловят мышь сами, поэтому рамка начинается только с пустого места).
        .background {
            PocketMarqueeArea(
                onChange: { pocket.marqueeChanged(from: $0, to: $1) },
                onEnd: { pocket.marqueeEnded() },
                onClick: { pocket.clearSelection() },
                menu: {
                    guard !pocket.items.isEmpty else { return nil }
                    let menu = NSMenu()
                    menu.addItem(ClosureMenuItem("Выбрать все") { pocket.selectAll() })
                    menu.addItem(ClosureMenuItem("Очистить карман") { pocket.clear() })
                    return menu
                }
            )
            .padding(-14)
        }
        .overlay { MarqueeView(rect: pocket.marquee) }
    }

    /// «Все · ✕» вместо счётчика, пока что-то выбрано.
    private var selectionBar: some View {
        HStack(spacing: 8) {
            Button("Все") { pocket.selectAll() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
            Button { pocket.clearSelection() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.white.opacity(0.1)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Снять выбор")
        }
    }

    /// Пустой карман или над ним держат файлы.
    private var hint: some View {
        VStack(spacing: 6) {
            Image(systemName: dropTarget ? "arrow.down.circle.fill" : "arrow.down.doc")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(dropTarget ? Color.coddyOrange : .white.opacity(0.35))
            Text(dropTarget ? "Брось сюда" : "Перетащи файл сюда")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(dropTarget ? .white : .white.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
    }

    private var tiles: some View {
        let overflow = pocket.items.count > Self.visibleTiles
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(pocket.items) { item in
                    PocketTile(pocket: pocket, item: item, onDragOut: onDragOut)
                }
            }
        }
        // Не всё влезло — правый край затухает: «там есть ещё, листай».
        .mask(
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: overflow ? 0.82 : 1),
                                   .init(color: .black.opacity(overflow ? 0.15 : 1), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        )
    }
}

/// Один файл в кармане: превью и имя.
/// Клик — выбрать (синяя галочка внизу, как в «Фото»); тащишь — наружу копия (выбранный — вместе со всеми выбранными).
/// Наведение — крестик «убрать из кармана». Оригинал удалён — серый, не выбирается и не тащится.
struct PocketTile: View {
    let pocket: PocketStore
    let item: PocketItem
    var onDragOut: () -> Void = {}
    static let width: CGFloat = 50

    var body: some View {
        let url = pocket.url(for: item)
        let hovered = pocket.hovered == item.id
        let selected = pocket.selected.contains(item.id)
        VStack(spacing: 4) {
            PocketThumbnail(pocket: pocket, item: item, url: url)
                .frame(width: 38, height: 38)
                .overlay(alignment: .bottomTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.selectionBlue)
                            .background(Circle().fill(Color.black).padding(1))
                            .offset(x: 5, y: 4)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            Text(url?.lastPathComponent ?? item.name)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(selected ? .white : .white.opacity(0.75))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(width: PocketTile.width - 4, height: 24, alignment: .top)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 2)
        .opacity(url == nil ? 0.35 : 1)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Color.selectionBlue.opacity(0.22) : Color.white.opacity(hovered ? 0.08 : 0))
        )
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: selected)
        // Мышь на значке — своё перетаскивание (AppKit): SwiftUI умеет тащить только один файл.
        .overlay {
            PocketTileMouse(
                onClick: { pocket.toggleSelection(item) },
                dragItems: { pocket.dragURLs(from: item).map { ($0, pocket.dragImage(for: $0)) } },
                onDragStart: onDragOut,
                // Унесли выбранные — выбор снимается; унесли один невыбранный — выбор остаётся.
                onDragEnd: { copied in if copied, selected { pocket.clearSelection() } },
                menu: { tileMenu(url: url) }
            )
        }
        .overlay(alignment: .topTrailing) {
            if hovered {
                Button { pocket.remove(item) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.3))
                }
                .buttonStyle(.plain)
                .help("Убрать из кармана")
                .offset(x: 2, y: -2)
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            pocket.setTileFrame(frame, for: item.id)
        }
        .onDisappear { pocket.setTileFrame(nil, for: item.id) }
    }

    private func tileMenu(url: URL?) -> NSMenu {
        let menu = NSMenu()
        if let url {
            menu.addItem(ClosureMenuItem("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) })
        }
        menu.addItem(ClosureMenuItem("Убрать из кармана") { pocket.remove(item) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Выбрать все") { pocket.selectAll() })
        menu.addItem(ClosureMenuItem("Очистить карман") { pocket.clear() })
        return menu
    }
}

extension Color {
    /// Синий выбора, как в «Фото».
    static let selectionBlue = Color(red: 0.04, green: 0.52, blue: 1.0)
}

/// Рамка выделения поверх карточки (рамка приходит в координатах окна).
struct MarqueeView: View {
    let rect: CGRect?

    var body: some View {
        GeometryReader { geo in
            if let rect {
                let origin = geo.frame(in: .global).origin
                let local = rect.offsetBy(dx: -origin.x, dy: -origin.y)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.selectionBlue.opacity(0.15))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.selectionBlue.opacity(0.8), lineWidth: 1))
                    .frame(width: local.width, height: local.height)
                    .position(x: local.midX, y: local.midY)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Превью: значок файла из Finder; у картинок, PDF и видео — миниатюра Quick Look (один раз).
struct PocketThumbnail: View {
    let pocket: PocketStore
    let item: PocketItem
    let url: URL?

    var body: some View {
        Group {
            if let image = pocket.thumbnails[item.id] {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "doc.questionmark")
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .onAppear { if let url { pocket.makeThumbnail(for: item, url: url) } }
    }
}

/// Приём файлов на чёлку (любое место чёлки). Файлы читаем прямо из системного буфера перетаскивания:
/// так видно, что тащат, ещё до броска, и свои же файлы из кармана не подсвечивают его.
struct PocketDropDelegate: DropDelegate {
    let model: NotchViewModel

    static func draggedURLs() -> [URL] {
        NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self],
                                              options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    func validateDrop(info: DropInfo) -> Bool {
        model.pocket.hasNew(Self.draggedURLs())
    }

    func dropEntered(info: DropInfo) {
        model.fileDragEntered()
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) {
        model.fileDragExited()
    }

    func performDrop(info: DropInfo) -> Bool {
        let urls = Self.draggedURLs()
        model.dropFiles(urls)
        return !urls.isEmpty
    }
}
