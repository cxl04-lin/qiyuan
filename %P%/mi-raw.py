# 排错:把几个设备列表接口的原始返回结构打出来(遮掉 token / beaconkey 的值),再按 MAC 猜几个 DID 去问密钥
import json, os, re, sys
sys.stdout.reconfigure(encoding="utf-8")
from mijiaAPI import mijiaAPI
HERE = os.path.dirname(os.path.abspath(__file__))
api = mijiaAPI(os.path.join(HERE, "mikey-auth.json"))
def mask(s):
    s = re.sub(r'("(?:token|beaconkey|ssecurity|passToken|serviceToken)"\s*:\s*")([^"]{4})[^"]*(")', r'\1\2***\3', s)
    return s
MAC = "98:17:1A:80:78:52"
h = MAC.replace(":", "")
cands = []
cands.append("blt.3." + str(int(h[-8:], 16)))       # 后 4 字节
cands.append("blt.3." + str(int(h[-6:], 16)))       # 后 3 字节
cands.append("blt.3." + str(int(h[:8], 16)))        # 前 4 字节
cands.append("blt.3." + str(int(h[-8:][::-1], 16)))
print("DID 候选:", cands)
for name, uri, data in [
    ("home/device_list", "/home/device_list", {"getVirtualModel": False, "getHuamiDevices": 0}),
    ("v2/home/device_list_page + home_id", "/v2/home/device_list_page", {"home_id": "452001949969", "getVirtualModel": False, "getHuamiDevices": 0, "limit": 200, "start_did": ""}),
    ("v2/home/device_list_page 全量", "/v2/home/device_list_page", {"ssid": "<unknown ssid>", "bssid": "02:00:00:00:00:00", "getVirtualModel": True, "getHuamiDevices": 1, "get_split_device": True, "support_smart_home": True, "get_cariot_device": True, "get_third_device": True, "get_phone_device": True, "get_miwear_device": True}),
]:
    try:
        r = api._request(uri, data)
        print(f"== {name}: keys={sorted(r.keys()) if isinstance(r, dict) else type(r).__name__}")
        print("   ", mask(json.dumps(r, ensure_ascii=False))[:700])
    except Exception as e:
        print(f"== {name}: error {repr(e)[:200]}")
for did in cands:
    try:
        r = api._request("/v2/device/blt_get_beaconkey", {"did": did, "pdid": 1})
        print("beaconkey", did, "->", mask(json.dumps(r, ensure_ascii=False))[:200])
    except Exception as e:
        print("beaconkey", did, "-> error", repr(e)[:200])
