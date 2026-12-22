// 语音播报播放器:三条路,前面的不通走后面的
//   ① 系统语音合成(Core Speech Kit 的 textToSpeech):手机自带的离线中文引擎,不依赖电脑,能念完整的药名;
//      extraParams 里带 isBackStage = true。注意 App 退到后台一小会儿就被系统暂停(鸿蒙不允许靠静音音频流保活),
//      所以提醒只在颐养四季开着(或刚退到后台那一小会儿)时才播得出来
//   ② 电脑上的语音服务 /api/tts(Windows 离线中文语音合成,16k/16bit/单声道 PCM)
//      → @kit.AudioKit AudioRenderer 经扬声器播放
//   ③ App 里内置的离线录音(rawfile/voice_remind.wav、voice_all_taken.wav,用 zc-make-clips.ps1 生成):
//      固定的两句话,不带老人名字和药名 —— 前两条都不通时用它,保证"语音提醒"一定出声
// 三条都不通才算"没出声"(onNoVoice 回调一次,调用方改成文字提示)。只用扬声器,和麦克风权限无关
import { http } from '@kit.NetworkKit';
import { audio } from '@kit.AudioKit';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ServerConfig } from './ServerConfig';

const DOMAIN: number = 0x0000;
const TAG: string = 'YianSpeech';

export class SpeechPlayer {
  // 读内置录音要用的上下文(EntryAbility 启动时登记)
  private static ctx: common.Context | null = null;
  private static renderer: audio.AudioRenderer | null = null;   // 走电脑语音 / 内置录音时的播放器
  private static playing: boolean = false;
  private static seq: number = 0;          // 每次 speakLines / stop 都加一:旧的播报链路看到序号变了就退出

  // ---------- 系统语音引擎 ----------
  private static engine: textToSpeech.TextToSpeechEngine | null = null;
  private static engineStarting: Promise<textToSpeech.TextToSpeechEngine | null> | null = null;
  private static engineBroken: boolean = false;    // 这台设备上引擎起不来:后面直接走电脑语音,不再反复试
  private static reqSeq: number = 0;
  // 正在播的那一句: requestId → 播完 / 出错 / 被打断时要通知谁
  private static pending: Map<string, (ok: boolean) => void> = new Map<string, (ok: boolean) => void>();

  static setContext(ctx: common.Context): void {
    SpeechPlayer.ctx = ctx;
  }

  // 这台设备有没有系统语音合成
  static hasSystemEngine(): boolean {
    try {
      const ok: boolean = canIUse('SystemCapability.AI.TextToSpeech');
      hilog.info(DOMAIN, TAG, 'system tts capability: %{public}s', `${ok}`);
      return ok;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'canIUse failed');
      return false;
    }
  }

  // 引擎最多等这么久(ms):创建引擎的回调要是迟迟不来,不能让播报卡死,到点先改走电脑语音
  private static readonly ENGINE_WAIT_MS: number = 4000;

  private static withTimeout(p: Promise<textToSpeech.TextToSpeechEngine | null>): Promise<textToSpeech.TextToSpeechEngine | null> {
    let timer: number = -1;
    const guard: Promise<null> = new Promise<null>((resolve: (v: null) => void) => {
      timer = setTimeout((): void => {
        resolve(null);
      }, SpeechPlayer.ENGINE_WAIT_MS);
    });
    const main: Promise<textToSpeech.TextToSpeechEngine | null> = p.then((e: textToSpeech.TextToSpeechEngine | null): textToSpeech.TextToSpeechEngine | null => {
      if (timer >= 0) {
        clearTimeout(timer);
      }
      return e;
    });
    return Promise.race([main, guard]);
  }

  // 引擎用的附加参数:允许后台播放
  private static extra(): Record<string, Object> {
    const e: Record<string, Object> = {
      'isBackStage': true
    };
    return e;
  }

  // 中文音色:13 = 灵小珊女声(官方推荐),0 是另一套内置音色。
  // 别的值不行:2026-12-17 在 Mate 60 Pro 上传 1 报 1002300003 "person not support",整条系统语音就断了
  private static readonly VOICE_MAIN: number = 13;
  private static readonly VOICE_FALLBACK: number = 0;

  private static createEngine(person: number): Promise<textToSpeech.TextToSpeechEngine> {
    const params: textToSpeech.CreateEngineParams = {
      language: 'zh-CN',
      person: person,
      online: 1,
      extraParams: SpeechPlayer.extra()
    };
    return textToSpeech.createEngine(params);
  }

  // 取引擎(第一次用到时创建并挂回调);拿不到返回 null
  private static getEngine(): Promise<textToSpeech.TextToSpeechEngine | null> {
    if (SpeechPlayer.engine !== null) {
      return Promise.resolve(SpeechPlayer.engine);
    }
    if (SpeechPlayer.engineBroken || !SpeechPlayer.hasSystemEngine()) {
      return Promise.resolve(null);
    }
    if (SpeechPlayer.engineStarting !== null) {
      return SpeechPlayer.engineStarting;
    }
    SpeechPlayer.engineStarting = SpeechPlayer.createEngine(SpeechPlayer.VOICE_MAIN)
      .catch((e1: BusinessError): Promise<textToSpeech.TextToSpeechEngine> => {
        // 推荐的那一声在这台设备上没装:换另一套内置音色再试一次
        hilog.info(DOMAIN, TAG, 'tts voice %{public}d unavailable (code=%{public}d), try voice %{public}d',
          SpeechPlayer.VOICE_MAIN, e1.code, SpeechPlayer.VOICE_FALLBACK);
        return SpeechPlayer.createEngine(SpeechPlayer.VOICE_FALLBACK);
      })
      .then((e: textToSpeech.TextToSpeechEngine): textToSpeech.TextToSpeechEngine => {
        e.setListener(SpeechPlayer.listener());
        SpeechPlayer.engine = e;
        SpeechPlayer.engineStarting = null;
        hilog.info(DOMAIN, TAG, 'system tts engine ready');
        return e;
      })
      .catch((err: BusinessError): null => {
        SpeechPlayer.engineStarting = null;
        SpeechPlayer.engineBroken = true;
        hilog.warn(DOMAIN, TAG, 'system tts engine unavailable, code=%{public}d %{public}s', err.code, err.message);
        return null;
      });
    return SpeechPlayer.engineStarting;
  }

  private static listener(): textToSpeech.SpeakListener {
    const l: textToSpeech.SpeakListener = {
      onStart: (requestId: string, response: textToSpeech.StartResponse): void => {
        hilog.info(DOMAIN, TAG, 'tts start %{public}s', requestId);
        if (!SpeechPlayer.pending.has(requestId)) {
          // 这一句还没真正开口就被 stop() 取消了(用户点了别的页面):那时引擎还没开始播,stop 可能被它当成"没东西可停",
          // 结果过一会儿照样整句念出来。所以等它一开口就再掐一次
          SpeechPlayer.hush('cancelled line just started');
        }
      },
      onComplete: (requestId: string, response: textToSpeech.CompleteResponse): void => {
        // type 1 = 播放完成(0 只是合成完成)
        if (response.type === 1) {
          hilog.info(DOMAIN, TAG, 'tts done %{public}s', requestId);
          SpeechPlayer.settle(requestId, true);
        }
      },
      onStop: (requestId: string, response: textToSpeech.StopResponse): void => {
        SpeechPlayer.settle(requestId, false);
      },
      onError: (requestId: string, errorCode: number, errorMessage: string): void => {
        hilog.warn(DOMAIN, TAG, 'tts error %{public}d %{public}s (%{public}s)', errorCode, errorMessage, requestId);
        SpeechPlayer.settle(requestId, false);
      }
    };
    return l;
  }

  // 一句播完 / 出错:通知等着的那个播报链路
  private static settle(requestId: string, ok: boolean): void {
    const r: ((ok: boolean) => void) | undefined = SpeechPlayer.pending.get(requestId);
    if (r === undefined) {
      return;
    }
    SpeechPlayer.pending.delete(requestId);
    r(ok);
  }

  private static settleAll(): void {
    const all: ((ok: boolean) => void)[] = Array.from(SpeechPlayer.pending.values());
    SpeechPlayer.pending.clear();
    for (const r of all) {
      r(false);
    }
  }

  // 用系统引擎念一句;resolve: true = 念完了,false = 出错或被打断
  private static speakWithEngine(engine: textToSpeech.TextToSpeechEngine, text: string): Promise<boolean> {
    return new Promise<boolean>((resolve: (ok: boolean) => void) => {
      SpeechPlayer.reqSeq = SpeechPlayer.reqSeq + 1;
      const id: string = 'yian_' + SpeechPlayer.reqSeq.toString();
      SpeechPlayer.pending.set(id, resolve);
      const params: textToSpeech.SpeakParams = {
        requestId: id,
        extraParams: SpeechPlayer.extra()
      };
      try {
        engine.speak(text, params);
      } catch (e) {
        SpeechPlayer.settle(id, false);
        return;
      }
      // 兜底:一直等不到"播完 / 出错"(比如系统把回调吞了),按字数估一个上限,到点就当这句没念成
      const guardMs: number = Math.max(8000, 4000 + text.length * 500);
      setTimeout((): void => {
        SpeechPlayer.settle(id, false);
      }, guardMs);
    });
  }

  static isPlaying(): boolean {
    return SpeechPlayer.playing;
  }

  // 让系统语音引擎停下来(它的 stop 是同步接口,回得很快;真正不出声是引擎内部的事,记一笔日志好对时间)。
  // 失败也不影响别的
  private static hush(why: string): void {
    const e: textToSpeech.TextToSpeechEngine | null = SpeechPlayer.engine;
    if (e === null) {
      return;
    }
    const at: number = Date.now();
    try {
      e.stop();
      hilog.info(DOMAIN, TAG, 'tts stop returned (%{public}s) in %{public}d ms', why, Date.now() - at);
    } catch (err) {
      // 引擎正忙等情况:忽略
      hilog.warn(DOMAIN, TAG, 'tts stop threw (%{public}s)', why);
    }
  }

  // 停止当前播报(切换页面 / 用户再次点击时调用)
  static stop(): void {
    const busy: boolean = SpeechPlayer.playing || SpeechPlayer.pending.size > 0;
    const myStop: number = SpeechPlayer.seq + 1;
    SpeechPlayer.seq = myStop;
    SpeechPlayer.playing = false;
    SpeechPlayer.settleAll();
    SpeechPlayer.hush('stop');
    if (busy) {
      // 兜底:刚开口时收到的 stop 有的引擎不认,过 200 毫秒再停一次。这期间要是又开始念新的一句(seq 变了),就不再多停
      setTimeout((): void => {
        if (SpeechPlayer.seq === myStop) {
          SpeechPlayer.hush('stop again');
        }
      }, 200);
    }
    const r: audio.AudioRenderer | null = SpeechPlayer.renderer;
    SpeechPlayer.renderer = null;
    if (r !== null) {
      try {
        r.stop(() => {
          try {
            r.release();
          } catch (e) {
            // 忽略释放异常
          }
        });
      } catch (e) {
        try {
          r.release();
        } catch (e2) {
          // 忽略释放异常
        }
      }
    }
  }

  // 拉取一段 PCM 语音(USB 隧道优先,秒回落局域网)
  private static baseUrls(): string[] {
    const lan: string = ServerConfig.getBaseUrl();
    const local: string = 'http://127.0.0.1:8000';
    return lan === local ? [local] : [local, lan];
  }

  private static async fetchPcm(text: string): Promise<ArrayBuffer | null> {
    const urls: string[] = SpeechPlayer.baseUrls();
    for (const base of urls) {
      const url: string = base + '/api/tts?text=' + encodeURIComponent(text);
      const req = http.createHttp();
      try {
        const resp = await req.request(url, {
          method: http.RequestMethod.GET,
          expectDataType: http.HttpDataType.ARRAY_BUFFER,
          connectTimeout: base.indexOf('127.0.0.1') >= 0 ? 1500 : 4000,
          readTimeout: 20000
        });
        if (resp.responseCode === 200 && resp.result instanceof ArrayBuffer && resp.result.byteLength > 1000) {
          return resp.result as ArrayBuffer;
        }
      } catch (e) {
        // 尝试下一个候选地址
      } finally {
        req.destroy();
      }
    }
    return null;
  }

  private static async playPcm(pcm: ArrayBuffer): Promise<void> {
    const opts: audio.AudioRendererOptions = {
      streamInfo: {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      },
      rendererInfo: {
        usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
        rendererFlags: 0
      }
    };
    const r: audio.AudioRenderer = await audio.createAudioRenderer(opts);
    SpeechPlayer.renderer = r;
    await r.start();
    // 按 ~0.5 秒分片写入,保证播放平稳不欠载
    const chunkSize: number = 16000 * 2 / 2;
    let offset: number = 0;
    const total: number = pcm.byteLength;
    const mySeq: number = SpeechPlayer.seq;
    while (offset < total && mySeq === SpeechPlayer.seq) {
      const end: number = Math.min(total, offset + chunkSize);
      const written: number = await r.write(pcm.slice(offset, end));
      if (written <= 0) {
        break;
      }
      offset = offset + written;
    }
    // 等待缓冲区尾部播放完毕再释放(按剩余数据长度估算)
    const tailMs: number = 600;
    await new Promise<void>((resolve: () => void) => {
      setTimeout(() => { resolve(); }, tailMs);
    });
    if (mySeq === SpeechPlayer.seq) {
      try {
        await r.stop();
        await r.release();
      } catch (e) {
        // 忽略释放异常
      }
      SpeechPlayer.renderer = null;
    }
  }

  // 读 App 里内置的一段录音(rawfile 里的 wav:16k / 16bit / 单声道,44 字节文件头),去掉文件头就是 PCM。
  // 文件不存在 / 读不出来返回 null
  private static async fetchClip(rawName: string): Promise<ArrayBuffer | null> {
    const ctx: common.Context | null = SpeechPlayer.ctx;
    if (ctx === null) {
      return null;
    }
    try {
      const data: Uint8Array = await ctx.resourceManager.getRawFileContent(rawName);
      if (data.byteLength <= 44) {
        return null;
      }
      const all: ArrayBuffer = data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength);
      return all.slice(44);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'clip %{public}s not found', rawName);
      return null;
    }
  }

  // 电脑语音这条路:取 PCM → 播放。返回 true = 念完了
  private static async speakViaServer(text: string, mySeq: number): Promise<boolean> {
    const pcm: ArrayBuffer | null = await SpeechPlayer.fetchPcm(text);
    if (SpeechPlayer.seq !== mySeq) {
      return false;
    }
    if (pcm === null) {
      return false;
    }
    try {
      await SpeechPlayer.playPcm(pcm);
    } catch (e) {
      return false;
    }
    return SpeechPlayer.seq === mySeq;
  }

  // 内置录音这条路(最后兜底)。返回 true = 念完了
  private static async speakViaClip(rawName: string, mySeq: number): Promise<boolean> {
    const pcm: ArrayBuffer | null = await SpeechPlayer.fetchClip(rawName);
    if (SpeechPlayer.seq !== mySeq) {
      return false;
    }
    if (pcm === null) {
      return false;
    }
    try {
      await SpeechPlayer.playPcm(pcm);
    } catch (e) {
      return false;
    }
    hilog.info(DOMAIN, TAG, 'clip %{public}s done', rawName);
    return SpeechPlayer.seq === mySeq;
  }

  // 逐条朗读文本(高亮回调与语音同步推进);onNoVoice:三条路都没出声时回调一次(调用方改用文字提示)。
  // clip = 前两条路都不通时改放的内置录音名(rawfile 里的文件名),不传 = 没有兜底。
  // 返回后立刻开始念;返回的 Promise 在全部念完 / 被打断时结束
  static async speakLines(lines: string[], onLineStart: (idx: number) => void, onDone: () => void,
    onNoVoice?: () => void, clip?: string): Promise<void> {
    if (lines.length === 0) {
      onDone();
      return;
    }
    SpeechPlayer.stop();
    SpeechPlayer.playing = true;
    const mySeq: number = SpeechPlayer.seq + 1;
    SpeechPlayer.seq = mySeq;
    const engine: textToSpeech.TextToSpeechEngine | null = await SpeechPlayer.withTimeout(SpeechPlayer.getEngine());
    if (SpeechPlayer.seq !== mySeq) {
      return;
    }
    hilog.info(DOMAIN, TAG, 'speak via %{public}s, %{public}d chars', engine !== null ? 'system tts' : 'server tts', lines[0].length);
    let noVoice: boolean = false;
    for (let i = 0; i < lines.length; i++) {
      if (SpeechPlayer.seq !== mySeq) {
        return;
      }
      onLineStart(i);
      let done: boolean = false;
      if (engine !== null) {
        done = await SpeechPlayer.speakWithEngine(engine, lines[i]);
        if (SpeechPlayer.seq !== mySeq) {
          return;
        }
        if (!done) {
          hilog.info(DOMAIN, TAG, 'system tts failed, fall back to server');
        }
      }
      if (!done) {
        done = await SpeechPlayer.speakViaServer(lines[i], mySeq);
        if (SpeechPlayer.seq !== mySeq) {
          return;
        }
      }
      if (!done && clip !== undefined && clip.length > 0) {
        // 系统语音和电脑语音都没出声:放内置的那句固定的话
        done = await SpeechPlayer.speakViaClip(clip, mySeq);
        if (SpeechPlayer.seq !== mySeq) {
          return;
        }
      }
      if (!done) {
        // 两条路都没出声:按字数估算停留,保持助手页高亮动画的节奏
        noVoice = true;
        const waitMs: number = Math.min(6000, 400 + lines[i].length * 180);
        await new Promise<void>((resolve: () => void) => {
          setTimeout(() => { resolve(); }, waitMs);
        });
      }
    }
    SpeechPlayer.playing = false;
    if (noVoice && onNoVoice !== undefined) {
      onNoVoice();
    }
    if (SpeechPlayer.seq === mySeq) {
      onDone();
    }
  }
}
