#!/usr/bin/env python3
"""App Store Connect 출시 단계(2026-12-13) — 상태 읽기 · 제출 준비 · 심사 제출. 키 값은 출력하지 않는다.

MODE=status   앱 버전(상태·연결 빌드)·최근 빌드(처리 상태)·심사 제출 묶음을 읽는다(쓰기 없음)
MODE=prepare  VERSION(예 1.1.33)의 iOS 버전을 찾거나 만들고(수정 가능한 상태일 때만), BUILD(빌드 번호)를 붙이고,
              WHATS_NEW(새 기능 문구, ko)를 넣고, 출시 방식을 RELEASE_TYPE(기본 AFTER_APPROVAL — 승인 즉시 공개)로 둔다
              KEYWORDS(ko 키워드, 쉼표 구분 100자 이하)·APP_NAME(ko 앱 이름 30자 이하)도 주면 같이 넣는다(2026-12-15)
MODE=submit   그 버전을 심사에 제출한다(심사 제출 묶음 → 항목 → submitted=true). 이미 심사 중이면 아무것도 안 한다
"""
import json, os, sys, time, urllib.request, urllib.error
import jwt  # PyJWT

APP_ID = os.environ.get("ASC_APP_ID", "6841855553")
MODE = os.environ.get("MODE", "status")
VERSION = os.environ.get("VERSION", "").strip()
BUILD = os.environ.get("BUILD", "").strip()
WHATS_NEW = os.environ.get("WHATS_NEW", "").strip()
KEYWORDS = os.environ.get("KEYWORDS", "").strip()
APP_NAME = os.environ.get("APP_NAME", "").strip()
RELEASE_TYPE = os.environ.get("RELEASE_TYPE", "AFTER_APPROVAL").strip()
# 심사 메모의 데모 계정 경로를 「로그인」 제목 길게 누르기로 바꾼다(1.1.36~, 2026-12-15 — 「결제 심사용 로그인」 줄을 화면에서 없앴다)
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
    if APP_NAME:
        # 이름은 버전이 아니라 앱 정보(appInfo)에 있다 — 출시 중인 것 말고 고칠 수 있는(새 버전에 딸린) 것에만
        infos = call("GET", f"/v1/apps/{APP_ID}/appInfos?limit=5")["data"]
        live = {"READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "REMOVED_FROM_SALE", "DEVELOPER_REMOVED_FROM_SALE"}
        editable = [i for i in infos if (i["attributes"].get("appStoreState") or i["attributes"].get("state")) not in live]
        if not editable:
            sys.exit("고칠 수 있는 앱 정보가 없다 — 이름은 새 버전이 「제출 준비 중」일 때만 바뀐다")
        ilocs = call("GET", f"/v1/appInfos/{editable[0]['id']}/appInfoLocalizations?limit=20")["data"]
        for l in [l for l in ilocs if l["attributes"]["locale"].startswith("ko")] or ilocs:
            old = l["attributes"].get("name")
            call("PATCH", f"/v1/appInfoLocalizations/{l['id']}", {"data": {"type": "appInfoLocalizations", "id": l["id"], "attributes": {"name": APP_NAME}}})
            print(f"앱 이름 「{old}」 → 「{APP_NAME}」({l['attributes']['locale']})")
    locs = call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations?limit=20")["data"]
    for l in locs:
        a = l["attributes"]
        print(json.dumps({"locale": a["locale"], "keywords": a.get("keywords"), "whatsNew": a.get("whatsNew")}, ensure_ascii=False))
    status()


def review_notes(vid):
    r = call("GET", f"/v1/appStoreVersions/{vid}/appStoreReviewDetail", ok_missing=True)
    d = (r or {}).get("data")
    return (d["id"], d["attributes"].get("notes") or "") if d else (None, None)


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


{"status": status, "prepare": prepare, "submit": submit}[MODE]()
