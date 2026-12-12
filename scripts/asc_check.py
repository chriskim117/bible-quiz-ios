#!/usr/bin/env python3
"""App Store Connect 설정 읽기(쓰기 없음) — 구독 결제 출시 점검용(2026-12-12).
알림 주소·결제 유예 기간·구독 상태·한국 가격·판매 국가 수만 출력한다. 키 값은 출력하지 않는다."""
import json, os, sys, time, urllib.request, urllib.error
import jwt  # PyJWT

APP_ID = os.environ.get("ASC_APP_ID", "6841855553")
key = os.environ["ASC_KEY_P8"].replace("\\n", "\n")
tok = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": int(time.time()), "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"},
                 key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})

def get(path):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, headers={"Authorization": f"Bearer {tok}"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        body = e.read().decode()[:300]
        print(f"  ! {path} → HTTP {e.code} {body}")
        return None

out = {}
app = get(f"/v1/apps/{APP_ID}?fields[apps]=bundleId,subscriptionStatusUrl,subscriptionStatusUrlVersion,subscriptionStatusUrlForSandbox,subscriptionStatusUrlVersionForSandbox")
if app:
    a = app["data"]["attributes"]
    out["알림"] = {"운영 주소": a.get("subscriptionStatusUrl"), "운영 판": a.get("subscriptionStatusUrlVersion"),
                 "샌드박스 주소": a.get("subscriptionStatusUrlForSandbox"), "샌드박스 판": a.get("subscriptionStatusUrlVersionForSandbox"), "번들": a.get("bundleId")}
g = get(f"/v1/apps/{APP_ID}/subscriptionGracePeriod")
if g:
    out["유예 기간"] = g["data"]["attributes"]
groups = get(f"/v1/apps/{APP_ID}/subscriptionGroups?include=subscriptions&limit[subscriptions]=50")
subs = []
if groups:
    for inc in groups.get("included", []):
        if inc["type"] != "subscriptions":
            continue
        at = inc["attributes"]
        s = {"상품": at.get("productId"), "상태": at.get("state"), "가족 공유": at.get("familySharable"), "기간": at.get("subscriptionPeriod"), "등급": at.get("groupLevel")}
        pr = get(f"/v1/subscriptions/{inc['id']}/prices?filter[territory]=KOR&include=subscriptionPricePoint,territory&limit=10")
        if pr:
            pts = {i["id"]: i["attributes"] for i in pr.get("included", []) if i["type"] == "subscriptionPricePoints"}
            s["한국 가격"] = [{"고객가": pts.get(p["relationships"]["subscriptionPricePoint"]["data"]["id"], {}).get("customerPrice"),
                            "수익": pts.get(p["relationships"]["subscriptionPricePoint"]["data"]["id"], {}).get("proceeds"),
                            "시작": p["attributes"].get("startDate")} for p in pr.get("data", [])]
        av = get(f"/v1/subscriptions/{inc['id']}/subscriptionAvailability?include=availableTerritories&limit[availableTerritories]=50")
        if av:
            terr = [i["id"] for i in av.get("included", []) if i["type"] == "territories"]
            total = av["data"].get("relationships", {}).get("availableTerritories", {}).get("meta", {}).get("paging", {}).get("total")
            s["판매 국가"] = {"수": total if total is not None else len(terr), "한국 포함": "KOR" in terr, "목록(앞 10)": terr[:10],
                          "새 국가 자동": av["data"]["attributes"].get("availableInNewTerritories")}
        subs.append(s)
out["구독"] = subs
print(json.dumps(out, ensure_ascii=False, indent=2))
