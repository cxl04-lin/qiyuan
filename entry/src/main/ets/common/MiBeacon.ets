// 米家信标(MiBeacon,蓝牙服务数据 0xFE95)的解析和解密,以及米家智能电子血压计(ihealth.bpm.bpx1,产品 ID 8120)读数的解码。
// 这台血压计不提供标准的血压服务(蓝牙连上去只有小米的私有通道,读数要小米账号的钥匙),所以它不"连接",改成听广播:
// 测完的一两秒内它会把读数用米家信标广播出来(AES-CCM 加密,密钥 = 使用者小米账号里这台设备的 bindkey,16 字节),
// 这里收到就解开。平时它每 20–30 秒发一帧不带数据的心跳,心跳帧里带设备地址(解密要用),所以先开着监听等一帧心跳最稳。
// 协议依据:开源实现 github.com/gainaixiaobing/mijia-bp-health-bridge 的协议记录(MIT);向量抄在 %P%\bp-logic-test.cjs 里。
// 这个文件只做纯计算,不碰蓝牙和界面,能在电脑上单测。地址在这套代码里一律用"帧里倒着存的那 6 个字节"(macText 能转回正常的写法)

export const MI_PID_BPX1: number = 8120;
// 设备时间字段从 2000-01-01 00:00:00 UTC 起算的秒数,换成 Unix 时间要加这个数
const DEVICE_EPOCH: number = 946684800;

// 米家血压计解出来的一组读数
export class MiBpReading {
  sys: number = 0;
  dia: number = 0;
  pulse: number = 0;
  flags: number = 0;      // bit0 = 血压计提示心律不齐;别的位没核实过
  unix: number = 0;       // 血压计自己记的测量时间(Unix 秒)

  constructor(sys: number, dia: number, pulse: number, flags: number, unix: number) {
    this.sys = sys;
    this.dia = dia;
    this.pulse = pulse;
    this.flags = flags;
    this.unix = unix;
  }
}

// 解一帧的结果:reading 有值就是解开了;否则 error 是原因
//   truncated 帧不完整 / wrongProduct 不是这个型号 / noPayload 心跳帧,没带数据 / plaintext 带了数据却没加密(不该出现)
//   noMac 不知道设备地址 / noKey 没有密钥 / decrypt 校验不过(密钥或地址不对) / outOfRange 数值不像血压 / noObject 解开了但里面没有血压
export class MiDecode {
  reading: MiBpReading | null = null;
  error: string = '';
}

// 一帧米家信标(服务数据部分,不含开头的 UUID)
export class MiFrame {
  fc: number = 0;             // frame control
  pid: number = 0;            // 产品 ID
  counter: number = 0;
  mac: number[] = [];         // 帧里带的设备地址(6 字节,倒序存的原样);帧里没带就是空
  hasPayload: boolean = false; // 带数据(测完那几帧)
  encrypted: boolean = false;
  cipher: number[] = [];
  random: number[] = [];      // 帧尾的 3 字节随机数,拼 nonce 用
  tag: number[] = [];         // 帧尾的 4 字节校验
}

// 从蓝牙广播的原始数据里取出米家信标(服务数据,16 位 UUID 0xFE95,低位在前)。没有就返回空数组
export function miServiceData(adv: number[]): number[] {
  let i: number = 0;
  while (i + 1 < adv.length) {
    const len: number = adv[i];
    if (len === 0 || i + len >= adv.length) {
      break;
    }
    if (adv[i + 1] === 0x16 && len >= 2 && adv[i + 2] === 0x95 && adv[i + 3] === 0xfe) {
      return adv.slice(i + 4, i + 1 + len);
    }
    i += len + 1;
  }
  return [];
}

// 按米家信标的格式拆一帧。短于 5 字节(连产品 ID 都读不全)返回 null
export function parseMiFrame(sd: number[]): MiFrame | null {
  if (sd.length < 5) {
    return null;
  }
  const f: MiFrame = new MiFrame();
  f.fc = sd[0] | (sd[1] << 8);
  f.pid = sd[2] | (sd[3] << 8);
  f.counter = sd[4];
  let cur: number = 5;
  if ((f.fc & 0x10) !== 0) {        // bit4:带设备地址(6 字节)
    if (sd.length < cur + 6) {
      return null;
    }
    f.mac = sd.slice(cur, cur + 6);
    cur += 6;
  }
  if ((f.fc & 0x20) !== 0) {        // bit5:带 capability(置了 0x20 的话后面还多 1 字节)
    if (sd.length <= cur) {
      return null;
    }
    const cap: number = sd[cur];
    cur += 1;
    if ((cap & 0x20) !== 0) {
      cur += 1;
    }
  }
  f.hasPayload = (f.fc & 0x40) !== 0;   // bit6:带数据
  f.encrypted = (f.fc & 0x08) !== 0;    // bit3:数据是加密的
  if (f.hasPayload && f.encrypted) {
    if (sd.length < cur + 7 + 1) {
      return null;
    }
    f.cipher = sd.slice(cur, sd.length - 7);
    f.random = sd.slice(sd.length - 7, sd.length - 4);
    f.tag = sd.slice(sd.length - 4);
  }
  return f;
}

// 设备地址:帧里倒序存的 6 字节 ↔ 平时看到的写法(98:17:1A:80:78:52)
export function macText(mac: number[]): string {
  let s: string = '';
  for (let i = mac.length - 1; i >= 0; i--) {
    s += (i < mac.length - 1 ? ':' : '') + (mac[i] < 16 ? '0' : '') + mac[i].toString(16).toUpperCase();
  }
  return s;
}

export function macFromText(text: string): number[] {
  const parts: string[] = text.replace(/[^0-9a-fA-F]/g, '').match(/.{1,2}/g) ?? [];
  if (parts.length !== 6) {
    return [];
  }
  const out: number[] = [];
  for (let i = 5; i >= 0; i--) {
    out.push(parseInt(parts[i], 16));
  }
  return out;
}

// 32 位十六进制的密钥 → 16 个字节。不是正好 16 字节就返回空
export function keyFromHex(hex: string): number[] {
  const parts: string[] = hex.replace(/[^0-9a-fA-F]/g, '').match(/.{1,2}/g) ?? [];
  if (parts.length !== 16) {
    return [];
  }
  const out: number[] = [];
  for (let i = 0; i < 16; i++) {
    out.push(parseInt(parts[i], 16));
  }
  return out;
}

// AES-128,只会加密一个 16 字节块。这里只拿它拼 AES-CCM,一帧也就加解密十来个字节,用不着更快的东西。
// S 盒不手抄(256 个数容易抄错一个),按定义现算:GF(2^8) 上求逆,再做仿射变换
class Aes128 {
  private static readonly sbox: number[] = Aes128.makeSbox();
  private static readonly rcon: number[] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36];
  private w: number[] = [];   // 轮密钥,176 字节

  constructor(key: number[]) {
    const w: number[] = key.slice();
    for (let i = 16; i < 176; i += 4) {
      // 新的一个字 = 往前数第 4 个字(16 字节前)⊕ 上一个字(后者每 16 字节过一次:环移一位、过 S 盒、首字节异或轮常量)
      const prev: number[] = [w[i - 4], w[i - 3], w[i - 2], w[i - 1]];
      const back: number[] = [w[i - 16], w[i - 15], w[i - 14], w[i - 13]];
      if (i % 16 === 0) {
        const first: number = prev[0];
        prev[0] = Aes128.sbox[prev[1]] ^ Aes128.rcon[i / 16 - 1];
        prev[1] = Aes128.sbox[prev[2]];
        prev[2] = Aes128.sbox[prev[3]];
        prev[3] = Aes128.sbox[first];
      }
      w.push(back[0] ^ prev[0], back[1] ^ prev[1], back[2] ^ prev[2], back[3] ^ prev[3]);
    }
    this.w = w;
  }

  private static rotl(x: number, n: number): number {
    return ((x << n) | (x >>> (8 - n))) & 0xff;
  }

  private static makeSbox(): number[] {
    const s: number[] = new Array<number>(256).fill(0);
    let p: number = 1;
    let q: number = 1;
    do {
      // p 乘 3,q 除 3(等于乘 0xf6)
      p ^= p << 1;
      if ((p & 0x100) !== 0) {
        p ^= 0x11b;
      }
      p &= 0xff;
      q ^= q << 1;
      q ^= q << 2;
      q ^= q << 4;
      q &= 0xff;
      if ((q & 0x80) !== 0) {
        q ^= 0x09;
      }
      const x: number = q ^ Aes128.rotl(q, 1) ^ Aes128.rotl(q, 2) ^ Aes128.rotl(q, 3) ^ Aes128.rotl(q, 4);
      s[p] = (x ^ 0x63) & 0xff;
    } while (p !== 1);
    s[0] = 0x63;
    return s;
  }

  private static xtime(x: number): number {
    return ((x << 1) ^ ((x & 0x80) !== 0 ? 0x1b : 0)) & 0xff;
  }

  encrypt(block: number[]): number[] {
    const s: number[] = block.slice();
    for (let i = 0; i < 16; i++) {
      s[i] ^= this.w[i];
    }
    for (let round = 1; round <= 9; round++) {
      this.subShiftMix(s);
      for (let i = 0; i < 16; i++) {
        s[i] ^= this.w[round * 16 + i];
      }
    }
    // 最后一轮不混列
    for (let i = 0; i < 16; i++) {
      s[i] = Aes128.sbox[s[i]];
    }
    const t: number[] = s.slice();
    for (let c = 0; c < 4; c++) {
      for (let r = 0; r < 4; r++) {
        s[r + 4 * c] = t[r + 4 * ((c + r) % 4)];
      }
    }
    for (let i = 0; i < 16; i++) {
      s[i] ^= this.w[160 + i];
    }
    return s;
  }

  // 一轮里的字节替换、行移位、列混合(状态按列存:s[4c + r])
  private subShiftMix(s: number[]): void {
    for (let i = 0; i < 16; i++) {
      s[i] = Aes128.sbox[s[i]];
    }
    const t: number[] = s.slice();
    for (let c = 0; c < 4; c++) {
      for (let r = 0; r < 4; r++) {
        s[r + 4 * c] = t[r + 4 * ((c + r) % 4)];
      }
    }
    for (let c = 0; c < 4; c++) {
      const a0: number = s[4 * c];
      const a1: number = s[4 * c + 1];
      const a2: number = s[4 * c + 2];
      const a3: number = s[4 * c + 3];
      s[4 * c] = Aes128.xtime(a0) ^ Aes128.xtime(a1) ^ a1 ^ a2 ^ a3;
      s[4 * c + 1] = a0 ^ Aes128.xtime(a1) ^ Aes128.xtime(a2) ^ a2 ^ a3;
      s[4 * c + 2] = a0 ^ a1 ^ Aes128.xtime(a2) ^ Aes128.xtime(a3) ^ a3;
      s[4 * c + 3] = Aes128.xtime(a0) ^ a0 ^ a1 ^ a2 ^ Aes128.xtime(a3);
    }
  }
}

// AES-128 加密一个 16 字节块(App 里只由 aesCcmDecrypt 调用;单独拿出来是为了能用标准向量单测)
export function aesEncryptBlock(key: number[], block: number[]): number[] {
  return new Aes128(key).encrypt(block);
}

function bigEndian(v: number, width: number): number[] {
  const out: number[] = [];
  for (let i = width - 1; i >= 0; i--) {
    out.push(Math.floor(v / Math.pow(256, i)) & 0xff);
  }
  return out;
}

// 切成 16 字节一块,最后一块补 0
function blocks16(bytes: number[]): number[][] {
  const out: number[][] = [];
  for (let i = 0; i < bytes.length; i += 16) {
    const b: number[] = bytes.slice(i, i + 16);
    while (b.length < 16) {
      b.push(0);
    }
    out.push(b);
  }
  return out;
}

// AES-CCM 解密并校验(RFC 3610):校验不过返回 null。tag 长度 4–16 的偶数,nonce 7–13 字节
export function aesCcmDecrypt(key: number[], nonce: number[], cipher: number[], tag: number[], aad: number[]): number[] | null {
  const len: number = 15 - nonce.length;
  if (key.length !== 16 || len < 2 || len > 8 || tag.length < 4 || tag.length > 16 || tag.length % 2 !== 0) {
    return null;
  }
  const aes: Aes128 = new Aes128(key);
  // 明文 = 密文 异或 计数器 1、2、… 加出来的字节流
  const plain: number[] = [];
  let counter: number = 1;
  while (plain.length < cipher.length) {
    const head: number[] = [len - 1].concat(nonce);
    const ks: number[] = aes.encrypt(head.concat(bigEndian(counter, len)));
    for (let i = 0; i < 16 && plain.length < cipher.length; i++) {
      plain.push(cipher[plain.length] ^ ks[i]);
    }
    counter++;
  }
  // 校验值 = CBC-MAC(标志字节 | nonce | 明文长度,附加数据,明文;后两样各自补齐到 16 字节,不能拼在一起补)再异或 E(K, len-1 | nonce | 0…0)
  const flags: number = ((aad.length > 0 ? 1 : 0) << 6) | (((tag.length - 2) / 2) << 3) | (len - 1);
  let x: number[] = aes.encrypt([flags].concat(nonce, bigEndian(plain.length, len)));
  const macBlocks: number[][] = [];
  if (aad.length > 0) {
    const withLen: number[] = bigEndian(aad.length, 2).concat(aad);
    for (let i = 0; i < blocks16(withLen).length; i++) {
      macBlocks.push(blocks16(withLen)[i]);
    }
  }
  const plainBlocks: number[][] = blocks16(plain);
  for (let i = 0; i < plainBlocks.length; i++) {
    macBlocks.push(plainBlocks[i]);
  }
  for (let i = 0; i < macBlocks.length; i++) {
    for (let j = 0; j < 16; j++) {
      x[j] ^= macBlocks[i][j];
    }
    x = aes.encrypt(x);
  }
  const maskHead: number[] = [len - 1].concat(nonce);
  for (let i = 0; i < len; i++) {
    maskHead.push(0);
  }
  const mask: number[] = aes.encrypt(maskHead);
  let diff: number = 0;
  for (let i = 0; i < tag.length; i++) {
    diff |= (x[i] ^ mask[i]) ^ tag[i];
  }
  return diff === 0 ? plain : null;
}

// 解一帧米家血压计的广播。mac = 设备地址(帧里带了就用帧里的);key = 16 字节密钥
export function decodeBpx1(sd: number[], mac: number[], key: number[]): MiDecode {
  const r: MiDecode = new MiDecode();
  const f: MiFrame | null = parseMiFrame(sd);
  if (f === null) {
    r.error = 'truncated';
    return r;
  }
  if (f.pid !== MI_PID_BPX1) {
    r.error = 'wrongProduct';
    return r;
  }
  if (!f.hasPayload) {
    r.error = 'noPayload';
    return r;
  }
  if (!f.encrypted) {
    r.error = 'plaintext';
    return r;
  }
  const m: number[] = f.mac.length === 6 ? f.mac : mac;
  if (m.length !== 6) {
    r.error = 'noMac';
    return r;
  }
  if (key.length !== 16) {
    r.error = 'noKey';
    return r;
  }
  // nonce(12 字节)= 设备地址(倒序,即帧里的样子)| 产品号 2 字节 | 计数器 | 随机数
  const nonce: number[] = m.concat([sd[2], sd[3], f.counter]).concat(f.random);
  const plain: number[] | null = aesCcmDecrypt(key, nonce, f.cipher, f.tag, [0x11]);
  if (plain === null) {
    r.error = 'decrypt';
    return r;
  }
  // 解开以后是一串"对象":2 字节对象号 + 1 字节长度 + 值。血压对象长度是 9:时间 u32 | 收缩压 u16 | 舒张压 u8 | 脉率 u8 | 标志位 u8
  let i: number = 0;
  while (i + 3 <= plain.length) {
    const len: number = plain[i + 2];
    if (i + 3 + len > plain.length) {
      r.error = 'truncated';
      return r;
    }
    if (len === 9) {
      const v: number[] = plain.slice(i + 3, i + 12);
      // 低 24 位按位拼,最高 1 字节按数加(按位或会把 ≥ 2^31 的值变成负数)
      const t: number = (v[0] | (v[1] << 8) | (v[2] << 16)) + v[3] * 0x1000000;
      const sys: number = v[4] | (v[5] << 8);
      const dia: number = v[6];
      const pulse: number = v[7];
      // 人不可能的数不认,免得错的数据进了记录
      if (sys < 70 || sys > 260 || dia < 40 || dia > 160 || pulse < 30 || pulse > 220 || sys <= dia) {
        r.error = 'outOfRange';
        return r;
      }
      r.reading = new MiBpReading(sys, dia, pulse, v[8], DEVICE_EPOCH + t);
      return r;
    }
    i += 3 + len;
  }
  r.error = 'noObject';
  return r;
}
