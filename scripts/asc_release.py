#!/usr/bin/env python3
"""App Store Connect 출시 단계(2026-12-13) — 상태 읽기 · 제출 준비 · 심사 제출. 키 값은 출력하지 않는다.

MODE=status   앱 버전(상태·연결 빌드)·최근 빌드(처리 상태)·심사 제출 묶음을 읽는다(쓰기 없음)
MODE=prepare  VERSION(예 1.1.33)의 iOS 버전을 찾거나 만들고(수정 가능한 상태일 때만), BUILD(빌드 번호)를 붙이고,
              WHATS_NEW(새 기능 문구, ko)를 넣고, 출시 방식을 RELEASE_TYPE(기본 AFTER_APPROVAL — 승인 즉시 공개)로 둔다
MODE=submit   그 버전을 심사에 제출한다(심사 제출 묶음 → 항목 → submitted=true). 이미 심사 중이면 아무것도 안 한다
"""
import json, os, sys, time, urllib.request, urllib.error
import jwt  # PyJWT

APP_ID = os.environ.get("ASC_APP_ID", "6841855553")
MODE = os.environ.get("MODE", "status")
VERSION = os.environ.get("VERSION", "").strip()
BUILD = os.environ.get("BUILD", "").strip()
WHATS_NEW = os.environ.get("WHATS_NEW", "").strip()
RELEASE_TYPE = os.environ.get("RELEASE_TYPE", "AFTER_APPROVAL").strip()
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
    if WHATS_NEW:
        locs = call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations?limit=20")["data"]
        targets = [l for l in locs if l["attributes"]["locale"].startswith("ko")] or locs
        for l in targets:
            call("PATCH", f"/v1/appStoreVersionLocalizations/{l['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": l["id"], "attributes": {"whatsNew": WHATS_NEW}}})
            print(f"새 기능 문구 넣음({l['attributes']['locale']})")
    status()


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
