import Foundation

// 공유 지점마다의 내용 — 기기 공유 시트에는 지금까지 넘기던 값을 그대로, 카카오 카드는 안드로이드 ShareRequest 와 같은 제목·설명·그림

extension BqShareRequest {
    /// 모임 초대 /join/{code} (GroupHomeView)
    static func groupInvite(name: String?, url: String, origin: String) -> BqShareRequest {
        let t = GroupText.inviteText(name)
        return BqShareRequest(subject: t, item: .text("\(t)\n\(url)"), url: url, title: t, description: "함께 말씀을 외우는 모임이에요",
                              imageUrl: ShareKit.appIcon(origin: origin), story: .member)
    }

    /// 릴레이 빈자리 초대 (GroupBoard)
    static func relayInvite(url: String, origin: String) -> BqShareRequest {
        let t = "한 절만 맡아줄래요? 함께 외우고 있어요"
        return BqShareRequest(subject: t, item: .text("\(t)\n\(url)"), url: url, title: t, description: "한 장을 나눠 함께 외워요",
                              imageUrl: ShareKit.appIcon(origin: origin), story: .member)
    }

    /// 말씀 선물 /gift/{code} (GardenResultCards)
    static func verseGift(url: URL, origin: String) -> BqShareRequest {
        BqShareRequest(subject: "말씀 선물", item: .url(url), url: url.absoluteString, title: "말씀 선물이 도착했어요",
                       description: "링크를 눌러 말씀을 받아 보세요", imageUrl: ShareKit.appIcon(origin: origin), story: .member)
    }

    /// 골든벨 /goldenbell?code= (GoldenbellView)
    static func goldenbell(code: String, link: String, origin: String) -> BqShareRequest {
        BqShareRequest(subject: bqCopy("말씀 골든벨에 초대해요"), item: .text(bqCopy("말씀 골든벨에 초대해요") + "\n참여 코드 \(code)\n\(link)"), url: link,
                       title: bqCopy("말씀 골든벨에 초대해요"), description: "참여 코드 \(code)", imageUrl: ShareKit.appIcon(origin: origin), story: .member)
    }

    /// 정원 자랑 /decor-share/{token} (DecorViews)
    static func decor(url: URL, token: String, origin: String) -> BqShareRequest {
        BqShareRequest(subject: "내가 꾸민 정원", item: .url(url), message: "내가 꾸민 정원 구경하러 와요!", url: url.absoluteString,
                       title: "내가 꾸민 정원", description: "내가 꾸민 정원 구경하러 와요!", imageUrl: ShareKit.decorImage(origin: origin, token: token),
                       imageWidth: 1200, imageHeight: 675, story: .member)
    }

    /// 초장 초대 /?ref= (GardenMeadow)
    static func meadowInvite(code: String, url: String, message: String, origin: String) -> BqShareRequest {
        BqShareRequest(subject: "성경 퀴즈 노트", item: .text(message), url: url, title: "함께 말씀을 외워요",
                       description: "성경 퀴즈 노트에서 함께 말씀을 외워요 🌿", imageUrl: ShareKit.appIcon(origin: origin), story: .invite(code))
    }

    /// 구절 카드 「↗ 카드로 건네기」 /v/{절-내 코드} — 안드로이드 LoopUi.kt GiveSection 과 같은 글·제목·그림
    static func verseCard(verseId: Int, reference: String, origin: String, userCode: String? = nil) -> BqShareRequest {
        let url = ShortLink.verseURL(origin: origin, verseId: verseId, userCode: userCode)
        return BqShareRequest(subject: "성경 퀴즈 노트", item: .text("\(reference) — 성경 퀴즈 노트\n\(url)"), url: url,
                              title: "\(reference) — 성경 퀴즈 노트", imageUrl: ShareKit.verseFeedImage(origin: origin, verseId: verseId),
                              imageWidth: 800, imageHeight: 400, story: .verse(verseId))
    }

    /// 말씀 쇼츠 /v/{절-내 코드} (ShortsView) — 카드 그림은 쇼츠 배경(본문 없음). 2026-12-01 말씀 순환 3-1: 장 단위 웹 성경 대신 그 구절 착륙
    static func shorts(_ item: ShortsItem, origin: String, userCode: String? = nil) -> BqShareRequest {
        BqShareRequest(subject: "성경 퀴즈 노트", item: .text(ShortsCopy.shareText(item, origin: origin, userCode: userCode)),
                       url: ShortsCopy.shareURL(item, origin: origin, userCode: userCode), title: "\(item.ref) — 성경 퀴즈 노트",
                       imageUrl: ShareKit.verseFeedImage(origin: origin, verseId: item.verseId), imageWidth: 800, imageHeight: 400,
                       story: .verse(item.verseId))
    }

    /// 영상 쇼츠(ShortsVideoFeedView) — 말씀 쇼츠와 같은 글(구절 위치 + /v/ 링크). 영상 파일은 보내지 않는다(계약 SHORTS-VIDEO §3).
    /// 절이 서비스 역본에 없으면(verseId nil) 앱 첫 화면 주소와 앱 그림
    static func shortsVideo(_ item: ShortsVideoItem, origin: String, userCode: String? = nil) -> BqShareRequest {
        let text = ShortsVideoCopy.shareText(item, origin: origin, userCode: userCode)
        let url = ShortsVideoCopy.shareURL(item, origin: origin, userCode: userCode)
        guard let v = item.verseId else {
            return BqShareRequest(subject: "성경 퀴즈 노트", item: .text(text), url: url, title: "\(item.ref) — 성경 퀴즈 노트",
                                  imageUrl: ShareKit.appIcon(origin: origin))
        }
        return BqShareRequest(subject: "성경 퀴즈 노트", item: .text(text), url: url, title: "\(item.ref) — 성경 퀴즈 노트",
                              imageUrl: ShareKit.verseFeedImage(origin: origin, verseId: v), imageWidth: 800, imageHeight: 400,
                              story: .verse(v))
    }
}
