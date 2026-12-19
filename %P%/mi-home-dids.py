# 排错:家庭信息里的 dids 列表,以及几种设备列表接口的原始返回结构(不打印 token / 密钥)
import json, os, sys, time
sys.stdout.reconfigure(encoding="utf-8")
from mijiaAPI import mijiaAPI
HERE = os.path.dirname(os.path.abspath(__file__))
api = mijiaAPI(os.path.join(HERE, "mikey-auth.json"))
r = api._request("/v2/homeroom/gethome_merged", {"fg": True, "fetch_share": True, "fetch_share_dev": True, "fetch_cariot": True, "limit": 300, "app_ver": 7, "plat_form": 0})
for h in r.get("homelist") or []:
    print("home id", h.get("id"), "name", h.get("name"), "permit_level", h.get("permit_level"), "shareflag", h.get("shareflag"), "status", h.get("status"),
          "created", time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(h.get("create_time", 0))))
    print("   dids:", h.get("dids"), "| temp_dids:", h.get("temp_dids"), "| car_did:", h.get("car_did"), "| appear_home_list:", h.get("appear_home_list"))
    for rm in h.get("roomlist") or []:
        print("   room:", rm.get("name"), "dids:", rm.get("dids"), "created", time.strftime("%H:%M:%S", time.localtime(rm.get("create_time", 0))))
    print("   other keys:", {k: (v if not isinstance(v, (list, dict)) else type(v).__name__) for k, v in h.items() if k not in ("roomlist", "background", "smart_room_background", "smart_scene_background", "address", "icon")})
print("top-level keys:", sorted(r.keys()))
for k in r:
    if k != "homelist":
        v = r[k]
        print("  ", k, "=", (json.dumps(v, ensure_ascii=False)[:200] if not isinstance(v, (list, dict)) else f"{type(v).__name__} len {len(v)}"))
dids = set()
for h in r.get("homelist") or []:
    for d in (h.get("dids") or []) + (h.get("temp_dids") or []):
        dids.add(d)
print("all dids:", dids)
for did in dids:
    try:
        info = api._request("/home/device_detail", {"did": did}) if False else None
    except Exception:
        pass
