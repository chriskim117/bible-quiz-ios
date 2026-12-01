import UIKit
import KakaoSDKCommon
import KakaoSDKShare
import KakaoSDKTemplate

// 카카오톡 공유(카카오 iOS SDK 2.30.0, SPM kakao-ios-sdk). SwiftUI 를 들이지 않는다 — SDK 의 Button·Link 가 SwiftUI 이름과 겹친다.
// 키가 비면 SDK 를 깨우지 않는다(ShareKit.channels 가 카카오 길을 세우지 않는다).

@MainActor
enum KakaoShareBridge {
    private static var initializedKey: String?

    private static func initialize(_ key: String) -> Bool {
        guard !key.isEmpty else { return false }
        if initializedKey != key {
            KakaoSDK.initSDK(appKey: key)
            initializedKey = key
        }
        return true
    }

    /// 키가 있고 카카오톡이 깔려 있는가(LSApplicationQueriesSchemes 에 kakaolink)
    static func ready(key: String) -> Bool {
        guard !key.isEmpty, let probe = URL(string: ShareKit.kakaoTalkProbe) else { return false }
        return UIApplication.shared.canOpenURL(probe)
    }

    static func template(_ spec: KakaoFeedSpec) -> FeedTemplate? {
        guard let image = URL(string: spec.imageUrl), let web = URL(string: spec.webUrl) else { return nil }
        let link = KakaoSDKTemplate.Link(webUrl: web, mobileWebUrl: web)
        let content = Content(title: spec.title, imageUrl: image, imageWidth: spec.imageWidth, imageHeight: spec.imageHeight,
                              description: spec.description, link: link)
        let buttons: [KakaoSDKTemplate.Button] = spec.buttons.map { b in
            if let exec = b.execParams {
                // 안드로이드·iOS 같은 실행 값. SDK 가 값을 한 번 인코딩해 이어 붙인다(ShareKit.kakaoExecParams)
                return KakaoSDKTemplate.Button(title: b.label, link: KakaoSDKTemplate.Link(androidExecutionParams: exec, iosExecutionParams: exec))
            }
            let u = b.webUrl.flatMap(URL.init(string:))
            return KakaoSDKTemplate.Button(title: b.label, link: KakaoSDKTemplate.Link(webUrl: u, mobileWebUrl: u))
        }
        return FeedTemplate(content: content, buttons: buttons)
    }

    /// 보내기 — 카카오톡을 열었으면 true. 실패(SDK 오류·카카오톡 못 엶)면 false → 부르는 쪽이 기기 공유 시트로
    static func send(_ spec: KakaoFeedSpec, key: String) async -> Bool {
        guard initialize(key), let t = template(spec) else { return false }
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            ShareApi.shared.shareDefault(templatable: t) { result, error in
                guard error == nil, let url = result?.url else { cont.resume(returning: false); return }
                DispatchQueue.main.async {
                    UIApplication.shared.open(url, options: [:]) { ok in cont.resume(returning: ok) }
                }
            }
        }
    }
}
