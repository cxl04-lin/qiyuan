# -*- coding: utf-8 -*-
"""
模拟 RK2206 v3.26 板端向 yian/sensor 上报报文(联调/演示用)。
用法(需先启动 server/mini_broker.py 或 Mosquitto 监听 1883):
  python publish.py drip    # 正常 -> 滴水(弹出滴水提醒 + 橙色滴水标)
  python publish.py soak    # 滴水满 5 分钟(弹出长期浸水提醒)
  python publish.py flood   # 洪水告警(type=water, state=1)
  python publish.py gas     # 燃气泄漏(type=gas, state=1)
  python publish.py fire    # 发现明火(type=fire, state=1)
  python publish.py clear   # 全部恢复正常并结案
"""
import json
import socket
import struct
import sys
import time


def enc_len(n):
    out = b''
    while True:
        d = n % 128
        n //= 128
        if n > 0:
            out += bytes([d | 0x80])
        else:
            out += bytes([d])
            return out


def mqtt_publish(topic, payload_dict, host='127.0.0.1', port=1883):
    payload = json.dumps(payload_dict, ensure_ascii=False).encode('utf-8')
    s = socket.create_connection((host, port), timeout=5)
    cid = b'rk2206_sim_' + str(int(time.time() * 1000)).encode()
    body = struct.pack('!H', 4) + b'MQTT' + bytes([4, 0x02]) + struct.pack('!H', 60)
    body += struct.pack('!H', len(cid)) + cid
    s.sendall(bytes([0x10]) + enc_len(len(body)) + body)
    ack = s.recv(4)
    if len(ack) < 4 or ack[0] != 0x20:
        raise RuntimeError('CONNACK expected')
    tb = topic.encode('utf-8')
    pbody = struct.pack('!H', len(tb)) + tb + payload
    s.sendall(bytes([0x30]) + enc_len(len(pbody)) + pbody)
    time.sleep(0.15)
    s.sendall(bytes([0xE0, 0x00]))
    s.close()
    print('[SENT]', topic, payload.decode('utf-8'))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'drip'
    host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
    topic = 'yian/sensor'
    if cmd == 'drip':
        mqtt_publish(topic, {
            'type': 'env', 'ppm': 12, 'temp': 25.0, 'water': True, 'status': '正常',
            'gas': '正常', 'fire': '正常', 'waterState': '滴水', 'soak': 0
        }, host)
    elif cmd == 'soak':
        mqtt_publish(topic, {
            'type': 'env', 'ppm': 12, 'temp': 25.0, 'water': True, 'status': '正常',
            'gas': '正常', 'fire': '正常', 'waterState': '滴水', 'soak': 5
        }, host)
    elif cmd == 'flood':
        mqtt_publish(topic, {'type': 'water', 'state': 1}, host)
        mqtt_publish(topic, {
            'type': 'env', 'ppm': 12, 'temp': 25.0, 'water': True, 'status': '异常',
            'gas': '正常', 'fire': '正常', 'waterState': '异常', 'soak': 1
        }, host)
    elif cmd == 'gas':
        mqtt_publish(topic, {'type': 'gas', 'state': 1}, host)
    elif cmd == 'fire':
        mqtt_publish(topic, {'type': 'fire', 'state': 1}, host)
    elif cmd == 'clear':
        for t in ('gas', 'fire', 'water'):
            mqtt_publish(topic, {'type': t, 'state': 0, 'ack': 1}, host)
        mqtt_publish(topic, {
            'type': 'env', 'ppm': 10, 'temp': 24.8, 'water': False, 'status': '正常',
            'gas': '正常', 'fire': '正常', 'waterState': '正常', 'soak': 0
        }, host)
    else:
        print('Usage: python publish.py [drip|soak|flood|gas|fire|clear] [broker_host]')


if __name__ == '__main__':
    main()
