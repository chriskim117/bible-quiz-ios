import XCTest
@testable import BibleQuizNote

/// 오늘의 퀴즈 시각·알림 종류 — 서버 app/api/notify/daily-quiz·app/api/notify/kinds 계약과 안드로이드 SettingsScreen.kt 의 문장·규칙.
@MainActor
final class NotifySettingsTests: XCTestCase {
    final class Fake {
        var calls: [(method: String, path: String, body: [String: Any]?)] = []
        var replies: [String: ApiResult] = [:]
        var client: NotifyClient {
            NotifyClient(
                get: { path in
                    await MainActor.run {
                        self.calls.append(("GET", path, nil))
                        return self.replies["GET \(path)"] ?? .network(message: NetworkMessages.offline)
                    }
                },
                put: { path, body in
                    await MainActor.run {
                        self.calls.append(("PUT", path, body))
                        return self.replies["PUT \(path)"] ?? .network(message: NetworkMessages.offline)
                    }
                }
            )
        }
    }

    private func ok(_ json: String) -> ApiResult { .ok(status: 200, data: Data(json.utf8)) }

    // ── 응답 해석 ──

    func testDailyDecodesAndIgnoresUnknown() throws {
        let json = #"{"ok":true,"enabled":true,"hour":21,"minute":45,"pushReady":true,"future":1}"#
        let v = try JSONDecoder().decode(DailyQuiz.self, from: Data(json.utf8))
        XCTAssertEqual(v, DailyQuiz(enabled: true, hour: 21, minute: 45, pushReady: true))
    }

    func testDailyMissingFieldsUseServerDefault() throws {
        // 세션이 없을 때 서버 DEFAULT 와 같다: 꺼짐·8시 0분·pushReady false
        let v = try JSONDecoder().decode(DailyQuiz.self, from: Data("{}".utf8))
        XCTAssertEqual(v, DailyQuiz(enabled: false, hour: 8, minute: 0, pushReady: false))
    }

    func testDailyBodyHasNoPushReady() {
        let b = DailyQuiz(enabled: true, hour: 7, minute: 30, pushReady: true).body
        XCTAssertEqual(Set(b.keys), ["enabled", "hour", "minute"])
        XCTAssertEqual(b["hour"] as? Int, 7)
        XCTAssertEqual(b["minute"] as? Int, 30)
        XCTAssertEqual(b["enabled"] as? Bool, true)
    }

    func testKindsDecodeDefaultsOnAndIgnoresUnknown() throws {
        XCTAssertEqual(try JSONDecoder().decode(NotifyKinds.self, from: Data("{}".utf8)), NotifyKinds(reviewReminder: true, groupNews: true))
        let v = try JSONDecoder().decode(NotifyKinds.self, from: Data(#"{"ok":true,"reviewReminder":false,"groupNews":true,"x":0}"#.utf8))
        XCTAssertEqual(v, NotifyKinds(reviewReminder: false, groupNews: true))
        XCTAssertEqual(Set(v.body.keys), ["reviewReminder", "groupNews"])
    }

    // ── 시각 규칙·문장 ──

    func testTimeValidationMatchesServerSchema() {
        XCTAssertEqual(DailyQuizTime.hours, Array(0...23))
        XCTAssertEqual(DailyQuizTime.minutes, [0, 15, 30, 45])
        XCTAssertTrue(DailyQuizTime.isValid(hour: 0, minute: 0))
        XCTAssertTrue(DailyQuizTime.isValid(hour: 23, minute: 45))
        XCTAssertFalse(DailyQuizTime.isValid(hour: 24, minute: 0))
        XCTAssertFalse(DailyQuizTime.isValid(hour: -1, minute: 0))
        XCTAssertFalse(DailyQuizTime.isValid(hour: 8, minute: 10))
        XCTAssertFalse(DailyQuizTime.isValid(hour: 8, minute: 60))
    }

    func testLabelsMatchAndroid() {
        XCTAssertEqual(DailyQuizTime.label(hour: 0, minute: 0), "오전 12시 00분")
        XCTAssertEqual(DailyQuizTime.label(hour: 8, minute: 0), "오전 8시 00분")
        XCTAssertEqual(DailyQuizTime.label(hour: 12, minute: 15), "오후 12시 15분")
        XCTAssertEqual(DailyQuizTime.label(hour: 21, minute: 45), "오후 9시 45분")
        XCTAssertEqual(DailyQuizTime.hourLabel(13), "오후 1시")
        XCTAssertEqual(DailyQuizTime.minuteLabel(0), "00분")
    }

    func testCopyMatchesWebAndAndroid() {
        // lib/notify-kinds-copy.ts 와 같다
        XCTAssertEqual(NotifyCopy.reviewTitle, "정원 소식")
        XCTAssertEqual(NotifyCopy.reviewBody, "물 줄 말씀 알림, 주간 정원 브리핑, 새벽 물주기 연속 지키기, 큰 절기 시작")
        XCTAssertEqual(NotifyCopy.groupTitle, "모임·친구 소식")
        XCTAssertEqual(NotifyCopy.groupBody, "암송 부탁, 내 암송을 들어줌, 모임·골든벨 시작, 초장 소식")
        XCTAssertEqual(NotifyCopy.dailyStatus(enabled: true, saving: true), "매일 받기 · 저장 중…")
        XCTAssertEqual(NotifyCopy.dailyStatus(enabled: false, saving: false), "받지 않기")
        XCTAssertEqual(NotifyCopy.kindSaved("정원 소식", on: false), "정원 소식을 받지 않도록 저장했어요.")
        XCTAssertEqual(NotifyCopy.kindSaved("모임·친구 소식", on: true), "모임·친구 소식을 받도록 저장했어요.")
    }

    // ── 저장 흐름 ──

    func testDailyLoadFailureThenRetry() async {
        let f = Fake()
        let c = DailyQuizController(client: f.client)
        await c.load()
        XCTAssertTrue(c.ui.failed)
        XCTAssertNil(c.ui.value)
        f.replies["GET /api/notify/daily-quiz"] = ok(#"{"enabled":false,"hour":8,"minute":0,"pushReady":false}"#)
        await c.load()
        XCTAssertFalse(c.ui.failed)
        XCTAssertEqual(c.ui.value, DailyQuiz())
    }

    func testDailySaveSendsPutAndUsesServerReply() async {
        let f = Fake()
        f.replies["GET /api/notify/daily-quiz"] = ok(#"{"enabled":false,"hour":8,"minute":0,"pushReady":false}"#)
        f.replies["PUT /api/notify/daily-quiz"] = ok(#"{"ok":true,"enabled":true,"hour":7,"minute":15,"pushReady":true}"#)
        let c = DailyQuizController(client: f.client)
        await c.load()
        await c.save(DailyQuiz(enabled: true, hour: 7, minute: 15, pushReady: false))
        let put = f.calls.last!
        XCTAssertEqual(put.method, "PUT")
        XCTAssertEqual(put.path, "/api/notify/daily-quiz")
        XCTAssertEqual(put.body?["minute"] as? Int, 15)
        XCTAssertEqual(c.ui.value, DailyQuiz(enabled: true, hour: 7, minute: 15, pushReady: true))
        XCTAssertEqual(c.ui.notice, "받을 시간을 저장했어요.")
        XCTAssertFalse(c.ui.saving)
    }

    func testDailySaveFailureRevertsAndOffNotice() async {
        let f = Fake()
        f.replies["GET /api/notify/daily-quiz"] = ok(#"{"enabled":true,"hour":9,"minute":30,"pushReady":true}"#)
        let c = DailyQuizController(client: f.client)
        await c.load()
        await c.save(DailyQuiz(enabled: true, hour: 10, minute: 30, pushReady: true))
        XCTAssertEqual(c.ui.value, DailyQuiz(enabled: true, hour: 9, minute: 30, pushReady: true))
        XCTAssertEqual(c.ui.notice, "저장하지 못했어요. 기존 설정을 유지했으니 다시 시도해 주세요.")
        f.replies["PUT /api/notify/daily-quiz"] = ok(#"{"ok":true,"enabled":false,"hour":9,"minute":30,"pushReady":true}"#)
        await c.save(DailyQuiz(enabled: false, hour: 9, minute: 30, pushReady: true))
        XCTAssertEqual(c.ui.notice, "오늘의 퀴즈를 받지 않도록 저장했어요.")
    }

    func testDailyInvalidTimeIsNotSent() async {
        let f = Fake()
        f.replies["GET /api/notify/daily-quiz"] = ok(#"{"enabled":true,"hour":8,"minute":0,"pushReady":true}"#)
        let c = DailyQuizController(client: f.client)
        await c.load()
        await c.save(DailyQuiz(enabled: true, hour: 8, minute: 10))
        await c.save(DailyQuiz(enabled: true, hour: 24, minute: 0))
        XCTAssertFalse(f.calls.contains { $0.method == "PUT" })
        XCTAssertEqual(c.ui.value?.minute, 0)
    }

    func testKindsSaveAndRevert() async {
        let f = Fake()
        f.replies["GET /api/notify/kinds"] = ok(#"{"reviewReminder":true,"groupNews":true}"#)
        let c = NotifyKindsController(client: f.client)
        await c.load()
        XCTAssertEqual(c.ui.value, NotifyKinds())
        // 실패 → 되돌림
        await c.save(NotifyKinds(reviewReminder: false, groupNews: true), changedTitle: NotifyCopy.reviewTitle, on: false)
        XCTAssertEqual(c.ui.value, NotifyKinds())
        XCTAssertEqual(c.ui.notice, NotifyCopy.saveFailed)
        // 성공 → 서버 응답
        f.replies["PUT /api/notify/kinds"] = ok(#"{"ok":true,"reviewReminder":true,"groupNews":false}"#)
        await c.save(NotifyKinds(reviewReminder: true, groupNews: false), changedTitle: NotifyCopy.groupTitle, on: false)
        XCTAssertEqual(c.ui.value, NotifyKinds(reviewReminder: true, groupNews: false))
        XCTAssertEqual(c.ui.notice, "모임·친구 소식을 받지 않도록 저장했어요.")
        XCTAssertEqual(f.calls.last?.body?["groupNews"] as? Bool, false)
    }

    func testKindsLoadFailure() async {
        let c = NotifyKindsController(client: Fake().client)
        await c.load()
        XCTAssertTrue(c.ui.failed)
        XCTAssertNil(c.ui.value)
    }
}
