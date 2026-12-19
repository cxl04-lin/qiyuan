// 把茶饮清单(编号、名字、茶类、偏温偏凉、材料、功效、适合谁)导出成 JSON,给挑配图的人/任务看
'use strict';
const fs = require('fs');
const path = require('path');
const ts = require('D:/DevEcoStudioproject/devecostudio-windows-26.0.0.851/DevEco Studio/plugins/codelinter/node_modules/typescript/lib/typescript.js');
global.$r = (n) => n;
const ROOT = 'D:/www/com/yian/entry/src/main/ets/common';
function load(rel) {
  const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
  const out = ts.transpileModule(src, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } });
  const mod = { exports: {} };
  new Function('require', 'exports', 'module', out.outputText)(() => ({}), mod.exports, mod);
  return mod.exports;
}
const { CareDB } = load('CareDB.ets');
const needs = CareDB.needs();
const teas = CareDB.teas().map((t) => {
  const parts = (t.parts || t.herbs || []).map((p) => (typeof p === 'string' ? p : (p.name || p.id))).join('、');
  return { id: t.id, name: t.name, need: t.need, need2: t.need2 || '', needName: CareDB.needName(t.need),
    warm: t.warm, parts: CareDB.partsText(t, false), effect: t.effect, notFor: t.notFor || '' };
});
const out = { needs: needs.map((n) => ({ id: n.id, name: n.name, sub: n.sub || '' })), teas };
fs.writeFileSync('D:/www/com/yian/%P%/care-photos/round4/teas.json', JSON.stringify(out, null, 1));
console.log('needs', out.needs.length, 'teas', teas.length);
const by = {};
for (const t of teas) { (by[t.needName] = by[t.needName] || []).push(t.name); }
for (const k of Object.keys(by)) console.log(k + ': ' + by[k].join('、'));
