import XCTest
@testable import BibleQuizNote

/// 화면 반응 시간(2026-12-15) — 첫 그림을 네트워크에 걸지 않으려고 더한 순수 규칙들
final class LatencyTests: XCTestCase {
    // MARK: 홈 계정 줄 저장본

    func testHomeAccountSnapshotFromUser() {
        XCTAssertEqual(HomeAccountSnapshot.make(nil), HomeAccountSnapshot(nickname: nil), "손님은 「로그인」 줄")
        let named = MeResponse.User(nickname: "베드로")
        XCTAssertEqual(HomeAccountSnapshot.make(named).nickname, "베드로")
        XCTAssertEqual(HomeAccountSnapshot.make(MeResponse.User()).nickname, "성도", "닉네임이 없으면 계정 줄과 같은 「성도」")
    }

    func testHomeAccountSnapshotRoundTrip() throws {
        let snap = HomeAccountSnapshot(nickname: "요한")
        let data = try XCTUnwrap(snap.encoded())
        XCTAssertEqual(HomeAccountSnapshot.decode(data), snap)
        let guest = try XCTUnwrap(HomeAccountSnapshot(nickname: nil).encoded())
        XCTAssertEqual(HomeAccountSnapshot.decode(guest), HomeAccountSnapshot(nickname: nil))
        XCTAssertNil(HomeAccountSnapshot.decode(Data("not json".utf8)))
    }

    func testSnapshotStoreKeepsPerOwner() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("latency-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ScreenSnapshotStore(directory: dir)
        let data = try XCTUnwrap(HomeAccountSnapshot(nickname: "마리아").encoded())
        store.put(owner: "a", key: HomeAccountSnapshot.key, data: data)
        XCTAssertEqual(store.get(owner: "a", key: HomeAccountSnapshot.key).flatMap(HomeAccountSnapshot.decode), HomeAccountSnapshot(nickname: "마리아"))
        XCTAssertNil(store.get(owner: "b", key: HomeAccountSnapshot.key), "다른 사람에게는 보이지 않는다")
    }

    // MARK: 성경 스위치 — 앱 공용 FeatureFlags 값에서

    func testBibleFeaturesFromSharedFlags() {
        let f = BibleFeatures.from(["topics": true, "marks": true, "readingPlan": false, "playBilling": true])
        XCTAssertTrue(f.topicsOn)
        XCTAssertTrue(f.marksOn)
        XCTAssertFalse(f.readingPlanOn)
        XCTAssertFalse(f.listeningOn, "없는 이름은 꺼짐")
        XCTAssertEqual(BibleFeatures.from([:]), BibleFeatures.off)
    }

    // MARK: 정원 탭 복귀 가드

    func testGardenReturnDue() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(GardenReturn.due(loadedAt: nil, changedAt: nil, now: t0), "받은 적이 없으면 받는다")
        XCTAssertFalse(GardenReturn.due(loadedAt: t0, changedAt: nil, now: t0.addingTimeInterval(29)))
        XCTAssertTrue(GardenReturn.due(loadedAt: t0, changedAt: nil, now: t0.addingTimeInterval(30)))
        XCTAssertTrue(GardenReturn.due(loadedAt: t0, changedAt: t0.addingTimeInterval(5), now: t0.addingTimeInterval(10)), "받은 뒤 채점이 있었으면 바로")
        XCTAssertFalse(GardenReturn.due(loadedAt: t0, changedAt: t0.addingTimeInterval(-5), now: t0.addingTimeInterval(10)), "받기 전 채점은 이미 반영됐다")
    }

    // MARK: 홈 배너 그림 자리

    func testBannerImageBoxStaysUnder220() {
        XCTAssertEqual(BannerRules.imageMaxWidth / BannerRules.imageAspect, 220, accuracy: 0.001)
        XCTAssertEqual(BannerRules.imageAspect, 16.0 / 9.0, accuracy: 0.0001)
    }
}
