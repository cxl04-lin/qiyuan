# -*- coding: utf-8 -*-
# 自建局域网服务器:
#   1. 药品库匹配 + 药盒/体检报告照片留档
#   2. Windows 系统内置离线中文 OCR (零第三方云服务、零 pip 依赖)
#      - POST /api/ocr/drug    药盒图片 -> OCR 识别文字 -> 自动匹配/提取药品数据
#      - POST /api/ocr/report  报告图片 -> OCR 识别文字 -> 自动提取血压/心率/体温
#   3. 鉴权与后台数据留存 (持久化到 server/data.json)
#      - POST /api/auth/send_code  生成并记录验证码
#      - POST /api/auth/login      登录鉴权并记录账号/老人档案
#      - POST /api/auth/role       记录当前选择的角色(老人端/家人端)
#      - POST /api/sync/state      同步老人用药/健康/告警数据到后台
#      - POST /api/reports         保存家人分享的周报
#      - GET  /api/reports         拉取已分享的周报(支持另一家人账号接收)
#      - GET  /api/data            查看后台全部 JSON 数据
#      - POST /api/sim/reminder    联调测试:模拟"家人端点提醒吃药",经 MQTT 下发到手机老人端(弹窗 + 语音播报)
#      - GET  /                    浏览器可直接打开的后台数据看板
import html
import json
import os
import random
import re
import subprocess
import sys
import threading
import time
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs, unquote

HOST = '0.0.0.0'
PORT = 8000
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
PHOTO_DIR = os.path.join(BASE_DIR, 'photos')
DATA_FILE = os.path.join(BASE_DIR, 'data.json')
# 连接建立后等待请求数据的最长秒数:浏览器打开看板后会预留"连着但不发请求"的空闲连接,
# 单线程时代这样一个连接就能把整个后台堵死 60 秒以上(App 同步/轮询全部超时)。
IDLE_TIMEOUT = 10
# 多线程服务下保护 data.json 的"读-改-写",避免两个请求同时写文件互相覆盖
DATA_LOCK = threading.RLock()
# 鉴权流水(获取验证码/登录/登录失败/进入老人端或家人端/更新家人身份)最多保留的条数,以及看板默认展示的最新条数
AUTH_LOG_MAX = 300
AUTH_FLOW_ROWS = 30
# 联调测试「模拟家人端提醒吃药」用的消息通道:与 App 的 SyncService 同一个 broker、同一个主题(server/mini_broker.py)
MQTT_BROKER = ('127.0.0.1', 1883)
SYNC_TOPIC = 'yian/sync'

# 药品库(21种慢病/常见病药品,含示例药盒卡托普利片、盐酸二甲双胍缓释片)
DRUGS = [
    {"name": "卡托普利片", "alias": "卡托普利", "category": "降压", "dose": "25mg", "usage": "餐前1小时服用", "defaultTime": "早 8:00", "remark": "用于高血压和心力衰竭;如出现干咳请告知医生"},
    {"name": "苯磺酸氨氯地平片", "alias": "氨氯地平", "category": "降压", "dose": "5mg", "usage": "早餐后", "defaultTime": "早 8:00", "remark": "可能出现踝部水肿,定期测血压"},
    {"name": "缬沙坦胶囊", "alias": "缬沙坦", "category": "降压", "dose": "80mg", "usage": "早餐前", "defaultTime": "早 8:00", "remark": "妊娠禁用;避免与保钾利尿剂合用"},
    {"name": "硝苯地平缓释片", "alias": "硝苯地平", "category": "降压", "dose": "30mg", "usage": "早餐后,整片吞服", "defaultTime": "早 8:00", "remark": "不可掰开嚼碎;忌柚子"},
    {"name": "厄贝沙坦片", "alias": "厄贝沙坦", "category": "降压", "dose": "150mg", "usage": "早餐前", "defaultTime": "早 8:00", "remark": "定期查血钾"},
    {"name": "阿托伐他汀钙片", "alias": "阿托伐他汀", "category": "降脂", "dose": "20mg", "usage": "晚餐后(他汀类夜间服用更有效)", "defaultTime": "晚 18:30", "remark": "出现肌肉酸痛及时告知医生;少饮西柚汁"},
    {"name": "瑞舒伐他汀钙片", "alias": "瑞舒伐他汀", "category": "降脂", "dose": "10mg", "usage": "晚餐后", "defaultTime": "晚 18:30", "remark": "定期复查肝功能与肌酸激酶"},
    {"name": "阿司匹林肠溶片", "alias": "阿司匹林", "category": "抗血小板", "dose": "100mg", "usage": "早餐前30分钟,整片吞服", "defaultTime": "早 7:30", "remark": "有出血倾向/胃溃疡慎用;不可嚼碎"},
    {"name": "硫酸氢氯吡格雷片", "alias": "氯吡格雷", "category": "抗血小板", "dose": "75mg", "usage": "早餐后", "defaultTime": "早 8:00", "remark": "手术前需告知医生正在服用"},
    {"name": "盐酸二甲双胍片", "alias": "二甲双胍", "category": "降糖", "dose": "0.5g", "usage": "随餐或餐后", "defaultTime": "午 12:00", "remark": "肾功能不全者慎用;造影检查前停药"},
    {"name": "格列美脲片", "alias": "格列美脲", "category": "降糖", "dose": "2mg", "usage": "早餐前即服", "defaultTime": "早 8:00", "remark": "注意低血糖,随身备糖果"},
    {"name": "酒石酸美托洛尔片", "alias": "美托洛尔", "category": "心血管", "dose": "25mg", "usage": "餐后", "defaultTime": "早 8:00", "remark": "不可突然停药;心率低于55次/分告知医生"},
    {"name": "奥美拉唑肠溶胶囊", "alias": "奥美拉唑", "category": "胃药", "dose": "20mg", "usage": "早餐前30分钟", "defaultTime": "早 7:30", "remark": "整粒吞服;长期服用注意维生素B12"},
    {"name": "多潘立酮片", "alias": "吗丁啉", "category": "胃药", "dose": "10mg", "usage": "饭前15-30分钟", "defaultTime": "早 7:45", "remark": "不宜长期服用"},
    {"name": "布洛芬缓释胶囊", "alias": "布洛芬", "category": "止痛", "dose": "0.3g", "usage": "餐后,必要时", "defaultTime": "午 12:00", "remark": "胃溃疡慎用;不超过每日限量"},
    {"name": "对乙酰氨基酚片", "alias": "扑热息痛", "category": "退热", "dose": "0.5g", "usage": "餐后,必要时", "defaultTime": "午 12:00", "remark": "退热不超过3天;避免饮酒"},
    {"name": "阿莫西林胶囊", "alias": "阿莫西林", "category": "抗感染", "dose": "0.5g", "usage": "餐后,遵医嘱疗程", "defaultTime": "早 8:00", "remark": "青霉素过敏者禁用"},
    {"name": "氯雷他定片", "alias": "氯雷他定", "category": "抗过敏", "dose": "10mg", "usage": "睡前", "defaultTime": "晚 21:00", "remark": "服药后避免驾驶"},
    {"name": "琥珀酸美托洛尔缓释片", "alias": "琥珀美托洛尔", "category": "心血管", "dose": "47.5mg", "usage": "早餐后", "defaultTime": "早 8:00", "remark": "不可掰开嚼碎"},
    {"name": "单硝酸异山梨酯缓释片", "alias": "单硝酸异山梨酯", "category": "心血管", "dose": "40mg", "usage": "早餐后", "defaultTime": "早 8:00", "remark": "头痛为常见反应,初期避免站立过猛"},
    {"name": "叶酸片", "alias": "叶酸", "category": "营养", "dose": "0.4mg", "usage": "早餐后", "defaultTime": "早 8:00", "remark": "遵医嘱剂量"}
]

# 验证码内存表: phone -> {"code": "1234", "ts": ...}
AUTH_CODES = {}

# ---------- 真实短信下发(可选,默认关闭) ----------
# 鸿蒙不允许第三方 App 读取或发送短信,验证码要真正发到手机的「信息」App,只能由后台调用短信服务。
# 这里以阿里云短信为例。配置好下面 4 个环境变量后自动启用;没配置时返回 False,流程和以前完全一样
# (验证码只由 App 内的短信横幅显示):
#   YIAN_SMS_KEY_ID         短信服务的 AccessKey ID
#   YIAN_SMS_KEY_SECRET     AccessKey Secret
#   YIAN_SMS_SIGN_NAME      已审核通过的短信签名
#   YIAN_SMS_TEMPLATE_CODE  已审核通过的验证码模板(模板里的变量名为 code)
# 还需安装 SDK:  pip install alibabacloud_dysmsapi20170525
def sms_configured():
    return all(os.environ.get(k, '').strip() for k in
               ('YIAN_SMS_KEY_ID', 'YIAN_SMS_KEY_SECRET', 'YIAN_SMS_SIGN_NAME', 'YIAN_SMS_TEMPLATE_CODE'))


def send_sms_real(phone, code):
    if not sms_configured():
        return False
    try:
        from alibabacloud_dysmsapi20170525.client import Client
        from alibabacloud_dysmsapi20170525 import models
        from alibabacloud_tea_openapi import models as open_api_models
        config = open_api_models.Config(
            access_key_id=os.environ.get('YIAN_SMS_KEY_ID', '').strip(),
            access_key_secret=os.environ.get('YIAN_SMS_KEY_SECRET', '').strip(),
        )
        config.endpoint = 'dysmsapi.aliyuncs.com'
        req = models.SendSmsRequest(
            phone_numbers=phone,
            sign_name=os.environ.get('YIAN_SMS_SIGN_NAME', '').strip(),
            template_code=os.environ.get('YIAN_SMS_TEMPLATE_CODE', '').strip(),
            template_param='{"code":"%s"}' % code,
        )
        resp = Client(config).send_sms(req)
        ok = getattr(resp.body, 'code', '') == 'OK'
        print('    [SMS] phone=%s %s %s' % (phone, '已下发' if ok else '下发失败',
                                            getattr(resp.body, 'message', '')))
        return ok
    except Exception as e:   # 短信服务任何异常都不影响登录流程
        print('    [SMS] 下发失败: %s' % e)
        return False


def load_data():
    default = {
        "users": [],
        "loginLogs": [],
        "elderState": {},
        "elderStates": {},
        "reports": [],
        "photos": []
    }
    if not os.path.exists(DATA_FILE):
        return default
    try:
        with open(DATA_FILE, 'r', encoding='utf-8') as f:
            obj = json.load(f)
            for k, v in default.items():
                if k not in obj:
                    obj[k] = v
            return obj
    except Exception:
        return default


def save_data(data):
    # 先写临时文件再原子替换,避免写一半时被读到残缺 JSON
    tmp = DATA_FILE + '.tmp'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    os.replace(tmp, DATA_FILE)


def read_data():
    """读一份最新数据(与其它线程的写入互斥)。"""
    with DATA_LOCK:
        return load_data()


def update_data(mutator):
    """原子地 读-改-写 data.json;mutator(data) 就地修改并返回给调用方的结果。"""
    with DATA_LOCK:
        data = load_data()
        result = mutator(data)
        save_data(data)
        return result


def state_ts(state):
    """快照版本时间戳(App 端 updatedTs,毫秒);缺失按 0 处理。"""
    try:
        return float((state or {}).get('updatedTs') or 0)
    except Exception:
        return 0.0


def now_str():
    return datetime.now().strftime('%Y-%m-%d %H:%M:%S')


def match_drugs(query):
    q = (query or '').strip()
    if not q:
        return DRUGS
    out = []
    for d in DRUGS:
        if (d['name'].find(q) >= 0 or d['alias'].find(q) >= 0
                or q.find(d['alias']) >= 0 or q.find(d['name']) >= 0
                or d['category'].find(q) >= 0):
            out.append(d)
    return out


def clean_ocr_text(raw):
    # Windows.Media.Ocr 中文识别常在汉字之间加空格,先把中文/数字/标点间多余空格收敛
    t = (raw or '').replace('\r', '\n').strip()
    t = t.replace('．', '.').replace('／', '/').replace('：', ':')
    # 合并汉字之间的空格
    for _ in range(3):
        t = re.sub(r'([\u4e00-\u9fff])\s+([\u4e00-\u9fff])', r'\1\2', t)
    t = re.sub(r'(\d)\s*\.\s*(\d)', r'\1.\2', t)
    t = re.sub(r'(\d)\s*/\s*(\d)', r'\1/\2', t)
    t = re.sub(r'(\d)\s+(mmHg|mg|g|ml|℃|次/分)', r'\1\2', t, flags=re.IGNORECASE)
    return t


def run_win_ocr(image_path):
    """三层离线 OCR 降级链:
    1) Windows 10/11 系统内置 WinRT 简体中文 OCR (无需安装任何第三方库,中文版 Windows 开箱即用)
    2) 若现场电脑为精简/英文 Windows 缺中文 OCR 包,自动尝试 rapidocr_onnxruntime (如现场已 pip 安装)
    3) 兜底调用系统当前语言 WinRT OCR (至少可识别数字/单位如 135/82 mmHg、25mg)
    """
    ps = r"""
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ImgPath = $env:OCR_IMG_PATH
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
function Await($WinRtTask, $ResultType) {
  $asTask = $asTaskGeneric.MakeGenericMethod($ResultType)
  $netTask = $asTask.Invoke($null, @($WinRtTask))
  $netTask.Wait(-1) | Out-Null
  $netTask.Result
}
[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime] | Out-Null
[Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics.Imaging,ContentType=WindowsRuntime] | Out-Null
[Windows.Media.Ocr.OcrEngine,Windows.Media.Ocr,ContentType=WindowsRuntime] | Out-Null
[Windows.Globalization.Language,Windows.Globalization,ContentType=WindowsRuntime] | Out-Null
$lang = New-Object Windows.Globalization.Language('zh-Hans-CN')
$ocr = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
if ($null -eq $ocr) { $ocr = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages() }
if ($null -eq $ocr) { exit 2 }
$sf = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($ImgPath)) ([Windows.Storage.StorageFile])
$stream = Await ($sf.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
$dec = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
$bmp = Await ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
$res = Await ($ocr.RecognizeAsync($bmp)) ([Windows.Media.Ocr.OcrResult])
Write-Output $res.Text
"""
    win_text = ''
    try:
        env = dict(os.environ)
        env['OCR_IMG_PATH'] = os.path.abspath(image_path)
        proc = subprocess.run(
            ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', ps],
            capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=15, env=env
        )
        if proc.stderr.strip():
            print('    [OCR stderr]', proc.stderr.strip()[:200])
        win_text = clean_ocr_text(proc.stdout)
    except Exception as e:
        print('    [OCR error]', e)

    # 若 WinRT 已识别出汉字则直接返回;否则尝试本地可选 rapidocr_onnxruntime 兜底
    if re.search(r'[\u4e00-\u9fff]', win_text):
        return win_text
    try:
        from rapidocr_onnxruntime import RapidOCR  # 可选兜底依赖
        global _RAPID_OCR
        if '_RAPID_OCR' not in globals() or _RAPID_OCR is None:
            _RAPID_OCR = RapidOCR()
        res, _ = _RAPID_OCR(os.path.abspath(image_path))
        if res:
            rapid_text = clean_ocr_text('\n'.join(item[1] for item in res if len(item) >= 2))
            if rapid_text:
                return rapid_text
    except Exception:
        pass
    return win_text


def match_drug_from_ocr(text):
    compact = re.sub(r'\s+', '', text or '')
    if not compact:
        return None, []
    # 1. 精确命中药品库(按药名/别名长度倒序,优先匹配长名)
    hits = []
    for d in sorted(DRUGS, key=lambda x: len(x['alias']), reverse=True):
        if d['name'] in compact or d['alias'] in compact:
            hits.append(d)
    if hits:
        best = dict(hits[0])
        # 如果图里标了更具体的剂量(如 25mg),覆盖默认值
        m_dose = re.search(r'(\d+(?:\.\d+)?\s*(?:mg|g|ml|ug))', compact, re.IGNORECASE)
        if m_dose and best['dose'] == '-':
            best['dose'] = m_dose.group(1)
        return best, hits
    # 2. 药库未收录时,直接从 OCR 文字提取"xxx片/胶囊/颗粒/口服液" + 剂量
    m_name = re.search(r'([\u4e00-\u9fff]{2,10}(?:缓释片|肠溶片|肠溶胶囊|缓释胶囊|分散片|滴丸|片|胶囊|颗粒|口服液|混悬液))', compact)
    if m_name:
        m_dose = re.search(r'(\d+(?:\.\d+)?(?:mg|g|ml))', compact, re.IGNORECASE)
        dose = m_dose.group(1) if m_dose else '遵医嘱'
        gen = {
            "name": m_name.group(1),
            "alias": m_name.group(1),
            "category": "识别药品",
            "dose": dose,
            "usage": "遵医嘱服用",
            "defaultTime": "早 8:00",
            "remark": "由药盒文字自动识别生成,请核对剂量与服药时间"
        }
        return gen, [gen]
    return None, []


def parse_vitals_from_ocr(text):
    compact = re.sub(r'\s+', '', text or '')
    v = {"sys": 0, "dia": 0, "hr": 0, "temp": 0.0}

    # 形态1: 收缩压xxx 舒张压xxx
    m1 = re.search(r'收缩压[^\d]{0,10}(\d{2,3})', compact)
    m2 = re.search(r'舒张压[^\d]{0,10}(\d{2,3})', compact)
    if m1 and m2:
        s, d = int(m1.group(1)), int(m2.group(1))
        if 60 <= s <= 260 and 40 <= d <= 160 and d < s:
            v['sys'], v['dia'] = s, d

    # 形态2: 135/82 斜杠写法
    if v['sys'] == 0:
        ms = re.search(r'血压:?(\d{2,3})/(\d{2,3})', compact) or re.search(r'(\d{2,3})/(\d{2,3})mmHg', compact, re.I) or re.search(r'(\d{2,3})/(\d{2,3})', compact)
        if ms:
            s, d = int(ms.group(1)), int(ms.group(2))
            if 60 <= s <= 260 and 40 <= d <= 160 and d < s:
                v['sys'], v['dia'] = s, d

    # 形态3: 表格式体检单 —— 两个连续的 xxxmmHg (如 135mmHg 82mmHg)
    if v['sys'] == 0:
        mm = re.findall(r'(\d{2,3})mmHg', compact, re.I)
        nums = [int(x) for x in mm if 40 <= int(x) <= 260]
        if len(nums) >= 2 and nums[0] > nums[1] and nums[0] >= 80 and nums[1] <= 150:
            v['sys'], v['dia'] = nums[0], nums[1]

    # 心率
    mh = re.search(r'心率:?(\d{2,3})', compact) or re.search(r'(\d{2,3})次/?分', compact)
    if mh:
        hr = int(mh.group(1))
        if 40 <= hr <= 200:
            v['hr'] = hr

    # 体温
    mt = re.search(r'体温:?(\d{2}\.\d{1,2})', compact) or re.search(r'(\d{2}\.\d{1,2})[℃°]', compact)
    if mt:
        tp = float(mt.group(1))
        if 35.0 <= tp <= 43.0:
            v['temp'] = tp

    return v


def save_uploaded_photo(raw_bytes, name):
    os.makedirs(PHOTO_DIR, exist_ok=True)
    safe = re.sub(r'[^0-9A-Za-z._-]', '_', name or 'photo.jpg')
    if not safe.lower().endswith(('.jpg', '.jpeg', '.png')):
        safe += '.jpg'
    stamp = datetime.now().strftime('%Y%m%d_%H%M%S')
    saved = os.path.join(PHOTO_DIR, stamp + '_' + safe)
    with open(saved, 'wb') as f:
        f.write(raw_bytes)

    def _remember(data):
        data['photos'].insert(0, {"file": os.path.basename(saved), "size": len(raw_bytes), "time": now_str()})
        data['photos'] = data['photos'][:50]

    update_data(_remember)
    return saved


def synth_speech(text):
    """调用 Windows 内置离线中文语音合成生成 16k/16bit/单声道 PCM 裸流(自动匹配任意中文语音包,零外网依赖)。"""
    ps = r"""
Add-Type -AssemblyName System.Speech
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
$zh = $synth.GetInstalledVoices() | Where-Object { $_.Enabled -and ($_.VoiceInfo.Culture.Name -like 'zh*' -or $_.VoiceInfo.Name -match 'Huihui|Yaoyao|Kangkang|Xiaoxiao') } | Select-Object -First 1
if ($null -ne $zh) { $synth.SelectVoice($zh.VoiceInfo.Name) }
$synth.Rate = 0
$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(16000, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)
$ms = New-Object System.IO.MemoryStream
$synth.SetOutputToAudioStream($ms, $fmt)
$synth.Speak($env:TTS_TEXT)
$ms.Position = 0
$ms.CopyTo([Console]::OpenStandardOutput())
"""
    try:
        env = dict(os.environ)
        env['TTS_TEXT'] = (text or '').strip()[:300]
        proc = subprocess.run(
            ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', ps],
            capture_output=True, timeout=20, env=env
        )
        if len(proc.stdout) > 44:
            print('    [TTS] bytes=%d text=%s' % (len(proc.stdout), (text or '')[:30]))
            return proc.stdout
        print('    [TTS stderr]', proc.stderr.decode('utf-8', 'replace').strip()[:200])
        return b''
    except Exception as e:
        print('    [TTS error]', e)
        return b''


def run_win_asr(wav_bytes):
    """调用 Windows 内置离线中文语音识别引擎(zh-CN | MS-2052-80-DESK)把 WAV 音频转为中文文字。"""
    os.makedirs(PHOTO_DIR, exist_ok=True)
    tmp_wav = os.path.join(PHOTO_DIR, '_asr_%d.wav' % int(time.time() * 1000))
    ps = r"""
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Speech
$rec = New-Object System.Speech.Recognition.SpeechRecognitionEngine([System.Globalization.CultureInfo]::GetCultureInfo('zh-CN'))
$rec.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar))
$rec.InitialSilenceTimeout = [TimeSpan]::FromSeconds(3)
$rec.EndSilenceTimeout = [TimeSpan]::FromSeconds(1)
$rec.SetInputToWaveFile($env:ASR_WAV_PATH)
$res = $rec.Recognize()
if ($null -ne $res -and $res.Text) { Write-Output $res.Text }
$rec.Dispose()
"""
    try:
        with open(tmp_wav, 'wb') as f:
            f.write(wav_bytes)
        env = dict(os.environ)
        env['ASR_WAV_PATH'] = os.path.abspath(tmp_wav)
        proc = subprocess.run(
            ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', ps],
            capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=20, env=env
        )
        if proc.stderr.strip():
            print('    [ASR stderr]', proc.stderr.strip()[:200])
        text = clean_ocr_text(proc.stdout)
        print('    [ASR] bytes=%d -> text=%s' % (len(wav_bytes), text[:60]))
        return text
    except Exception as e:
        print('    [ASR error]', e)
        return ''
    finally:
        try:
            if os.path.exists(tmp_wav):
                os.remove(tmp_wav)
        except Exception:
            pass


def role_label(u):
    """看板"进入端"列:家人端附带该账号登录时确认的家人身份。"""
    role = u.get('role', '')
    if role == 'elder':
        return '老人端'
    if role == 'family':
        name = (u.get('familyName') or '').strip()
        rel = (u.get('familyRelation') or '').strip()
        if not name:
            return '家人端 · 未确认身份'
        return '家人端 · ' + (rel + ' ' if rel else '') + name
    return role or '未选'


def family_identity_text(u):
    rel = (u.get('familyRelation') or '').strip()
    name = (u.get('familyName') or '').strip()
    if not name:
        return ''
    return (rel + ' ' if rel else '') + name


def esc_html(x):
    return html.escape(str(x))


def to_int(v, default=0):
    try:
        n = int(v)
    except Exception:
        return default
    return n


def _dash(v, placeholder):
    return placeholder if v is None or v == '' else v


def elder_rows_html(states):
    """老人实时状态表:每位老人一行,来自 App 每次打卡/录入/告警处理后自动同步的快照。"""
    rows = ''
    for st in sorted((states or {}).values(), key=lambda s: str((s or {}).get('updatedAt', '')), reverse=True):
        if not isinstance(st, dict):
            continue
        parts = []
        abnormal = False
        for s in (st.get('sensors') or []):
            label = str((s or {}).get('label') or '')
            status = str((s or {}).get('status') or '正常')
            if status != '正常':
                abnormal = True
            if label:
                parts.append('%s %s' % (esc_html(label), esc_html(status)))
        env = ' · '.join(parts) if parts else '--'
        if abnormal:
            env = '<span class="bad">%s</span>' % env
        pending = to_int(st.get('pendingAlerts', 0), 0)
        rows += ('<tr><td>%s</td><td>%s</td><td>%s/%s 次</td><td%s>%d 条</td><td>%s</td><td>%s</td></tr>' % (
            esc_html('%s · %s岁' % (_dash(st.get('elderName'), '--'), _dash(st.get('elderAge'), '--'))),
            esc_html(_dash(st.get('lastBp'), '--/--')),
            esc_html(_dash(st.get('takenCount'), '-')), esc_html(_dash(st.get('totalCount'), '-')),
            ' class="bad"' if pending > 0 else '', pending,
            env, esc_html(_dash(st.get('updatedAt'), '--'))
        ))
    return rows or '<tr><td colspan="6" style="color:#888">暂无老人状态,App 登录并同步后自动出现</td></tr>'


def is_login_event(e):
    return isinstance(e, dict) and (e.get('action') == 'login' or (not e.get('action') and 'elderName' in e))


def auth_event_view(e):
    """把一条鉴权记录转成 (动作, 详情, 样式),供看板流水表使用。"""
    act = e.get('action') or ('login' if 'elderName' in e else '')
    fam = str(e.get('family') or '').strip()
    prev = str(e.get('prevFamily') or '').strip()
    role = str(e.get('role') or '')
    if act == 'send_code':
        return '获取验证码', '演示验证码 %s' % (e.get('code') or '--'), 'muted'
    if act == 'login':
        return '登录建档', '守护老人 %s · %s岁 · 家人身份 %s' % (
            _dash(e.get('elderName'), '--'), _dash(e.get('elderAge'), '--'), fam or '未填写'), 'ok'
    if act == 'login_failed':
        return '登录失败', '验证码不正确', 'bad'
    if act == 'select_role' and role == 'elder':
        return '进入老人端', ('身份 ' + fam) if fam else '—', 'ok'
    if act == 'select_role' and role == 'family':
        detail = ('家人身份 ' + fam) if fam else '未确认身份'
        if fam and prev and prev != fam:
            detail += ' · 原为 ' + prev
        return '进入家人端', detail, 'primary'
    if act == 'update_identity':
        return '更新家人身份', fam + ('' if not prev or prev == fam else ' · 原为 ' + prev), 'primary'
    return '切换角色 · %s' % (role or '未知'), fam or '—', 'muted'


def auth_today_text(logs):
    """今日鉴权动作汇总,如「今日 12 条:进入家人端 4 · 登录建档 3 · 获取验证码 3 · 进入老人端 2」。"""
    today = now_str()[:10]
    counts = []
    total = 0
    for e in (logs or []):
        if not isinstance(e, dict) or not str(e.get('time') or '').startswith(today):
            continue
        action = auth_event_view(e)[0]
        total += 1
        for item in counts:
            if item[0] == action:
                item[1] += 1
                break
        else:
            counts.append([action, 1])
    if not total:
        return '今日暂无鉴权记录'
    return '今日 %d 条:%s' % (total, ' · '.join('%s %d' % (a, n) for a, n in counts))


def auth_rows_html(logs, limit=AUTH_FLOW_ROWS):
    """鉴权流水:获取验证码 / 登录 / 登录失败 / 进入老人端或家人端 / 更新家人身份,最新在前。"""
    rows = ''
    for e in (logs or [])[:limit]:
        if not isinstance(e, dict):
            continue
        action, detail, kind = auth_event_view(e)
        rows += ('<tr><td>%s</td><td>%s</td><td><span class="tag %s">%s</span></td><td>%s</td></tr>' % (
            esc_html(_dash(e.get('time'), '--')), esc_html(_dash(e.get('phone'), '--')),
            kind, esc_html(action), esc_html(detail)))
    return rows or '<tr><td colspan="4" style="color:#888">暂无鉴权记录,App 获取验证码 / 登录 / 切换角色后会实时出现在这里</td></tr>'


def user_last_action(u, logs):
    """账号的最近一次鉴权动作;老数据没有该字段时从流水里回溯。"""
    if u.get('lastAction'):
        return '%s %s' % (u.get('lastActionTime', ''), u['lastAction'])
    phone = u.get('phone')
    for e in (logs or []):
        if isinstance(e, dict) and e.get('phone') == phone:
            action, detail, _ = auth_event_view(e)
            return '%s %s · %s' % (e.get('time', ''), action, detail)
    return '--'


def user_rows_html(users, logs):
    rows = ''
    for u in (users or []):
        phone = str(u.get('phone', ''))
        logins = u.get('loginCount')
        if logins is None:   # 升级前建档的账号:用流水里的登录次数补齐
            logins = sum(1 for e in (logs or []) if isinstance(e, dict) and e.get('phone') == phone and is_login_event(e))
        age = u.get('elderAge')
        age_text = '%s岁' % esc_html(age) if age not in (None, '') else '--'
        rows += ('<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%d 次</td><td>%s</td><td>%s</td></tr>' % (
            esc_html(phone), esc_html(_dash(u.get('elderName'), '--')), age_text,
            esc_html(role_label(u)), to_int(logins, 0),
            esc_html(_dash(u.get('lastLogin'), '--')), esc_html(user_last_action(u, logs))))
    return rows or '<tr><td colspan="7" style="color:#888">暂无登录账号</td></tr>'


# ---------- 联调测试:电脑模拟"家人端点提醒吃药" ----------
# 只有一台手机时,家人端和老人端在同一个设备上:本机发出的消息会被 App 当成"自己发的"而不弹出。
# 这里由后台扮演"另一台手机上的家人",经 MQTT 发布一条与家人端「提醒吃药」格式完全相同的 SyncEvent,
# 手机老人端收到后弹窗并语音播报,与真实双机链路一致。
def sim_family_label(data):
    # 提醒里显示的发送人:取后台最近操作且已确认身份的家人,如"女儿 张林"
    recent = sorted(data.get('users', []), key=lambda u: str(u.get('lastActionTime', '')), reverse=True)
    for u in recent:
        name = (u.get('familyName') or '').strip()
        if name:
            rel = (u.get('familyRelation') or '').strip()
            return (rel + ' ' + name) if rel else name
    return '家人'


def sim_reminder_event(from_name='家人'):
    now_ms = int(time.time() * 1000)
    msg = {
        "id": "pc_family_sim_%d_%d" % (now_ms, random.randint(0, 999999)),
        "kind": "reminder", "fromRole": "family", "toRole": "elder", "fromName": from_name,
        "text": "该吃药了,请按时服药并打卡",
        "time": datetime.now().strftime('%m-%d %H:%M'), "read": False, "status": "sent"
    }
    return {
        "id": "pc_family_sim_ev_%d_%d" % (now_ms, random.randint(0, 999999)),
        "from": "pc_family_sim", "role": "family", "type": "message", "ts": now_ms,
        "payload": json.dumps(msg, ensure_ascii=False)
    }


def mqtt_publish(topic, event):
    # 复用 publish.py 里零依赖的 MQTT 3.1.1 发布(同目录;按需加载并补上搜索路径)
    if BASE_DIR not in sys.path:
        sys.path.insert(0, BASE_DIR)
    import publish
    publish.mqtt_publish(topic, event, MQTT_BROKER[0], MQTT_BROKER[1])


def render_dashboard():
    data = read_data()
    users = data.get('users', [])
    logs = data.get('loginLogs', [])
    reports = data.get('reports', [])
    state = data.get('elderState', {})
    states = data.get('elderStates', {})
    photos = data.get('photos', [])

    auth_rows = auth_rows_html(logs)
    user_rows = user_rows_html(users, logs)
    auth_today = auth_today_text(logs)
    if len(logs) > AUTH_FLOW_ROWS:   # 流水默认收起:标题行只提示总条数
        auth_today += ' · 共 %d 条' % len(logs)

    rep_rows = ''.join(
        '<tr><td>%s</td><td>%s → %s</td><td>%s</td><td>%s</td></tr>' % (
            esc_html(r.get('time', '')), esc_html(r.get('fromName', '') + '(' + r.get('fromPhone', '') + ')'),
            esc_html(r.get('toFamily', '')), esc_html(r.get('elderName', '')), esc_html(r.get('summary', ''))
        ) for r in reports
    ) or '<tr><td colspan="4" style="color:#888">暂无分享周报</td></tr>'

    med_info = '%s/%s 次' % (state.get('takenCount', '-'), state.get('totalCount', '-'))
    bp_info = state.get('lastBp', '-')
    alert_info = '%s 条待处理' % state.get('pendingAlerts', 0)

    # 看板每 2 秒拉一次 /api/data 原地刷新(不整页重载),App 的同步一落盘这里立刻可见;
    # 「鉴权流水」默认收起(标题行始终显示今日汇总),点标题展开/收起,选择记在浏览器本机
    return """<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<title>颐养四季 · 后台数据看板</title>
<style>
body{font-family:"Microsoft YaHei",sans-serif;background:#F4F3FC;color:#1E1B3A;margin:0;padding:24px;}
.wrap{max-width:1100px;margin:0 auto;}
h1{color:#3A36A6;margin:0 0 6px;}
.sub{color:#68638C;margin-bottom:20px;font-size:13px;}
#live{font-weight:600;}#live.on{color:#2E9E6B;}#live.bad{color:#E03E4E;}
.bad{color:#E03E4E;font-weight:600;}
.tag{display:inline-block;padding:2px 9px;border-radius:999px;font-size:12px;white-space:nowrap;}
.tag.ok{background:#E4F7EE;color:#2E9E6B;}
.tag.primary{background:#ECEBFE;color:#3E3EA8;}
.tag.muted{background:#F1F0F7;color:#706E8A;}
.tag.bad{background:#FDECEF;color:#E03E4E;}
.hint{font-size:12px;font-weight:400;color:#68638C;margin-left:8px;}
.flow > summary{cursor:pointer;font-size:14px;font-weight:600;color:#3A36A6;margin:16px 0 12px;outline:none;user-select:none;}
.flow[open] > summary{margin-bottom:8px;}
details.card > summary{cursor:pointer;color:#68638C;font-size:13px;outline:none;}
.more{display:block;margin:14px auto 0;font:13px "Microsoft YaHei",sans-serif;color:#3E3EA8;background:#ECEBFE;border:0;border-radius:999px;padding:6px 18px;cursor:pointer;}
.simbtn{font:12px "Microsoft YaHei",sans-serif;color:#3E3EA8;background:#fff;border:1px solid #C9C5F2;border-radius:999px;padding:3px 12px;cursor:pointer;margin-left:4px;}
.simbtn:active{background:#ECEBFE;}
.simtip{color:#68638C;margin-left:8px;}
.grid{display:grid;grid-template-columns:repeat(4,1fr);gap:12px;margin-bottom:18px;}
.kpi{background:#fff;border-radius:16px;padding:14px 16px;box-shadow:0 6px 20px rgba(91,91,214,.08);}
.kpi b{font-size:22px;color:#5B5BD6;display:block;margin-top:4px;}
.card{background:#fff;border-radius:18px;padding:18px;margin-bottom:16px;box-shadow:0 6px 20px rgba(91,91,214,.08);}
h2{font-size:16px;margin:0 0 12px;color:#3A36A6;}
table{width:100%%;border-collapse:collapse;font-size:13px;}
th,td{padding:8px 10px;border-bottom:1px solid #E7E5F6;text-align:left;}
th{color:#68638C;font-weight:600;background:#F8F7FE;}
.accounts th,.accounts td{white-space:nowrap;}
.accounts th:last-child,.accounts td:last-child{white-space:normal;}
</style></head><body><div class="wrap">
<h1>颐养四季 · 后台数据中心</h1>
<div class="sub">实时持久化于 server/data.json · 刷新时间：<span id="stamp">%s</span> · 自动刷新：<span id="live" class="on">每 2 秒</span> · JSON 接口：<a href="/api/data">/api/data</a> · 联调测试：<button type="button" id="sim-reminder" class="simbtn">模拟家人端提醒吃药</button><span id="sim-result" class="simtip"></span></div>
<div class="grid">
  <div class="kpi"><span>注册/登录账号</span><b id="kpi-users">%d</b></div>
  <div class="kpi"><span>最新血压 / 用药</span><b id="kpi-bp">%s · %s</b></div>
  <div class="kpi"><span>告警状态</span><b id="kpi-alerts">%s</b></div>
  <div class="kpi"><span>留档照片 / 周报</span><b id="kpi-photos">%d / %d</b></div>
</div>
<div class="card"><h2>老人实时状态（App 打卡 / 录入 / 告警处理后自动同步）</h2><table><tr><th>老人</th><th>最新血压</th><th>今日用药</th><th>待处理告警</th><th>居家环境</th><th>最近同步</th></tr><tbody id="tbody-elders">%s</tbody></table></div>
<div class="card"><h2>账号与角色鉴权记录<span class="hint">实时 · 每 2 秒自动刷新</span></h2><table class="accounts"><tr><th>手机号</th><th>守护老人</th><th>年龄</th><th>当前进入端 / 登录的家人</th><th>登录次数</th><th>最近登录</th><th>最近鉴权动作</th></tr><tbody id="tbody-users">%s</tbody></table>
<details id="auth-flow" class="flow"><summary>鉴权流水<span class="hint" id="auth-today">%s</span></summary><table><tr><th>时间</th><th>手机号</th><th>动作</th><th>详情</th></tr><tbody id="tbody-auth">%s</tbody></table><div id="auth-more-wrap" style="display:none"></div></details></div>
<div class="card"><h2>已分享周报（家人跨账号同步）</h2><table><tr><th>时间</th><th>发送 → 接收</th><th>老人</th><th>周报摘要</th></tr><tbody id="tbody-reports">%s</tbody></table></div>
<details class="card"><summary>原始审计日志 JSON（最新 10 条）</summary><pre id="log-pre" style="font-size:12px;background:#F8F7FE;padding:12px;border-radius:12px;overflow:auto;margin-top:10px;">%s</pre></details>
</div>
<script>
(function () {
  var REFRESH_MS = 2000, inFlight = false, lastData = null, authShown = 30;
  function el(id) { return document.getElementById(id); }
  function esc(x) {
    return String(x).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#x27;');
  }
  function toInt(v, d) { var n = parseInt(v, 10); return isNaN(n) ? d : n; }
  function dash(v, d) { return (v === undefined || v === null || v === '') ? d : v; }
  function clock() {
    var d = new Date(), p = function (n) { return (n < 10 ? '0' : '') + n; };
    return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + ' ' + p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds());
  }
  function roleLabel(u) {
    var role = u.role || '';
    if (role === 'elder') { return '老人端'; }
    if (role === 'family') {
      var name = (u.familyName || '').trim(), rel = (u.familyRelation || '').trim();
      if (!name) { return '家人端 · 未确认身份'; }
      return '家人端 · ' + (rel ? rel + ' ' : '') + name;
    }
    return role || '未选';
  }
  function isLoginEvent(e) {
    return !!e && (e.action === 'login' || (!e.action && e.elderName !== undefined));
  }
  function authEventView(e) {
    var act = e.action || (e.elderName !== undefined ? 'login' : '');
    var fam = (e.family || '').trim(), prev = (e.prevFamily || '').trim(), role = e.role || '';
    if (act === 'send_code') { return ['获取验证码', '演示验证码 ' + (e.code || '--'), 'muted']; }
    if (act === 'login') {
      return ['登录建档', '守护老人 ' + dash(e.elderName, '--') + ' · ' + dash(e.elderAge, '--') + '岁 · 家人身份 ' + (fam || '未填写'), 'ok'];
    }
    if (act === 'login_failed') { return ['登录失败', '验证码不正确', 'bad']; }
    if (act === 'select_role' && role === 'elder') { return ['进入老人端', fam ? '身份 ' + fam : '—', 'ok']; }
    if (act === 'select_role' && role === 'family') {
      var fd = fam ? '家人身份 ' + fam : '未确认身份';
      if (fam && prev && prev !== fam) { fd += ' · 原为 ' + prev; }
      return ['进入家人端', fd, 'primary'];
    }
    if (act === 'update_identity') {
      return ['更新家人身份', fam + (!prev || prev === fam ? '' : ' · 原为 ' + prev), 'primary'];
    }
    return ['切换角色 · ' + (role || '未知'), fam || '—', 'muted'];
  }
  function authToday(logs) {
    var today = clock().slice(0, 10), counts = [], total = 0;
    (logs || []).forEach(function (e) {
      if (!e || typeof e !== 'object' || String(e.time || '').slice(0, 10) !== today) { return; }
      var k = authEventView(e)[0], hit = null;
      counts.forEach(function (c) { if (c[0] === k) { hit = c; } });
      if (hit) { hit[1]++; } else { counts.push([k, 1]); }
      total++;
    });
    if (!total) { return '今日暂无鉴权记录'; }
    return '今日 ' + total + ' 条:' + counts.map(function (c) { return c[0] + ' ' + c[1]; }).join(' · ');
  }
  function authRows(logs) {
    var list = (logs || []).slice(0, authShown).filter(function (e) { return e && typeof e === 'object'; });
    if (!list.length) { return '<tr><td colspan="4" style="color:#888">暂无鉴权记录,App 获取验证码 / 登录 / 切换角色后会实时出现在这里</td></tr>'; }
    return list.map(function (e) {
      var v = authEventView(e);
      return '<tr><td>' + esc(dash(e.time, '--')) + '</td><td>' + esc(dash(e.phone, '--')) + '</td><td><span class="tag ' + v[2] + '">' + esc(v[0]) +
        '</span></td><td>' + esc(v[1]) + '</td></tr>';
    }).join('');
  }
  function userLastAction(u, logs) {
    if (u.lastAction) { return (u.lastActionTime || '') + ' ' + u.lastAction; }
    for (var i = 0; i < (logs || []).length; i++) {
      var e = logs[i];
      if (e && e.phone === u.phone) { var v = authEventView(e); return (e.time || '') + ' ' + v[0] + ' · ' + v[1]; }
    }
    return '--';
  }
  function userRows(users, logs) {
    if (!users.length) { return '<tr><td colspan="7" style="color:#888">暂无登录账号</td></tr>'; }
    return users.map(function (u) {
      var logins = u.loginCount;
      if (logins === undefined || logins === null) {
        logins = (logs || []).filter(function (e) { return isLoginEvent(e) && e.phone === u.phone; }).length;
      }
      var ageText = (u.elderAge === undefined || u.elderAge === null || u.elderAge === '') ? '--' : (esc(u.elderAge) + '岁');
      return '<tr><td>' + esc(u.phone || '') + '</td><td>' + esc(dash(u.elderName, '--')) + '</td><td>' + ageText + '</td><td>' +
        esc(roleLabel(u)) + '</td><td>' + esc(logins) + ' 次</td><td>' + esc(dash(u.lastLogin, '--')) + '</td><td>' + esc(userLastAction(u, logs)) + '</td></tr>';
    }).join('');
  }
  function elderRows(states) {
    var list = Object.keys(states || {}).map(function (k) { return states[k]; }).filter(function (s) { return s && typeof s === 'object'; });
    list.sort(function (a, b) {
      var x = String(b.updatedAt || ''), y = String(a.updatedAt || '');
      return x < y ? -1 : (x > y ? 1 : 0);
    });
    if (!list.length) { return '<tr><td colspan="6" style="color:#888">暂无老人状态,App 登录并同步后自动出现</td></tr>'; }
    return list.map(function (st) {
      var parts = [], abnormal = false;
      (st.sensors || []).forEach(function (s) {
        var label = (s && s.label) || '', status = (s && s.status) || '正常';
        if (status !== '正常') { abnormal = true; }
        if (label) { parts.push(esc(label) + ' ' + esc(status)); }
      });
      var env = parts.length ? parts.join(' · ') : '--';
      if (abnormal) { env = '<span class="bad">' + env + '</span>'; }
      var pending = toInt(st.pendingAlerts, 0);
      return '<tr><td>' + esc(dash(st.elderName, '--') + ' · ' + dash(st.elderAge, '--') + '岁') + '</td><td>' + esc(dash(st.lastBp, '--/--')) +
        '</td><td>' + esc(dash(st.takenCount, '-')) + '/' + esc(dash(st.totalCount, '-')) + ' 次</td><td' + (pending > 0 ? ' class="bad"' : '') + '>' + pending +
        ' 条</td><td>' + env + '</td><td>' + esc(dash(st.updatedAt, '--')) + '</td></tr>';
    }).join('');
  }
  function reportRows(reports) {
    if (!reports.length) { return '<tr><td colspan="4" style="color:#888">暂无分享周报</td></tr>'; }
    return reports.map(function (r) {
      return '<tr><td>' + esc(r.time || '') + '</td><td>' + esc((r.fromName || '') + '(' + (r.fromPhone || '') + ')') + ' → ' + esc(r.toFamily || '') +
        '</td><td>' + esc(r.elderName || '') + '</td><td>' + esc(r.summary || '') + '</td></tr>';
    }).join('');
  }
  function authHint(logs, open) {
    var hint = authToday(logs);
    if (logs.length > authShown) {   // 收起时只提示总条数,展开后说明"先显示最新多少条"
      hint += open ? ' · 共 ' + logs.length + ' 条,先显示最新 ' + authShown + ' 条' : ' · 共 ' + logs.length + ' 条';
    }
    return hint;
  }
  function updateMore(logs) {
    var wrap = el('auth-more-wrap'), btn = el('auth-more'), more = logs.length > authShown;
    if (more && !btn) {
      btn = document.createElement('button');
      btn.id = 'auth-more';
      btn.type = 'button';
      btn.className = 'more';
      btn.onclick = function () { authShown = 100000; render(lastData); };
      wrap.appendChild(btn);
    }
    wrap.style.display = more ? '' : 'none';
    if (btn) { btn.textContent = '显示全部 ' + logs.length + ' 条'; }
  }
  function render(d) {
    d = d || {};
    var users = d.users || [], logs = d.loginLogs || [], reports = d.reports || [], state = d.elderState || {}, photos = d.photos || [];
    lastData = d;
    el('kpi-users').textContent = String(users.length);
    el('kpi-bp').textContent = dash(state.lastBp, '-') + ' · ' + dash(state.takenCount, '-') + '/' + dash(state.totalCount, '-') + ' 次';
    el('kpi-alerts').textContent = (toInt(state.pendingAlerts, 0)) + ' 条待处理';
    el('kpi-photos').textContent = photos.length + ' / ' + reports.length;
    el('tbody-elders').innerHTML = elderRows(d.elderStates || {});
    el('tbody-users').innerHTML = userRows(users, logs);
    el('auth-today').textContent = authHint(logs, el('auth-flow').open);
    // 鉴权流水收起时不重绘表格(省电),展开的那一刻再画
    if (el('auth-flow').open) {
      el('tbody-auth').innerHTML = authRows(logs);
      updateMore(logs);
    }
    el('tbody-reports').innerHTML = reportRows(reports);
    el('log-pre').textContent = JSON.stringify(logs.slice(0, 10), null, 2);
  }
  function tick() {
    if (inFlight) { return; }
    inFlight = true;
    fetch('/api/data', { cache: 'no-store' }).then(function (r) { return r.json(); }).then(function (j) {
      render(j.data);
      el('stamp').textContent = clock();
      el('live').textContent = '每 2 秒';
      el('live').className = 'on';
    }).catch(function () {
      el('live').textContent = '连接中断,重试中…';
      el('live').className = 'bad';
    }).then(function () { inFlight = false; });
  }
  // 鉴权流水默认收起(不占位置);展开/收起的选择记在本机浏览器里,下次打开看板沿用
  var flow = el('auth-flow');
  try {
    flow.open = localStorage.getItem('yian-auth-flow') === 'open';
  } catch (e) {
    flow.open = false;
  }
  flow.addEventListener('toggle', function () {
    try {
      localStorage.setItem('yian-auth-flow', flow.open ? 'open' : 'closed');
    } catch (e) {
      // 浏览器不允许本地存储时忽略
    }
    if (flow.open && lastData !== null) {
      render(lastData);
    }
  });
  // 联调测试:后台扮演"另一台手机上的家人"发一条提醒吃药,手机停在老人端时会弹窗并语音播报
  el('sim-reminder').addEventListener('click', function () {
    var out = el('sim-result'), btn = el('sim-reminder');
    btn.disabled = true;
    out.textContent = '发送中…';
    fetch('/api/sim/reminder', { method: 'POST' }).then(function (r) { return r.json(); }).then(function (j) {
      if (!j.ok) {
        out.textContent = j.error || '发送失败';
        return;
      }
      var m = JSON.parse(j.event.payload);
      out.textContent = '已发送(来自 ' + m.fromName + ')。手机停在老人端时会立即弹窗并语音播报;当时在家人端的话这条会被忽略,切到老人端后需再点一次。';
    }).catch(function () {
      out.textContent = '后台未响应';
    }).then(function () { btn.disabled = false; });
  });
  setInterval(tick, REFRESH_MS);
})();
</script>
</body></html>""" % (
        esc_html(now_str()), len(users), esc_html(bp_info), esc_html(med_info), esc_html(alert_info),
        len(photos), len(reports), elder_rows_html(states), user_rows, auth_today, auth_rows, rep_rows,
        esc_html(json.dumps(logs[:10], ensure_ascii=False, indent=2))
    )


class Handler(BaseHTTPRequestHandler):
    # 连接空闲超时:只连不发(浏览器预连接/半开连接)的套接字最多占用一个线程 IDLE_TIMEOUT 秒,
    # 之后被主动关闭;配合多线程服务,这类连接再也不会堵住 App 的同步与轮询。
    timeout = IDLE_TIMEOUT

    def log_message(self, fmt, *args):
        print('[%s] %s' % (datetime.now().strftime('%H:%M:%S'), fmt % args), flush=True)

    def log_request(self, code='-', size='-'):
        pass  # 请求结果统一在 _send() 里按"是否真正发回客户端"记录

    def log_error(self, fmt, *args):
        if fmt == 'Request timed out: %r':
            print('[%s] 空闲连接 %s:%s %d 秒内未发送任何请求,已关闭(不影响其它请求)' % (
                datetime.now().strftime('%H:%M:%S'), self.client_address[0], self.client_address[1], IDLE_TIMEOUT), flush=True)
            return
        super().log_error(fmt, *args)

    def handle(self):
        # 客户端在发来请求前就复位/断开(浏览器预连接被回收、App 超时取消)时静默结束,不打印堆栈
        try:
            super().handle()
        except (ConnectionError, TimeoutError):
            self.close_connection = True

    def _send(self, body, content_type, code=200):
        """发送响应。客户端(App/浏览器)已超时断开时静默结束:只记一行日志,不再回 500、不再打印堆栈。"""
        ok = True
        try:
            self.send_response(code)
            self.send_header('Content-Type', content_type)
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except OSError as e:
            # ConnectionAbortedError / ConnectionResetError / BrokenPipeError / TimeoutError 都是 OSError 子类
            ok = False
            self.close_connection = True
            print('    [client gone] %s %s (%s)' % (self.command, self.path, type(e).__name__), flush=True)
        ms = int((time.time() - getattr(self, '_t0', time.time())) * 1000)
        print('[%s] "%s" %s - %dms' % (
            datetime.now().strftime('%H:%M:%S'), self.requestline, code if ok else 'client-gone', ms), flush=True)
        return ok

    def _send_json(self, obj, code=200):
        return self._send(json.dumps(obj, ensure_ascii=False).encode('utf-8'), 'application/json; charset=utf-8', code)

    def _send_html(self, content, code=200):
        return self._send(content.encode('utf-8'), 'text/html; charset=utf-8', code)

    def _send_bytes(self, body, content_type, code=200):
        return self._send(body, content_type, code)

    def _read_json(self):
        length = int(self.headers.get('Content-Length', '0'))
        if length <= 0:
            return {}
        raw = self.rfile.read(length).decode('utf-8', errors='replace')
        return json.loads(raw)

    def do_GET(self):
        self._t0 = time.time()
        url = urlparse(self.path)
        qs = parse_qs(url.query)
        if url.path == '/':
            self._send_html(render_dashboard())
        elif url.path == '/api/ping':
            self._send_json({"ok": True, "server": "oldpeoples-server", "time": now_str()})
        elif url.path == '/api/drugs':
            q = unquote(qs.get('q', [''])[0])
            drugs = match_drugs(q)
            self._send_json({"ok": True, "count": len(drugs), "drugs": drugs})
        elif url.path == '/api/data':
            self._send_json({"ok": True, "data": read_data()})
        elif url.path == '/api/reports':
            elder = unquote(qs.get('elder', [''])[0]).strip()
            data = read_data()
            reps = data.get('reports', [])
            if elder:
                reps = [r for r in reps if (r.get('elderName') or '').strip() in ('', elder)]
            self._send_json({"ok": True, "reports": reps})
        elif url.path == '/api/elders':
            # 返回后台已登记/已同步的所有老人列表,供家人端「+ 绑定老人」一键关联
            data = read_data()
            states = data.get('elderStates', {})
            merged = {}
            for u in data.get('users', []):
                name = (u.get('elderName') or '').strip()
                phone = (u.get('phone') or '').strip()
                if not name:
                    continue
                key = phone or name
                if key not in merged:
                    merged[key] = {
                        "id": key,
                        "name": name,
                        "age": int(u.get('elderAge') or 72),
                        "phone": phone,
                        "liveAlone": True,
                        "lastBp": "--/--",
                        "takenCount": 0,
                        "totalCount": 0,
                        "pendingAlerts": 0,
                        "updatedAt": u.get('lastLogin', '')
                    }
            for k, st in states.items():
                name = (st.get('elderName') or '').strip()
                phone = (st.get('elderPhone') or '').strip()
                if not name:
                    continue
                key = phone or k or name
                base = merged.get(key, {
                    "id": key, "name": name, "age": int(st.get('elderAge') or 72),
                    "phone": phone, "liveAlone": bool(st.get('liveAlone', True))
                })
                base['name'] = name
                if st.get('elderAge'):
                    base['age'] = int(st.get('elderAge'))
                if phone:
                    base['phone'] = phone
                base['liveAlone'] = bool(st.get('liveAlone', base.get('liveAlone', True)))
                base['lastBp'] = st.get('lastBp', '--/--')
                base['takenCount'] = int(st.get('takenCount', 0))
                base['totalCount'] = int(st.get('totalCount', 0))
                base['pendingAlerts'] = int(st.get('pendingAlerts', 0))
                base['updatedAt'] = st.get('updatedAt', '')
                merged[key] = base
            elders = sorted(merged.values(), key=lambda x: x.get('updatedAt', ''), reverse=True)
            self._send_json({"ok": True, "count": len(elders), "elders": elders})
        elif url.path == '/api/elder/state':
            # 按 elderKey / phone / elderName 查询指定老人的实时状态快照
            elder_id = unquote(qs.get('id', [''])[0]).strip()
            elder_name = unquote(qs.get('elder', [''])[0]).strip()
            phone = unquote(qs.get('phone', [''])[0]).strip()
            data = read_data()
            states = data.get('elderStates', {})
            hit = None
            for cand in (phone, elder_id, elder_name):
                if cand and cand in states:
                    hit = states[cand]
                    break
            if hit is None:
                for st in states.values():
                    st_phone = (st.get('elderPhone') or '').strip()
                    st_name = (st.get('elderName') or '').strip()
                    if (phone and st_phone == phone) or (elder_name and st_name == elder_name):
                        hit = st
                        break
            if hit is None:
                self._send_json({"ok": True, "found": False, "state": None})
            else:
                self._send_json({"ok": True, "found": True, "state": hit})
        elif url.path == '/api/family':
            # 按当前守护老人筛选已登记的家人账号,避免不同老人的家人串入周报分享列表
            elder = unquote(qs.get('elder', [''])[0]).strip()
            data = read_data()
            fam = []
            for u in data.get('users', []):
                name = (u.get('familyName') or '').strip()
                if u.get('role') == 'family' and name:
                    if elder and (u.get('elderName') or '').strip() != elder:
                        continue
                    fam.append({"phone": u.get('phone', ''), "name": name,
                                "relation": (u.get('familyRelation') or '').strip()})
            self._send_json({"ok": True, "count": len(fam), "family": fam})
        elif url.path == '/api/tts':
            # 离线中文语音合成:GET /api/tts?text=要朗读的内容 -> 返回 16k/16bit/单声道 PCM 裸流
            text = unquote(qs.get('text', [''])[0]).strip()
            if not text:
                self._send_json({"ok": False, "error": "text required"}, 400)
                return
            pcm = synth_speech(text)
            if len(pcm) == 0:
                self._send_json({"ok": False, "error": "tts failed"}, 500)
                return
            self._send_bytes(pcm, 'application/octet-stream')
        else:
            self._send_json({"ok": False, "error": "not found"}, 404)

    def do_POST(self):
        self._t0 = time.time()
        url = urlparse(self.path)
        qs = parse_qs(url.query)
        try:
            if url.path == '/api/photo':
                length = int(self.headers.get('Content-Length', '0'))
                raw = self.rfile.read(length)
                if not raw:
                    self._send_json({"ok": False, "error": "empty body"}, 400)
                    return
                name = unquote(qs.get('name', ['photo.jpg'])[0])
                saved = save_uploaded_photo(raw, name)
                print('    saved photo -> %s (%d bytes)' % (saved, len(raw)))
                self._send_json({"ok": True, "saved": saved, "size": len(raw)})

            elif url.path == '/api/ocr/drug':
                length = int(self.headers.get('Content-Length', '0'))
                raw = self.rfile.read(length)
                if not raw:
                    self._send_json({"ok": False, "error": "empty body"}, 400)
                    return
                name = unquote(qs.get('name', ['drug.jpg'])[0])
                saved = save_uploaded_photo(raw, name)
                text = run_win_ocr(saved)
                drug, cands = match_drug_from_ocr(text)
                print('    OCR drug -> text=%s | matched=%s' % (text[:60], drug['name'] if drug else 'None'))
                self._send_json({
                    "ok": True, "saved": saved, "text": text,
                    "drug": drug, "candidates": cands
                })

            elif url.path == '/api/ocr/report':
                length = int(self.headers.get('Content-Length', '0'))
                raw = self.rfile.read(length)
                if not raw:
                    self._send_json({"ok": False, "error": "empty body"}, 400)
                    return
                name = unquote(qs.get('name', ['report.jpg'])[0])
                saved = save_uploaded_photo(raw, name)
                text = run_win_ocr(saved)
                vitals = parse_vitals_from_ocr(text)
                print('    OCR report -> vitals=%s' % vitals)
                self._send_json({
                    "ok": True, "saved": saved, "text": text, "vitals": vitals
                })

            elif url.path == '/api/asr':
                length = int(self.headers.get('Content-Length', '0'))
                raw = self.rfile.read(length)
                if not raw or len(raw) < 100:
                    self._send_json({"ok": False, "error": "录音内容为空"}, 400)
                    return
                text = run_win_asr(raw)
                self._send_json({"ok": True, "text": text})

            elif url.path == '/api/auth/send_code':
                body = self._read_json()
                phone = str(body.get('phone', '')).strip()
                if len(phone) != 11:
                    self._send_json({"ok": False, "error": "请输入11位手机号"}, 400)
                    return
                code = str(random.randint(1000, 9999))
                AUTH_CODES[phone] = {"code": code, "ts": time.time()}
                stamp = now_str()
                print('    [AUTH] phone=%s code=%s' % (phone, code))
                # 配置了短信服务就真实下发到手机;没配置则为 False,验证码由 App 内的短信横幅显示
                sms_sent = send_sms_real(phone, code)

                def _send_code(data):
                    for u in data['users']:
                        if u.get('phone') == phone:
                            u['lastAction'] = '获取验证码'
                            u['lastActionTime'] = stamp
                            break
                    data['loginLogs'].insert(0, {"time": stamp, "phone": phone, "action": "send_code", "code": code})
                    data['loginLogs'] = data['loginLogs'][:AUTH_LOG_MAX]

                update_data(_send_code)
                self._send_json({"ok": True, "phone": phone, "code": code, "sms": sms_sent})

            elif url.path == '/api/auth/login':
                body = self._read_json()
                phone = str(body.get('phone', '')).strip()
                code = str(body.get('code', '')).strip()
                elder_name = str(body.get('elderName', '张奶奶')).strip() or '张奶奶'
                elder_age = int(body.get('elderAge', 72) or 72)
                role = str(body.get('role', '')).strip()
                fam_rel = str(body.get('familyRelation', '')).strip()
                fam_name = str(body.get('familyName', '')).strip()
                saved_code = AUTH_CODES.get(phone, {}).get('code', '')
                if saved_code and code != saved_code:
                    stamp = now_str()
                    print('    [LOGIN FAILED] phone=%s' % phone)

                    def _login_failed(data):
                        for u in data['users']:
                            if u.get('phone') == phone:
                                u['lastAction'] = '登录失败 · 验证码不正确'
                                u['lastActionTime'] = stamp
                                break
                        data['loginLogs'].insert(0, {"time": stamp, "phone": phone, "action": "login_failed"})
                        data['loginLogs'] = data['loginLogs'][:AUTH_LOG_MAX]

                    update_data(_login_failed)
                    self._send_json({"ok": False, "error": "验证码不正确"}, 400)
                    return
                token = 'tok_%s_%d' % (phone[-4:] if len(phone) >= 4 else '0000', int(time.time()))
                stamp = now_str()

                def _login(data):
                    for u in data['users']:
                        if u.get('phone') == phone:
                            u['elderName'] = elder_name
                            u['elderAge'] = elder_age
                            if role:
                                u['role'] = role
                            if fam_name:
                                u['familyRelation'] = fam_rel
                                u['familyName'] = fam_name
                            u['lastLogin'] = stamp
                            u['token'] = token
                            if u.get('loginCount') is None:   # 升级前建档的账号:先用流水里留存的登录次数补齐
                                u['loginCount'] = sum(1 for e in data['loginLogs'] if isinstance(e, dict)
                                                      and e.get('phone') == phone and is_login_event(e))
                            u['loginCount'] = to_int(u.get('loginCount'), 0) + 1
                            u['lastAction'] = '登录建档'
                            u['lastActionTime'] = stamp
                            break
                    else:
                        data['users'].insert(0, {
                            "phone": phone, "elderName": elder_name, "elderAge": elder_age,
                            "role": role or "pending", "lastLogin": stamp, "token": token,
                            "familyRelation": fam_rel, "familyName": fam_name,
                            "loginCount": 1, "lastAction": "登录建档", "lastActionTime": stamp
                        })
                    cur_user = None
                    for u in data['users']:
                        if u.get('phone') == phone:
                            cur_user = u
                            break
                    data['loginLogs'].insert(0, {
                        "time": stamp, "phone": phone, "action": "login", "elderName": elder_name,
                        "elderAge": elder_age, "role": role or "logged_in",
                        "family": family_identity_text(cur_user) if cur_user else ''
                    })
                    data['loginLogs'] = data['loginLogs'][:AUTH_LOG_MAX]
                    return cur_user

                cur_user = update_data(_login)
                print('    [LOGIN] phone=%s elder=%s(%d) family=%s' % (
                    phone, elder_name, elder_age, family_identity_text(cur_user) if cur_user else '-'))
                self._send_json({
                    "ok": True, "token": token, "phone": phone, "elderName": elder_name, "elderAge": elder_age,
                    "familyRelation": (cur_user.get('familyRelation', '') if cur_user else ''),
                    "familyName": (cur_user.get('familyName', '') if cur_user else '')
                })

            elif url.path == '/api/auth/role':
                body = self._read_json()
                phone = str(body.get('phone', '')).strip()
                role = str(body.get('role', 'elder')).strip()
                fam_rel = str(body.get('familyRelation', '')).strip()
                fam_name = str(body.get('familyName', '')).strip()
                stamp = now_str()

                def _role(data):
                    cur_user = None
                    for u in data['users']:
                        if u.get('phone') == phone:
                            cur_user = u
                            break
                    if cur_user is None:
                        # 离线登录过、此刻才连上后台的账号:补建档案
                        cur_user = {"phone": phone, "elderName": "", "elderAge": "",
                                    "role": "pending", "lastLogin": now_str(), "token": "",
                                    "familyRelation": "", "familyName": ""}
                        data['users'].insert(0, cur_user)
                    # 该账号上一次留痕是否已是家人端:是,且这次换了家人身份 → 属于设置页的「切换家人身份」
                    was_family = False
                    for e in data['loginLogs']:
                        if isinstance(e, dict) and e.get('phone') == phone:
                            was_family = e.get('action') == 'select_role' and e.get('role') == 'family'
                            break
                    prev_identity = family_identity_text(cur_user)
                    cur_user['role'] = role
                    cur_user['lastLogin'] = stamp
                    identity = ''
                    # 进入家人端时登记/更新登录家人的身份(与手机号绑定)
                    if role == 'family' and fam_name:
                        cur_user['familyRelation'] = fam_rel
                        cur_user['familyName'] = fam_name
                        identity = family_identity_text(cur_user)
                    if role == 'family' and was_family and identity and identity != prev_identity:
                        action, label = 'update_identity', '更新家人身份'
                    else:
                        action, label = 'select_role', ('进入家人端' if role == 'family' else '进入老人端')
                    entry = {
                        "time": stamp, "phone": phone, "action": action, "role": role,
                        "family": family_identity_text(cur_user)
                    }
                    if role == 'family':
                        entry['prevFamily'] = prev_identity
                    data['loginLogs'].insert(0, entry)
                    data['loginLogs'] = data['loginLogs'][:AUTH_LOG_MAX]
                    cur_user['lastAction'] = label
                    cur_user['lastActionTime'] = stamp
                    return cur_user

                cur_user = update_data(_role)
                print('    [ROLE] phone=%s role=%s family=%s' % (phone, role, family_identity_text(cur_user) or '-'))
                self._send_json({"ok": True, "role": role, "familyRelation": cur_user.get('familyRelation', ''),
                                 "familyName": cur_user.get('familyName', '')})

            elif url.path == '/api/sync/state':
                body = self._read_json()
                key = str(body.get('elderPhone', '')).strip() or str(body.get('elderId', '')).strip() or str(body.get('elderName', '')).strip()

                def _apply_sync(data):
                    body['updatedAt'] = now_str()
                    if not key:
                        data['elderState'] = body
                        return 'ok'
                    states = data.setdefault('elderStates', {})
                    prev = states.get(key)
                    # 同一台设备迟到的旧快照(失败重试/请求乱序)不覆盖已存的更新数据;
                    # 不同设备(老人机/家人机)之间仍以后到者为准,保持原有口径
                    dev = str(body.get('deviceId', '') or '')
                    if dev and isinstance(prev, dict) and dev == str(prev.get('deviceId', '') or '') \
                            and state_ts(prev) > state_ts(body):
                        return 'stale'
                    states[key] = body
                    data['elderState'] = body
                    return 'ok'

                verdict = update_data(_apply_sync)
                self._send_json({"ok": True, "key": key, "stale": verdict == 'stale'})

            elif url.path == '/api/reports':
                body = self._read_json()
                rep = {
                    "id": str(body.get('id', 'rep_%d' % int(time.time() * 1000))),
                    "fromPhone": str(body.get('fromPhone', '')),
                    "fromName": str(body.get('fromName', '家人')),
                    "toFamily": str(body.get('toFamily', '其他家人')),
                    "elderName": str(body.get('elderName', '李奶奶')),
                    "summary": str(body.get('summary', '')),
                    "detail": str(body.get('detail', '')),
                    "time": str(body.get('time', now_str()))
                }

                def _save_report(data):
                    if any(r.get('id') == rep['id'] for r in data['reports']):
                        return False
                    data['reports'].insert(0, rep)
                    data['reports'] = data['reports'][:30]
                    return True

                update_data(_save_report)
                print('    [REPORT] %s -> %s' % (rep['fromName'], rep['toFamily']), flush=True)
                self._send_json({"ok": True, "report": rep})

            elif url.path == '/api/sim/reminder':
                # 联调测试:电脑模拟家人端点「提醒吃药」,手机老人端收到后弹窗 + 语音播报
                ev = sim_reminder_event(sim_family_label(read_data()))
                try:
                    mqtt_publish(SYNC_TOPIC, ev)
                except (OSError, RuntimeError) as e:
                    self._send_json({"ok": False, "error": "消息服务未连接(%s),请先启动 server/mini_broker.py" % type(e).__name__}, 502)
                    return
                print('    [SIM] family reminder -> %s | from=%s' % (SYNC_TOPIC, json.loads(ev['payload'])['fromName']), flush=True)
                self._send_json({"ok": True, "event": ev})

            else:
                self._send_json({"ok": False, "error": "not found"}, 404)
        except OSError as e:
            # 读取请求体/回写响应前客户端已超时断开:静默结束
            print('    [client gone] %s %s (%s)' % (self.command, self.path, type(e).__name__), flush=True)
        except Exception as e:
            self._send_json({"ok": False, "error": str(e)}, 500)


class Server(ThreadingHTTPServer):
    # 每个连接一个线程:浏览器预连接、慢速 OCR/TTS 都不会再阻塞 App 的同步与轮询
    daemon_threads = True
    # 等待队列:默认只有 5,后台稍慢时 App 排队的请求会被直接拒掉
    request_queue_size = 64


def main():
    os.makedirs(PHOTO_DIR, exist_ok=True)
    server = Server((HOST, PORT), Handler)
    print('======================================================')
    print(' 颐养四季后台服务器已启动  http://(本机IP):%d' % PORT)
    print(' 后台数据看板: http://127.0.0.1:%d/  (多线程并发,看板每 2 秒自动刷新)' % PORT)
    print(' 药盒/报告OCR: POST /api/ocr/drug  &  /api/ocr/report')
    print(' 鉴权与周报:   POST /api/auth/login & /api/reports')
    print(' 验证码短信:   %s' % ('已接入短信服务,验证码真实下发到手机' if sms_configured()
                                else '未配置短信服务,验证码由 App 内的短信横幅显示'))
    print(' 按 Ctrl+C 停止')
    print('======================================================', flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print('服务器已停止')


if __name__ == '__main__':
    main()
