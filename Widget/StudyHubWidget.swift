// StudyHub widget (2026-11-28). Reads GET <server>/api/widget (server/Widget.cs) with the X-Token header.
// The server and token come from the login link the user already has (https://study.example.com/?token=…), pasted
// once in the widget's own settings: no shared app group, so it works with a free Apple ID through Sideloadly.
// Sizes: small / medium (home screen), rectangular / inline / circular (lock screen).
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - data

struct WClass: Codable, Hashable {
    let name: String?
    let short: String?
    let color: String?
    let room: String
    let start: String
    let end: String
    let att: String?
    var startDate: Date { Fmt.iso(start) ?? .distantFuture }
    var endDate: Date { Fmt.iso(end) ?? .distantFuture }
    var title: String { short ?? name ?? "-" }
}
struct WDue: Codable, Hashable { let title: String?; let course: String?; let due: String? }
struct WExam: Codable, Hashable { let title: String?; let date: String?; let days: Int? }
struct WWarn: Codable, Hashable { let name: String; let left: Int }
struct WData: Codable {
    let now: String
    let week: Int
    let classes: [WClass]
    let due: [WDue]
    let exam: WExam?
    let warn: [WWarn]
    let quizDue: Int
    let focusToday: Int
    /// เงิน page (2026-11-30): what is left to spend today; optional so data cached by the old build still decodes
    let moneyLeftToday: Double?
}

enum Fmt {
    static func iso(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
    static let th = Locale(identifier: "th_TH")
    static func baht(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
        return "฿" + (f.string(from: NSNumber(value: abs(v.rounded()))) ?? "\(Int(abs(v)))")
    }
    static func time(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = th; f.timeZone = TimeZone(identifier: "Asia/Bangkok"); f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
    /// "วันนี้", "พรุ่งนี้", or "จ. 30 พ.ย."
    static func day(_ d: Date, from now: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        if cal.isDate(d, inSameDayAs: now) { return "วันนี้" }
        if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: t) { return "พรุ่งนี้" }
        let f = DateFormatter(); f.locale = th; f.timeZone = cal.timeZone; f.dateFormat = "EEE d MMM"
        return f.string(from: d)
    }
}

extension Color {
    init(hex: String?) {
        var s = (hex ?? "#3b6ef5").trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

// MARK: - settings: the login link

struct LinkIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "StudyHub"
    static var description = IntentDescription("วางลิงก์เข้า StudyHub ที่ได้รับ (มี ?token= ต่อท้าย)")

    @Parameter(title: "ลิงก์เข้าใช้", default: "")
    var link: String
}

struct Account {
    let base: URL
    let token: String
    /// "https://study.example.com/?token=abc" -> base https://study.example.com, token abc
    init?(_ link: String) {
        guard let c = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = c.scheme, let host = c.host,
              let t = c.queryItems?.first(where: { $0.name == "token" })?.value, !t.isEmpty else { return nil }
        var b = URLComponents(); b.scheme = scheme; b.host = host; b.port = c.port
        guard let u = b.url else { return nil }
        base = u; token = t
    }
}

// MARK: - timeline

struct Entry: TimelineEntry {
    let date: Date
    let data: WData?
    let error: String?
    let base: URL?
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), data: Sample.data, error: nil, base: nil) }

    func snapshot(for configuration: LinkIntent, in context: Context) async -> Entry {
        if context.isPreview { return placeholder(in: context) }
        return await load(configuration)
    }

    func timeline(for configuration: LinkIntent, in context: Context) async -> Timeline<Entry> {
        let first = await load(configuration)
        var entries = [first]
        // roll over to the next class at each start/end in the coming 12 hours, without a network call
        let now = Date(), until = now.addingTimeInterval(12 * 3600)
        var marks = Set<Date>()
        for c in first.data?.classes ?? [] {
            for d in [c.startDate, c.endDate] where d > now && d < until { marks.insert(d) }
        }
        for d in marks.sorted() { entries.append(Entry(date: d, data: first.data, error: first.error, base: first.base)) }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60)))
    }

    func load(_ cfg: LinkIntent) async -> Entry {
        guard let acc = Account(cfg.link) else {
            return Entry(date: Date(), data: nil, error: "กดค้าง > แก้ไขวิดเจ็ต แล้ววางลิงก์เข้าใช้", base: nil)
        }
        let cacheKey = "w:" + acc.base.absoluteString
        var req = URLRequest(url: acc.base.appendingPathComponent("api/widget"))
        req.setValue(acc.token, forHTTPHeaderField: "X-Token")
        req.timeoutInterval = 15
        do {
            let (body, res) = try await URLSession.shared.data(for: req)
            guard (res as? HTTPURLResponse)?.statusCode == 200 else {
                let code = (res as? HTTPURLResponse)?.statusCode ?? 0
                return cached(cacheKey, acc, code == 401 ? "ลิงก์/รหัสไม่ถูกต้อง" : "เซิร์ฟเวอร์ตอบ \(code)")
            }
            let data = try JSONDecoder().decode(WData.self, from: body)
            UserDefaults.standard.set(body, forKey: cacheKey)
            return Entry(date: Date(), data: data, error: nil, base: acc.base)
        } catch {
            return cached(cacheKey, acc, "ออฟไลน์ แสดงข้อมูลล่าสุด")
        }
    }

    /// no signal: keep showing the last good data (class times do not change)
    func cached(_ key: String, _ acc: Account, _ err: String) -> Entry {
        if let b = UserDefaults.standard.data(forKey: key), let d = try? JSONDecoder().decode(WData.self, from: b) {
            return Entry(date: Date(), data: d, error: err, base: acc.base)
        }
        return Entry(date: Date(), data: nil, error: err, base: acc.base)
    }
}

// MARK: - views

/// the class in progress, else the next one (relative to the entry's date)
func current(_ e: Entry) -> WClass? { e.data?.classes.first { $0.endDate > e.date } }
func isNow(_ c: WClass, _ e: Entry) -> Bool { c.startDate <= e.date && e.date < c.endDate }

struct ClassBlock: View {
    let e: Entry
    let compact: Bool
    var body: some View {
        if let c = current(e) {
            VStack(alignment: .leading, spacing: 3) {
                Text(isNow(c, e) ? "กำลังเรียน" : "ถัดไป · " + Fmt.day(c.startDate, from: e.date))
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: c.color)).frame(width: 4)
                    Text(c.title).font(compact ? .headline : .title3.weight(.bold)).lineLimit(2).minimumScaleFactor(0.7)
                }
                .fixedSize(horizontal: false, vertical: true)
                Text("\(Fmt.time(c.startDate))–\(Fmt.time(c.endDate))").font(.subheadline.monospacedDigit())
                if !c.room.isEmpty { Text("ห้อง " + c.room).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if !isNow(c, e), c.startDate.timeIntervalSince(e.date) < 6 * 3600 {
                    (Text("อีก ") + Text(c.startDate, style: .relative)).font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: c.color)).lineLimit(1)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("ไม่มีคาบเรียน").font(.headline)
                Text("ใน 7 วันข้างหน้า").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct Footer: View {
    let d: WData
    var body: some View {
        HStack(spacing: 8) {
            if !d.due.isEmpty { Label("\(d.due.count)", systemImage: "tray.full").foregroundStyle(.red) }
            if d.quizDue > 0 { Label("\(d.quizDue)", systemImage: "brain.head.profile").foregroundStyle(.orange) }
            if let w = d.warn.first { Label(w.left <= 0 ? "หมดสิทธิ์" : "ขาดได้ \(w.left)", systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
        }
        .font(.caption2.weight(.semibold)).labelStyle(.titleAndIcon).lineLimit(1)
    }
}

/// "ใช้ได้วันนี้ ฿320", red "เกินงบวันนี้ ฿80" when over
struct MoneyLine: View {
    let d: WData
    var body: some View {
        if let m = d.moneyLeftToday {
            Label(m < 0 ? "เกินงบวันนี้ " + Fmt.baht(m) : "ใช้ได้วันนี้ " + Fmt.baht(m), systemImage: "wallet.pass")
                .font(.caption2.weight(.semibold)).foregroundStyle(m < 0 ? Color.red : Color.green)
                .labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

struct SmallView: View {
    let e: Entry
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ClassBlock(e: e, compact: true)
            Spacer(minLength: 4)
            if let d = e.data { MoneyLine(d: d); Footer(d: d) }
        }
    }
}

struct MediumView: View {
    let e: Entry
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                ClassBlock(e: e, compact: false)
                Spacer(minLength: 4)
                if let x = e.data?.exam, let days = x.days {
                    Text("\(x.title ?? "สอบ") อีก \(days) วัน").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                if let d = e.data { MoneyLine(d: d) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                Text("ใกล้ส่ง").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                if let d = e.data, !d.due.isEmpty {
                    ForEach(d.due, id: \.self) { w in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.title ?? "-").font(.caption.weight(.semibold)).lineLimit(1)
                            if let dd = Fmt.iso(w.due) {
                                Text("ส่ง " + Fmt.day(dd, from: e.date) + " " + Fmt.time(dd)).font(.caption2)
                                    .foregroundStyle(dd.timeIntervalSince(e.date) < 86400 ? .red : .secondary).lineLimit(1)
                            }
                        }
                    }
                } else {
                    Text("ไม่มีงานค้าง").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let q = e.data?.quizDue, q > 0 {
                    Label("ทวนความจำ \(q) ข้อ", systemImage: "brain.head.profile").font(.caption2.weight(.semibold)).foregroundStyle(.orange).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct RectView: View {
    let e: Entry
    var body: some View {
        if let c = current(e) {
            VStack(alignment: .leading, spacing: 1) {
                Text(isNow(c, e) ? "กำลังเรียน" : "ถัดไป · " + Fmt.day(c.startDate, from: e.date)).font(.caption2).lineLimit(1)
                Text(c.title).font(.headline).lineLimit(1).widgetAccentable()
                Text("\(Fmt.time(c.startDate)) · \(c.room)" + money).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Text("ไม่มีคาบเรียน 7 วันนี้").font(.caption)
                if !money.isEmpty { Text("วันนี้ใช้ได้ " + money.dropFirst(3)).font(.caption).widgetAccentable() }
            }
        }
    }
    /// the lock screen has three lines: today's money rides on the time/room line (" · ฿320", " · -฿80")
    var money: String {
        guard let m = e.data?.moneyLeftToday else { return "" }
        return " · " + (m < 0 ? "-" : "") + Fmt.baht(m)
    }
}

struct InlineView: View {
    let e: Entry
    var body: some View {
        if let c = current(e) {
            Text("\(c.title) \(Fmt.time(c.startDate)) \(c.room)")
        } else {
            Text("StudyHub")
        }
    }
}

struct CircleView: View {
    let e: Entry
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                if let days = e.data?.exam?.days {
                    Text("สอบ").font(.system(size: 10))
                    Text("\(days)").font(.title3.bold()).widgetAccentable()
                    Text("วัน").font(.system(size: 9))
                } else {
                    Image(systemName: "book.closed")
                }
            }
        }
    }
}

struct EntryView: View {
    @Environment(\.widgetFamily) var family
    let e: Entry
    var body: some View {
        Group {
            if e.data == nil {
                VStack(alignment: .leading, spacing: 4) {
                    Text("StudyHub").font(.headline)
                    Text(e.error ?? "").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                switch family {
                case .systemMedium: MediumView(e: e)
                case .accessoryRectangular: RectView(e: e)
                case .accessoryInline: InlineView(e: e)
                case .accessoryCircular: CircleView(e: e)
                default: SmallView(e: e)
                }
            }
        }
        .widgetURL(e.base)
        .containerBackground(for: .widget) { Color(UIColor.systemBackground) }
    }
}

@main
struct StudyHubWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "StudyHubWidget", intent: LinkIntent.self, provider: Provider()) { e in
            EntryView(e: e)
        }
        .configurationDisplayName("StudyHub")
        .description("คาบถัดไป ห้อง งานใกล้ส่ง วันสอบ และเงินที่ใช้ได้วันนี้")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

// MARK: - preview data (widget gallery)

enum Sample {
    static var data: WData {
        let f = ISO8601DateFormatter(); f.timeZone = TimeZone(identifier: "Asia/Bangkok")
        let s = Date().addingTimeInterval(3600), e = s.addingTimeInterval(3 * 3600)
        return WData(now: f.string(from: Date()), week: 2,
                     classes: [WClass(name: "Problem Solving", short: "Problem Solving", color: "#e8b52e", room: "1-B4-16",
                                      start: f.string(from: s), end: f.string(from: e), att: nil)],
                     due: [WDue(title: "Homework 1", course: "PSA", due: f.string(from: Date().addingTimeInterval(20 * 3600)))],
                     exam: WExam(title: "สอบกลางภาค", date: nil, days: 44), warn: [], quizDue: 6, focusToday: 0, moneyLeftToday: 320)
    }
}
