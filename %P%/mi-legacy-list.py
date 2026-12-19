# 排错:换小米账号的 xiaomiio 服务登录(和 python-miio / 取 token 工具同一条路),直接问 api.io.mi.com 的设备列表。
# 不改任何登录文件,不打印 token / 密钥
import json, os, sys
sys.stdout.reconfigure(encoding="utf-8")
import requests
from mijiaAPI import mijiaAPI
HERE = os.path.dirname(os.path.abspath(__file__))
api = mijiaAPI(os.path.join(HERE, "mikey-auth.json"))
a = api.auth_data
s = requests.Session()
UA = "Android-7.1.1-1.0.0-ONEPLUS A3010-136-{ua} APP/xiaomi.smarthome APPV/62830".format(ua=api.user_agent)
headers = {"User-Agent": UA, "Content-Type": "application/x-www-form-urlencoded", "Accept-Encoding": "identity"}
r = s.get("https://account.xiaomi.com/pass/serviceLogin?sid=xiaomiio&_json=true", headers={**headers,
    "Cookie": f"userId={a.get('userId','')}; yetiCookie={a.get('passToken','')}; cUserId={a.get('cUserId','')}; passToken={a.get('passToken','')};"}, timeout=20)
j = json.loads(r.text.replace("&&&START&&&", ""))
print("serviceLogin sid=xiaomiio: code", j.get("code"), "desc", j.get("desc"), "| ssecurity", "yes" if j.get("ssecurity") else "no")
if j.get("code") != 0:
    sys.exit(1)
r2 = s.get(j["location"], headers=headers, timeout=20)
ck = s.cookies.get_dict()
print("callback status", r2.status_code, "| cookies:", sorted(ck.keys()))
tok = ck.get("serviceToken")
if not tok:
    sys.exit(1)
api.auth_data["ssecurity"] = j["ssecurity"]
api.auth_data["serviceToken"] = tok
api.api_base_url = "https://api.io.mi.com/app"
api._init_session()
def show(items, tag):
    print(f"{tag}: {len(items)}")
    for d in items:
        print("   -", json.dumps({k: d.get(k) for k in ("name", "model", "did", "mac", "pid", "localtype", "isConnect", "owner", "uid") if k in d}, ensure_ascii=False)[:340],
              "| beaconkey:", ("yes" if d.get("beaconkey") else "no"), "| token:", ("yes" if d.get("token") else "no"))
try:
    r = api._request("/home/device_list", {"getVirtualModel": False, "getHuamiDevices": 0})
    show(r.get("list") or [], "api.io.mi.com /home/device_list")
    r = api._request("/v2/home/device_list_page", {"getVirtualModel": False, "getHuamiDevices": 0})
    show(r.get("list") or [], "api.io.mi.com /v2/home/device_list_page")
except Exception as e:
    print("error:", repr(e))
