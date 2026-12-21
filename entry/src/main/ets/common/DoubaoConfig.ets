// 豆包(火山方舟)配置:API Key 由用户在设置页填写,存本地 PersistentStorage,不写死在代码里。
// 接口为 OpenAI 兼容格式,base url / model 固定官方值,一般不用改。
export class DoubaoConfig {
  static readonly ENDPOINT: string = 'https://ark.cn-beijing.volces.com/api/v3/chat/completions';
  static readonly MODEL: string = 'doubao-seed-2-1-pro-260915';

  // 系统提示词:让豆包以养老健康助手身份、用老人听得懂的话简短回答
  static readonly SYSTEM_PROMPT: string =
    '你是居家养老健康助手。请用简洁、口语化、老人能听懂的中文回答问题,控制在150字以内。' +
    '涉及用药和疾病时提醒遵医嘱、必要时就医,不编造具体药品剂量。';

  static getKey(): string {
    return (AppStorage.get('doubaoKey') as string) ?? '';
  }

  static setKey(key: string): void {
    AppStorage.set('doubaoKey', key.trim());
  }

  static configured(): boolean {
    return DoubaoConfig.getKey().length > 0;
  }
}
