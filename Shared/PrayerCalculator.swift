import Foundation

struct PrayerTime: Identifiable {
    let id: String
    let name: String
    let date: Date
}

/// حساب مواقيت الصلاة فلكياً بمعايير تقويم أم القرى، دون اتصال بالإنترنت.
/// الفجر: الشمس 18.5 درجة تحت الأفق. العشاء: بعد المغرب 90 دقيقة، و120 في رمضان.
enum PrayerCalculator {

    static let prayerIDs = ["fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha"]
    static let prayerNames = ["fajr": "الفجر", "sunrise": "الشروق", "dhuhr": "الظهر",
                              "asr": "العصر", "maghrib": "المغرب", "isha": "العشاء"]

    static func times(on day: Date, latitude: Double, longitude: Double,
                      adjustments: [String: Int] = [:]) -> [PrayerTime] {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month, .day], from: day)
        let tz = Double(TimeZone.current.secondsFromGMT(for: day)) / 3600.0
        let jDate = julian(year: comps.year!, month: comps.month!, day: comps.day!)
            - longitude / (15.0 * 24.0)

        // أوقات أولية بالساعات
        var t: [String: Double] = ["fajr": 5, "sunrise": 6, "dhuhr": 12,
                                    "asr": 15, "maghrib": 18, "isha": 19]
        // تمريرة واحدة تكفي عملياً، ونكرر لتحسين الدقة
        for _ in 0..<2 {
            t["fajr"] = sunAngleTime(angle: 18.5, time: t["fajr"]!, jDate: jDate,
                                     lat: latitude, direction: -1)
            t["sunrise"] = sunAngleTime(angle: 0.833, time: t["sunrise"]!, jDate: jDate,
                                        lat: latitude, direction: -1)
            t["dhuhr"] = midDay(time: t["dhuhr"]!, jDate: jDate)
            t["asr"] = asrTime(factor: 1, time: t["asr"]!, jDate: jDate, lat: latitude)
            t["maghrib"] = sunAngleTime(angle: 0.833, time: t["maghrib"]!, jDate: jDate,
                                        lat: latitude, direction: 1)
        }
        // العشاء في أم القرى: بعد المغرب بمدة ثابتة
        let isRamadan = isRamadan(day)
        t["isha"] = t["maghrib"]! + (isRamadan ? 120.0 : 90.0) / 60.0

        // تحويل من التوقيت الشمسي إلى توقيت المنطقة
        let offset = tz - longitude / 15.0
        return prayerIDs.map { id in
            var hours = t[id]! + offset
            hours = hours.truncatingRemainder(dividingBy: 24)
            if hours < 0 { hours += 24 }
            let totalMinutes = Int((hours * 60).rounded()) + (adjustments[id] ?? 0)
            let date = cal.date(bySettingHour: (totalMinutes / 60) % 24,
                                minute: totalMinutes % 60, second: 0, of: day)!
            return PrayerTime(id: id, name: prayerNames[id]!, date: date)
        }
    }

    static func isRamadan(_ day: Date) -> Bool {
        var cal = Calendar(identifier: .islamicUmmAlQura)
        cal.timeZone = .current
        return cal.component(.month, from: day) == 9
    }

    static func nextPrayer(from now: Date, latitude: Double, longitude: Double,
                           adjustments: [String: Int] = [:]) -> PrayerTime? {
        let today = times(on: now, latitude: latitude, longitude: longitude, adjustments: adjustments)
            .filter { $0.id != "sunrise" }
        if let next = today.first(where: { $0.date > now }) { return next }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        return times(on: tomorrow, latitude: latitude, longitude: longitude, adjustments: adjustments)
            .first { $0.id == "fajr" }
    }

    // MARK: - فلك الشمس (خوارزمية PrayTimes المعروفة)

    private static func dtr(_ d: Double) -> Double { d * .pi / 180 }
    private static func rtd(_ r: Double) -> Double { r * 180 / .pi }
    private static func sinD(_ d: Double) -> Double { sin(dtr(d)) }
    private static func cosD(_ d: Double) -> Double { cos(dtr(d)) }
    private static func tanD(_ d: Double) -> Double { tan(dtr(d)) }
    private static func asinD(_ x: Double) -> Double { rtd(asin(x)) }
    private static func acosD(_ x: Double) -> Double { rtd(acos(x)) }
    private static func atanD(_ x: Double) -> Double { rtd(atan(x)) }
    private static func atan2D(_ y: Double, _ x: Double) -> Double { rtd(atan2(y, x)) }
    private static func fixAngle(_ a: Double) -> Double {
        var x = a.truncatingRemainder(dividingBy: 360)
        if x < 0 { x += 360 }
        return x
    }
    private static func fixHour(_ h: Double) -> Double {
        var x = h.truncatingRemainder(dividingBy: 24)
        if x < 0 { x += 24 }
        return x
    }

    private static func julian(year: Int, month: Int, day: Int) -> Double {
        var y = year, m = month
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(Double(y) / 100)
        let b = 2 - a + floor(a / 4)
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1))
            + Double(day) + b - 1524.5
    }

    /// يعيد (ميل الشمس، معادلة الوقت بالساعات)
    private static func sunPosition(jd: Double) -> (declination: Double, equation: Double) {
        let d = jd - 2451545.0
        let g = fixAngle(357.529 + 0.98560028 * d)
        let q = fixAngle(280.459 + 0.98564736 * d)
        let l = fixAngle(q + 1.915 * sinD(g) + 0.020 * sinD(2 * g))
        let e = 23.439 - 0.00000036 * d
        var ra = atan2D(cosD(e) * sinD(l), cosD(l)) / 15.0
        ra = fixHour(ra)
        let decl = asinD(sinD(e) * sinD(l))
        let equation = q / 15.0 - ra
        return (decl, equation)
    }

    private static func midDay(time: Double, jDate: Double) -> Double {
        let (_, eq) = sunPosition(jd: jDate + time / 24)
        return fixHour(12 - eq)
    }

    private static func sunAngleTime(angle: Double, time: Double, jDate: Double,
                                     lat: Double, direction: Double) -> Double {
        let (decl, _) = sunPosition(jd: jDate + time / 24)
        let noon = midDay(time: time, jDate: jDate)
        let cosH = (-sinD(angle) - sinD(decl) * sinD(lat)) / (cosD(decl) * cosD(lat))
        let h = acosD(min(1, max(-1, cosH))) / 15.0
        return noon + direction * h
    }

    private static func asrTime(factor: Double, time: Double, jDate: Double, lat: Double) -> Double {
        let (decl, _) = sunPosition(jd: jDate + time / 24)
        let angle = -atanD(1.0 / (factor + tanD(abs(lat - decl))))
        return sunAngleTime(angle: angle, time: time, jDate: jDate, lat: lat, direction: 1)
    }
}
