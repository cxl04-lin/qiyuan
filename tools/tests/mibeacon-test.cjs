// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。
// 用法: node tools/tests/mibeacon-test.cjs
// Logic test for common/MiBeacon.ets of the 颐养四季 app (米家血压计 ihealth.bpm.bpx1 的广播解码).
// Runs on the PC without a phone: the .ets file is transpiled with DevEco's bundled TypeScript and executed in Node.
// The MiBeacon vectors are copied from the test fixtures of the open-source reference implementation
// (github.com/gainaixiaobing/mijia-bp-health-bridge, MIT); the AES block vector is FIPS-197 appendix C.1.
// The idle heartbeat at the end was recorded from the user's real monitor on 2026-12-17.
// Usage: node mibeacon-logic-test.cjs
'use strict';
const fs = require('fs');
const ts = require(require('./_proj.cjs').typescript());
const SRC = (require('./_proj.cjs').root() + '/entry/src/main/ets/common/MiBeacon.ets');

const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
const mod = { exports: {} };
new Function('require', 'module', 'exports', code)(() => { throw new Error('unexpected import'); }, mod, mod.exports);
const M = mod.exports;

const hex = (s) => { const out = []; for (let i = 0; i < s.length; i += 2) { out.push(parseInt(s.substr(i, 2), 16)); } return out; };
const KEY = '00112233445566778899aabbccddeeff';
const MAC = '8C:D0:B2:11:22:33';

let pass = 0;
let fail = 0;
function eq(actual, expected, label) {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a === b) { pass++; console.log('  ok   ' + label); } else { fail++; console.log('  FAIL ' + label + '\n         got      ' + a + '\n         expected ' + b); }
}
async function test(name, fn) {
  console.log('\n== ' + name);
  try { await fn(); } catch (e) { fail++; console.log('  FAIL threw: ' + (e && e.stack ? e.stack.split('\n').slice(0, 4).join(' | ') : e)); }
}
function reading(sd, key, mac) {
  const r = M.decodeBpx1(hex(sd), M.macFromText(mac || MAC), M.keyFromHex(key || KEY));
  return r.reading === null ? { error: r.error } : { sys: r.reading.sys, dia: r.reading.dia, pulse: r.reading.pulse, flags: r.reading.flags, unix: r.reading.unix };
}

(async () => {
  await test('AES-128 单块(FIPS-197 C.1)', async () => {
    const out = M.aesEncryptBlock(hex('000102030405060708090a0b0c0d0e0f'), hex('00112233445566778899aabbccddeeff'));
    eq(out.map((b) => b.toString(16).padStart(2, '0')).join(''), '69c4e0d86a7b0430d8cdb78070b4c55a', '标准向量');
  });

  await test('米家血压计的测量帧(开源实现的 14 条向量)', async () => {
    const basic = { sys: 118, dia: 80, pulse: 56, flags: 0, unix: 1791621268 };
    eq(reading('4850b81f07d9937222f85a1b7d6b5fd482a1b2c3124ab447'), basic, 'valid-basic:v5、加密、帧里不带地址');
    eq(reading('5850b81f07332211b2d08cd9937222f85a1b7d6b5fd482a1b2c3124ab447'), basic, 'valid-mac-in-frame:帧里带地址(倒序),要能跳过');
    eq(reading('6850b81f072000d9937222f85a1b7d6b5fd482a1b2c3124ab447'), basic, 'valid-capability:带 capability');
    eq(reading('4850b81f07d9937222f85a1b8f6b57ab83a1b2c3fc9a5164'), { sys: 132, dia: 88, pulse: 71, flags: 1, unix: 1791621268 }, 'valid-irregular-flag:心律不齐标志位');
    eq(reading('4850b81f07f6d779374f1d7f027fbab0b0944b60b6d6a1b2c3e9b1a538'), basic, 'valid-unknown-object-first:前面有个不认识的对象,要跳过');
    eq(reading('4850b81f07d99372364d0629736b40d082a1b2c348a6ace8'), { sys: 120, dia: 79, pulse: 60, flags: 0, unix: 946684800 }, 'timestamp-epoch-zero:时间 0 = 2000-01-01');
    eq(reading('0850b81f07'), { error: 'noPayload' }, 'heartbeat:没带数据');
    eq(reading('48500f270767360ab188e879be741dec77a1b2c39476119a'), { error: 'wrongProduct' }, 'wrong-product-id:别的米家设备');
    eq(reading('4050b81f071b560914b55c327600503800'), { error: 'plaintext' }, 'plaintext-payload:有数据却没加密');
    eq(reading('4850b81f07d9937222f85a1b7d6b5fd482a1b2c3124ab4b8'), { error: 'decrypt' }, 'tampered-tag:校验值被改,必须失败');
    eq(reading('4850b81f07d9937222f85a1b7d6b5fd482a1b2c3124ab447', 'ffeeddccbbaa99887766554433221100'), { error: 'decrypt' }, 'wrong-bindkey:别人的密钥,必须失败');
    eq(reading('4850b81f07d9937222f8'), { error: 'truncated' }, 'truncated:半截帧');
    eq(reading('4858b81f'), { error: 'truncated' }, 'too-short:连产品号都读不全');
    eq(reading('4850b81f07d9937222f85a1b276a5fd482a1b2c34c6a927b'), { error: 'outOfRange' }, 'systolic-out-of-range:收缩压 300');
    // 协议记录里标了数的那一帧(密钥不在记录里,只能验到"校验不过")
    eq(reading('4858b81f02a13836970d6cb77a78580bb074000 0f6038438'.replace(' ', '')), { error: 'decrypt' }, '协议记录里的实测帧:没有密钥时是 decrypt 而不是崩');
  });

  await test('没有地址 / 没有密钥时先说清楚缺什么', async () => {
    eq(M.decodeBpx1(hex('4850b81f07d9937222f85a1b7d6b5fd482a1b2c3124ab447'), [], M.keyFromHex(KEY)).error, 'noMac', '帧里不带地址、也没给地址:noMac');
    eq(M.decodeBpx1(hex('4850b81f07d9937222f85a1b7d6b5fd482a1b2c3124ab447'), M.macFromText(MAC), []).error, 'noKey', '没有密钥:noKey');
    eq(M.decodeBpx1(hex('5850b81f07332211b2d08cd9937222f85a1b7d6b5fd482a1b2c3124ab447'), [], M.keyFromHex(KEY)).reading !== null, true, '帧里自带地址:不用另外给地址也能解');
    eq(M.decodeBpx1(hex('5850b81f07332211b2d08cd9937222f85a1b7d6b5fd482a1b2c3124ab447'), M.macFromText('AA:BB:CC:DD:EE:FF'), M.keyFromHex(KEY)).reading !== null, true, '帧里自带地址时以帧里的为准');
  });

  await test('地址和密钥的写法', async () => {
    eq(M.macFromText('98:17:1A:80:78:52'), [0x52, 0x78, 0x80, 0x1a, 0x17, 0x98], '地址转成帧里倒序的 6 字节');
    eq(M.macText([0x52, 0x78, 0x80, 0x1a, 0x17, 0x98]), '98:17:1A:80:78:52', '再转回来');
    eq(M.macFromText('98-17-1a-80-78-52'), M.macFromText('98171A807852'), true, '带不带冒号、大小写都认');
    eq(M.macFromText('98:17:1A'), [], '少于 6 段:不要');
    eq(M.keyFromHex('0011-2233-4455-6677-8899-aabb-ccdd-eeff'), M.keyFromHex(KEY), true, '密钥带横线也认');
    eq(M.keyFromHex('00112233'), [], '密钥不是 16 字节:不要');
  });

  await test('真机录到的心跳帧(2026-12-17,用户的血压计)', async () => {
    const adv = '0201060f1695fe3058b81f005278801a1798081109696865616c74682e62706d2e62707831';
    const sd = M.miServiceData(hex(adv));
    eq(sd.length, 12, '从广播里取出 12 字节米家信标(帧头 5 + 地址 6 + capability 1)');
    const f = M.parseMiFrame(sd);
    eq([f.fc, f.pid, f.counter, f.hasPayload, f.encrypted], [0x5830, 8120, 0, false, false], 'frameControl 0x5830,产品 8120,不带数据');
    eq(M.macText(f.mac), '98:17:1A:80:78:52', '帧里的设备地址');
    eq(M.decodeBpx1(sd, f.mac, M.keyFromHex(KEY)).error, 'noPayload', '心跳帧:没有读数');
    eq(M.miServiceData(hex('07ff4c0012020002')), [], '别的广播里没有米家信标');
    eq(M.miServiceData(hex('021695fe30')), [], '米家信标被截断:不要,也不报错');
  });

  console.log(`\n${pass} 项通过,${fail} 项失败`);
  process.exit(fail ? 1 : 0);
})();
