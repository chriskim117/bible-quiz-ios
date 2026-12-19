import Foundation

// 유입 두 줄기(카카오톡·인스타그램)의 앱 몫 — 안드로이드 ShareKit.kt·InstallReferralLink.kt(KakaoLinkIn·sharedPath) 의 iOS 판.
// 설계: docs/ACQUISITION-KAKAO-INSTAGRAM-DESIGN-20261130.md §2·§3. 순수 규칙만 둔다(ShareKitTests 가 잠근다).
// 빌드 값 KAKAO_NATIVE_APP_KEY·META_APP_ID(Info.plist, project.yml 기본 빈 값)가 비면 지금 그대로의 기기 공유 시트만 쓴다.

/// 공유 한 건 — 모임 초대·릴레이·말씀 선물·골든벨·정원 자랑·초장 초대·말씀 쇼츠가 모두 이것 하나로 공유한다
struct BqShareRequest: Identifiable, Equatable {
    /// 기기 공유 시트에 넘기는 것 — 지금까지 각 화면이 넘기던 값 그대로(주소 또는 글)
    enum Item: Equatable { case url(URL), text(String) }

    let id = UUID()
    var subject: String
    var item: Item
    /// 기기 공유 시트의 덧붙임 글(ShareLink message) — 지금 쓰던 화면만
    var message: String? = nil
    /// 받는 사람이 열 주소(절대 https) — 카카오 「웹에서 보기」·「앱에서 열기」 경로·스토리 링크 스티커의 대비 주소
    var url: String
    var title: String
    var description: String? = nil
    var imageUrl: String
    var imageWidth: Int? = nil
    var imageHeight: Int? = nil
    var story: BqStoryCard? = nil

    static func == (a: BqShareRequest, b: BqShareRequest) -> Bool { a.id == b.id }
}

/// 인스타 스토리 배경 카드(서버 GET /api/shorts/story-card, 1080×1920 PNG)
enum BqStoryCard: Equatable {
    /// 말씀 쇼츠 — 구절 그림
    case verse(Int)
    /// 초대 카드 — 회원 코드가 손에 있을 때(초장 초대)
    case invite(String)
    /// 초대 카드 — 내 회원 코드를 /api/auth/me 의 userCode 에서 찾아 쓴다
    case member
}

enum BqShareChannel: Hashable { case kakao, instagramStory, system }

struct KakaoButtonSpec: Equatable {
    var label: String
    var webUrl: String?
    var execParams: [String: String]?
}

/// 카카오 FeedTemplate 의 순수 모양 — KakaoShareBridge 가 SDK 객체로 옮긴다
struct KakaoFeedSpec: Equatable {
    var title: String
    var description: String?
    var imageUrl: String
    var imageWidth: Int?
    var imageHeight: Int?
    var webUrl: String
    var buttons: [KakaoButtonSpec]
}

enum ShareKit {
    static let storyCardPath = "/api/shorts/story-card"
    static let appIconPath = "/icons/app-icon-512.png"
    static let linkStickerTip = "스토리에서 링크 스티커로 이 주소를 붙이면 친구가 바로 들어와요"
    /// 카카오 카드 설명 끝 — 앱이 없으면 카카오가 스토어로 보내고 경로는 넘어가지 않는다(설계 §2-2)
    static let kakaoInstallNote = "앱 설치 뒤 한 번 더 눌러 주세요"
    static let storyFailed = "스토리 카드를 만들지 못했어요. 「다른 앱」으로 보내 주세요."
    /// 메타 문서 Sharing to Stories(iOS) — 붙여넣기 판 키·주소
    static let instagramBackgroundKey = "com.instagram.sharedSticker.backgroundImage"
    static let instagramScheme = "instagram-stories"
    static let pasteboardLifetime: TimeInterval = 5 * 60
    /// 카카오톡이 깔려 있는지 보는 주소(SDK Urls.compose(.TalkLink, path: "send") 와 같다)
    static let kakaoTalkProbe = "kakaolink://send"

    /// 우리 주소로 보는 호스트 — 앱 호스트와 본 사이트(선물 주소는 서버가 본 사이트로 줄 수 있다)
    static func allowedHosts(origin: URL) -> Set<String> {
        var s: Set<String> = ["biblequiznote.com", "www.biblequiznote.com", "play.biblequiznote.com"]
        if let h = origin.host?.lowercased() { s.insert(h) }
        return s
    }

    /// 시트에 세울 길. 카카오는 키가 있고 카카오톡이 깔려 있을 때만, 인스타 스토리는 메타 앱 ID 가 맞고 인스타가 받을 때만.
    /// 기기 공유는 언제나 마지막. 결과가 [.system] 하나면 지금 그대로의 기기 공유 시트를 바로 연다.
    static func channels(kakaoKey: String, kakaoTalkReady: Bool, metaAppId: String, instagramReady: Bool, hasStory: Bool) -> [BqShareChannel] {
        var out: [BqShareChannel] = []
        if !kakaoKey.trimmingCharacters(in: .whitespaces).isEmpty && kakaoTalkReady { out.append(.kakao) }
        if instagramURL(metaAppId: metaAppId) != nil && instagramReady && hasStory { out.append(.instagramStory) }
        out.append(.system)
        return out
    }

    /// 주소에서 앱이 열 경로(경로 + query). 우리 주소가 아니거나 https 가 아니면 nil — 그때는 「앱에서 열기」 단추를 빼고 보낸다
    static func appPath(_ url: String, allowedHosts: Set<String>) -> String? {
        guard let c = URLComponents(string: url), c.scheme == "https", let host = c.host?.lowercased(), allowedHosts.contains(host),
              c.user == nil, c.password == nil, c.fragment == nil else { return nil }
        let path = c.percentEncodedPath.isEmpty ? "/" : c.percentEncodedPath
        return path + (c.percentEncodedQuery.map { "?" + $0 } ?? "")
    }

    /// 실행 값 — `path=<앱 경로>`. **iOS SDK 는 값을 스스로 한 번 인코딩한다**(KakaoSDKCommon Dictionary.queryParameters,
    /// fixedUrlQueryAllowed — 안드로이드 SDK 와 다르다). 그래서 여기서는 인코딩하지 않고 넘긴다 — 미리 인코딩하면 %252F 로 두 번 된다.
    /// 받는 쪽 주소는 안드로이드가 보낸 카드와 같이 `path=` 값이 한 번 인코딩된 모양이 된다([sdkQuery] 로 잰다).
    static func kakaoExecParams(_ path: String) -> [String: String] { ["path": path] }

    /// 카카오 iOS SDK 2.30.0 이 실행 값을 이어 붙이는 규칙을 그대로 옮긴 것 — 시험이 「한 번 인코딩」을 잰다
    static func sdkQuery(_ params: [String: String]) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.subtract(CharacterSet(charactersIn: ":#[]@!$&'()*+,;="))
        return params.sorted { $0.key < $1.key }.map { k, v in
            "\(k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)"
        }.joined(separator: "&")
    }

    static func kakaoSpec(_ req: BqShareRequest, allowedHosts: Set<String>) -> KakaoFeedSpec {
        let exec = appPath(req.url, allowedHosts: allowedHosts).map(kakaoExecParams)
        let parts = [req.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? req.description : nil,
                     exec != nil ? kakaoInstallNote : nil].compactMap { $0 }
        let desc = parts.isEmpty ? nil : String(parts.joined(separator: "\n").prefix(200))
        var buttons: [KakaoButtonSpec] = []
        if let exec { buttons.append(KakaoButtonSpec(label: "앱에서 열기", webUrl: nil, execParams: exec)) }
        buttons.append(KakaoButtonSpec(label: "웹에서 보기", webUrl: req.url, execParams: nil))
        return KakaoFeedSpec(title: String(req.title.prefix(200)), description: desc, imageUrl: req.imageUrl,
                             imageWidth: req.imageWidth, imageHeight: req.imageHeight, webUrl: req.url, buttons: buttons)
    }

    static func storyCardPath(_ card: BqStoryCard, memberCode: String? = nil) -> String? {
        switch card {
        case .verse(let id): return id > 0 ? "\(storyCardPath)?verseId=\(id)" : nil
        case .invite(let code): return inviteCard(code)
        case .member: return memberCode.flatMap(inviteCard)
        }
    }

    private static func inviteCard(_ code: String) -> String? {
        let c = code.trimmingCharacters(in: .whitespaces)
        guard c.range(of: #"^[A-Za-z0-9_-]{2,40}$"#, options: .regularExpression) != nil else { return nil }
        return "\(storyCardPath)?kind=invite&code=\(c)"
    }

    /// 카카오 카드 그림 — 쇼츠는 서버가 만든 800×400(본문 없음)
    static func verseFeedImage(origin: String, verseId: Int) -> String { "\(origin)\(storyCardPath)?verseId=\(verseId)&format=feed" }
    static func appIcon(origin: String) -> String { origin + appIconPath }
    /// 정원 자랑 og 그림(app/decor-share/[token]/page.tsx 와 같은 주소)
    static func decorImage(origin: String, token: String) -> String { "\(origin)/api/decor-shares/\(token)/image" }

    /// 링크 스티커에 붙일 주소 — 서버 머리말(x-bq-short-url)이 https 면 그것, 아니면 공유 주소
    static func stickerUrl(shortUrl: String?, fallback: String) -> String {
        guard let s = shortUrl?.trimmingCharacters(in: .whitespaces), s.count <= 200, let c = URLComponents(string: s),
              c.scheme == "https", c.host?.isEmpty == false, c.user == nil, c.password == nil else { return fallback }
        return s
    }

    /// 인스타 스토리 주소 — 메타 앱 ID(숫자 5~20자리)가 없으면 nil(스토리 단추를 세우지 않는다)
    static func instagramURL(metaAppId: String) -> URL? {
        let id = metaAppId.trimmingCharacters(in: .whitespaces)
        guard id.range(of: #"^[0-9]{5,20}$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: "\(instagramScheme)://share?source_application=\(id)")
    }

    /// 붙여넣기 판에 올릴 항목 — 배경 그림 하나
    static func instagramPasteboardItems(png: Data) -> [[String: Any]] { [[instagramBackgroundKey: png]] }

    /// Info.plist 의 빌드 값 — 비었거나 치환되지 않은 `$(…)` 면 빈 값(그 기능은 꺼짐)
    static func buildValue(_ raw: Any?) -> String {
        guard let s = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty, !s.contains("$(") else { return "" }
        return s
    }
}

/// 이 빌드의 공유 키(Info.plist ← project.yml 빌드 설정). 둘 다 앱에 실리는 공개 값이다
enum BqShareConfig {
    static let kakaoKey = ShareKit.buildValue(Bundle.main.object(forInfoDictionaryKey: "KAKAO_NATIVE_APP_KEY"))
    static let metaAppId = ShareKit.buildValue(Bundle.main.object(forInfoDictionaryKey: "META_APP_ID"))
}

/// 카카오톡 「앱에서 열기」로 들어온 실행 값 — `kakao{네이티브 앱 키}://kakaolink?path=<앱 경로>`.
/// 받은 path 는 안드로이드 InstallReferralLink.sharedPath 와 같은 허용 목록(공유로 나가는 화면)으로만 연다.
enum KakaoLinkIn {
    static let host = "kakaolink"

    /// 이 빌드의 카카오 실행 스킴인가. 키가 비면 어떤 주소도 받지 않는다
    static func isKakaoLink(_ url: URL, appKey: String) -> Bool {
        !appKey.isEmpty && url.scheme?.lowercased() == "kakao\(appKey)".lowercased() && url.host == host
    }

    /// 열 앱 경로 — 허용되지 않으면 nil
    static func path(from url: URL, appKey: String) -> String? {
        guard isKakaoLink(url, appKey: appKey), url.absoluteString.count <= 1000,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        return sharedPath(items.first { $0.name == "path" }?.value)
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }

    /// 바깥에서 받은 앱 경로를 **공유 화면만** 열도록 거른다 — join·gift·gift-pass·decor-share·goldenbell·/?ref·/?verse·bible·group·shorts
    /// (gift-pass 는 2026-12-19 사용자 결정으로 다시 받는다 — 안드로이드와 같다. 맛보기 /gift-pass/preview 는 웹)
    static func sharedPath(_ raw: String?) -> String? {
        guard let raw, raw.count <= 300, raw.hasPrefix("/"), !raw.hasPrefix("//"), !raw.hasPrefix("/\\") else { return nil }
        let comps = URLComponents(string: raw)
        let path = raw.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
        let q = Dictionary((comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        let ok: Bool
        switch path {
        // 홈은 초대 코드(ref)나 공유된 구절(verse — 그 절 빈칸 퀴즈)이 있을 때만. 안드로이드 InstallReferralLink 와 같다(12-18 검수)
        case "/": ok = ["ref", "verse"].contains { !(q[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        // 영상 쇼츠 공유(/shorts?video=…) — 12-18 전에는 빠져 있어 「앱에서 열기」가 그 영상으로 가지 않았다
        case "/goldenbell", "/group", "/bible", "/shorts": ok = true
        default:
            ok = matches(path, #"^/join/[A-Za-z0-9]{1,32}$"#)
                || matches(path, #"^/gift/[A-Za-z0-9]{1,32}$"#)
                || (matches(path, #"^/gift-pass/[A-Za-z0-9%-]{4,60}$"#) && path != "/gift-pass/preview")
                || matches(path, #"^/decor-share/[a-f0-9]{48}$"#)
                || matches(path, #"^/bible/[0-9]{1,3}$"#)
                || matches(path, #"^/bible/[0-9]{1,3}/[0-9]{1,3}$"#)
                || (path.hasPrefix("/v/") && ShortLink.parse(String(path.dropFirst(3))) != nil)
        }
        return ok ? raw : nil
    }
}
