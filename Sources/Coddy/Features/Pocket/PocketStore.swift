import AppKit
import Observation
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Файл в кармане. Храним не копию, а закладку на оригинал: файл найдётся, даже если его переместили.
struct PocketItem: Identifiable, Codable, Hashable {
    let id: UUID
    let bookmark: Data
    /// Имя на момент добавления — показываем, если оригинал пропал.
    let name: String
}

/// Карман для файлов: список, сохранение между запусками (`UserDefaults`), без опросов.
@MainActor
@Observable
final class PocketStore {
    static let maxItems = 50
    private static let defaultsKey = "pocketItems"

    /// Новые — первыми.
    private(set) var items: [PocketItem] = []
    /// Файл под курсором (показываем крестик). Не сохраняется.
    private(set) var hovered: UUID?
    /// Миниатюры Quick Look, делаются один раз за запуск.
    private(set) var thumbnails: [UUID: NSImage] = [:]
    @ObservationIgnored private var thumbnailsRequested: Set<UUID> = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([PocketItem].self, from: data) {
            items = saved
        }
    }

    /// Где сейчас лежит файл; nil — оригинал удалён.
    func url(for item: PocketItem) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: item.bookmark, options: [.withoutUI],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return url
    }

    /// Есть ли среди файлов такие, которых в кармане ещё нет.
    func hasNew(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        let paths = Set(items.compactMap { url(for: $0)?.standardizedFileURL.path })
        return urls.contains { !paths.contains($0.standardizedFileURL.path) }
    }

    /// Кладёт файлы в карман; уже лежащие не дублируются.
    func add(_ urls: [URL]) {
        var paths = Set(items.compactMap { url(for: $0)?.standardizedFileURL.path })
        var added: [PocketItem] = []
        for url in urls where url.isFileURL {
            let path = url.standardizedFileURL.path
            guard paths.insert(path).inserted,
                  let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            else { continue }
            added.append(PocketItem(id: UUID(), bookmark: bookmark, name: url.lastPathComponent))
        }
        guard !added.isEmpty else { return }
        items = Array((added + items).prefix(Self.maxItems))
        save()
    }

    func remove(_ item: PocketItem) {
        items.removeAll { $0.id == item.id }
        thumbnails[item.id] = nil
        tileFrames[item.id] = nil
        if hovered == item.id { hovered = nil }
        save()
    }

    func clear() {
        guard !items.isEmpty else { return }
        items = []
        thumbnails = [:]
        tileFrames = [:]
        hovered = nil
        save()
    }

    /// Где стоят значки в окне (верхний левый угол — начало). Пишут сами значки, читает слежение за мышью.
    @ObservationIgnored private var tileFrames: [UUID: CGRect] = [:]

    func setTileFrame(_ frame: CGRect?, for id: UUID) {
        tileFrames[id] = frame
    }

    /// Курсор сдвинулся (точка в окне; nil — ушёл из панели). Крестик — на значке под курсором.
    /// Своё слежение, потому что неактивной панели macOS события наведения шлёт ненадёжно.
    func pointerMoved(to point: CGPoint?) {
        let id = point.flatMap { p in tileFrames.first { $0.value.contains(p) }?.key }
        if hovered != id { hovered = id }
    }

    /// Панель закрылась — крестик ни на одном значке не висит.
    func endHover() {
        if hovered != nil { hovered = nil }
    }

    /// Миниатюра Quick Look — только картинкам, PDF и видео (у текста она выходит пустым белым листом).
    func makeThumbnail(for item: PocketItem, url: URL) {
        guard thumbnailsRequested.insert(item.id).inserted,
              let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType,
              [UTType.image, .pdf, .movie].contains(where: { type.conforms(to: $0) })
        else { return }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 88, height: 88),
                                                   scale: 2, representationTypes: .thumbnail)
        let id = item.id
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let image = rep?.nsImage else { return }
            Task { @MainActor in
                guard let self, self.items.contains(where: { $0.id == id }) else { return }
                self.thumbnails[id] = image
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
