import SwiftUI
import WidgetKit

/// 홈 화면 「오늘의 말씀」 위젯(안드로이드 TodayVerseWidget 대응). 한국 자정마다 새 구절, 받기 실패면 마지막 저장본·30분 뒤 다시.
/// 누르면 그 장을 앱에서 연다(biblequiznote://open/bible/권/장).
struct TodayVerseEntry: TimelineEntry {
    let date: Date
    let shown: TodayVerse.Shown?
}

struct TodayVerseProvider: TimelineProvider {
    private var origin: URL {
        let raw = Bundle.main.object(forInfoDictionaryKey: "BQApiOrigin") as? String ?? "https://play.biblequiznote.com"
        return URL(string: raw) ?? URL(string: "https://play.biblequiznote.com")!
    }

    func placeholder(in context: Context) -> TodayVerseEntry {
        TodayVerseEntry(date: Date(), shown: TodayVerse.Shown(date: "", text: "하나님이 세상을 이처럼 사랑하사 독생자를 주셨으니 이는 그를 믿는 자마다 멸망하지 않고 영생을 얻게 하려 하심이라",
                                                         reference: "요한복음 3:16", bookId: 43, chapter: 3))
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayVerseEntry) -> Void) {
        if context.isPreview, TodayVerse.cached() == nil { completion(placeholder(in: context)); return }
        completion(TodayVerseEntry(date: Date(), shown: TodayVerse.cached()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayVerseEntry>) -> Void) {
        let origin = self.origin
        Task {
            let now = Date()
            let shown = await TodayVerse.load(origin: origin, now: now)
            let fresh = shown?.date == TodayVerse.day(now).label
            let next = fresh ? TodayVerse.nextMidnight(after: now).addingTimeInterval(60) : now.addingTimeInterval(30 * 60)
            completion(Timeline(entries: [TodayVerseEntry(date: now, shown: shown)], policy: .after(next)))
        }
    }
}

enum TodayVerseColors {
    // 안드로이드 widget_bg·widget_text·widget_accent·widget_muted
    static let background = Color(red: 0xFB / 255, green: 0xF8 / 255, blue: 0xEE / 255)
    static let text = Color(red: 0x2E / 255, green: 0x3C / 255, blue: 0x2A / 255)
    static let accent = Color(red: 0x5F / 255, green: 0x7D / 255, blue: 0x58 / 255)
    static let muted = Color(red: 0x78 / 255, green: 0x71 / 255, blue: 0x6C / 255)
}

struct TodayVerseWidgetView: View {
    let entry: TodayVerseEntry
    @Environment(\.widgetFamily) private var family

    private var lines: Int {
        switch family {
        case .systemSmall: return 4
        case .systemMedium: return 3
        default: return 10
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("오늘의 말씀")
                .font(.caption.weight(.bold))
                .foregroundColor(TodayVerseColors.accent)
            Text(entry.shown?.text ?? "오늘의 말씀을 불러오고 있어요. 인터넷에 연결되면 여기에 떠요.")
                .font(family == .systemSmall ? .footnote : .subheadline)
                .foregroundColor(TodayVerseColors.text)
                .lineLimit(lines)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            if let s = entry.shown {
                Text("— " + s.reference)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(TodayVerseColors.accent)
                    .lineLimit(1)
            }
            Text("성경전서 개역개정판 · 재단법인 대한성서공회")
                .font(.system(size: 9))
                .foregroundColor(TodayVerseColors.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .widgetURL(TodayVerse.openURL(entry.shown))
        .modifier(TodayVerseBackground())
    }
}

/// iOS 17 부터는 위젯 바탕을 containerBackground 로 줘야 한다 — 16 에서는 그냥 바탕색
private struct TodayVerseBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            content.containerBackground(for: .widget) { TodayVerseColors.background }
        } else {
            content.padding(16).background(TodayVerseColors.background)
        }
    }
}

struct TodayVerseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayVerseWidget", provider: TodayVerseProvider()) { entry in
            TodayVerseWidgetView(entry: entry)
        }
        .configurationDisplayName("오늘의 말씀")
        .description("날마다 한 구절, 홈 화면에서 만나는 말씀")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct TodayVerseWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayVerseWidget()
    }
}
