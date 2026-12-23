# -*- coding: utf-8 -*-
"""
极简 MQTT 3.1.1 broker(仅 QoS0,局域网演示/联调用)。
用途:在没有安装 Mosquitto 的 Windows 电脑上提供标准 1883 端口中转,
     让 RK2206 板子与手机/平板/模拟器上的「颐养四季」双向通信。
启动:python mini_broker.py   (监听 0.0.0.0:1883)
"""
import socket
import struct
import threading

HOST = '0.0.0.0'
PORT = 1883

clients_lock = threading.Lock()
clients = {}  # sock -> {'id': str, 'subs': set}


def read_exact(conn, n):
    buf = b''
    while len(buf) < n:
        chunk = conn.recv(n - len(buf))
        if not chunk:
            raise ConnectionError('peer closed')
        buf += chunk
    return buf


def read_remaining_len(conn):
    mult = 1
    val = 0
    while True:
        b = read_exact(conn, 1)[0]
        val += (b & 0x7F) * mult
        if b & 0x80 == 0:
            return val
        mult *= 128


def read_utf(data, pos):
    n = struct.unpack('!H', data[pos:pos + 2])[0]
    s = data[pos + 2:pos + 2 + n].decode('utf-8', 'replace')
    return s, pos + 2 + n


def encode_len(n):
    out = b''
    while True:
        d = n % 128
        n //= 128
        if n > 0:
            out += bytes([d | 0x80])
        else:
            out += bytes([d])
            return out


def encode_publish(topic, payload):
    tb = topic.encode('utf-8')
    body = struct.pack('!H', len(tb)) + tb + payload
    return bytes([0x30]) + encode_len(len(body)) + body


def route(topic, payload):
    with clients_lock:
        targets = []
        for c, info in clients.items():
            for t in info['subs']:
                if t == topic or (t.endswith('#') and topic.startswith(t[:-1])):
                    targets.append(c)
                    break
        for c in targets:
            try:
                c.sendall(encode_publish(topic, payload))
            except Exception:
                pass
    print('[ROUTE] %s -> %d client(s) | %s' % (topic, len(targets), payload.decode('utf-8', 'replace')), flush=True)


def serve(conn, addr):
    info = {'id': '%s:%d' % addr, 'subs': set()}
    conn.settimeout(600)
    try:
        first = read_exact(conn, 1)[0]
        if (first >> 4) != 1:
            return
        rem = read_remaining_len(conn)
        data = read_exact(conn, rem)
        pos = 0
        _, pos = read_utf(data, pos)   # protocol name
        pos += 1                       # protocol level
        pos += 1                       # connect flags
        pos += 2                       # keepalive
        if pos + 2 <= len(data):
            cid, pos = read_utf(data, pos)
            if cid:
                info['id'] = cid
        conn.sendall(bytes([0x20, 0x02, 0x00, 0x00]))  # CONNACK
        with clients_lock:
            clients[conn] = info
        print('[CONN] %s as %s' % (addr, info['id']), flush=True)
        while True:
            first = read_exact(conn, 1)[0]
            rem = read_remaining_len(conn)
            data = read_exact(conn, rem) if rem > 0 else b''
            ptype = first >> 4
            if ptype == 3:             # PUBLISH
                flags = first & 0x0F
                topic, pos = read_utf(data, 0)
                if flags & 0x06:       # QoS1/2 packet id
                    pos += 2
                route(topic, data[pos:])
            elif ptype == 8:           # SUBSCRIBE
                pid = struct.unpack('!H', data[0:2])[0]
                pos = 2
                subs = []
                while pos < len(data):
                    t, pos = read_utf(data, pos)
                    pos += 1           # requested QoS
                    subs.append(t)
                    info['subs'].add(t)
                resp = struct.pack('!H', pid) + bytes([0x00] * len(subs))
                conn.sendall(bytes([0x90]) + encode_len(len(resp)) + resp)
                print('[SUB] %s -> %s' % (info['id'], subs), flush=True)
            elif ptype == 12:          # PINGREQ
                conn.sendall(bytes([0xD0, 0x00]))
            elif ptype == 14:          # DISCONNECT
                break
    except Exception:
        pass
    finally:
        with clients_lock:
            clients.pop(conn, None)
        try:
            conn.close()
        except Exception:
            pass
        print('[DISC] %s' % info['id'], flush=True)


def main():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((HOST, PORT))
    srv.listen(32)
    print('[BROKER] MQTT 3.1.1 listening on %s:%d' % (HOST, PORT), flush=True)
    while True:
        conn, addr = srv.accept()
        threading.Thread(target=serve, args=(conn, addr), daemon=True).start()


if __name__ == '__main__':
    main()
