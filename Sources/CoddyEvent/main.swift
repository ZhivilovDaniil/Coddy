import AppKit

// coddy-event claude | status
//
// Вызывается хуками Claude Code (см. scripts/install-claude-hooks.sh). Читает из stdin JSON хука,
// берёт из него только тип события, id сессии и папку проекта и отправляет Coddy системное
// уведомление. Ничего не печатает (вывод UserPromptSubmit/SessionStart попал бы Claude в контекст),
// всегда завершается с кодом 0 и не ждёт ответа: Coddy не запущен — уведомление просто никто не получит.

/// Имя уведомления — общее с Coddy (ClaudeMonitor.notificationName).
let notificationName = Notification.Name("com.zhivilovdaniil.coddy.claude")

let mode = CommandLine.arguments.dropFirst().first
guard mode == "claude" || mode == "status" else { exit(0) }
// Запустили руками из терминала — stdin не ждём.
guard isatty(STDIN_FILENO) == 0 else { exit(0) }

// coddy-event status — строка состояния Claude Code (statusLine): передаёт Coddy лимиты подписки
// (5-часовое окно и неделя) и печатает короткую строку для самой строки состояния.
if mode == "status" {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let json = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    let limits = json["rate_limits"] as? [String: Any]
    func window(_ key: String) -> (Double, Double)? {
        guard let w = limits?[key] as? [String: Any],
              let used = (w["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
        return (used, (w["resets_at"] as? NSNumber)?.doubleValue ?? 0)
    }
    var info: [String: Any] = ["time": Date().timeIntervalSince1970]
    var parts: [String] = []
    if let model = (json["model"] as? [String: Any])?["display_name"] as? String { parts.append(model) }
    if let (used, reset) = window("five_hour") {
        info["five"] = used; info["fiveReset"] = reset
        parts.append("5ч \(Int(used.rounded()))%")
    }
    if let (used, reset) = window("seven_day") {
        info["week"] = used; info["weekReset"] = reset
        parts.append("нед \(Int(used.rounded()))%")
    }
    if info["five"] != nil || info["week"] != nil {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.zhivilovdaniil.coddy.limits"), object: nil, userInfo: info, deliverImmediately: true)
    }
    print(parts.joined(separator: " · "))
    exit(0)
}

let input = FileHandle.standardInput.readDataToEndOfFile()
guard let json = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
      let hook = json["hook_event_name"] as? String,
      let session = json["session_id"] as? String
else { exit(0) }

/// Состояние для Coddy по событию хука; nil — событие нам не нужно.
func state() -> String? {
    switch hook {
    case "SessionStart": return "ready"
    case "UserPromptSubmit", "PostToolUse": return "working"
    case "PreToolUse":
        // Claude задаёт вопрос или ждёт одобрения плана.
        let tool = json["tool_name"] as? String
        return tool == "AskUserQuestion" || tool == "ExitPlanMode" ? "asking" : nil
    case "Notification":
        switch json["notification_type"] as? String {
        case "permission_prompt": return "permission"
        case "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input": return "asking"
        case "idle_prompt": return "idle"
        default: return nil
        }
    case "Stop": return "done"
    case "StopFailure": return "failed"
    case "SessionEnd": return "ended"
    default: return nil
    }
}

guard let state = state() else { exit(0) }

func procInfo(_ pid: pid_t) -> kinfo_proc? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
    return info
}

/// Приложение с окнами, в котором идёт сессия (VS Code, Терминал…): первый «обычный» предок по цепочке процессов.
func hostApp() -> NSRunningApplication? {
    var pid = getppid()
    for _ in 0..<32 where pid > 1 {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
            return app
        }
        guard let info = procInfo(pid) else { return nil }
        pid = info.kp_eproc.e_ppid
    }
    return nil
}

/// Терминал (tty) сессии, например /dev/ttys003: по нему Coddy находит нужную вкладку Терминала.
func sessionTTY() -> String? {
    var pid = getppid()
    for _ in 0..<8 where pid > 1 {
        guard let info = procInfo(pid) else { return nil }
        let dev = info.kp_eproc.e_tdev
        if dev != -1, dev != 0, let name = devname(dev, S_IFCHR) {
            return "/dev/" + String(cString: name)
        }
        pid = info.kp_eproc.e_ppid
    }
    return nil
}

var info: [String: Any] = [
    "session": session,
    "state": state,
    "time": Date().timeIntervalSince1970,
]
if let cwd = json["cwd"] as? String { info["cwd"] = cwd }
if let tty = sessionTTY() { info["tty"] = tty }
if let app = hostApp() {
    info["pid"] = Int(app.processIdentifier)
    if let id = app.bundleIdentifier { info["bundle"] = id }
}

DistributedNotificationCenter.default().postNotificationName(
    notificationName, object: nil, userInfo: info, deliverImmediately: true)
exit(0)
