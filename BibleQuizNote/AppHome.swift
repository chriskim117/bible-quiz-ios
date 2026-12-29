import SwiftUI

// 서버가 정하는 홈 카드·메뉴(2026-12-29, 약속 docs/SERVER-DRIVEN-APP-CONTRACT.md §4 · 서버 lib/app-home.ts · 안드로이드 AppHome.kt 와 같은 규칙).
// 서버는 플랫폼·버전·기간을 거른 목록을 순서대로 주고, 대상(손님·회원)과 공개 비율은 앱이 거른다. 목록이 비면 홈은 앱에 든 순서 그대로다.

enum AppHomeBuiltin: String, CaseIterable {
    case trivia, newYearWord, shorts, due, course, journey, season
    /// 퀴즈 위 · 아래 묶음 — 서로 넘나들지 않는다(문제 카드의 자리는 앱이 지킨다)
    static let top: [AppHomeBuiltin] = [.trivia, .newYearWord, .shorts]
    static let bottom: [AppHomeBuiltin] = [.due, .course, .journey, .season]
}

struct AppHomeItem: Equatable, Identifiable {
    enum Slot: String { case home, menu }
    enum Kind: String { case image, row, icon, builtin }
    enum Audience: String { case all, guest, member }

    let id: String
    let slot: Slot
    let kind: Kind
    var audience: Audience = .all
    var rollout: Int = 100
    var builtin: AppHomeBuiltin? = nil
    var hidden = false
    var title = ""
    var body: String? = nil
    var imageUrl: URL? = nil
    var path = ""
}

enum AppHomeCell: Equatable, Identifiable {
    case builtin(AppHomeBuiltin)
    case card(AppHomeItem)

    var id: String {
        switch self {
        case .builtin(let b): return "builtin." + b.rawValue
        case .card(let i): return "card." + i.id
        }
    }
}

struct AppHomeLayout: Equatable {
    var top: [AppHomeCell]
    var bottom: [AppHomeCell]
}

enum AppHomeRules {
    /// JSON 의 정수 — true·1.5 는 정수가 아니다
    static func integer(_ raw: Any?) -> Int? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return Int(exactly: n.doubleValue)
    }

    /// 그림 — https 주소이거나 앱 호스트 안의 경로
    static func image(_ raw: String?, origin: URL) -> URL? {
        guard let raw else { return nil }
        if InAppRules.isInternal(raw) { return URL(string: origin.absoluteString + raw) }
        return BannerRules.safeImage(raw)
    }

    /// 응답 → 목록. 모양이 틀리면 nil(마지막 목록을 지킨다), 모르는 값이 든 줄은 그 줄만 건너뛴다
    static func parse(_ data: Data, origin: URL = ApiClient.shared.origin) -> [AppHomeItem]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = obj["items"] as? [Any] else { return nil }
        var seen = Set<String>()
        return list.compactMap { e -> AppHomeItem? in
            guard let o = e as? [String: Any], let item = row(o, origin: origin), seen.insert(item.id).inserted else { return nil }
            return item
        }
    }

    private static func row(_ o: [String: Any], origin: URL) -> AppHomeItem? {
        guard let id = o["id"] as? String, !id.isEmpty,
              let slot = (o["slot"] as? String).flatMap(AppHomeItem.Slot.init(rawValue:)),
              let kind = (o["kind"] as? String).flatMap(AppHomeItem.Kind.init(rawValue:)),
              let audience = (o["audience"] as? String).flatMap(AppHomeItem.Audience.init(rawValue:)),
              let rollout = integer(o["rollout"]) else { return nil }
        // 메뉴에는 한 줄만
        if slot == .menu, kind != .row { return nil }
        var item = AppHomeItem(id: id, slot: slot, kind: kind, audience: audience, rollout: rollout)
        if kind == .builtin {
            guard let b = (o["builtin"] as? String).flatMap(AppHomeBuiltin.init(rawValue:)) else { return nil }
            item.builtin = b
            item.hidden = o["hidden"] as? Bool == true
            return item
        }
        let title = (o["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let path = o["path"] as? String, InAppRules.isInternal(path) else { return nil }
        item.title = title
        item.path = path
        item.body = (o["body"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        item.imageUrl = image(o["imageUrl"] as? String, origin: origin)
        return kind == .image && item.imageUrl == nil ? nil : item
    }

    /// 이 사람에게 보이는가. member 가 nil(로그인 정보를 아직 모름)이면 「모두」만
    static func shows(_ i: AppHomeItem, member: Bool?, dice: Int) -> Bool {
        guard dice < i.rollout else { return false }
        switch i.audience {
        case .all: return true
        case .guest: return member == false
        case .member: return member == true
        }
    }

    static func menu(_ items: [AppHomeItem], member: Bool?, dice: Int) -> [AppHomeItem] {
        items.filter { $0.slot == .menu && shows($0, member: member, dice: dice) }
    }

    static func layout(_ items: [AppHomeItem], member: Bool?, dice: Int) -> AppHomeLayout {
        let home = items.filter { $0.slot == .home }
        // 앱에 든 카드 — 같은 이름이 두 번 오면 앞의 것
        var listed: [AppHomeBuiltin] = []
        var hidden = Set<AppHomeBuiltin>()
        for i in home where shows(i, member: member, dice: dice) {
            guard let b = i.builtin, !listed.contains(b) else { continue }
            listed.append(b)
            if i.hidden { hidden.insert(b) }
        }
        // 서버 카드 — 목록에서 바로 앞에 온 앱 카드 뒤에. 앞에 없으면 위 묶음 맨 앞
        var head: [AppHomeCell] = []
        var after: [AppHomeBuiltin: [AppHomeCell]] = [:]
        var anchor: AppHomeBuiltin?
        for i in home {
            if let b = i.builtin { anchor = b; continue }
            guard shows(i, member: member, dice: dice) else { continue }
            if let a = anchor { after[a, default: []].append(.card(i)) } else { head.append(.card(i)) }
        }
        func cells(_ group: [AppHomeBuiltin]) -> [AppHomeCell] {
            // 목록에 있는 것끼리 저희 자리 안에서 순서를 바꾼다 — 목록에 없는 것은 제자리
            var next = listed.filter { group.contains($0) }[...]
            let order = group.map { listed.contains($0) ? next.removeFirst() : $0 }
            return order.flatMap { b in (hidden.contains(b) ? [] : [AppHomeCell.builtin(b)]) + (after[b] ?? []) }
        }
        return AppHomeLayout(top: head + cells(AppHomeBuiltin.top), bottom: cells(AppHomeBuiltin.bottom))
    }

    static func requestPath(version: String, preview: Bool) -> String {
        "/api/app-home?platform=ios&version=" + GardenNet.enc(version) + (preview ? "&preview=1" : "")
    }
}

// MARK: - 읽기·저장

@MainActor
final class AppHome: ObservableObject {
    static let shared = AppHome()
    static let storeKey = "appHome.body"
    static let diceKey = "appHome.dice"

    @Published private(set) var items: [AppHomeItem]
    /// 설치마다 하나 — 공개 비율(rollout)을 가른다. 앱을 다시 열어도 같은 사람은 같은 쪽이다
    let dice: Int
    private let api: ApiClient
    private let store: UserDefaults
    private let version: String
    private var readAt: Date?
    private var readPreview = false
    private var inflight: Task<Void, Never>?

    init(api: ApiClient = .shared, store: UserDefaults = .standard, version: String = CommonApi.appVersion()) {
        self.api = api
        self.store = store
        self.version = version
        if let d = store.object(forKey: Self.diceKey) as? Int, (0..<100).contains(d) {
            dice = d
        } else {
            dice = Int.random(in: 0..<100)
            store.set(dice, forKey: Self.diceKey)
        }
        items = Self.saved(store, api)
    }

    private static func saved(_ store: UserDefaults, _ api: ApiClient) -> [AppHomeItem] {
        store.data(forKey: storeKey).flatMap { AppHomeRules.parse($0, origin: api.origin) } ?? []
    }

    func layout(member: Bool?) -> AppHomeLayout { AppHomeRules.layout(items, member: member, dice: dice) }
    func menu(member: Bool?) -> [AppHomeItem] { AppHomeRules.menu(items, member: member, dice: dice) }

    /// AppSwitches.refresh 와 같은 규칙 — 60초 안에 읽었으면 건너뛰고, 실패는 기억하지 않는다. 미리 보기가 켜지거나 꺼지면 바로 다시 읽는다
    func refresh(preview: Bool) async {
        while let running = inflight { await running.value }
        if preview == readPreview, let at = readAt, Date().timeIntervalSince(at) < AppSwitches.ttl { return }
        // 미리 보기가 꺼졌다(로그아웃 등) — 답을 기다리지 않고 저장해 둔 보통 목록으로 돌아간다
        if readPreview, !preview {
            readPreview = false
            readAt = nil
            show(Self.saved(store, api))
        }
        let task = Task { [api, version] in
            if case .ok(_, let data) = await api.get(AppHomeRules.requestPath(version: version, preview: preview)) { self.accept(data, preview: preview) }
            self.inflight = nil
        }
        inflight = task
        await task.value
    }

    /// 읽은 응답을 적용한다. 모양이 틀리면 아무것도 바꾸지 않는다. 미리 보기 목록은 기기에 남기지 않는다
    func accept(_ data: Data, preview: Bool = false) {
        guard let next = AppHomeRules.parse(data, origin: api.origin) else { return }
        readAt = Date()
        readPreview = preview
        show(next)
        if !preview { store.set(data, forKey: Self.storeKey) }
    }

    private func show(_ next: [AppHomeItem]) {
        if next != items { items = next }
    }
}

// MARK: - 화면

/// 서버 카드 한 장 — 모양 셋(그림·한 줄·아이콘)은 홈의 배너·「이어서 하기」 줄·여정 카드와 같은 부품이다
struct AppHomeCard: View {
    let item: AppHomeItem
    let go: (String) -> Void

    var body: some View {
        Button { go(item.path) } label: {
            switch item.kind {
            case .image: imageCard
            case .icon: iconCard
            case .row, .builtin: rowCard
            }
        }
        .buttonStyle(GoRowButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.card." + item.id)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title).font(.body.weight(.bold)).foregroundStyle(Bq.title)
            if let body = item.body { Text(body).font(.body).foregroundStyle(Bq.muted) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var rowCard: some View {
        HStack(spacing: 12) {
            words
            Spacer(minLength: 0)
            GoPill()
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }

    private var iconCard: some View {
        HStack(spacing: 12) {
            if let url = item.imageUrl {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() } else { Color.clear }
                }
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            } else {
                BqIconCircle(systemName: "sparkles", tone: .bloom)
            }
            words
            Spacer(minLength: 0)
            GoPill()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line, lineWidth: 1))
        .contentShape(Rectangle())
    }

    private var imageCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 그림이 오기 전에도 16:9 자리를 잡아 아래가 밀리지 않게 하고, 못 받으면 접는다(HomeBannerBody 와 같은 방식)
            AsyncImage(url: item.imageUrl) { phase in
                if let image = phase.image {
                    Color.clear
                        .aspectRatio(BannerRules.imageAspect, contentMode: .fit)
                        .overlay(image.resizable().scaledToFill())
                        .clipped()
                } else if phase.error != nil {
                    Color.clear.frame(height: 0)
                } else {
                    Color.clear.aspectRatio(BannerRules.imageAspect, contentMode: .fit)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            HStack(spacing: 12) {
                words
                Spacer(minLength: 0)
                GoPill()
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Bq.softPanel)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Bq.line, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

/// 메뉴 끝에 붙는 줄 — 내 계정(손님은 설정). 줄이 없으면 칸도 없다
struct AppHomeMenuSection: View {
    @ObservedObject private var home = AppHome.shared
    @ObservedObject private var auth = AuthModel.shared

    var body: some View {
        let rows = home.menu(member: auth.loaded ? auth.user != nil : nil)
        if !rows.isEmpty {
            Section {
                ForEach(rows) { item in
                    Button { PushRouter.shared.open(url: item.path) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).foregroundStyle(Bq.body)
                                if let body = item.body { Text(body).font(.footnote).foregroundStyle(Bq.muted) }
                            }
                            Spacer(minLength: 8)
                            GoPill()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(GoRowButtonStyle())
                    .accessibilityIdentifier("menu.card." + item.id)
                }
            }
        }
    }
}
