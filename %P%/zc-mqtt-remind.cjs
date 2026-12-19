// 从电脑上冒充"家人手机":连到手机里的 MQTT 中转(默认本机托管,127.0.0.1:1883),
// ① 订阅 yian/presence,把手机报上来的心跳打出来(看设备在线状态是不是真的在报);
// ② 往 yian/sync 发一条"用药提醒"(和家人端点"提醒吃药"发出去的报文一样),看老人端收不收得到、有没有语音播报。
// 用法:
//   export MSYS_NO_PATHCONV=1
//   bash phone.sh 所用的同一个 hdc 先把端口转出来:hdc fport tcp:18830 tcp:1883
//   node zc-mqtt-remind.cjs [host] [port] [监听秒数]      默认 127.0.0.1 18830 20
// ---- MQTT 3.1.1 最小客户端(QoS0),只用到 CONNECT / SUBSCRIBE / PUBLISH ----
const net = require('net');
const host = process.argv[2] || '127.0.0.1';
const port = parseInt(process.argv[3] || '18830', 10);
const listenSec = parseInt(process.argv[4] || '20', 10);

function str(x) {
  const b = Buffer.from(x, 'utf8');
  const o = Buffer.alloc(2 + b.length);
  o.writeUInt16BE(b.length, 0);
  b.copy(o, 2);
  return o;
}
function pkt(head, body) {
  let x = body.length;
  const rl = [];
  do {
    let b = x % 128;
    x = Math.floor(x / 128);
    if (x > 0) b |= 128;
    rl.push(b);
  } while (x > 0);
  return Buffer.concat([Buffer.from([head]), Buffer.from(rl), body]);
}
function readStr(buf, at) {
  const n = buf.readUInt16BE(at);
  return [buf.toString('utf8', at + 2, at + 2 + n), at + 2 + n];
}
const stamp = () => new Date().toTimeString().slice(0, 8);

const sock = net.connect(port, host, () => {
  console.log(`[${stamp()}] tcp 已连上 ${host}:${port},发 CONNECT`);
  sock.write(pkt(0x10, Buffer.concat([str('MQTT'), Buffer.from([4, 2, 0, 60]), str('zc_tester')])));
});
sock.on('error', (e) => { console.log(`[${stamp()}] 出错: ${e.message}`); process.exit(1); });
sock.on('close', () => { console.log(`[${stamp()}] 连接断开`); });

let acc = Buffer.alloc(0);
let beats = 0;
sock.on('data', (chunk) => {
  acc = Buffer.concat([acc, chunk]);
  for (;;) {
    if (acc.length < 2) return;
    let mult = 1, remain = 0, i = 1, done = false;
    while (!done) {
      if (i >= acc.length) return;
      const b = acc[i++];
      remain += (b & 0x7f) * mult;
      mult *= 128;
      if ((b & 0x80) === 0) done = true;
    }
    if (acc.length < i + remain) return;
    const type = acc[0] & 0xf0;
    const body = acc.slice(i, i + remain);
    acc = acc.slice(i + remain);
    handle(type, body);
  }
});

function handle(type, body) {
  if (type === 0x20) {
    console.log(`[${stamp()}] CONNACK: ${body[1] === 0 ? '接入成功' : '被拒绝(' + body[1] + ')'}`);
    // 订阅设备心跳
    sock.write(pkt(0x82, Buffer.concat([Buffer.from([0, 1]), str('yian/presence'), Buffer.from([0])])));
    // 3 秒后发用药提醒(和家人端点"提醒吃药"是同一条报文:见 SyncService.makeEvent + Store.sendMessage)
    setTimeout(() => {
      const now = Date.now();
      const msg = {
        id: 'zc_msg_' + now, kind: 'reminder', fromRole: 'family', toRole: 'elder',
        fromName: '张小雅', text: '该吃药了,请按时服药并打卡',
        time: new Date().toTimeString().slice(0, 5), read: false, status: 'sent'
      };
      const ev = {
        id: 'zc_' + now, from: 'zc_tester', role: 'family', type: 'message', ts: now,
        payload: JSON.stringify(msg)
      };
      sock.write(pkt(0x30, Buffer.concat([str('yian/sync'), Buffer.from(JSON.stringify(ev))])));
      console.log(`[${stamp()}] 已发用药提醒 ${msg.id}`);
    }, 3000);
    return;
  }
  if (type === 0x30 || type === 0x32 || type === 0x34) {
    const [topic, at] = readStr(body, 0);
    const payload = body.toString('utf8', at);
    if (topic === 'yian/presence') {
      beats++;
      let b = {};
      try { b = JSON.parse(payload); } catch (e) { /* 非 JSON 原样打印 */ }
      console.log(`[${stamp()}] 心跳 #${beats}: ${b.role || ''} ${b.name || ''} fg=${b.fg}`);
    } else {
      console.log(`[${stamp()}] 收到 ${topic}: ${payload.slice(0, 160)}`);
    }
    return;
  }
}

setTimeout(() => {
  console.log(`[${stamp()}] 监听结束:一共收到 ${beats} 条心跳`);
  sock.write(pkt(0xe0, Buffer.alloc(0)));
  setTimeout(() => process.exit(0), 300);
}, listenSec * 1000);
