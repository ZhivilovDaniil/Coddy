import Foundation
import IOKit.ps
import Observation

/// Событие батареи, которое чёлка показывает сама на пару секунд.
enum BatteryEvent: Hashable {
    case pluggedIn
    case unplugged
    case low(Int)   // 20 или 10
    case full
    case lowPower(Bool)  // энергорежим включили / выключили
}

/// Следит за батареей через IOKit. Обновляется по событиям системы, без опроса.
@MainActor
@Observable
final class BatteryMonitor {
    /// Есть ли у Мака батарея.
    private(set) var hasBattery = false
    /// Заряд, 0–100.
    private(set) var percent = 0
    /// Подключён кабель.
    private(set) var isPluggedIn = false
    /// Идёт зарядка.
    private(set) var isCharging = false
    /// Заряжено полностью.
    private(set) var isCharged = false
    /// Минут до полной зарядки (nil — ещё считается).
    private(set) var minutesToFull: Int?
    /// Минут до разрядки (nil — ещё считается).
    private(set) var minutesToEmpty: Int?
    /// Включён режим энергосбережения.
    private(set) var lowPowerMode = false

    /// Вызывается, когда случилось событие для показа в чёлке.
    var onEvent: ((BatteryEvent) -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        refresh(emitEvents: false)

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh(emitEvents: true) }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }

        // Энергорежим включили/выключили (в Пункте управления, Настройках или через Coddy).
        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lowPowerChanged() }
        }
    }

    private func lowPowerChanged() {
        let now = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard now != lowPowerMode else { return }
        lowPowerMode = now
        onEvent?(.lowPower(now))
    }

    /// Перечитывает состояние; при изменениях сообщает о событиях.
    func refresh(emitEvents: Bool) {
        lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let battery = list.lazy.compactMap({ source -> [String: Any]? in
                  IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
              }).first(where: { ($0[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType })
        else {
            hasBattery = false
            isPluggedIn = true
            return
        }

        let current = battery[kIOPSCurrentCapacityKey] as? Int ?? 0
        let max = battery[kIOPSMaxCapacityKey] as? Int ?? 100
        let newPercent = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
        let newPlugged = (battery[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        let newCharging = battery[kIOPSIsChargingKey] as? Bool ?? false
        let newCharged = (battery[kIOPSIsChargedKey] as? Bool ?? false) || (newPlugged && newPercent >= 100)

        let toFull = battery[kIOPSTimeToFullChargeKey] as? Int ?? -1
        let toEmpty = battery[kIOPSTimeToEmptyKey] as? Int ?? -1

        if emitEvents, hasBattery {
            if newPlugged != isPluggedIn {
                onEvent?(newPlugged ? .pluggedIn : .unplugged)
            } else if !newPlugged, newPercent <= 10, percent > 10 {
                onEvent?(.low(10))
            } else if !newPlugged, newPercent <= 20, percent > 20 {
                onEvent?(.low(20))
            } else if newPlugged, newCharged, !isCharged {
                onEvent?(.full)
            }
        }

        hasBattery = true
        percent = newPercent
        isPluggedIn = newPlugged
        isCharging = newCharging
        isCharged = newCharged
        minutesToFull = toFull > 0 ? toFull : nil
        minutesToEmpty = toEmpty > 0 ? toEmpty : nil
    }
}
