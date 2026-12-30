#!/usr/bin/env python3
"""App Store Connect 출시 단계(2026-12-13) — 상태 읽기 · 제출 준비 · 심사 제출. 키 값은 출력하지 않는다.

MODE=status   앱 버전(상태·연결 빌드)·최근 빌드(처리 상태)·심사 제출 묶음을 읽는다(쓰기 없음)
MODE=prepare  VERSION(예 1.1.33)의 iOS 버전을 찾거나 만들고(수정 가능한 상태일 때만), BUILD(빌드 번호)를 붙이고,
              WHATS_NEW(새 기능 문구, ko)를 넣고, 출시 방식을 RELEASE_TYPE(기본 AFTER_APPROVAL — 승인 즉시 공개)로 둔다
              KEYWORDS(ko 키워드, 쉼표 구분 100자 이하)·APP_NAME(ko 앱 이름 30자 이하)도 주면 같이 넣는다(2026-12-15)
              STORE_LISTING=yes 면 store/ko/ 의 설명(description.txt)·프로모션 텍스트(promotional.txt)·
              6.9인치 스크린샷(screenshots/*.jpg, 이름순)으로 바꾼다 — 스크린샷은 기존 것을 지우고 순서대로 다시 올린다(2026-12-15)
MODE=cancel   심사에 낸 묶음(WAITING_FOR_REVIEW)을 거둔다 — 새 빌드로 다시 내기 전(버전은 DEVELOPER_REJECTED 로 고칠 수 있게 된다, 12-18)
MODE=submit   그 버전을 심사에 제출한다(심사 제출 묶음 → 항목 → submitted=true). 이미 심사 중이면 아무것도 안 한다
"""
import glob, hashlib, json, os, sys, time, urllib.request, urllib.error
import jwt  # PyJWT

APP_ID = os.environ.get("ASC_APP_ID", "6841855553")
MODE = os.environ.get("MODE", "status")
VERSION = os.environ.get("VERSION", "").strip()
BUILD = os.environ.get("BUILD", "").strip()
WHATS_NEW = os.environ.get("WHATS_NEW", "").strip()
KEYWORDS = os.environ.get("KEYWORDS", "").strip()
APP_NAME = os.environ.get("APP_NAME", "").strip()
SUBTITLE = os.environ.get("SUBTITLE", "").strip()
STORE_LISTING = os.environ.get("STORE_LISTING", "").strip() == "yes"
STORE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "store", "ko")
# 6.9인치(1320×2868)는 ASC API 에서 APP_IPHONE_67 묶음으로 올린다 — 6.9 전용 값은 API 에 없다
SHOT_TYPE = os.environ.get("SHOT_TYPE", "APP_IPHONE_67").strip()
RELEASE_TYPE = os.environ.get("RELEASE_TYPE", "AFTER_APPROVAL").strip()
# 심사 메모의 데모 계정 경로를 「로그인」 제목 길게 누르기로 바꾼다(1.1.36~, 2026-12-15 — 「결제 심사용 로그인」 줄을 화면에서 없앴다)
# 운영 스위치·앱 안 웹 화면을 심사 메모 끝에 밝혀 적는다(1.2.11~, 애플 2.5.19 — 문서에 없는 기능 금지). 이미 있으면 그대로 둔다
REVIEW_NOTE_OPS = os.environ.get("REVIEW_NOTE_OPS", "").strip() == "yes"
OPS_NOTE_TITLE = "Operational switches (since 1.2.11):"
OPS_NOTE = OPS_NOTE_TITLE + (
    " during an outage we can temporarily pause an individual feature that is already in this build (for example shorts, groups or narration) from our server; "
    "the screen then shows \"잠시 쉬고 있어요\" (temporarily paused), or the related button or home card is hidden. "
    "Some content screens can also be shown as our own website (play.biblequiznote.com) inside the app, and home cards and short texts can be updated from our server. "
    "No executable code is downloaded and no feature is hidden from review: all switches are on (nothing is paused) during review.")
REVIEW_PATH_HOLD = os.environ.get("REVIEW_PATH_HOLD", "").strip() == "yes"
# 옛 문장 → 새 문장. 옛 문장이 메모에 정확히 하나씩 있어야만 바꾼다 — 없으면 아무것도 고치지 않고 멈춘다(사람이 확인)
REVIEW_PATH_SWAPS = [
    ("로그인 화면 맨 아래 회색 링크 「결제 심사용 로그인」", "로그인 화면 맨 위 「로그인」 제목을 1초쯤 길게 누르기"),
    ('on the sign-in screen, tap the gray link "결제 심사용 로그인" (Review sign-in) at the bottom',
     'on the sign-in screen, touch and hold the "로그인" (Sign in) title at the top for about 1 second'),
]
key = os.environ["ASC_KEY_P8"].replace("\\n", "\n")


def token():
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": int(time.time()), "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


def call(method, path, body=None, ok_missing=False):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, data=data, method=method,
                                 headers={"Authorization": f"Bearer {token()}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        txt = e.read().decode()[:1500]
        if ok_missing and e.code == 404:
            return None
        print(f"! {method} {path} → HTTP {e.code} {txt}")
        sys.exit(1)


EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
IN_REVIEW = {"WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE", "PROCESSING_FOR_APP_STORE", "PENDING_APPLE_RELEASE"}


def versions():
    r = call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS&limit=10&include=build&fields[builds]=version,processingState,uploadedDate")
    builds = {b["id"]: b["attributes"] for b in r.get("included", []) if b["type"] == "builds"}
    out = []
    for v in r["data"]:
        a = v["attributes"]
        bid = ((v.get("relationships", {}).get("build") or {}).get("data") or {}).get("id")
        out.append({"id": v["id"], "버전": a.get("versionString"), "상태": a.get("appStoreState") or a.get("appVersionState"),
                    "출시 방식": a.get("releaseType"), "빌드": builds.get(bid, {}).get("version") if bid else None})
    return out


def find_build(number):
    r = call("GET", f"/v1/builds?filter[app]={APP_ID}&filter[version]={number}&filter[preReleaseVersion.version]={VERSION}&limit=5"
                    f"&fields[builds]=version,processingState,expired,uploadedDate")
    for b in r["data"]:
        return b["id"], b["attributes"]
    return None, None


def status():
    out = {"버전": versions()}
    r = call("GET", f"/v1/builds?filter[app]={APP_ID}&sort=-uploadedDate&limit=6&include=preReleaseVersion&fields[builds]=version,processingState,uploadedDate,expired&fields[preReleaseVersions]=version")
    pre = {p["id"]: p["attributes"]["version"] for p in r.get("included", []) if p["type"] == "preReleaseVersions"}
    out["최근 빌드"] = [{"판": pre.get(((b.get("relationships", {}).get("preReleaseVersion") or {}).get("data") or {}).get("id")),
                     "빌드": b["attributes"]["version"], "처리": b["attributes"]["processingState"], "만료": b["attributes"]["expired"],
                     "올림": b["attributes"]["uploadedDate"]} for b in r["data"]]
    # 판마다 화면 크기별 스크린샷 묶음(스토어가 어느 묶음을 보이는지 가르는 데 쓴다 — 12-24: 6.9 는 새것인데 6.3 묶음이 옛것으로 남아 있었다)
    shots = {}
    for v in out["버전"][:3]:
        for l in call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations?limit=20")["data"]:
            sets = call("GET", f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets?limit=20&include=appScreenshots&fields[appScreenshots]=fileName,imageAsset")
            names = {x["id"]: (x["attributes"].get("fileName"), (x["attributes"].get("imageAsset") or {}).get("width"), (x["attributes"].get("imageAsset") or {}).get("height")) for x in sets.get("included", [])}
            shots[f"{v['버전']} {l['attributes']['locale']}"] = {x["attributes"]["screenshotDisplayType"]: [list(names.get(d["id"], (d["id"],))) for d in ((x.get("relationships", {}).get("appScreenshots") or {}).get("data") or [])] for x in sets["data"]}
    out["스크린샷 묶음"] = shots
    s = call("GET", f"/v1/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS&limit=5", ok_missing=True)
    if s:
        out["심사 제출 묶음"] = [{"id": x["id"], "상태": x["attributes"].get("state"), "제출": x["attributes"].get("submittedDate")} for x in s["data"]]
    print(json.dumps(out, ensure_ascii=False, indent=2))


def version_for(create):
    for v in versions():
        if v["버전"] == VERSION:
            return v
    if not create:
        return None
    # 아직 내지 않은(거둔) 판이 남아 있으면 Apple 은 새 판을 만들지 못하게 한다 — 그 판의 번호를 바꿔 쓴다(12-23: 1.1.45 → 1.2.1)
    for v in versions():
        if v["상태"] in EDITABLE:
            call("PATCH", f"/v1/appStoreVersions/{v['id']}", {"data": {"type": "appStoreVersions", "id": v["id"], "attributes": {"versionString": VERSION}}})
            print(f"버전 {v['버전']} → {VERSION} 번호 바꿈")
            return {**v, "버전": VERSION}
    r = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": VERSION, "releaseType": RELEASE_TYPE},
                                                        "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})
    print(f"버전 {VERSION} 만듦")
    return {"id": r["data"]["id"], "버전": VERSION, "상태": "PREPARE_FOR_SUBMISSION"}


def prepare():
    if not VERSION or not BUILD:
        sys.exit("VERSION·BUILD 가 필요하다")
    if len(KEYWORDS) > 100:
        sys.exit(f"키워드 {len(KEYWORDS)}자 — 100자 이하만")
    if len(APP_NAME) > 30:
        sys.exit(f"앱 이름 {len(APP_NAME)}자 — 30자 이하만")
    if len(SUBTITLE) > 30:
        sys.exit(f"부제 {len(SUBTITLE)}자 — 30자 이하만")
    v = version_for(create=True)
    if v["상태"] not in EDITABLE:
        sys.exit(f"버전 {VERSION} 상태 {v['상태']} — 고칠 수 없는 상태라 멈춘다")
    bid, b = find_build(BUILD)
    if not bid:
        sys.exit(f"빌드 {VERSION}({BUILD}) 를 찾지 못했다 — TestFlight 업로드·처리를 기다린다")
    if b["processingState"] != "VALID" or b.get("expired"):
        sys.exit(f"빌드 {BUILD} 처리 상태 {b['processingState']} 만료 {b.get('expired')} — 처리가 끝나면 다시")
    call("PATCH", f"/v1/appStoreVersions/{v['id']}/relationships/build", {"data": {"type": "builds", "id": bid}})
    call("PATCH", f"/v1/appStoreVersions/{v['id']}", {"data": {"type": "appStoreVersions", "id": v["id"], "attributes": {"releaseType": RELEASE_TYPE}}})
    print(f"빌드 {BUILD} 연결·출시 방식 {RELEASE_TYPE}")
    # 수출 규정(암호화) — 빌드에 아직 답이 없으면 「표준 암호화만 사용(면제)」. Info.plist ITSAppUsesNonExemptEncryption=NO 면 이미 답이 있다
    battr = call("GET", f"/v1/builds/{bid}?fields[builds]=usesNonExemptEncryption")["data"]["attributes"]
    if battr.get("usesNonExemptEncryption") is None:
        call("PATCH", f"/v1/builds/{bid}", {"data": {"type": "builds", "id": bid, "attributes": {"usesNonExemptEncryption": False}}})
        print("수출 규정: 면제(표준 암호화만)")
    if WHATS_NEW or KEYWORDS:
        locs = call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations?limit=20")["data"]
        targets = [l for l in locs if l["attributes"]["locale"].startswith("ko")] or locs
        attrs = {k: val for k, val in (("whatsNew", WHATS_NEW), ("keywords", KEYWORDS)) if val}
        for l in targets:
            call("PATCH", f"/v1/appStoreVersionLocalizations/{l['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": l["id"], "attributes": attrs}})
            print(f"{'·'.join(attrs)} 넣음({l['attributes']['locale']})")
    if REVIEW_PATH_HOLD:
        swap_review_path(v["id"])
    if REVIEW_NOTE_OPS:
        add_ops_note(v["id"])
    if STORE_LISTING:
        store_listing(v["id"])
    if APP_NAME or SUBTITLE:
        # 이름·부제는 버전이 아니라 앱 정보(appInfo)에 있다 — 출시 중인 것 말고 고칠 수 있는(새 버전에 딸린) 것에만
        infos = call("GET", f"/v1/apps/{APP_ID}/appInfos?limit=5")["data"]
        live = {"READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "REMOVED_FROM_SALE", "DEVELOPER_REMOVED_FROM_SALE"}
        editable = [i for i in infos if (i["attributes"].get("appStoreState") or i["attributes"].get("state")) not in live]
        if not editable:
            sys.exit("고칠 수 있는 앱 정보가 없다 — 이름은 새 버전이 「제출 준비 중」일 때만 바뀐다")
        ilocs = call("GET", f"/v1/appInfos/{editable[0]['id']}/appInfoLocalizations?limit=20")["data"]
        for l in [l for l in ilocs if l["attributes"]["locale"].startswith("ko")] or ilocs:
            attrs = {k: val for k, val in (("name", APP_NAME), ("subtitle", SUBTITLE)) if val}
            call("PATCH", f"/v1/appInfoLocalizations/{l['id']}", {"data": {"type": "appInfoLocalizations", "id": l["id"], "attributes": attrs}})
            for k, val in attrs.items():
                print(f"{'앱 이름' if k == 'name' else '부제'} 「{l['attributes'].get(k)}」 → 「{val}」({l['attributes']['locale']})")
    locs = call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations?limit=20")["data"]
    for l in locs:
        a = l["attributes"]
        print(json.dumps({"locale": a["locale"], "keywords": a.get("keywords"), "whatsNew": a.get("whatsNew")}, ensure_ascii=False))
    status()


def read_text(name, limit):
    t = open(os.path.join(STORE_DIR, name), encoding="utf-8").read().strip()
    if not t or len(t) > limit:
        sys.exit(f"{name} {len(t)}자 — 1~{limit}자만")
    return t


def upload_screenshot(set_id, path):
    data = open(path, "rb").read()
    r = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots", "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
                                                     "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})
    sid = r["data"]["id"]
    for op in r["data"]["attributes"]["uploadOperations"]:
        part = data[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=part, method=op["method"], headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
        with urllib.request.urlopen(req, timeout=120) as resp:
            resp.read()
    call("PATCH", f"/v1/appScreenshots/{sid}", {"data": {"type": "appScreenshots", "id": sid,
                                                         "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    return sid


def store_listing(vid):
    desc = read_text("description.txt", 4000)
    promo = read_text("promotional.txt", 170)
    shots = sorted(glob.glob(os.path.join(STORE_DIR, "screenshots", "*.jpg")) + glob.glob(os.path.join(STORE_DIR, "screenshots", "*.png")))
    if not 1 <= len(shots) <= 10:
        sys.exit(f"스크린샷 {len(shots)}장 — 1~10장만")
    for bad in ("Google Play", "Play 스토어", "Android", "안드로이드"):
        if bad in desc or bad in promo:
            sys.exit(f"설명에 「{bad}」 — 애플은 다른 플랫폼 이름을 거절한다(2.3.10)")
    locs = call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations?limit=20")["data"]
    targets = [l for l in locs if l["attributes"]["locale"].startswith("ko")]
    if not targets:
        sys.exit("한국어 현지화가 없다")
    for l in targets:
        call("PATCH", f"/v1/appStoreVersionLocalizations/{l['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": l["id"],
                                                                               "attributes": {"description": desc, "promotionalText": promo}}})
        print(f"설명 {len(desc)}자·프로모션 텍스트 {len(promo)}자 넣음({l['attributes']['locale']})")
        sets = call("GET", f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets?limit=20")["data"]
        cur = [x for x in sets if x["attributes"]["screenshotDisplayType"] == SHOT_TYPE]
        # 다른 아이폰 크기 묶음은 지운다 — 남아 있으면 스토어가 그 크기 기기·웹에 옛 그림을 보인다
        # (12-24: 6.3인치 APP_IPHONE_61 에 12-07 의 6장이 남아 Play 와 달랐다). 지우면 애플이 6.9인치 것을 줄여 쓴다.
        for other in sets:
            t = other["attributes"]["screenshotDisplayType"]
            if t != SHOT_TYPE and t.startswith("APP_IPHONE_"):
                call("DELETE", f"/v1/appScreenshotSets/{other['id']}")
                print(f"다른 크기 묶음 {t} 지움")
        if cur:
            set_id = cur[0]["id"]
            for old in call("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots?limit=20")["data"]:
                call("DELETE", f"/v1/appScreenshots/{old['id']}")
            print(f"기존 {SHOT_TYPE} 스크린샷 지움")
        else:
            set_id = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": SHOT_TYPE},
                                                                     "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": l["id"]}}}}})["data"]["id"]
        ids = [upload_screenshot(set_id, p) for p in shots]
        call("PATCH", f"/v1/appScreenshotSets/{set_id}/relationships/appScreenshots", {"data": [{"type": "appScreenshots", "id": i} for i in ids]})
        # 애플이 처리를 끝낼 때까지 본다 — 실패면 멈춘다
        for _ in range(40):
            got = call("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots?limit=20")["data"]
            states = [(g["attributes"].get("assetDeliveryState") or {}).get("state") for g in got]
            if any(st == "FAILED" for st in states):
                sys.exit(f"스크린샷 처리 실패: {[(g['attributes']['fileName'], (g['attributes'].get('assetDeliveryState') or {}).get('errors')) for g in got]}")
            if len(got) == len(ids) and all(st == "COMPLETE" for st in states):
                break
            time.sleep(6)
        else:
            sys.exit(f"스크린샷 처리가 끝나지 않았다: {states}")
        order = [g["attributes"]["fileName"] for g in got]
        if order != [os.path.basename(p) for p in shots]:
            sys.exit(f"스크린샷 순서가 다르다: {order}")
        print(f"스크린샷 {len(ids)}장 올림·처리 끝·순서 확인: {order}")
        left = [x["attributes"]["screenshotDisplayType"] for x in call("GET", f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets?limit=20")["data"]]
        if [t for t in left if t.startswith("APP_IPHONE_") and t != SHOT_TYPE]:
            sys.exit(f"다른 아이폰 크기 묶음이 남았다: {left}")
        print(f"남은 묶음: {left}")


def review_notes(vid):
    r = call("GET", f"/v1/appStoreVersions/{vid}/appStoreReviewDetail", ok_missing=True)
    d = (r or {}).get("data")
    return (d["id"], d["attributes"].get("notes") or "") if d else (None, None)


def add_ops_note(vid):
    rid, notes = review_notes(vid)
    if not rid:
        sys.exit("이 버전에 심사 정보(App Review Information)가 아직 없다 — ASC 화면에서 한 번 열어 이전 값을 채운 뒤 다시")
    if OPS_NOTE_TITLE in notes:
        print("심사 메모: 운영 스위치 문단이 이미 있다"); return
    new = (notes.rstrip() + "\n\n" + OPS_NOTE).strip()
    if len(new) > 4000:
        sys.exit(f"심사 메모가 {len(new)}자 — 4000자를 넘는다. 고치지 않고 멈춘다")
    call("PATCH", f"/v1/appStoreReviewDetails/{rid}", {"data": {"type": "appStoreReviewDetails", "id": rid, "attributes": {"notes": new}}})
    if review_notes(vid)[1].strip() != new:
        sys.exit("심사 메모를 다시 읽었더니 보낸 값과 다르다 — 멈춘다")
    print(f"심사 메모: 운영 스위치 문단을 더함({len(notes)}자 → {len(new)}자, 다시 읽어 확인)")


def swap_review_path(vid):
    rid, notes = review_notes(vid)
    if not rid:
        sys.exit("이 버전에 심사 정보(App Review Information)가 아직 없다 — ASC 화면에서 한 번 열어 이전 값을 채운 뒤 다시")
    new = notes
    # 메모에 있는 옛 문장만 바꾼다(12-15 실측: ASC 메모엔 영문 경로 문장만 있었다). 같은 문장이 둘 이상이면 멈춘다
    for old, rep_ in REVIEW_PATH_SWAPS:
        if new.count(old) > 1:
            sys.exit(f"옛 경로 문장이 {new.count(old)}개 — 고치지 않고 멈춘다: {old[:40]}…")
        new = new.replace(old, rep_)
    # 바꾼 뒤에도 옛 입구 이름이 남았거나, 새 경로 문장이 하나도 없으면 사람이 봐야 한다
    if "결제 심사용 로그인" in new or not any(rep_ in new for _, rep_ in REVIEW_PATH_SWAPS):
        for line in new.splitlines():
            if "심사용" in line or "Demo account" in line or "playreview01" in line:
                print("메모 줄:", line)
        sys.exit("심사 메모에 옛 입구(결제 심사용 로그인)가 남았거나 새 경로가 없다 — 고치지 않고 멈춘다")
    if new == notes:
        print("심사 메모: 이미 새 경로"); return
    call("PATCH", f"/v1/appStoreReviewDetails/{rid}", {"data": {"type": "appStoreReviewDetails", "id": rid, "attributes": {"notes": new}}})
    _, after = review_notes(vid)
    if after != new:
        sys.exit("심사 메모를 다시 읽었더니 보낸 값과 다르다 — 멈춘다")
    print("심사 메모: 데모 계정 경로를 「로그인」 제목 길게 누르기로 바꿈(다시 읽어 확인)")
    for line in after.splitlines():
        if "playreview01" in line:
            print("  ", line)


def submit():
    v = version_for(create=False)
    if not v:
        sys.exit(f"버전 {VERSION} 없음 — prepare 먼저")
    if v["상태"] in IN_REVIEW:
        print(f"이미 심사 단계({v['상태']}) — 할 일 없음"); status(); return
    if v["상태"] not in EDITABLE or not v["빌드"]:
        sys.exit(f"버전 {VERSION} 상태 {v['상태']}·빌드 {v['빌드']} — 제출할 수 없다")
    # 열린(아직 안 낸) 제출 묶음이 있으면 그것을 쓴다
    s = call("GET", f"/v1/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW&limit=5", ok_missing=True)
    sid = s["data"][0]["id"] if s and s["data"] else None
    if not sid:
        r = call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                                                             "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})
        sid = r["data"]["id"]
    items = call("GET", f"/v1/reviewSubmissions/{sid}/items?limit=20")["data"]
    if not items:
        call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems",
                                                            "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
                                                                              "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}})
    call("PATCH", f"/v1/reviewSubmissions/{sid}", {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
    print(f"심사 제출: 버전 {VERSION}(빌드 {v['빌드']}) · 묶음 {sid}")
    status()


def cancel():
    # 아직 심사가 시작되지 않은 묶음만 거둔다 — 심사 중(IN_REVIEW)이면 Apple 이 거부할 수 있다
    s = call("GET", f"/v1/reviewSubmissions?filter[app]={APP_ID}&filter[platform]=IOS&limit=10", ok_missing=True)
    open_ = [d for d in (s or {}).get("data", []) if d["attributes"].get("state") in ("WAITING_FOR_REVIEW", "IN_REVIEW", "READY_FOR_REVIEW")]
    if not open_:
        print("거둘 심사 묶음 없음"); status(); return
    for d in open_:
        call("PATCH", f"/v1/reviewSubmissions/{d['id']}", {"data": {"type": "reviewSubmissions", "id": d["id"], "attributes": {"canceled": True}}})
        print(f"심사 거둠: 묶음 {d['id']}({d['attributes'].get('state')})")
    # 버전 상태가 고칠 수 있는 값으로 바뀔 때까지 기다린다(보통 수십 초)
    import time
    for _ in range(30):
        v = version_for(create=False)
        if v and v["상태"] in EDITABLE:
            print(f"버전 {VERSION} 상태 {v['상태']} — 다시 prepare 가능"); break
        time.sleep(10)
    status()


if __name__ == "__main__":
    {"status": status, "prepare": prepare, "submit": submit, "cancel": cancel}[MODE]()
