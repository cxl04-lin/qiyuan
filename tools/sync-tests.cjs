// 把开发工作目录里散着的逻辑用例收进 tools/tests/,顺手把写死的路径改成"自己找"(见 tests/_proj.cjs)。
// 工作目录里那几份是日常在改的原件,这里只是副本:交仓库之前跑一遍(node sync-tests.cjs),
// 或者直接跑 tools/export-repo.py(它会先调这一步)。
//
// 用法: node sync-tests.cjs          同步全部
//       node sync-tests.cjs --check  只检查副本是不是最新的(不一样就返回 1),适合放在导出脚本里
'use strict';
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const WS = path.join(ROOT, '%P%');          // 开发时的工作目录(不进仓库)
const OUT = path.join(__dirname, 'tests');

// [工作目录里的原文件, tools/tests/ 里的文件名]
const MAP = [
  ['bp-logic-test.cjs', 'bp-test.cjs'],
  ['mibeacon-logic-test.cjs', 'mibeacon-test.cjs'],
  ['dose-logic-test.cjs', 'dose-test.cjs'],
  ['yangsheng/care-logic-test.cjs', 'care-test.cjs'],
  ['zc-medpics-test.cjs', 'medpics-test.cjs'],
  ['zc-widget-test.cjs', 'widget-test.cjs'],
  ['xiaoyi/xy-care-show-test.cjs', 'care-show-test.cjs'],
  ['xiaoyi/xy-elder-split-test.cjs', 'elder-split-test.cjs'],
  ['xiaoyi/xy-medphoto-test.cjs', 'medphoto-test.cjs']
];

// 原文件里写死的两样东西:DevEco Studio 自带的 TypeScript、工程目录
const TS_RE = /require\((['"])D:\/DevEcoStudioproject\/[^'"]*typescript\/lib\/typescript\.js\1\)/;
const ROOT_RE = /(['"])D:\/www\/com\/yian\/([^'"]*)\1/g;

function convert(src, name) {
  let out = src.replace(TS_RE, "require(require('./_proj.cjs').typescript())");
  out = out.replace(ROOT_RE, "(require('./_proj.cjs').root() + '/$2')");
  if (TS_RE.test(out) || ROOT_RE.test(out)) {
    throw new Error(name + ': 还有没替换掉的写死路径');
  }
  return '// 这一份是从开发工作目录同步来的副本,由 tools/sync-tests.cjs 生成;路径按 tests/_proj.cjs 自己找。\n'
    + '// 用法: node tools/tests/' + name + '\n' + out;
}

const check = process.argv.includes('--check');
let stale = 0;
let missing = 0;
for (const [from, to] of MAP) {
  const src = path.join(WS, from);
  const dst = path.join(OUT, to);
  if (!fs.existsSync(src)) {
    if (!fs.existsSync(dst)) {
      missing++;
      console.log('  ✗ 工作目录里没有 ' + from + ',tools/tests 里也没有 ' + to);
    } else {
      console.log('  - 工作目录里没有 ' + from + ',保留 tools/tests/' + to);
    }
    continue;
  }
  const want = convert(fs.readFileSync(src, 'utf8'), to);
  const have = fs.existsSync(dst) ? fs.readFileSync(dst, 'utf8') : '';
  if (want === have) {
    console.log('  = ' + to);
    continue;
  }
  stale++;
  if (check) {
    console.log('  ≠ ' + to + ' 和工作目录里的 ' + from + ' 不一样');
  } else {
    fs.writeFileSync(dst, want, 'utf8');
    console.log('  ✓ ' + to + '  ←  ' + from);
  }
}
console.log(check ? ('检查完:' + stale + ' 份过期,' + missing + ' 份缺失') : ('同步完:' + stale + ' 份更新了'));
// 检查模式:有过期 / 缺失才算失败;同步模式:只有"两边都没有"才算失败
process.exit(missing > 0 || (check && stale > 0) ? 1 : 0);
