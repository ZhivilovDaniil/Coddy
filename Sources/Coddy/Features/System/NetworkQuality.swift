import CoreWLAN
import Darwin
import Foundation
import Observation
import SwiftUI

/// Качество подключения: сигнал Wi-Fi, скорость связи с роутером и отклик роутера.
///
/// Работает только пока открыт мониторинг, своего таймера нет — такт задаёт `SystemMonitor`.
/// - Сигнал Wi-Fi приходит **событием** от macOS (`linkQualityDidChange`) — опроса нет.
///   Полный снимок (шум, диапазон, канал) — только при открытии и при смене сети/роутера.
/// - Отклик роутера — маленький пинг внутри домашней сети раз в 3 секунды (наружу ничего не уходит).
@MainActor
@Observable
final class NetworkQuality {
    enum Kind { case wifi, ethernet, offline }
    enum Grade: Int, Comparable {
        case poor, fair, good, excellent
        static func < (a: Grade, b: Grade) -> Bool { a.rawValue < b.rawValue }
    }

    private(set) var kind: Kind = .offline
    private(set) var wifi: NetProbe.WiFi?
    /// Отклик роутера, мс (nil — ещё не мерили или нет ответа).
    private(set) var routerPing: Double?
    /// Подряд потерянных пингов.
    private(set) var lost = 0
    /// Первые данные ещё не пришли.
    private(set) var measuring = true

    private var running = false
    private var pingSeq: UInt16 = 0
    private var gateway: UInt32?
    private let queue = DispatchQueue(label: "coddy.network-quality", qos: .utility)
    private let events = WiFiEvents()

    func start() {
        guard !running else { return }
        running = true
        measuring = true
        events.onLinkQuality = { [weak self] rssi, txRate in self?.linkQualityChanged(rssi: rssi, txRate: txRate) }
        events.onLinkChanged = { [weak self] in self?.probe(withWiFiSnapshot: true) }
        events.start()
        probe(withWiFiSnapshot: true)
    }

    func stop() {
        guard running else { return }
        running = false
        events.stop()
    }

    /// Такт от `SystemMonitor` (раз в секунду): пинг роутера — каждый третий.
    func tick(_ n: Int) {
        guard running, n % 3 == 0 else { return }
        probe(withWiFiSnapshot: false)
    }

    /// Сигнал изменился — macOS сама прислала новые значения.
    private func linkQualityChanged(rssi: Int, txRate: Double) {
        guard running else { return }
        if rssi == 0 {
            probe(withWiFiSnapshot: true)  // отключились от Wi-Fi — перепроверить всё
            return
        }
        if let old = wifi {
            let new = NetProbe.WiFi(rssi: rssi, noise: old.noise, txRate: txRate, band: old.band, channel: old.channel)
            if new != old { wifi = new }
        } else {
            probe(withWiFiSnapshot: true)
        }
    }

    /// Шлюз и пинг роутера (+ при необходимости полный снимок Wi-Fi) — в фоне.
    private func probe(withWiFiSnapshot: Bool) {
        pingSeq &+= 1
        let seq = pingSeq
        queue.async { [weak self] in
            // Шлюз ищем каждый раз заново: сеть могла смениться. Это дешёвый системный вызов.
            let gateway = NetProbe.defaultGateway()
            let ping = gateway.flatMap { NetProbe.ping($0, seq: seq) }
            let wifi = withWiFiSnapshot ? NetProbe.wifi() : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.apply(gateway: gateway, ping: ping, wifi: wifi, wifiChecked: withWiFiSnapshot)
                }
            }
        }
    }

    private func apply(gateway: UInt32?, ping: Double?, wifi: NetProbe.WiFi?, wifiChecked: Bool) {
        guard running else { return }
        if wifiChecked, self.wifi != wifi { self.wifi = wifi }
        if gateway != self.gateway { lost = 0 }
        self.gateway = gateway
        let newKind: Kind = gateway == nil ? .offline : (self.wifi != nil ? .wifi : .ethernet)
        if kind != newKind { kind = newKind }
        if gateway == nil {
            if routerPing != nil { routerPing = nil }
        } else if let ping {
            // Храним с точностью до 1 мс — как показываем; иначе лишние перерисовки.
            let rounded = max(1, ping.rounded())
            if routerPing != rounded { routerPing = rounded }
            if lost != 0 { lost = 0 }
        } else {
            lost += 1
            if lost >= 2, routerPing != nil { routerPing = nil }
        }
        if measuring { measuring = false }
    }

    // MARK: Оценка

    /// Итоговая оценка: по сигналу Wi-Fi, затем отклик роутера может её понизить.
    var grade: Grade {
        guard kind != .offline else { return .poor }
        var grade: Grade = .excellent
        if kind == .wifi, let rssi = wifi?.rssi {
            grade = rssi >= -55 ? .excellent : rssi >= -67 ? .good : rssi >= -75 ? .fair : .poor
        }
        if lost >= 2 { return .poor }
        if let ping = routerPing {
            if ping > 100 { grade = min(grade, .poor) } else if ping > 30 { grade = min(grade, .fair) }
        }
        return grade
    }

    var title: String {
        if measuring { return "Проверяем" }
        switch kind {
        case .offline: return "Нет сети"
        case .wifi, .ethernet:
            if lost >= 2 { return "Нет ответа" }
            if let ping = routerPing, ping > 30, grade < .good { return "Медленно" }
            switch grade {
            case .excellent: return kind == .ethernet ? "Кабель" : "Отлично"
            case .good: return "Хорошо"
            case .fair: return "Слабый"
            case .poor: return "Плохой"
            }
        }
    }

    var tint: Color {
        if measuring { return .white.opacity(0.6) }
        switch grade {
        case .excellent, .good: return .batteryGreen
        case .fair: return .batteryYellow
        case .poor: return .batteryRed
        }
    }

    var tileTitle: String {
        switch kind {
        case .wifi: "Wi-Fi"
        case .ethernet: "Ethernet"
        case .offline: "Сеть"
        }
    }

    /// Иконка: Wi-Fi с делениями по силе сигнала, кабель или перечёркнутый Wi-Fi.
    var symbol: String {
        switch kind {
        case .wifi: "wifi"
        case .ethernet: "cable.connector"
        case .offline: "wifi.slash"
        }
    }

    /// Сила сигнала 0…1 для делений иконки Wi-Fi.
    var signalLevel: Double {
        guard let rssi = wifi?.rssi else { return 1 }
        return max(0.05, min(1, Double(rssi + 90) / 40))  // −90 дБм → 0, −50 дБм → 1
    }

    /// Мелкая строка в плитке.
    var detail: String {
        if measuring { return "…" }
        let ping = routerPing.map { "\(max(1, Int($0.rounded()))) мс" } ?? "—"
        switch kind {
        case .offline: return "нет подключения"
        case .ethernet: return "роутер \(ping)"
        case .wifi:
            guard let rssi = wifi?.rssi else { return "роутер \(ping)" }
            return "\(rssi) дБм · \(ping)"
        }
    }

    /// Подсказка при наведении — все подробности.
    var help: String {
        var lines: [String] = []
        if let w = wifi {
            lines.append("Сигнал: \(w.rssi) дБм, шум: \(w.noise) дБм (запас \(w.rssi - w.noise) дБ)")
            lines.append("Скорость связи с роутером: \(Int(w.txRate)) Мбит/с")
            lines.append("Диапазон: \(w.band), канал \(w.channel)")
        }
        lines.append("Отклик роутера: " + (routerPing.map { String(format: "%.0f мс", $0) } ?? "нет ответа"))
        lines.append("Сигнал: от −55 отлично, до −67 хорошо, до −75 слабо, ниже — плохо")
        return lines.joined(separator: "\n")
    }
}

/// Подписка на события Wi-Fi от macOS. Колбэки приходят в фоновом потоке — переносим в главный.
final class WiFiEvents: NSObject, CWEventDelegate, @unchecked Sendable {
    @MainActor var onLinkQuality: ((Int, Double) -> Void)?
    @MainActor var onLinkChanged: (() -> Void)?
    private let client = CWWiFiClient.shared()

    @MainActor func start() {
        client.delegate = self
        try? client.startMonitoringEvent(with: .linkQualityDidChange)
        try? client.startMonitoringEvent(with: .linkDidChange)
        try? client.startMonitoringEvent(with: .bssidDidChange)
    }

    @MainActor func stop() {
        try? client.stopMonitoringAllEvents()
        client.delegate = nil
    }

    func linkQualityDidChangeForWiFiInterface(withName interfaceName: String, rssi: Int, transmitRate: Double) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onLinkQuality?(rssi, transmitRate) }
        }
    }

    func linkDidChangeForWiFiInterface(withName interfaceName: String) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onLinkChanged?() }
        }
    }

    func bssidDidChangeForWiFiInterface(withName interfaceName: String) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onLinkChanged?() }
        }
    }
}

/// Низкоуровневые замеры. Выполняются в фоновом потоке.
enum NetProbe {
    struct WiFi: Sendable, Equatable {
        let rssi: Int
        let noise: Int
        let txRate: Double
        let band: String
        let channel: Int
    }

    /// Данные Wi-Fi; nil — Wi-Fi выключен или не подключён.
    static func wifi() -> WiFi? {
        guard let i = CWWiFiClient.shared().interface(), i.powerOn() else { return nil }
        let rssi = i.rssiValue()
        guard rssi != 0 else { return nil }  // 0 — не подключён к сети
        let channel = i.wlanChannel()
        let band: String = switch channel?.channelBand {
        case .band2GHz: "2,4 ГГц"
        case .band5GHz: "5 ГГц"
        case .band6GHz: "6 ГГц"
        default: "—"
        }
        return WiFi(rssi: rssi, noise: i.noiseMeasurement(), txRate: i.transmitRate(),
                    band: band, channel: channel?.channelNumber ?? 0)
    }

    /// IPv4-адрес роутера (шлюза по умолчанию) из таблицы маршрутов.
    static func defaultGateway() -> UInt32? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_GATEWAY]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }
        return buffer.withUnsafeBytes { raw -> UInt32? in
            var offset = 0
            while offset + MemoryLayout<rt_msghdr>.size <= length {
                let route = raw.loadUnaligned(fromByteOffset: offset, as: rt_msghdr.self)
                guard route.rtm_msglen > 0 else { break }
                let end = offset + Int(route.rtm_msglen)
                var p = offset + MemoryLayout<rt_msghdr>.size
                var destination: UInt32?
                var gateway: UInt32?
                for index in 0..<Int(RTAX_MAX) where route.rtm_addrs & (1 << index) != 0 {
                    guard p + 2 <= end else { break }
                    let saLength = Int(raw[p])
                    if raw[p + 1] == UInt8(AF_INET), saLength >= MemoryLayout<sockaddr_in>.size, p + saLength <= end {
                        let address = raw.loadUnaligned(fromByteOffset: p, as: sockaddr_in.self).sin_addr.s_addr
                        if index == Int(RTAX_DST) { destination = address }
                        if index == Int(RTAX_GATEWAY) { gateway = address }
                    } else if index == Int(RTAX_DST), saLength == 0 {
                        destination = 0
                    }
                    p += saLength > 0 ? (saLength + 3) & ~3 : 4
                }
                // Маршрут по умолчанию: назначение 0.0.0.0, шлюз — роутер.
                if destination == nil || destination == 0, let gateway, gateway != 0 { return gateway }
                offset = end
            }
            return nil
        }
    }

    /// Один ICMP-пинг без прав администратора. Время ответа в мс или nil (нет ответа за 1 с).
    static func ping(_ address: UInt32, seq: UInt16) -> Double? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        let ident = UInt16(truncatingIfNeeded: getpid())
        var packet: [UInt8] = [8, 0, 0, 0, UInt8(ident >> 8), UInt8(ident & 0xff), UInt8(seq >> 8), UInt8(seq & 0xff)]
        packet += [UInt8](repeating: 0x43, count: 24)
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8)
        packet[3] = UInt8(sum & 0xff)

        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_addr = in_addr(s_addr: address)

        let start = DispatchTime.now().uptimeNanoseconds
        let sent = withUnsafePointer(to: &target) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard sent == packet.count else { return nil }

        var reply = [UInt8](repeating: 0, count: 256)
        // Ждём именно наш ответ (тип 0 — echo reply, наш номер); чужие пакеты пропускаем.
        for _ in 0..<8 {
            let n = recv(fd, &reply, reply.count, 0)
            guard n > 0 else { return nil }
            let header = reply[0] >> 4 == 4 ? Int(reply[0] & 0x0f) * 4 : 0
            guard n >= header + 8 else { continue }
            let replySeq = UInt16(reply[header + 6]) << 8 | UInt16(reply[header + 7])
            if reply[header] == 0, replySeq == seq {
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            }
        }
        return nil
    }

    private static func checksum(_ data: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i + 1 < data.count {
            sum += UInt32(data[i]) << 8 | UInt32(data[i + 1])
            i += 2
        }
        if i < data.count { sum += UInt32(data[i]) << 8 }
        while sum >> 16 != 0 { sum = (sum & 0xffff) + (sum >> 16) }
        return ~UInt16(truncatingIfNeeded: sum)
    }
}
