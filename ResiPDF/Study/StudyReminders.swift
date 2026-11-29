import SwiftUI
import UserNotifications

/// Avisos locales (sin internet ni servidor): tarjetas pendientes, racha en riesgo y libros abandonados.
/// Se reprograman cada vez que abres «Cuadernos», con los números del momento.
enum StudyReminders {
    static let enabledKey = "Bisturi.avisos.activos"
    static let hourKey = "Bisturi.avisos.hora"
    static let minuteKey = "Bisturi.avisos.minuto"
    private static let prefix = "bisturi."

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var hour: Int { UserDefaults.standard.object(forKey: hourKey) as? Int ?? 7 }
    static var minute: Int { UserDefaults.standard.object(forKey: minuteKey) as? Int ?? 0 }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    /// Borra los avisos de la app y, si están activos, programa los de los próximos días.
    static func reschedule(_ notebooks: [Notebook], now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let ours = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            guard enabled else { return }
            for request in plan(notebooks, now: now) { center.add(request) }
        }
    }

    static func plan(_ notebooks: [Notebook], now: Date = Date()) -> [UNNotificationRequest] {
        let cal = Calendar.current
        var out: [UNNotificationRequest] = []
        let log = StudyCards.mergedLog(notebooks)
        let studiedToday = (log[StudyCards.dayKey(now)] ?? 0) > 0

        // 1. Repaso de cada uno de los próximos 7 días, con las tarjetas que vencen ese día.
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)),
                  let fire = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  fire > now else { continue }
            if offset == 0 && studiedToday { continue }
            let endOfDay = cal.date(byAdding: .day, value: 1, to: day) ?? day
            let due = notebooks.reduce(0) { $0 + StudyCards.due(in: $1, now: endOfDay).count }
            guard due > 0 else { continue }
            let guardDay = StudyPlan.guardDays.contains(StudyCards.dayKey(day))
            out.append(request("repaso.\(offset)", at: fire,
                               title: guardDay ? "Día de guardia" : "Hoy te tocan \(due) tarjetas",
                               body: guardDay
                                   ? "Si tienes un hueco, 5 tarjetas «entre casos». Tu racha está protegida."
                                   : "Repasar justo antes de olvidar es lo más rápido. 2 minutos entre casos también cuentan."))
        }

        // 2. Racha en riesgo: hoy a las 21:00 si aún no estudiaste.
        let streak = StudyCards.streak(log, now: now)
        if streak >= 2, !studiedToday, !StudyPlan.isGuardToday,
           let fire = cal.date(bySettingHour: 21, minute: 0, second: 0, of: now), fire > now {
            out.append(request("racha", at: fire, title: "🔥 Tu racha de \(streak) días está en riesgo",
                               body: "Con 5 tarjetas la mantienes."))
        }

        // 3. Libros sin tocar 14 días (con tarjetas): un aviso, al día siguiente.
        let cutoff = cal.date(byAdding: .day, value: -14, to: now) ?? now
        let forgotten = notebooks.filter { nb in
            guard !StudyCards.cards(for: nb).isEmpty else { return false }
            let last = nb.studyLog.filter { $0.value > 0 }.keys.max() ?? ""
            return !last.isEmpty && last < StudyCards.dayKey(cutoff)
        }
        if let nb = forgotten.first,
           let tomorrow = cal.date(byAdding: .day, value: 1, to: now),
           let fire = cal.date(bySettingHour: hour, minute: minute + 30 > 59 ? 59 : minute + 30, second: 0, of: tomorrow) {
            out.append(request("olvido", at: fire, title: "14 días sin tocar «\(nb.bookTitle)»",
                               body: "Lo que no repasas se olvida. Hoy unas tarjetas de este libro."))
        }
        return out
    }

    private static func request(_ id: String, at date: Date, title: String, body: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        return UNNotificationRequest(identifier: prefix + id, content: content, trigger: trigger)
    }
}

/// «Avisos» en Preferencias y en el plan de estudio.
struct RemindersSection: View {
    @AppStorage(StudyReminders.enabledKey) private var enabled = false
    @AppStorage(StudyReminders.hourKey) private var hour = 7
    @AppStorage(StudyReminders.minuteKey) private var minute = 0
    @State private var denied = false

    private var time: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            hour = c.hour ?? 7
            minute = c.minute ?? 0
        })
    }

    var body: some View {
        Section {
            Toggle(isOn: $enabled) { Label("Avisos de estudio", systemImage: "bell.badge") }
                .onChange(of: enabled) { _, on in
                    guard on else { return }
                    Task {
                        if !(await StudyReminders.requestPermission()) {
                            enabled = false
                            denied = true
                        }
                    }
                }
            if enabled {
                DatePicker("Hora del repaso", selection: time, displayedComponents: .hourAndMinute)
            }
            if denied {
                Text("iOS no dio permiso. Actívalo en Ajustes › Notificaciones › Bisturí.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Avisos")
        } footer: {
            Text("Tarjetas que te tocan cada día, racha en riesgo (21:00) y libros que llevas 14 días sin repasar. Sin internet: todo se calcula en el iPad.")
        }
    }
}
