// 认药盒(添加药品页用):照片上的字 → 药名。
// 顺序:本机文字识别(照片不出手机,不联网)→ 从读出来的字里认药名(DrugNameFinder);
//       这台手机本机认字用不了时,再试后台的文字识别服务。
// 认不出就如实说"没认出",让使用者手动选或输入。以前离线时会按图片颜色随便推荐三种药,那是假识别,已经去掉。
import { DrugServer } from './DrugServer';
import { DrugInfo } from './DrugDB';
import { BoxOcr } from './BoxOcr';
import { DrugNameFinder, NameHit } from './DrugNameFinder';

export interface OnDeviceDrugResult {
  ok: boolean;                  // 认出了药名
  drug: NameHit | null;         // 最可能的药名
  candidates: NameHit[];        // 其他可能(点一下换)
  engine: string;               // 用的哪种方式认的字
  rawText: string;              // 照片上读到的字(核对用)
  doseOnBox: string;            // 盒子上印的规格(如 5mg),没读到是 ''
  tip: string;                  // 给使用者看的一句话
}

export class OnDeviceDrugAI {
  static async recognizeDrug(localPath: string): Promise<OnDeviceDrugResult> {
    // 1) 本机认字
    const ocr = await BoxOcr.readText(localPath);
    if (ocr.ok) {
      const hits: NameHit[] = DrugNameFinder.find(ocr.lines);
      const dose: string = DrugNameFinder.doseOnBox(ocr.lines);
      if (hits.length > 0) {
        const top: NameHit = hits[0];
        const out: OnDeviceDrugResult = {
          ok: true,
          drug: top,
          candidates: hits.slice(1),
          engine: '本机认字',
          rawText: ocr.text,
          doseOnBox: dose,
          tip: top.info !== null
            ? `认出了「${top.name}」，剂量和时间已按常用量填好，请核对`
            : `读到了「${top.name}」，药库里没有这种药，剂量和时间请照盒子填`
        };
        return out;
      }
      const none: OnDeviceDrugResult = {
        ok: false, drug: null, candidates: [], engine: '本机认字', rawText: ocr.text, doseOnBox: dose,
        tip: '读到了盒子上的字，但没认出药名，可以从下面选，或手动输入'
      };
      return none;
    }

    // 2) 本机认字不可用(个别机型没有这项服务):再试后台的文字识别服务(需要连得上电脑上的后台)
    const server = await DrugServer.ocrDrug(localPath);
    if (server.ok && server.text.trim().length > 0) {
      const lines: string[] = [];
      for (const raw of server.text.split('\n')) {
        const line: string = raw.trim();
        if (line.length > 0 && !lines.includes(line)) {
          lines.push(line);
        }
      }
      const hits: NameHit[] = DrugNameFinder.find(lines);
      const dose: string = DrugNameFinder.doseOnBox(lines);
      // 后台自己匹配出的药也并进候选
      const sd: DrugInfo | null = server.drug;
      if (sd !== null && !hits.some((h: NameHit): boolean => h.info !== null && h.info.name === sd.name)) {
        const extra: NameHit = { name: sd.name, info: sd, score: 70 };
        hits.push(extra);
        hits.sort((a: NameHit, b: NameHit): number => b.score - a.score);
      }
      if (hits.length > 0) {
        const top: NameHit = hits[0];
        const out: OnDeviceDrugResult = {
          ok: true,
          drug: top,
          candidates: hits.slice(1),
          engine: '后台认字',
          rawText: server.text,
          doseOnBox: dose,
          tip: top.info !== null ? `认出了「${top.name}」，请核对剂量和时间` : `读到了「${top.name}」，请照盒子填剂量和时间`
        };
        return out;
      }
      const none: OnDeviceDrugResult = {
        ok: false, drug: null, candidates: [], engine: '后台认字', rawText: server.text, doseOnBox: dose,
        tip: '读到了盒子上的字，但没认出药名，可以从下面选，或手动输入'
      };
      return none;
    }

    // 3) 都不行:如实说,让人手动选
    const fail: OnDeviceDrugResult = {
      ok: false, drug: null, candidates: [], engine: '', rawText: '', doseOnBox: '', tip: ocr.why
    };
    return fail;
  }
}
