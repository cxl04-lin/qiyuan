# 取米家血压计(ihealth.bpm.bpx1)的 bindkey:用使用者自己的小米账号登录(米家 App 扫二维码),从小米云拿这台设备的 beaconkey。
# 2026-12-17 给"听广播读血压"做的(App 里是 common/BleBp.ets + common/MiBeacon.ets)。依赖见工程根目录的 requirements.txt。
# 用法(在这个目录下;先按 README.md 建好虚拟环境):
#     python mi-fetch-key.py [最多等几分钟,默认 6]
# 产出(都只留在本机,已经被 .gitignore 挡住,别外发):
#     mikey-login-qr.png   登录二维码(用米家 App 扫)
#     mikey-auth.json      登录态(token,等于你的小米账号)
#     bp_bindkey.txt       密钥、设备地址、设备 DID
# 这是小米没有公开的接口(开源社区在用的做法),小米那边一改就会失效。
import json
import os
import sys
import time

sys.stdout.reconfigure(encoding="utf-8")
from mijiaAPI import mijiaAPI  # noqa: E402
from mijiaAPI.errors import LoginError  # noqa: E402
import qrcode  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
MODEL = "ihealth.bpm.bpx1"


def log(msg):
    print(time.strftime("[%H:%M:%S] "), msg, flush=True)


api = mijiaAPI(os.path.join(HERE, "mikey-auth.json"))
data = api._get_qr_login_data()
if data.get("refreshed"):
    log("之前的登录态还有效,不用扫码")
else:
    url = data["loginUrl"]
    png = os.path.join(HERE, "mikey-login-qr.png")
    qrcode.make(url).save(png)
    with open(os.path.join(HERE, "mikey-login-url.txt"), "w", encoding="utf-8") as f:
        f.write(url + "\n")
    log(f"二维码已存成 {png}")
    log(f"二维码图片链接(打不开文件时用): {data.get('qr')}")
    wait_min = int(sys.argv[1]) if len(sys.argv) > 1 else 6
    deadline = time.time() + wait_min * 60
    while True:
        try:
            api._complete_qr_login(data)
            break
        except LoginError as e:
            if "超时" in str(e) and time.time() < deadline:
                log("还没扫,继续等…")
                continue
            log(f"登录没成功: {e}")
            sys.exit(2)

devices = api.get_devices_list()
log(f"账号下设备 {len(devices)} 台")
target = None
for d in devices:
    log("  - " + json.dumps({k: d.get(k) for k in ("name", "model", "did", "mac")}, ensure_ascii=False))
    blob = " ".join(str(v) for v in d.values()).lower()
    if target is None and (d.get("model") == MODEL or "血压" in blob or "bpm" in blob):
        target = d
if target is None:
    log("没找到米家血压计。请确认它已经绑在这个小米账号的米家 App 里")
    sys.exit(3)

did = target.get("did")
mac = (target.get("mac") or "").upper()
log(f"目标设备: {target.get('name')} / {target.get('model')} / did={did} / MAC={mac or '(云端的设备列表里没有)'}")
r = api._request("/v2/device/blt_get_beaconkey", {"did": did, "pdid": 1})
key = (r.get("beaconkey") or "").strip() if isinstance(r, dict) else ""
if len(key) != 32:
    log(f"云端没给 beaconkey(返回: {json.dumps(r, ensure_ascii=False)[:200]})")
    sys.exit(4)
with open(os.path.join(HERE, "bp_bindkey.txt"), "w", encoding="utf-8") as f:
    f.write(f"key={key}\nmac={mac}\ndid={did}\n")
log(f"拿到了 beaconkey:{key[:4]}…{key[-4:]}(完整密钥写在 bp_bindkey.txt 里,不要外发)")
