# 排错:登录的小米账号在各个区域服务器上有哪些设备(只打印名字 / 型号 / DID / 地址 / 有没有密钥,不打印 token 和密钥本身)
import json, os, sys
sys.stdout.reconfigure(encoding="utf-8")
from mijiaAPI import mijiaAPI
HERE = os.path.dirname(os.path.abspath(__file__))
api = mijiaAPI(os.path.join(HERE, "mikey-auth.json"))
print("available:", api.available, " userId:", str(api.auth_data.get("userId", ""))[:3] + "***")
def show(items, tag):
    print(f"{tag}: {len(items)}")
    for d in items:
        print("   -", json.dumps({k: d.get(k) for k in ("name", "model", "did", "mac", "pid", "localtype", "isConnect", "owner", "uid") if k in d}, ensure_ascii=False)[:340],
              "| beaconkey:", ("yes" if d.get("beaconkey") else "no"), "| token:", ("yes" if d.get("token") else "no"))
base = api.api_base_url
for region, host in [("cn", "api.io.mi.com"), ("cn2", "api.mijia.tech"), ("de", "de.api.io.mi.com"), ("i2", "i2.api.io.mi.com"), ("us", "us.api.io.mi.com"), ("ru", "ru.api.io.mi.com"), ("sg", "sg.api.io.mi.com"), ("tw", "tw.api.io.mi.com")]:
    api.api_base_url = f"https://{host}/app"
    try:
        r = api._request("/home/device_list", {"getVirtualModel": False, "getHuamiDevices": 0})
        show(r.get("list") or [], f"{region} {host} /home/device_list")
    except Exception as e:
        print(f"{region} {host}: error {repr(e)[:160]}")
api.api_base_url = base
try:
    r = api._request("/v2/homeroom/gethome_merged", {"fg": True, "fetch_share": True, "fetch_share_dev": True, "fetch_cariot": True, "limit": 300, "app_ver": 7, "plat_form": 0})
    homes = r.get("homelist") or []
    print("homes raw keys:", [sorted(h.keys()) for h in homes][:1])
    for h in homes:
        print("   home:", json.dumps({k: h.get(k) for k in ("id", "name", "uid", "shareType", "shareTypePriv", "deviceNum", "roomlist") if k in h}, ensure_ascii=False)[:300])
except Exception as e:
    print("gethome_merged error:", repr(e))
