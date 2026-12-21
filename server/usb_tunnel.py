# -*- coding: utf-8 -*-
"""保持所有连着的鸿蒙设备(手机 / 平板 / 电脑)的 USB 反向端口转发不断。

设备上的 127.0.0.1:8000(后台) / 1883(MQTT) -> 本机。USB 重新枚举或 hdc 服务重启后转发会掉,
App 就连不上后台和消息服务(登录变成"离线登录",两台设备之间也就不再互通)。
这里每隔几秒检查一次,缺了就补上;只在状态变化时输出。

用法:
  python -I -X utf8 -u usb_tunnel.py            管所有连着的华为鸿蒙设备(手机 / 平板 / 电脑)
  python -I -X utf8 -u usb_tunnel.py --once     只补一次就退出
  python -I -X utf8 -u usb_tunnel.py 序列号...   只管指定的设备
"""
import subprocess
import sys
import time

sys.dont_write_bytecode = True
HDC = r'E:\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
PAIRS = [('tcp:8000', 'tcp:8000'), ('tcp:1883', 'tcp:1883')]
INTERVAL = 8


def hdc(args, timeout=15):
    try:
        r = subprocess.run([HDC] + args, capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=timeout)
        return (r.stdout or '') + (r.stderr or '')
    except Exception as e:   # noqa: BLE001
        return 'ERR %s' % e


def stamp():
    return time.strftime('%H:%M:%S')


def online_targets():
    out = hdc(['list', 'targets'])
    return [line.split()[0] for line in out.splitlines() if line.strip() and '[Empty]' not in line]


def is_huawei(target):
    # 只给华为鸿蒙设备建转发:开发板等其它 hdc 设备不加
    return 'huawei' in hdc(['-t', target, 'shell', 'param', 'get', 'const.product.brand']).lower()


def missing_pairs(target, listing):
    return [(a, b) for (a, b) in PAIRS
            if not any(line.startswith(target) and a in line and b in line and 'Reverse' in line
                       for line in listing.splitlines())]


def main():
    once = '--once' in sys.argv[1:]
    wanted = [a for a in sys.argv[1:] if a != '--once']
    managed = {}     # 序列号 -> 是否纳入管理(新出现的设备查一次品牌)
    was = None       # 上一次的状态,用来做到"只在变化时输出"
    while True:
        targets = online_targets()
        listing = hdc(['fport', 'ls'])
        restored = []
        ok_count = 0
        for t in targets:
            if t not in managed:
                managed[t] = True if t in wanted else is_huawei(t)
                print('[%s] %s %s' % (stamp(), 'manage' if managed[t] else 'skip (not HUAWEI)', t), flush=True)
            if not managed[t]:
                continue
            miss = missing_pairs(t, listing)
            for a, b in miss:
                res = hdc(['-t', t, 'rport', a, b]).strip().splitlines()
                restored.append('%s %s -> %s' % (t, a, res[-1] if res else ''))
            if not miss:
                ok_count += 1
        if restored:
            for line in restored:
                print('[%s] restored %s' % (stamp(), line), flush=True)
            was = 'restored'
        elif ok_count > 0 and was != 'ok':
            print('[%s] forwards ok: %s' % (stamp(), listing.strip().replace('\n', ' | ')), flush=True)
            was = 'ok'
        elif ok_count == 0 and was != 'none':
            print('[%s] no device connected (targets: %s)' % (stamp(), targets or 'none'), flush=True)
            was = 'none'
        if once:
            break
        time.sleep(INTERVAL)


if __name__ == '__main__':
    main()
