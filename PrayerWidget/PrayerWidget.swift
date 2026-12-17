import WidgetKit
import SwiftUI

struct PrayerEntry: TimelineEntry {
    let date: Date
    let nextName: String
    let nextTime: Date
    let today: [PrayerTime]
}

struct Provider: TimelineProvider {
    // الويدجت يحسب للرياض افتراضياً، لأن مشاركة الإعدادات مع التطبيق
    // تحتاج مجموعة تطبيقات قد يتعثر توقيعها خارج المتجر.
    let lat = 24.7136
    let lon = 46.6753

    func placeholder(in context: Context) -> PrayerEntry {
        entry(for: Date())
    }
    func getSnapshot(in context: Context, completion: @escaping (PrayerEntry) -> Void) {
        completion(entry(for: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PrayerEntry>) -> Void) {
        let now = Date()
        var entries: [PrayerEntry] = [entry(for: now)]
        // تحديث عند كل صلاة قادمة خلال اليومين التاليين
        for dayOffset in 0...1 {
            let day = Calendar.current.date(byAdding: .day, value: dayOffset, to: now)!
            for p in PrayerCalculator.times(on: day, latitude: lat, longitude: lon)
            where p.id != "sunrise" && p.date > now {
                entries.append(entry(for: p.date.addingTimeInterval(60)))
            }
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
    func entry(for date: Date) -> PrayerEntry {
        let next = PrayerCalculator.nextPrayer(from: date, latitude: lat, longitude: lon)
        return PrayerEntry(date: date,
                           nextName: next?.name ?? "",
                           nextTime: next?.date ?? date,
                           today: PrayerCalculator.times(on: date, latitude: lat, longitude: lon))
    }
}

struct PrayerWidgetView: View {
    var entry: PrayerEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("الصلاة القادمة")
                .font(.caption).foregroundStyle(.secondary)
            Text("\(entry.nextName)\(Calendar.current.isDateInTomorrow(entry.nextTime) ? " غداً" : "") \(timeText(entry.nextTime))")
                .font(.title3).bold()
            Text(entry.nextTime, style: .relative)
                .font(.subheadline)
            if family == .systemMedium {
                Divider()
                ForEach(entry.today.filter { $0.id != "sunrise" }) { p in
                    HStack {
                        Text(p.name).font(.caption)
                        Spacer()
                        Text(timeText(p.date)).font(.caption)
                    }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("الصلاة القادمة \(entry.nextName)\(Calendar.current.isDateInTomorrow(entry.nextTime) ? " غداً" : "") الساعة \(timeText(entry.nextTime))")
    }

    func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_SA")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
}

@main
struct PrayerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PrayerWidget", provider: Provider()) { entry in
            PrayerWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("مواقيت الصلاة")
        .description("الصلاة القادمة ووقتها والعد التنازلي لها")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
