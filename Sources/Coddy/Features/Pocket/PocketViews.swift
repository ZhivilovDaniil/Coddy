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
                Text("Карман")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 4)
                if !pocket.items.isEmpty {
                    Text("\(pocket.items.count)")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            Spacer(minLength: 0)
            if pocket.items.isEmpty || dropTarget {
                hint
            } else {
                tiles
            }
            Spacer(minLength: 0)
        }
        .contextMenu {
            if !pocket.items.isEmpty {
                Button("Очистить карман") { pocket.clear() }
            }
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

/// Один файл в кармане: превью и имя. Тащишь наружу — там появляется копия.
/// Наведение — крестик «убрать из кармана». Оригинал удалён — серый, вытащить нельзя.
struct PocketTile: View {
    let pocket: PocketStore
    let item: PocketItem
    var onDragOut: () -> Void = {}
    static let width: CGFloat = 50

    var body: some View {
        let url = pocket.url(for: item)
        let hovered = pocket.hovered == item.id
        VStack(spacing: 4) {
            PocketThumbnail(pocket: pocket, item: item, url: url)
                .frame(width: 38, height: 38)
            Text(url?.lastPathComponent ?? item.name)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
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
                .fill(Color.white.opacity(hovered ? 0.08 : 0))
        )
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
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            pocket.setTileFrame(frame, for: item.id)
        }
        .onDisappear { pocket.setTileFrame(nil, for: item.id) }
        .help(url == nil ? "\(item.name) — файл удалён" : (url?.path ?? item.name))
        .onDrag {
            guard let url else { return NSItemProvider() }
            // Чёлка сворачивается, чтобы файл можно было бросить и в то, что под ней.
            onDragOut()
            return NSItemProvider(object: url as NSURL)
        } preview: {
            PocketThumbnail(pocket: pocket, item: item, url: url)
                .frame(width: 44, height: 44)
        }
        .contextMenu {
            if let url {
                Button("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Button("Убрать из кармана") { pocket.remove(item) }
            Divider()
            Button("Очистить карман") { pocket.clear() }
        }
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
