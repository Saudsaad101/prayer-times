import SwiftUI
import CoreLocation
import UserNotifications
import UIKit

struct City: Identifiable, Hashable {
    let name: String
    let lat: Double
    let lon: Double
    var id: String { name }
}

let cities: [City] = [
    City(name: "الرياض", lat: 24.7136, lon: 46.6753),
    City(name: "مكة المكرمة", lat: 21.4225, lon: 39.8262),
    City(name: "المدينة المنورة", lat: 24.5247, lon: 39.5692),
    City(name: "جدة", lat: 21.4858, lon: 39.1925),
    City(name: "الدمام", lat: 26.4207, lon: 50.0888),
    City(name: "الخبر", lat: 26.2172, lon: 50.1971),
    City(name: "الطائف", lat: 21.2703, lon: 40.4158),
    City(name: "تبوك", lat: 28.3998, lon: 36.5715),
    City(name: "أبها", lat: 18.2164, lon: 42.5053),
    City(name: "حائل", lat: 27.5114, lon: 41.7208),
    City(name: "بريدة", lat: 26.3260, lon: 43.9750),
    City(name: "جازان", lat: 16.8892, lon: 42.5511)
]

final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var coordinate: CLLocationCoordinate2D?
    @Published var denied = false
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }
    func request() {
        denied = false
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            denied = true
        default:
            // نطلب الإذن أولاً، ونطلب الموقع بعد منحه في locationManagerDidChangeAuthorization
            manager.requestWhenInUseAuthorization()
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            denied = false
            manager.requestLocation()
        case .denied, .restricted:
            denied = true
        default:
            break
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        coordinate = locations.first?.coordinate
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        denied = true
    }
}

struct ContentView: View {
    @AppStorage("cityName") private var cityName = "الرياض"
    @AppStorage("lat") private var lat = 24.7136
    @AppStorage("lon") private var lon = 46.6753
    @AppStorage("useGPS") private var useGPS = false
    @AppStorage("preAlert") private var preAlert = 0
    @StateObject private var location = LocationManager()
    @State private var now = Date()
    @State private var verifyResult = ""
    @State private var verifying = false
    @State private var adjustments: [String: Int] =
        (UserDefaults.standard.dictionary(forKey: "adjustments") as? [String: Int]) ?? [:]
    @State private var enabled: [String: Bool] =
        (UserDefaults.standard.dictionary(forKey: "enabled") as? [String: Bool]) ?? [:]
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var todayTimes: [PrayerTime] {
        PrayerCalculator.times(on: now, latitude: lat, longitude: lon, adjustments: adjustments)
    }
    var next: PrayerTime? {
        PrayerCalculator.nextPrayer(from: now, latitude: lat, longitude: lon, adjustments: adjustments)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(hijriDate)
                        .accessibilityAddTraits(.isHeader)
                    if let next {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("الصلاة القادمة: \(next.name)\(Calendar.current.isDateInTomorrow(next.date) ? " غداً" : "") \(timeText(next.date))")
                                .font(.title3).bold()
                            Text("المتبقي: \(remainingText(to: next.date))")
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Section("مواقيت اليوم في \(cityName)") {
                    ForEach(todayTimes) { p in
                        HStack {
                            Text(p.name)
                            Spacer()
                            Text(timeText(p.date))
                            if p.id == next?.id {
                                Text("القادمة").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(p.name) الساعة \(timeText(p.date))\(p.id == next?.id ? "، وهي الصلاة القادمة" : "")")
                    }
                }
                Section("الإشعارات") {
                    ForEach(todayTimes.filter { $0.id != "sunrise" }) { p in
                        Toggle("تنبيه \(p.name)", isOn: bindingEnabled(p.id))
                    }
                    Picker("تنبيه قبل الأذان", selection: $preAlert) {
                        Text("بدون تنبيه مسبق").tag(0)
                        Text("قبل 5 دقائق").tag(5)
                        Text("قبل 10 دقائق").tag(10)
                        Text("قبل 15 دقيقة").tag(15)
                        Text("قبل 30 دقيقة").tag(30)
                    }
                    Button("إرسال إشعار تجريبي بعد 10 ثوانٍ") { testNotification() }
                }
                Section("الموقع") {
                    Toggle("استخدام موقعي الحالي", isOn: $useGPS)
                        .onChange(of: useGPS) { _, on in if on { location.request() } }
                    Picker("المدينة", selection: $cityName) {
                        ForEach(cities) { city in Text(city.name).tag(city.name) }
                    }
                    .onChange(of: cityName) { _, name in
                        if let city = cities.first(where: { $0.name == name }) {
                            lat = city.lat; lon = city.lon
                            scheduleNotifications()
                        }
                    }
                    if location.denied && useGPS {
                        Text("تعذر تحديد الموقع. تأكد من منح التطبيق إذن الموقع من الإعدادات، أو اختر مدينتك يدوياً.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("تعديل المواقيت بالدقائق") {
                    ForEach(todayTimes) { p in
                        Stepper("\(p.name): \(adjustmentText(p.id))",
                                value: bindingAdjustment(p.id), in: -10...10)
                    }
                }
                Section("التحقق") {
                    Button(verifying ? "جارٍ الجلب..." : "تحقق من مواقيت اليوم عبر الإنترنت") {
                        verify()
                    }
                    .disabled(verifying)
                    if !verifyResult.isEmpty {
                        Text(verifyResult)
                    }
                }
                Section {
                    Text("الحساب فلكي داخل الجهاز بمعايير تقويم أم القرى، ويعمل دون إنترنت. إعداد سعود العريفي.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("مواقيت الصلاة")
        }
        .onReceive(timer) { now = $0 }
        .onReceive(location.$coordinate) { coord in
            guard useGPS, let coord else { return }
            lat = coord.latitude; lon = coord.longitude
            cityName = "موقعي الحالي"
            scheduleNotifications()
        }
        .onAppear {
            requestNotificationPermission()
            scheduleNotifications()
        }
        .onChange(of: preAlert) { _, _ in scheduleNotifications() }
    }

    var hijriDate: String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .islamicUmmAlQura)
        f.locale = Locale(identifier: "ar_SA")
        f.dateFormat = "EEEE d MMMM yyyy"
        return f.string(from: now) + " هجرية"
    }

    func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_SA")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }

    func remainingText(to date: Date) -> String {
        let mins = max(0, Int(date.timeIntervalSince(now) / 60))
        if mins < 60 { return "\(mins) دقيقة" }
        return "\(mins / 60) ساعة و\(mins % 60) دقيقة"
    }

    func adjustmentText(_ id: String) -> String {
        let v = adjustments[id] ?? 0
        if v == 0 { return "دون تعديل" }
        return v > 0 ? "زائد \(v) دقيقة" : "ناقص \(-v) دقيقة"
    }

    func bindingEnabled(_ id: String) -> Binding<Bool> {
        Binding(get: { enabled[id] ?? true },
                set: { enabled[id] = $0
                       UserDefaults.standard.set(enabled, forKey: "enabled")
                       scheduleNotifications() })
    }
    func bindingAdjustment(_ id: String) -> Binding<Int> {
        Binding(get: { adjustments[id] ?? 0 },
                set: { adjustments[id] = $0
                       UserDefaults.standard.set(adjustments, forKey: "adjustments")
                       scheduleNotifications() })
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func scheduleNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        var count = 0
        for dayOffset in 0..<6 {
            let day = Calendar.current.date(byAdding: .day, value: dayOffset, to: Date())!
            let times = PrayerCalculator.times(on: day, latitude: lat, longitude: lon,
                                               adjustments: adjustments)
            for p in times where p.id != "sunrise" && (enabled[p.id] ?? true) {
                if p.date > Date(), count < 60 {
                    addNotification(id: "\(p.id)-\(dayOffset)", title: "حان وقت صلاة \(p.name)",
                                    body: "الساعة \(timeText(p.date)) في \(cityName)", date: p.date)
                    count += 1
                }
                if preAlert > 0 {
                    let preDate = p.date.addingTimeInterval(Double(-preAlert * 60))
                    if preDate > Date(), count < 60 {
                        addNotification(id: "pre-\(p.id)-\(dayOffset)",
                                        title: "صلاة \(p.name) بعد \(preAlert) دقيقة",
                                        body: "الساعة \(timeText(p.date)) في \(cityName)", date: preDate)
                        count += 1
                    }
                }
            }
        }
    }

    func addNotification(id: String, title: String, body: String, date: Date) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func testNotification() {
        requestNotificationPermission()
        let content = UNMutableNotificationContent()
        content.title = "إشعار تجريبي"
        content.body = "إشعارات مواقيت الصلاة تعمل على جهازك."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)
        UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: "test", content: content, trigger: trigger))
        UIAccessibility.post(notification: .announcement,
                             argument: "سيصلك إشعار تجريبي بعد عشر ثوانٍ")
    }

    func verify() {
        verifying = true
        verifyResult = ""
        let df = DateFormatter()
        df.dateFormat = "dd-MM-yyyy"
        let urlString = "https://api.aladhan.com/v1/timings/\(df.string(from: Date()))?latitude=\(lat)&longitude=\(lon)&method=4"
        guard let url = URL(string: urlString) else { verifying = false; return }
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                verifying = false
                guard let data, error == nil,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let dataDict = json["data"] as? [String: Any],
                      let timings = dataDict["timings"] as? [String: String] else {
                    verifyResult = "تعذر الجلب، تحقق من الاتصال وحاول مجدداً."
                    return
                }
                let map = ["fajr": "Fajr", "sunrise": "Sunrise", "dhuhr": "Dhuhr",
                           "asr": "Asr", "maghrib": "Maghrib", "isha": "Isha"]
                var lines: [String] = []
                for p in todayTimes {
                    if let remote = timings[map[p.id] ?? ""] {
                        let parts = remote.split(separator: ":").compactMap { Int($0) }
                        var status = ""
                        if parts.count == 2 {
                            let comps = Calendar.current.dateComponents([.hour, .minute], from: p.date)
                            let diff = (comps.hour! * 60 + comps.minute!) - (parts[0] * 60 + parts[1])
                            status = diff == 0 ? "، مطابق" : "، فرق \(abs(diff)) دقيقة"
                        }
                        lines.append("\(p.name): حسابنا \(timeText(p.date))، والخدمة \(remote)\(status)")
                    }
                }
                verifyResult = lines.joined(separator: "\n")
                UIAccessibility.post(notification: .announcement,
                                     argument: "اكتمل التحقق، النتائج أسفل زر التحقق")
            }
        }.resume()
    }
}
