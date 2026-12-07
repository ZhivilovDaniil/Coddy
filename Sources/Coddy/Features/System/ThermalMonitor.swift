import Foundation
import Observation
import SwiftUI

/// Нагрев Мака — системное состояние, по которому macOS решает, замедлять ли процессор.
/// Приходит событием (`thermalStateDidChangeNotification`), опроса нет.
@MainActor
@Observable
final class ThermalMonitor {
    private(set) var state: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState

    init() {
        NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.state = ProcessInfo.processInfo.thermalState }
        }
    }

    var title: String {
        switch state {
        case .nominal: "Норма"
        case .fair: "Тепло"
        case .serious: "Горячо"
        case .critical: "Перегрев"
        @unknown default: "Норма"
        }
    }

    var symbol: String {
        switch state {
        case .nominal: "thermometer.low"
        case .fair: "thermometer.medium"
        case .serious, .critical: "thermometer.high"
        @unknown default: "thermometer.low"
        }
    }

    var tint: Color {
        switch state {
        case .nominal: .white.opacity(0.75)
        case .fair: .batteryYellow
        case .serious: .coddyOrange
        case .critical: .batteryRed
        @unknown default: .white.opacity(0.75)
        }
    }
}

/// Градусник в шапке панели: иконка и состояние нагрева.
struct ThermalBadge: View {
    let thermal: ThermalMonitor
    var showTitle = true

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: thermal.symbol)
                .font(.system(size: 12, weight: .semibold))
            if showTitle {
                Text(thermal.title)
                    .font(.system(size: 12, weight: .medium))
            }
        }
        .foregroundStyle(thermal.tint)
        .help("Нагрев Мака")
        .animation(.easeInOut(duration: 0.3), value: thermal.state)
    }
}
