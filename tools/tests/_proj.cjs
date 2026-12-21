// 逻辑用例公用的两个路径:工程根目录、TypeScript。
// 用例原来写死了 D:/www/com/yian 和 DevEco Studio 的安装位置,换一台电脑就跑不了,所以改成自己找:
//   · 工程根 = 从这个文件一路往上找,第一个带 AppScope/app.json5 的目录
//   · TypeScript(把 .ets 转成 JS 用)按这个顺序找:
//       1) 环境变量 DEVECO_TYPESCRIPT 指的 typescript.js
//       2) DevEco Studio 自带的那一份(到几个常见安装位置里找;装在别处的话设环境变量 DEVECO_HOME 指到安装目录)
//       3) 在 tools/ 目录下 npm install 装的那一份(tools/package.json)
'use strict';
const fs = require('fs');
const path = require('path');

function root() {
  let d = __dirname;
  for (let i = 0; i < 8; i++) {
    if (fs.existsSync(path.join(d, 'AppScope', 'app.json5'))) {
      return d.replace(/\\/g, '/');
    }
    d = path.dirname(d);
  }
  throw new Error('没找到工程根目录(从这个文件往上应该有 AppScope/app.json5)');
}

// DevEco Studio 里 TypeScript 的位置(相对安装目录)
const TS_REL = 'plugins/codelinter/node_modules/typescript/lib/typescript.js';

function typescript() {
  const env = process.env.DEVECO_TYPESCRIPT;
  if (env && fs.existsSync(env)) {
    return env;
  }
  const bases = [
    process.env.DEVECO_HOME, 'D:/DevEcoStudioproject', 'C:/DevEcoStudioproject',
    'C:/Program Files/Huawei', 'D:/Program Files/Huawei'
  ].filter(Boolean);
  const cands = [];
  for (const b of bases) {
    cands.push(path.join(b, 'DevEco Studio', TS_REL));
    cands.push(path.join(b, TS_REL));
    try {
      for (const n of fs.readdirSync(b)) {
        cands.push(path.join(b, n, 'DevEco Studio', TS_REL));
        cands.push(path.join(b, n, TS_REL));
      }
    } catch (e) {
      // 这个目录不存在或者读不了,跳过
    }
  }
  for (const c of cands) {
    if (fs.existsSync(c)) {
      return c;
    }
  }
  try {
    return require.resolve('typescript');
  } catch (e) {
    throw new Error('没找到 TypeScript:设置环境变量 DEVECO_TYPESCRIPT 指到 DevEco Studio 自带的 typescript.js,'
      + '或者先在 tools/ 目录下执行 npm install');
  }
}

module.exports = { root, typescript };
