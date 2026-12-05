import Darwin
import Foundation
import IOKit
import Observation

/// Мониторинг для разработчика: процессор и кто его ест, давление памяти, сеть, диск.
///
/// Считает **только пока открыт экран мониторинга**, в остальное время полностью спит.
/// Один общий такт раз в секунду: процессор/память/сеть — каждый такт (готовые системные счётчики,
/// почти бесплатно), «кто ест процессор» — каждый 3-й (обход процессов, ~1–2 мс), пинг роутера —
/// каждый 3-й, диск — каждый 10-й. Процессор и сеть сглажены, чтобы цифры не прыгали.
@MainActor
@Observable
final class SystemMonitor {
    enum Pressure { case normal, warning, critical }

    // То, что видно на экране. Меняется, только когда меняется видимое значение, —
    // иначе SwiftUI перерисовывал бы плитки каждую секунду впустую (это и была основная нагрузка).

    /// Загрузка процессора, % (nil — ещё считаем).
    private(set) var cpuPercent: Int?
    /// Кто больше всех ест процессор: «Visual Studio Code 19%».
    private(set) var topProcessText: String?
    /// Давление памяти.
    private(set) var pressure: Pressure = .normal
    /// «12 из 16 ГБ».
    private(set) var memoryText = "—"
    /// Скорость сети: «226 Б/с».
    private(set) var downloadText = "—"
    private(set) var uploadText = "—"
    /// Диск: «371 ГБ» и «494 ГБ».
    private(set) var diskFreeText = "—"
    private(set) var diskTotalText = "—"

    // Сырые значения — без слежения SwiftUI.
    @ObservationIgnored private var cpu: Double?
    @ObservationIgnored private var download: Double?
    @ObservationIgnored private var upload: Double?

    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    /// Качество подключения (сигнал, роутер).
    let network = NetworkQuality()
    /// «MacBook Air (15-inch, M5) · 16 ГБ · macOS 27.2.1» — читается один раз.
    @ObservationIgnored lazy var macInfo: String = Self.readMacInfo()

    private var timer: Timer?
    private var tick = 0
    private var previousTicks: [UInt32] = []
    private var previousNet: (down: UInt64, up: UInt64, time: Double)?
    private var previousProcessTimes: [pid_t: UInt64] = [:]
    private var previousProcessTime: Double = 0
    /// Последние 3 секунды: показываем честное среднее за окно, как Мониторинг системы
    /// (там окно 5 с). Короткие рывки программ не дёргают цифру, настоящая нагрузка видна за 1–3 с.
    private var cpuWindow = SlidingWindow(size: 3)
    private var downWindow = SlidingWindow(size: 3)
    private var upWindow = SlidingWindow(size: 3)

    func start() {
        guard timer == nil else { return }
        tick = 0
        cpuWindow.reset()
        downWindow.reset()
        upWindow.reset()
        cpu = nil
        download = nil
        upload = nil
        set(\.cpuPercent, nil)
        set(\.topProcessText, nil)
        set(\.downloadText, "—")
        set(\.uploadText, "—")
        previousTicks = cpuTicks()
        previousNet = nil
        previousProcessTimes = [:]
        sampleNetwork()
        sampleProcesses()
        sampleMemory()
        sampleDisk()
        network.start()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Первые значения — через полсекунды, чтобы не ждать.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, self.timer != nil else { return }
            self.sampleCPU()
            self.sampleNetwork()
            self.sampleProcesses()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        previousProcessTimes = [:]
        network.stop()
    }

    private func sample() {
        tick += 1
        sampleCPU()
        sampleMemory()
        sampleNetwork()
        network.tick(tick)
        if tick % 3 == 0 { sampleProcesses() }
        if tick % 10 == 0 { sampleDisk() }
    }


    // MARK: Процессор

    private func sampleCPU() {
        let ticks = cpuTicks()
        guard ticks.count == previousTicks.count, !ticks.isEmpty else {
            previousTicks = ticks
            return
        }
        var busy: UInt64 = 0, total: UInt64 = 0
        // На каждое ядро 4 счётчика: user, system, idle, nice.
        for i in stride(from: 0, to: ticks.count, by: 4) {
            let user = UInt64(ticks[i] &- previousTicks[i])
            let system = UInt64(ticks[i + 1] &- previousTicks[i + 1])
            let idle = UInt64(ticks[i + 2] &- previousTicks[i + 2])
            let nice = UInt64(ticks[i + 3] &- previousTicks[i + 3])
            busy += user + system + nice
            total += user + system + idle + nice
        }
        previousTicks = ticks
        if total > 0 {
            cpuWindow.add(Double(busy), over: Double(total))
            let value = cpuWindow.rate * 100
            cpu = value
            set(\.cpuPercent, Int(value.rounded()))
        }
    }

    private func cpuTicks() -> [UInt32] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        var result: [UInt32] = []
        result.reserveCapacity(Int(count) * 4)
        for core in 0..<Int(count) {
            let base = core * Int(CPU_STATE_MAX)
            result.append(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            result.append(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            result.append(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            result.append(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
        }
        return result
    }

    // MARK: Кто ест процессор

    private static let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()

    /// Обходит процессы пользователя и находит самый прожорливый за последний интервал.
    private func sampleProcesses() {
        let now = ProcessInfo.processInfo.systemUptime
        let capacity = proc_listallpids(nil, 0)
        guard capacity > 0 else { return }
        var pids = [pid_t](repeating: 0, count: Int(capacity) + 32)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        guard count > 0 else { return }

        var times: [pid_t: UInt64] = [:]
        times.reserveCapacity(count)
        var bestPid: pid_t = 0
        var bestDelta: UInt64 = 0
        let me = getpid()
        for pid in pids.prefix(count) where pid > 0 && pid != me {
            var usage = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard ok == 0 else { continue }
            let time = usage.ri_user_time + usage.ri_system_time
            times[pid] = time
            if let before = previousProcessTimes[pid], time > before, time - before > bestDelta {
                bestDelta = time - before
                bestPid = pid
            }
        }

        let elapsed = now - previousProcessTime
        let hadPrevious = !previousProcessTimes.isEmpty
        previousProcessTimes = times
        previousProcessTime = now
        guard hadPrevious, elapsed > 0 else { return }

        if bestPid > 0 {
            let seconds = Double(bestDelta) * Self.timebase / 1_000_000_000
            set(\.topProcessText, "\(Self.processName(bestPid)) \(Int((seconds / elapsed * 100).rounded()))%")
        } else {
            set(\.topProcessText, nil)
        }
    }

    /// Понятное имя: для частей приложения (помощники, рендереры) — название самого приложения,
    /// например «Яндекс Музыка» вместо «Яндекс Музыка Helper (Renderer)». Иначе — имя программы.
    private static func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)  // PROC_PIDPATHINFO_MAXSIZE
        if proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 {
            let path = text(buffer)
            if let app = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) {
                return String(app.dropLast(4))
            }
            // Имя файла, если это слово, а не номер версии (Claude Code лежит в …/versions/2.1.337).
            if let last = path.split(separator: "/").last, last.contains(where: \.isLetter) { return String(last) }
        }
        var short = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &short, UInt32(short.count)) > 0 else { return "pid \(pid)" }
        return text(short)
    }

    // MARK: Память

    private func sampleMemory() {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            set(\.pressure, level >= 4 ? .critical : (level >= 2 ? .warning : .normal))
        }

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        // Как «Использовано памяти» в Мониторинге системы: приложения + системная + сжатая.
        let page = UInt64(getpagesize())
        let app = UInt64(stats.internal_page_count) - min(UInt64(stats.internal_page_count), UInt64(stats.purgeable_count))
        let used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        set(\.memoryText, "\(Self.gb(used)) из \(Self.gb(memoryTotal)) ГБ")
    }

    // MARK: Сеть

    private func sampleNetwork() {
        guard let (down, up) = Self.networkBytes() else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let previous = previousNet, now > previous.time, down >= previous.down, up >= previous.up {
            let elapsed = now - previous.time
            downWindow.add(Double(down - previous.down), over: elapsed)
            upWindow.add(Double(up - previous.up), over: elapsed)
            let d = downWindow.rate
            let u = upWindow.rate
            download = d
            upload = u
            set(\.downloadText, Self.speed(d))
            set(\.uploadText, Self.speed(u))
        }
        previousNet = (down, up, now)
    }

    /// Байты через Wi-Fi/Ethernet (интерфейсы en*) с загрузки системы — точные 64-битные счётчики,
    /// тот же источник, что у `netstat` (`net.link.generic.ifdata`). Счётчики из `getifaddrs` и
    /// `NET_RT_IFLIST2` округлены до 1 КБ и переполняются каждые 4 ГБ — проверено 2026-12-06.
    private static func networkBytes() -> (UInt64, UInt64)? {
        var count: UInt32 = 0
        var size = MemoryLayout<UInt32>.size
        var countMib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_SYSTEM, IFMIB_IFCOUNT]
        guard sysctl(&countMib, UInt32(countMib.count), &count, &size, nil, 0) == 0, count > 0 else { return nil }

        var down: UInt64 = 0, up: UInt64 = 0
        for index in 1...Int32(count) {
            var data = ifmibdata()
            var length = MemoryLayout<ifmibdata>.size
            var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, index, IFDATA_GENERAL]
            guard sysctl(&mib, UInt32(mib.count), &data, &length, nil, 0) == 0 else { continue }
            let isEthernetOrWiFi = withUnsafeBytes(of: data.ifmd_name) { $0.count > 1 && $0[0] == 0x65 && $0[1] == 0x6E }  // "en"
            guard isEthernetOrWiFi else { continue }
            down += data.ifmd_data.ifi_ibytes
            up += data.ifmd_data.ifi_obytes
        }
        return (down, up)
    }

    // MARK: Диск

    private func sampleDisk() {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return }
        set(\.diskFreeText, Self.diskSize(values.volumeAvailableCapacityForImportantUsage ?? 0))
        set(\.diskTotalText, Self.diskSize(Int64(values.volumeTotalCapacity ?? 0)))
    }

    /// Записать значение, только если оно изменилось (Observation сообщает SwiftUI о любой записи).
    private func set<T: Equatable>(_ key: ReferenceWritableKeyPath<SystemMonitor, T>, _ value: T) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    // MARK: Форматирование

    static func gb(_ bytes: UInt64) -> String {
        let value = Double(bytes) / 1_073_741_824
        return value >= 10 ? String(format: "%.0f", value) : String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        let b = bytesPerSecond
        if b >= 1_000_000 { return String(format: "%.1f МБ/с", b / 1_000_000).replacingOccurrences(of: ".", with: ",") }
        if b >= 1_000 { return "\(Int(b / 1_000)) КБ/с" }
        return "\(Int(b)) Б/с"
    }

    static func diskSize(_ bytes: Int64) -> String {
        let gb = Double(bytes) / 1_000_000_000  // диски считаются в десятичных ГБ, как в Finder
        if gb >= 1000 { return String(format: "%.1f ТБ", gb / 1000).replacingOccurrences(of: ".", with: ",") }
        return "\(Int(gb.rounded())) ГБ"
    }

    /// C-строка из буфера (до первого нуля).
    private static func text(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    // MARK: О Маке

    private static func readMacInfo() -> String {
        var parts: [String] = []
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        if entry != 0 {
            if let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data,
               let name = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters) {
                parts.append(name)
            }
            IOObjectRelease(entry)
        }
        if parts.isEmpty {
            var size = 0
            sysctlbyname("hw.model", nil, &size, nil, 0)
            var model = [CChar](repeating: 0, count: max(size, 1))
            sysctlbyname("hw.model", &model, &size, nil, 0)
            parts.append(text(model))
        }
        let gb = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())
        parts.append("\(gb) ГБ")
        let v = ProcessInfo.processInfo.operatingSystemVersion
        parts.append("macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : ""))
        return parts.joined(separator: " · ")
    }
}

/// Скользящее окно: сумма значений за последние N замеров, делённая на сумму их длительностей.
/// Это точное среднее за окно (а не «среднее средних»).
struct SlidingWindow {
    let size: Int
    private var amounts: [Double] = []
    private var spans: [Double] = []

    init(size: Int) { self.size = size }

    mutating func add(_ amount: Double, over span: Double) {
        amounts.append(amount)
        spans.append(span)
        if amounts.count > size {
            amounts.removeFirst()
            spans.removeFirst()
        }
    }

    mutating func reset() {
        amounts.removeAll()
        spans.removeAll()
    }

    var rate: Double {
        let span = spans.reduce(0, +)
        return span > 0 ? amounts.reduce(0, +) / span : 0
    }
}
