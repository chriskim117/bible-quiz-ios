import XCTest
@testable import BibleQuizNote

/// 2026-12-19 사용자 결정 — iOS 의 결제·계정·설정을 안드로이드 1.1.55 와 같게(B1~B5, A1·A2·A16·A22).
/// 「App Store 3.1.1 때문에 iOS 에 두지 않는다」로 잠그던 시험을 이 결정으로 바꿨다(docs/mobile/IOS-PARITY-AUDIT-20261219.md).
/// 글자는 안드로이드 원본(nativeui/NativeBillingScreen.kt·NativeBilling.kt·NativeRedeem.kt·Account.kt·SubscribeCta.kt·Help.kt·Login.kt) 그대로다.
final class BillingParityTests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    override func tearDown() {
        G3Stub.reset()
        URLProtocol.unregisterClass(G3Stub.self)
        super.tearDown()
    }

    private func stubClient() -> ApiClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [G3Stub.self]
        return ApiClient(origin: URL(string: "https://g3-stub.invalid")!, session: URLSession(configuration: config), warmPath: nil)
    }

    // MARK: B1 선물권·초대권 코드 등록

    func testRedeemCardCopyMatchesAndroid() {
        XCTAssertEqual(RedeemText.heading, "🎟️ 선물권·초대권 코드 등록")
        XCTAssertEqual(RedeemText.giftHelp, "선물받은 구독 선물권 코드를 넣으면 구독 기간이 더해져요.")
        XCTAssertEqual(RedeemText.inviteHeading, "🎫 초대권 코드")
        XCTAssertEqual(AccountScreenCopy.redeemEntry, "🎟️ 선물권·초대권 코드가 있으세요?")
        // 계정의 입구는 안드로이드처럼 /access(내 이용권의 등록 칸)
        XCTAssertEqual(CommonRoute(path: "/access"), .subscription)
    }

    func testGiftPassLinksOpenInApp() {
        XCTAssertEqual(GardenRouter.action("/gift-pass/ABCD-EFGH-IJKL?ref=T009"), .push(.giftPass(code: "ABCD-EFGH-IJKL", ref: "T009")))
        XCTAssertEqual(GardenRouter.action("/gift-pass/ABCD%2DEFGH%2DIJKL"), .push(.giftPass(code: "ABCD-EFGH-IJKL", ref: nil)))
        XCTAssertEqual(GardenRouter.action("/gift-pass/preview"), .unknown, "맛보기는 웹")
        XCTAssertEqual(AppRoute.of("/gift-pass/ABCD-EFGH-IJKL"), .garden("/gift-pass/ABCD-EFGH-IJKL"))
        XCTAssertEqual(KakaoLinkIn.sharedPath("/gift-pass/ABCD-EFGH-IJKL?ref=T009"), "/gift-pass/ABCD-EFGH-IJKL?ref=T009")
        XCTAssertNil(KakaoLinkIn.sharedPath("/gift-pass/preview"))
    }

    func testAccessOnboardingPointsAtTheField() {
        // 「아래 칸에 넣어 등록해요」 — 칸이 다시 생겨 맞는 말이 됐다. 안드로이드 OnboardingCopy.AccessFirst 와 같은 글자
        let t = OnboardingCopy.text(for: .accessFirst)
        XCTAssertEqual(t?.title, "이용권은 계정에 붙어요")
        XCTAssertEqual(t?.body, "지금 로그인한 계정과 이용권 만료일을 여기서 확인해요. 선물권이나 초대권 코드를 받았다면 아래 칸에 넣어 등록해요.")
    }

    // MARK: B2 결제 내역·영수증·환불

    func testBillingRoutesAndEntries() {
        XCTAssertEqual(CommonRoute(path: "/settings/billing"), .billing(refunds: false))
        XCTAssertEqual(CommonRoute(path: "/settings/billing#refunds"), .billing(refunds: true))
        XCTAssertEqual(AccountScreenCopy.billingHint, "결제 내역·영수증·문의 내역·고객지원")
        XCTAssertEqual(AccountScreenCopy.billingHistory, "결제 내역 · 영수증")
        XCTAssertEqual(AccountScreenCopy.refunds, "환불 신청·처리 내역")
        XCTAssertEqual(StoreCopy.accessLinks.map { $0.0 }, ["로그인 · 연결된 계정 확인", "기존 결제 내역 확인", "결제 오류 · 계정 복구 · 삭제 문의", "퀴즈로 돌아가기"])
        XCTAssertEqual(StoreCopy.accessLinks.map { $0.1 }, ["/login", "/settings/billing", "/support", "/"])
        XCTAssertEqual(CommonRoute(path: "/login"), .login(deleted: false))
        XCTAssertNil(CommonRoute(path: "/"), "퀴즈로 돌아가기는 홈 탭으로 연다")
    }

    func testBillingTextMatchesAndroid() {
        XCTAssertEqual(BillingText.money(6900), "₩6,900")
        XCTAssertEqual(BillingText.money(49000), "₩49,000")
        XCTAssertEqual(BillingText.date(nil), "-")
        XCTAssertEqual(BillingText.status("paid"), "결제 완료")
        XCTAssertEqual(BillingText.status("weird"), "결제 상태 확인 필요")
        XCTAssertEqual(BillingText.refundStatus("review_required"), "확인 중 · 아직 완료되지 않았어요")
        XCTAssertEqual(BillingText.refundStatus("x"), "처리 상태 확인 필요")
        let order = BillingOrder(id: "o1", merchantUid: "BQ-1", label: "베이직 월간", amount: 6900, status: "paid", provider: "portone", createdAt: "2026-12-01T03:00:00Z")
        XCTAssertEqual(BillingText.orderLine(order), "₩6,900 · 2026년 12월 1일 · 결제 완료")
        var labelled = order; labelled.statusLabel = "확인 중"
        XCTAssertEqual(BillingText.orderLine(labelled), "₩6,900 · 2026년 12월 1일 · 확인 중", "서버가 정한 상태 한 줄이 먼저")
        XCTAssertTrue(BillingText.refundable(order))
        var apple = order; apple.provider = "apple"
        XCTAssertFalse(BillingText.refundable(apple), "스토어 결제는 스토어 환불 절차")
        var free = order; free.amount = 0
        XCTAssertFalse(BillingText.refundable(free))
        XCTAssertTrue(BillingText.hasReceipt(order))
        var pending = order; pending.status = "pending"
        XCTAssertFalse(BillingText.hasReceipt(pending))
        XCTAssertTrue(BillingText.reasonValid(" 환불요 "))
        XCTAssertFalse(BillingText.reasonValid("  아 "))
        XCTAssertFalse(BillingText.reasonValid(String(repeating: "가", count: 1001)))
        XCTAssertFalse(BillingText.pageValid(page: 0, count: 0))
        XCTAssertFalse(BillingText.pageValid(page: 2, count: 2))
        XCTAssertTrue(BillingText.pageValid(page: 1, count: 2))
        XCTAssertEqual(BillingText.stopAsk("2026-12-27T00:00:00Z"), "자동 결제를 끌까요? 2026년 12월 27일까지는 그대로 쓸 수 있어요.")
        XCTAssertEqual(BillingText.submitted("R1"), "환불 신청이 접수됐어요. 신청 번호: R1. 아직 환불 완료는 아니에요.")
    }

    func testReceiptPeriodAndPrintParagraphs() throws {
        let json = #"{"orderId":"o1","merchantUid":"BQ-1","productLabel":"선물권 30일","amount":6900,"currency":"KRW","paidAt":"2026-12-01T03:00:00Z","productKind":"gift_pass","giftDays":30,"business":{"name":"성경 퀴즈 노트","representative":"대표","registrationNumber":"000-00-00000","mailOrderNumber":"제2026-0000호","address":"주소","contact":"메일","phone":"전화"},"canResend":true}"#
        let r = try XCTUnwrap(ApiClient.decode(BillingReceipt.self, data(json)))
        XCTAssertEqual(BillingText.period(r), "선물권 기간: 30일 · 받는 사람이 등록할 때 시작")
        let p = ReceiptPrintContent.paragraphs(r)
        XCTAssertEqual(p.first, "성경 퀴즈 노트 영수증")
        XCTAssertEqual(p[1], "선물권 30일")
        XCTAssertEqual(p[2], "결제 금액: ₩6,900 (KRW)")
        XCTAssertTrue(p.last?.hasPrefix("사업자: 성경 퀴즈 노트\n대표: 대표") == true)
        var sub = r; sub.productKind = "subscription"; sub.servicePeriodStart = "2026-12-01T03:00:00Z"; sub.servicePeriodEnd = "2027-01-01T03:00:00Z"
        XCTAssertEqual(BillingText.period(sub), "이용기간: 2026년 12월 1일 ~ 2027년 1월 1일")
    }

    func testCancelLinesBySource() {
        XCTAssertEqual(BillingCancelCopy.lines(source: "apple", status: "active", hasPaymentMethod: false, appleIap: true),
                       ["· " + AccountSubscriptionCopy.appleManage, BillingCancelCopy.appleRefund, BillingCancelCopy.refundTail])
        XCTAssertEqual(BillingCancelCopy.lines(source: "play", status: "canceled", hasPaymentMethod: false, appleIap: true).first,
                       "· Google Play 정기 결제를 해지했어요. \(AccountSubscriptionCopy.playCanceledNote)")
        XCTAssertEqual(BillingCancelCopy.lines(source: nil, status: nil, hasPaymentMethod: nil, appleIap: false).first, BillingCancelCopy.notSold)
        XCTAssertEqual(BillingCancelCopy.lines(source: nil, status: nil, hasPaymentMethod: nil, appleIap: true).first, BillingCancelCopy.appleSell)
        XCTAssertEqual(BillingCancelCopy.lines(source: "billing", status: "active", hasPaymentMethod: true, appleIap: false),
                       [BillingCancelCopy.webRenew1, BillingCancelCopy.webRenew2, BillingCancelCopy.refundTail])
        XCTAssertEqual(BillingCancelCopy.lines(source: "gift_pass", status: "active", hasPaymentMethod: false, appleIap: false).first, BillingCancelCopy.nothingToCancel)
        XCTAssertFalse(BillingCancelCopy.lines(source: nil, status: nil, hasPaymentMethod: nil, appleIap: true).joined().contains("토스페이먼츠"),
                       "iOS 는 토스페이먼츠로 팔지 않는다")
    }

    func testRefundTicketReusesIdForSameContent() {
        let t = RefundTicket()
        let a = t.body(orderId: "o1", reason: " 사유입니다 ", unused: false)
        let b = t.body(orderId: "o1", reason: "사유입니다", unused: false)
        XCTAssertEqual(a["requestId"] as? String, b["requestId"] as? String, "같은 내용 다시 보내기는 같은 신청 번호")
        XCTAssertEqual(a["reason"] as? String, "사유입니다")
        XCTAssertEqual(a["noUsageConfirmed"] as? Bool, false)
        let c = t.body(orderId: "o1", reason: "사유입니다", unused: true)
        XCTAssertNotEqual(a["requestId"] as? String, c["requestId"] as? String, "내용이 바뀌면 새 번호")
        t.clear()
        let d = t.body(orderId: "o1", reason: "사유입니다", unused: true)
        XCTAssertNotEqual(c["requestId"] as? String, d["requestId"] as? String)
    }

    func testSubscriptionParseForBilling() throws {
        XCTAssertNil(BillingHistoryModel.parseSubscription(data(#"{"subscription":null}"#)), "loggedIn 칸이 없으면 받지 않는다")
        let guest = try XCTUnwrap(BillingHistoryModel.parseSubscription(data(#"{"loggedIn":false,"subscription":null}"#)))
        XCTAssertEqual(guest.loggedIn, false)
        XCTAssertNil(BillingHistoryModel.parseSubscription(data(#"{"loggedIn":true,"subscription":{"label":"베이직","status":"active"}}"#)), "autoRenew 가 없으면 받지 않는다")
        let sub = try XCTUnwrap(BillingHistoryModel.parseSubscription(data(#"{"loggedIn":true,"subscription":{"label":"베이직 월간","status":"active","autoRenew":true,"nextChargeAmount":6900,"currentPeriodEnd":"2026-12-27T00:00:00Z"}}"#)))
        XCTAssertEqual(sub.subscription?.nextChargeAmount, 6900)
        XCTAssertNil(BillingHistoryModel.parseOrders(data(#"{"page":0,"pageCount":0,"total":0,"rows":[]}"#)), "쪽 수 0 은 목록을 못 받은 것")
        XCTAssertNotNil(BillingHistoryModel.parseOrders(data(#"{"page":0,"pageCount":1,"total":0,"rows":[]}"#)))
        XCTAssertNotNil(BillingHistoryModel.parseRefunds(data(#"{"page":0,"pageCount":1,"items":[],"openOrderIds":["o1"]}"#)))
        XCTAssertEqual(BillingHistoryModel.receiptPath("a/b"), "/api/payment/orders/a%2Fb/receipt")
    }

    @MainActor
    func testBillingModelLoadsOrdersAndRefunds() async {
        G3Stub.routes["GET /api/subscription"] = [(200, #"{"loggedIn":true,"subscription":{"label":"베이직 월간","status":"active","autoRenew":true,"currentPeriodEnd":"2026-12-27T00:00:00Z","source":"billing"}}"#)]
        G3Stub.routes["GET /api/native/billing/orders"] = [(200, #"{"page":0,"pageCount":1,"total":2,"rows":[{"id":"o1","merchantUid":"BQ-1","label":"베이직 월간","amount":6900,"status":"paid","provider":"portone","createdAt":"2026-12-01T00:00:00Z"},{"id":"o2","merchantUid":"BQ-2","label":"베이직 월간","amount":6900,"status":"paid","provider":"portone","createdAt":"2026-11-01T00:00:00Z"}]}"#)]
        G3Stub.routes["GET /api/refunds"] = [(200, #"{"page":0,"pageCount":1,"items":[{"id":"r1","orderId":"o2","merchantUid":"BQ-2","status":"requested","reason":"사유","createdAt":"2026-12-02T00:00:00Z","updatedAt":"2026-12-02T00:00:00Z"}],"openOrderIds":["o2"]}"#)]
        let model = BillingHistoryModel(api: stubClient())
        await model.load()
        XCTAssertTrue(model.loggedIn)
        XCTAssertFalse(model.loading)
        XCTAssertFalse(model.busy)
        XCTAssertEqual(model.orders?.rows.count, 2)
        XCTAssertEqual(model.refundChoices.map(\.id), ["o1"], "신청 중인 주문은 다시 신청하지 않는다")
        XCTAssertTrue(model.canApply(model.orders!.rows[0]))
        XCTAssertFalse(model.canApply(model.orders!.rows[1]))
    }

    @MainActor
    func testBillingModelGuestAndExpiredSession() async {
        G3Stub.routes["GET /api/subscription"] = [(401, #"{"error":"login"}"#)]
        let model = BillingHistoryModel(api: stubClient())
        await model.load()
        XCTAssertEqual(model.subscription?.loggedIn, false, "401 은 손님으로 — 로그인하러 가기")
        XCTAssertNil(model.orders)
        XCTAssertEqual(G3Stub.count("GET /api/native/billing/orders"), 0, "손님은 주문을 묻지 않는다")
    }

    // MARK: B3 앱 결제가 꺼졌을 때의 안내

    func testWebGuideReplacesButtonWhenSalesOff() {
        XCTAssertEqual(SubscribeGate.webGuide, "구독 회원 기능이에요. 이용권이 있는 계정으로 로그인하면 이 앱에서도 바로 열려요.")
        XCTAssertFalse(SubscribeGate.webGuide.contains("http"), "주소를 적지 않는다")
        XCTAssertEqual(SubscribeGate.slot(checked: false, available: false), .nothing, "묻기 전에는 깜빡이지 않게 비워 둔다")
        XCTAssertEqual(SubscribeGate.slot(checked: true, available: false), .guide)
        XCTAssertEqual(SubscribeGate.slot(checked: true, available: true), .button)
        XCTAssertEqual(HelpText.pathBox(available: false, checked: true, summary: "요약"), .guide, "도움말 구독 길도 같다(안드로이드 Help.kt)")
        XCTAssertEqual(HelpText.pathBox(available: true, checked: true, summary: "요약"), .subscribe("요약"))
        XCTAssertEqual(HelpText.pathBox(available: true, checked: true, summary: nil), .none)
        XCTAssertEqual(HelpText.pathBox(available: false, checked: false, summary: "요약"), .none)
    }

    // MARK: B4 내 선물권은 늘 보인다

    func testMyGiftEmptyStateIsShown() throws {
        let empty = try XCTUnwrap(MyGiftText.parse(data(#"{"loggedIn":true,"giftPasses":[]}"#)))
        XCTAssertTrue(empty.passes.isEmpty)
        XCTAssertEqual(MyGiftText.title, "🎁 내 선물권")
        XCTAssertEqual(MyGiftText.empty, "아직 구매한 선물권이 없어요.", "빈 목록이면 이 문장을 그린다(칸을 숨기지 않는다)")
        XCTAssertEqual(MyGiftText.failed + MyGiftText.retry, "선물권 목록을 불러오지 못했어요. 다시 시도")
    }

    // MARK: B5 서비스·상품 및 가격 안내

    func testBusinessFooterAddsProductsWhenNotConsumptionOnly() {
        XCTAssertEqual(HelpLinks.businessFooter(consumptionOnly: false).first?.1, "서비스·상품 및 가격 안내")
        XCTAssertEqual(HelpLinks.businessFooter(consumptionOnly: false).first?.0, "/products")
        XCTAssertEqual(HelpLinks.businessFooter(consumptionOnly: true).map { $0.0 }, HelpLinks.footer.map { $0.0 })
        XCTAssertEqual(HelpLinks.businessFooter(consumptionOnly: nil).map { $0.0 }, HelpLinks.footer.map { $0.0 }, "옛 서버는 소비 전용으로 본다")
        XCTAssertEqual(CommonRoute(path: "/products"), .subscription, "안드로이드 NativeRoutes 처럼 내 이용권으로")
    }

    // MARK: A1 로그인 차단 안내

    func testBlockNoticeLines() {
        let blocked = LoginOutcome.errorText("blocked")
        let notice = ["period": "2026년 12월 31일까지 이용이 제한돼요.", "reason": "사유: 운영 정책 위반"]
        let lines = LoginCopy.blockLines(message: blocked, notice: notice)
        XCTAssertEqual(lines?.period, "2026년 12월 31일까지 이용이 제한돼요.")
        XCTAssertEqual(lines?.reason, "사유: 운영 정책 위반")
        XCTAssertNil(LoginCopy.blockLines(message: "로그인했어요.", notice: notice), "막힘 안내 뒤에만")
        XCTAssertNil(LoginCopy.blockLines(message: blocked, notice: nil))
        XCTAssertNil(LoginCopy.blockLines(message: blocked, notice: ["period": "기간"]), "두 줄이 다 있어야")
    }

    // MARK: A16 Play 보류·일시중지

    func testPlayHoldHidesSubscribeAndShowsServerSentence() throws {
        let json = #"{"loggedIn":true,"subscription":null,"playHold":{"state":"paused","message":"Google Play 에서 정기 결제를 일시중지했어요."}}"#
        let reply = try XCTUnwrap(AccountSubscriptionReply.parse(data(json)))
        XCTAssertEqual(reply.hold?.message, "Google Play 에서 정기 결제를 일시중지했어요.")
        XCTAssertFalse(AccountSubscriptionCopy.offerSubscribe(reply), "보류 중에는 구독하기를 세우지 않는다(두 번 청구)")
        XCTAssertEqual(AccountSubscriptionCopy.holdTitle(reply.hold!), "Google Play 정기 결제 일시중지됨")
        XCTAssertEqual(AccountSubscriptionCopy.holdTitle(.init(state: "on_hold", message: "x")), "Google Play 정기 결제 보류됨")
        let store = try XCTUnwrap(ApiClient.decode(StoreSubscriptionStatus.self, data(json)))
        XCTAssertNotNil(store.hold, "내 이용권도 보류를 읽는다")
        let blank = try XCTUnwrap(ApiClient.decode(StoreSubscriptionStatus.self, data(#"{"loggedIn":true,"playHold":{"state":"paused","message":" "}}"#)))
        XCTAssertNil(blank.hold, "서버 문장이 없으면 그리지 않는다")
    }

    // MARK: A22 문장

    func testLapsedAccessSentenceMatchesAndroid() {
        XCTAssertEqual(StoreCopy.lapsedAccess, "결제가 안 돼 구독 기능이 잠겨 있어요. 아래 ‘기존 결제 내역 확인’에서 다시 시도 일정을 보고 자동 결제를 끌 수 있어요.")
        XCTAssertTrue(StoreCopy.accessLinks.contains { $0.0 == "기존 결제 내역 확인" }, "가리키는 링크가 화면에 있다")
    }
}
