// 养生页的数据:需求分类、药食同源材料、茶饮方、资料依据,以及"茶饮 × 在吃的药"的交叉检查。
// 三条规矩:
//   1) 茶饮里用到的材料只限于国家公布的"按照传统既是食品又是中药材的物质目录"(药食同源目录)和普通食物;
//   2) 每款茶写清楚:适合谁、不适合谁、怎么喝、喝多久;它是日常调理,不是药,不能代替治疗,也不说治病;
//   3) 材料和药物之间可能碍事的地方在这里登记,页面拿老人用药计划里的药来对,有交叉就提醒"先问医生"。
// 出处核查(2026-12-18 逐条打开官方页面、下载官方 PDF 核对过,网址见下面的 SOURCES):
//   · 目录一共 4 批:2002 年 87 种 + 2019 年 6 种(只当香辛料,本页没用到)+ 2023 年 9 种(党参、黄芪、西洋参、铁皮石斛、灵芝……)
//     + 2024 年 4 种(麦冬……)。公告附件里没有"每天吃多少克",只有安全限量;这里的用量参考《中国药典》和食养指南的原方
//   · 玫瑰花不在目录里,它是 2010 年第 3 号公告允许作为普通食品的;茶叶、柠檬、雪梨是日常食物
//   · 国家没有"养气血茶""解疲累茶"这样的官方配方,官方给的是食养指南里按证型的食药物质推荐和带用量的食养方。
//     所以茶饮分两种(Tea.off):true = 食养指南原方,用量照抄;false = 自己搭配的日常茶,材料都在目录里,不是官方配方
//   · 茶 × 药:西洋参(会让华法林效果变差)、甘草(升血压、排钾)有医疗机构的用药说明;其余几条是按药理做的保守提醒,没有逐条核实
// 药物一侧的标签(anticoag / hypoglyc / sedative / caffeine……)来自药品库(见 common/DrugDB 的 DrugInfo.tags)。

export interface Herb {
  id: string;            // 编号
  name: string;          // 名字(目录里的叫法)
  alias: string;         // 平时的叫法
  nature: string;        // 性味(《中国药典》的写法)
  feel: string;          // 给老人看的一句话:偏温 / 平和 / 偏凉
  effect: string;        // 功效(《中国药典》的写法)
  amount: string;        // 泡茶时常用的量
  catalog: string;       // 目录依据(CareSource 的编号);SHX = 2023 / 2024 年新增的,官方说孕妇、哺乳期、婴幼儿不推荐
  caution: string;       // 哪些人不宜
  medTags: string[];     // 和哪些药有关系(对应 DrugInfo.tags);空 = 没有登记要提醒的
  medLv: number[];       // 和 medTags 一一对应:1 留意 / 2 先问医生
  medNote: string;       // 有交叉时提醒的话
}

export interface TeaPart {
  herb: string;          // Herb 的编号
  amount: string;        // 这一味放多少
}

export interface TeaNeed {
  id: string;
  name: string;          // 需求的名字(养气血 / 解疲累 …)
  sub: string;           // 一句话说明(说的是表现,不是病)
}

export interface Tea {
  id: string;
  name: string;
  need: string;          // 主需求(TeaNeed 的编号)
  need2: string;         // 次需求('' = 没有)
  forText: string;       // 适合谁(描述表现,不写成"治病")
  effect: string;        // 功效一句话
  parts: TeaPart[];      // 材料
  extra: string;         // 普通食物类材料('' = 没有)
  method: string[];      // 做法,一步一句
  drink: string;         // 怎么喝、喝多久
  notFor: string;        // 不适合谁(不含"孕妇、哺乳期"这类,那部分按材料自动加,见 CareDB.notForOf)
  seasons: string[];     // 适合的季节(春 / 夏 / 秋 / 冬;四个都有 = 一年四季)
  audience: string[];    // 适合的人群:elder 老人 / worker 上班族、常熬夜的人
  warm: number;          // 1 偏温 / 0 平和 / -1 偏凉
  tags: string[];        // caffeine 含茶(咖啡因)/ sugar 含糖较多
  off: boolean;          // true = 国家卫健委食养指南里的原方(用量照抄)
  official: string;      // 是原方时写明出自哪份指南;自己搭配的为 ''
  sources: string[];     // 额外的资料依据(CareSource 的编号;材料的目录依据和《中国药典》由 CareDB.sourcesOf 自动加上)
}

export interface CareSource {
  id: string;
  org: string;           // 发布单位
  title: string;         // 名称
  date: string;          // 发布年份 / 日期
  url: string;           // 网址('' = 没有单独的页面)
}

// 一款茶和"在吃的药"对上的一条提醒
export interface MedCaution {
  medName: string;       // 药名(用药计划里的写法)
  herbName: string;      // 是哪味材料
  note: string;          // 提醒的话
  level: number;         // 1 留意 / 2 先问医生
}

const NEEDS: TeaNeed[] = [
  { id: 'qixue', name: '养气血', sub: '气色差、容易累、头晕心慌' },
  { id: 'pilao', name: '解疲累', sub: '熬夜后、久坐、提不起劲' },
  { id: 'shuimian', name: '睡得稳', sub: '入睡难、多梦、容易醒' },
  { id: 'wei', name: '脾胃好', sub: '没胃口、肚子胀、大便稀' },
  { id: 'yanmu', name: '眼睛亮', sub: '眼干、眼涩、看久了模糊' },
  { id: 'hou', name: '嗓子润', sub: '咽干、嗓子哑、干咳' },
  { id: 'xinqing', name: '心情好', sub: '压力大、胸口发堵、爱叹气' }
];

// 资料依据(发布单位、名称、日期、网址都是 2026-12-18 打开官方页面核对过的)
const SOURCES: CareSource[] = [
  { id: 'ML2002', org: '卫生部', title: '《关于进一步规范保健食品原料管理的通知》(卫法监发〔2002〕51号)附件1:既是食品又是药品的物品名单',
    date: '2002 年', url: 'https://www.nhc.gov.cn/zwgk/wtwj/201304/e33435ce0d894051b15490aa3219cdc4.shtml' },
  { id: 'ML2023', org: '国家卫生健康委、国家市场监督管理总局', title: '《关于党参等9种新增按照传统既是食品又是中药材的物质公告》(2023年 第9号):党参、黄芪、西洋参、铁皮石斛、灵芝等',
    date: '2023 年', url: 'https://www.nhc.gov.cn/sps/c100088/202311/5b062dd13fe646198b56c7d76a99aab4.shtml' },
  { id: 'ML2024', org: '国家卫生健康委、国家市场监督管理总局', title: '《关于地黄等4种按照传统既是食品又是中药材的物质的公告》(2024年 第4号):地黄、麦冬、天冬、化橘红',
    date: '2024 年', url: 'https://www.nhc.gov.cn/sps/c100088/202408/53150d0918ec40899b5293147ec0dd01.shtml' },
  { id: 'SHIPIN', org: '卫生部', title: '《关于批准DHA藻油、棉籽低聚糖等7种物品为新资源食品及其他相关规定的公告》(2010年 第3号):玫瑰花(重瓣红玫瑰)作为普通食品',
    date: '2010 年', url: 'https://www.nhc.gov.cn/sps/c100088/201003/e062ff20925d4f49875ea74739eb584f.shtml' },
  { id: 'ZD', org: '国家药典委员会', title: '《中华人民共和国药典》2020年版 一部(各味的性味、功效、用量)',
    date: '2020 年', url: '' },
  { id: 'SYZN23', org: '国家卫生健康委', title: '《成人高血压食养指南》《成人高脂血症食养指南》《成人糖尿病食养指南》(2023年版),国卫办食品函〔2023〕5号',
    date: '2023 年', url: 'https://www.nhc.gov.cn/sps/c100088/202301/f01895a06c5349ef999f25da833c166d.shtml' },
  { id: 'SYZN24', org: '国家卫生健康委', title: '《成人高尿酸血症与痛风食养指南》《成人肥胖食养指南》《成人慢性肾脏病食养指南》(2024年版),国卫办食品函〔2024〕53号',
    date: '2024 年', url: 'https://www.nhc.gov.cn/wjw/c100378/202402/afd5dda4bd6745fda10aad8d43a16369.shtml' },
  { id: 'GBTZ', org: '国家市场监督管理总局(国家标准委)、国家中医药管理局', title: '《中医体质分类与判定》国家标准(GB/T 46939—2025),2026 年 4 月 1 日起实施',
    date: '2026 年', url: 'https://www.samr.gov.cn/xw/sj/art/2026/art_bbc0d96fbbb741a2a66d2f4f7a44fd82.html' },
  { id: 'SZ', org: '中国营养学会', title: '《中国居民膳食指南(2022)》:少盐少油、足量饮水,推荐喝白水或茶水',
    date: '2022 年', url: 'https://www.cnsoc.org/chpolicy/0522202018.html' },
  { id: 'YSBJ', org: '国家中医药管理局、国家卫生计生委', title: '《中国公民中医养生保健素养》(国中医药办发〔2014〕15号)',
    date: '2014 年', url: 'http://www.natcm.gov.cn/bangongshi/gongzuodongtai/2018-03-25/5248.html' },
  { id: 'HERB', org: 'Memorial Sloan Kettering 癌症中心 About Herbs、英国 NHS、美国 MedlinePlus', title: '西洋参、甘草等和华法林、降压药相互作用的用药说明',
    date: '2024—2026 年更新', url: 'https://www.mskcc.org/cancer-care/integrative-medicine/herbs' },
  { id: 'GL', org: '国家卫生健康委', title: '《按照传统既是食品又是中药材的物质目录管理规定》(国卫食品发〔2021〕36号):不得声称保健功能、不得涉及疾病预防治疗',
    date: '2021 年', url: 'https://www.nhc.gov.cn/sps/c100088/202111/a0f07a6f1d4f4607add51e5a9de73abe.shtml' }
];

const HERBS: Herb[] = [
  { id: 'gouqi', name: '枸杞子', alias: '枸杞', nature: '甘,平', feel: '平和', effect: '滋补肝肾,益精明目', amount: '6–10 克', catalog: 'ML2002',
    caution: '感冒发烧、拉肚子、舌苔厚腻时少吃;血糖高的人控制量', medTags: ['warfarin'], medLv: [1],
    medNote: '国外有吃枸杞后华法林凝血指标波动的个案报道:偶尔放几粒问题不大,别天天大量喝' },
  { id: 'dazao', name: '大枣', alias: '红枣、干枣', nature: '甘,温', feel: '偏温', effect: '补中益气,养血安神', amount: '2–4 枚(掰开去核)', catalog: 'ML2002',
    caution: '血糖高的人控制量(含糖高);肚子胀、舌苔厚的人少吃;痰多的人少吃', medTags: [], medLv: [], medNote: '' },
  { id: 'longyan', name: '龙眼肉', alias: '桂圆、桂圆肉', nature: '甘,温', feel: '偏温', effect: '补益心脾,养血安神', amount: '3–6 克(鲜桂圆 3–5 颗)', catalog: 'ML2002',
    caution: '容易上火(口干、咽痛、长口疮)的人不宜;血糖高的人控制量', medTags: [], medLv: [], medNote: '' },
  { id: 'huangqi', name: '黄芪', alias: '北芪、绵芪', nature: '甘,微温', feel: '偏温', effect: '补气升阳,固表止汗', amount: '5–10 克', catalog: 'ML2023',
    caution: '感冒发烧、咽喉肿痛、上火时不宜;手脚心发热、夜里盗汗的人不宜;孕妇、哺乳期不推荐', medTags: ['hypoglyc', 'immunosuppress'],
    medLv: [1, 2],
    medNote: '黄芪可能让血糖再低一点,吃降糖药的人要留意心慌、出冷汗这些低血糖的表现;器官移植后吃抗排异药的人、有自身免疫病的人要先问医生' },
  { id: 'dangshen', name: '党参', alias: '党参', nature: '甘,平', feel: '平和', effect: '健脾益肺,养血生津', amount: '5–10 克', catalog: 'ML2023',
    caution: '感冒发烧时不宜;肚子胀、胸闷的人不宜;不宜和藜芦同用;孕妇、哺乳期不推荐', medTags: ['hypoglyc'], medLv: [1],
    medNote: '党参可能让血糖再低一点,吃降糖药的人留意低血糖的表现' },
  { id: 'xiyangshen', name: '西洋参', alias: '花旗参、洋参', nature: '甘、微苦,凉', feel: '偏凉', effect: '补气养阴,清热生津', amount: '3–6 克(切片)', catalog: 'ML2023',
    caution: '怕冷、手脚凉、大便稀的人不宜;感冒发烧时不宜;不宜和藜芦同用;孕妇、哺乳期不推荐', medTags: ['warfarin', 'anticoag', 'hypoglyc'],
    medLv: [2, 2, 1],
    medNote: '西洋参会让华法林、抗凝药的效果变差(有人体研究的用药说明):吃这类药的人要先问医生,别自己天天喝;吃降糖药的人留意低血糖' },
  { id: 'maidong', name: '麦冬', alias: '麦门冬、寸冬', nature: '甘、微苦,微寒', feel: '偏凉', effect: '养阴生津,润肺清心', amount: '3–6 克', catalog: 'ML2024',
    caution: '脾胃虚寒、大便稀的人不宜;风寒感冒咳嗽时不宜;孕妇、哺乳期不推荐', medTags: [], medLv: [], medNote: '' },
  { id: 'shihu', name: '铁皮石斛', alias: '石斛、铁皮枫斗', nature: '甘,微寒', feel: '偏凉', effect: '益胃生津,滋阴清热', amount: '3–6 克', catalog: 'ML2023',
    caution: '脾胃虚寒、大便稀的人不宜;感冒初期不宜;孕妇、哺乳期不推荐', medTags: [], medLv: [], medNote: '' },
  { id: 'lingzhi', name: '灵芝', alias: '赤芝、紫芝', nature: '甘,平', feel: '平和', effect: '补气安神,止咳平喘', amount: '3–6 克(切片)', catalog: 'ML2023',
    caution: '手术前一周停喝;器官移植后、有自身免疫病的人先问医生;孕妇、哺乳期不推荐', medTags: ['sedative', 'immunosuppress'], medLv: [2, 2],
    medNote: '灵芝会增强免疫、让人犯困:吃抗排异药的人要先问医生;吃安眠药、镇静药的人别叠加着喝,免得更困、起夜跌倒' },
  { id: 'suanzaoren', name: '酸枣仁', alias: '枣仁、山枣仁', nature: '甘、酸,平', feel: '平和', effect: '养心补肝,宁心安神,敛汗', amount: '5–10 克(拍碎)', catalog: 'ML2002',
    caution: '容易腹泻的人不宜;正在吃安眠药的人先问医生', medTags: ['sedative'], medLv: [2],
    medNote: '酸枣仁本身安神,和安眠药、镇静药叠加可能更困、起夜更容易跌倒:要先问医生' },
  { id: 'baihe', name: '百合', alias: '百合干、龙牙百合', nature: '甘,寒', feel: '偏凉', effect: '养阴润肺,清心安神', amount: '5–10 克', catalog: 'ML2002',
    caution: '风寒咳嗽(痰白稀)的人不宜;脾胃虚寒、容易腹泻的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'lianzi', name: '莲子', alias: '莲子肉(去心)', nature: '甘、涩,平', feel: '平和', effect: '补脾止泻,止带,益肾涩精,养心安神', amount: '6–10 克', catalog: 'ML2002',
    caution: '大便干结、肚子胀的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'fuling', name: '茯苓', alias: '云苓、白茯苓', nature: '甘、淡,平', feel: '平和', effect: '利水渗湿,健脾,宁心安神', amount: '5–10 克', catalog: 'ML2002',
    caution: '口干、尿少的人不宜;肚子胀的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'shanzha', name: '山楂', alias: '山里红、干山楂片', nature: '酸、甘,微温', feel: '平和', effect: '消食健胃,行气散瘀', amount: '3–6 克', catalog: 'ML2002',
    caution: '胃酸多、胃溃疡、反酸的人不宜;孕妇慎用;空腹别喝', medTags: ['warfarin', 'anticoag', 'antiplatelet', 'digoxin'], medLv: [2, 2, 1, 1],
    medNote: '山楂有活血的作用,和抗凝、抗血小板药叠加可能更容易出血(保守提醒,没有逐条核实);吃地高辛的人也要留意' },
  { id: 'juhua', name: '菊花', alias: '杭白菊、胎菊、贡菊', nature: '甘、苦,微寒', feel: '偏凉', effect: '疏散风热,平抑肝阳,清肝明目,清热解毒', amount: '3–6 克',
    catalog: 'ML2002', caution: '平时怕冷、容易腹泻的人不宜;对菊花、蒿草过敏的人不能用', medTags: [], medLv: [], medNote: '' },
  { id: 'sangye', name: '桑叶', alias: '霜桑叶、冬桑叶', nature: '甘、苦,寒', feel: '偏凉', effect: '疏散风热,清肺润燥,清肝明目', amount: '3–6 克', catalog: 'ML2002',
    caution: '脾胃虚寒、大便稀的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'juemingzi', name: '决明子', alias: '草决明、炒决明子', nature: '甘、苦、咸,微寒', feel: '偏凉', effect: '清热明目,润肠通便', amount: '5–10 克(炒过)',
    catalog: 'ML2002', caution: '容易腹泻、血压偏低的人不宜;孕妇慎用;晚上少喝(利尿)', medTags: ['bp'], medLv: [1],
    medNote: '决明子偏凉、会滑肠,也可能让血压再低一点:吃降压药的人出现头晕、大便稀就停' },
  { id: 'sangshen', name: '桑椹', alias: '桑葚、桑椹干', nature: '甘、酸,寒', feel: '偏凉', effect: '滋阴补血,生津润燥', amount: '6–10 克(干)', catalog: 'ML2002',
    caution: '容易腹泻的人不宜;血糖高的人控制量', medTags: [], medLv: [], medNote: '' },
  { id: 'jupi', name: '橘皮', alias: '陈皮、广陈皮', nature: '苦、辛,温', feel: '偏温', effect: '理气健脾,燥湿化痰', amount: '3–6 克', catalog: 'ML2002',
    caution: '干咳无痰(阴虚燥咳)的人不宜;胃里有烧灼感、爱上火的人少喝', medTags: [], medLv: [], medNote: '' },
  { id: 'shengjiang', name: '生姜', alias: '鲜姜、姜', nature: '辛,微温', feel: '偏温', effect: '解表散寒,温中止呕,化痰止咳', amount: '2–3 片', catalog: 'ML2002',
    caution: '咽喉肿痛、痰黄的人不宜;胃溃疡、痔疮出血的人不宜;晚上少吃', medTags: ['warfarin', 'anticoag'], medLv: [1, 1],
    medNote: '姜放多了对凝血有一点影响:吃抗凝药的人放两三片提味就好,别大量喝姜茶' },
  { id: 'maiya', name: '麦芽', alias: '炒麦芽、生麦芽', nature: '甘,平', feel: '平和', effect: '行气消食,健脾开胃,回乳消胀', amount: '10–15 克', catalog: 'ML2002',
    caution: '哺乳期不宜(会回奶);孕妇慎用', medTags: [], medLv: [], medNote: '' },
  { id: 'shanyao', name: '山药', alias: '干山药片、淮山', nature: '甘,平', feel: '平和', effect: '补脾养胃,生津益肺,补肾涩精', amount: '10–15 克(干片)',
    catalog: 'ML2002', caution: '肚子胀(湿盛中满)的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'qianshi', name: '芡实', alias: '鸡头米、芡米', nature: '甘、涩,平', feel: '平和', effect: '益肾固精,补脾止泻,除湿止带', amount: '6–10 克', catalog: 'ML2002',
    caution: '大便干结、肚子胀的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'luohanguo', name: '罗汉果', alias: '罗汉果、长寿果', nature: '甘,凉', feel: '偏凉', effect: '清热润肺,利咽开音,滑肠通便', amount: '1/4–1/2 个(掰碎)',
    catalog: 'ML2002', caution: '脾胃虚寒、容易腹泻的人不宜;夜尿多的老人别在晚上喝', medTags: [], medLv: [], medNote: '' },
  { id: 'pangdahai', name: '胖大海', alias: '大海、安南子、大洞果', nature: '甘,寒', feel: '偏凉', effect: '清热润肺,利咽开音,润肠通便', amount: '1–2 枚',
    catalog: 'ML2002', caution: '脾胃虚寒、容易腹泻的人不宜;血压偏低、年纪大的人慎用;只能短期喝', medTags: [], medLv: [], medNote: '' },
  { id: 'fengmi', name: '蜂蜜', alias: '蜜糖', nature: '甘,平', feel: '平和', effect: '补中,润燥,止痛,解毒', amount: '1 勺(约 10 克)', catalog: 'ML2002',
    caution: '血糖高的人不宜;1 岁以下婴儿不能吃蜂蜜;用 60℃ 以下的温水冲', medTags: ['hypoglyc'], medLv: [1],
    medNote: '蜂蜜含糖:吃降糖药、血糖高的人别加蜂蜜' },
  { id: 'yuzhu', name: '玉竹', alias: '萎蕤、尾参', nature: '甘,微寒', feel: '偏凉', effect: '养阴润燥,生津止渴', amount: '5–10 克', catalog: 'ML2002',
    caution: '脾胃虚寒、痰多的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'jinyinhua', name: '金银花', alias: '忍冬花、双花', nature: '甘,寒', feel: '偏凉', effect: '清热解毒,疏散风热', amount: '3–6 克', catalog: 'ML2002',
    caution: '脾胃虚寒、平时怕冷的人不宜;月经期不宜;老人别长期喝,不上火就不喝', medTags: [], medLv: [], medNote: '' },
  { id: 'bohe', name: '薄荷', alias: '薄荷叶、苏薄荷', nature: '辛,凉', feel: '偏凉', effect: '疏散风热,清利头目,利咽透疹,疏肝行气', amount: '2–3 克',
    catalog: 'ML2002', caution: '哺乳期不宜(可能回奶);容易出汗、口干的人少喝;胃反酸的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'meigui', name: '玫瑰花', alias: '重瓣红玫瑰、玫瑰花瓣', nature: '甘、微苦,温', feel: '偏温', effect: '行气解郁,和血,止痛', amount: '3–5 克',
    catalog: 'SHIPIN', caution: '孕妇不宜;月经量多的那几天不宜;口干、手足心热的人少喝', medTags: [], medLv: [], medNote: '' },
  { id: 'heye', name: '荷叶', alias: '干荷叶、荷叶丝', nature: '苦,平', feel: '平和', effect: '清暑化湿,升发清阳,凉血止血', amount: '3–6 克', catalog: 'ML2002',
    caution: '脾胃虚寒、体瘦气血弱的人不宜;孕妇慎用', medTags: [], medLv: [], medNote: '' },
  { id: 'foshou', name: '佛手', alias: '佛手柑、佛手片', nature: '辛、苦、酸,温', feel: '偏温', effect: '疏肝理气,和胃止痛,燥湿化痰', amount: '3–6 克',
    catalog: 'ML2002', caution: '口干、手足心热(阴虚火旺)的人少喝', medTags: [], medLv: [], medNote: '' },
  { id: 'huangjing', name: '黄精', alias: '制黄精、鸡头黄精', nature: '甘,平', feel: '平和', effect: '补气养阴,健脾,润肺,益肾', amount: '5–10 克(制黄精,切片)',
    catalog: 'ML2002', caution: '感冒发烧时不宜;痰多、舌苔厚、容易腹泻的人不宜', medTags: ['hypoglyc'], medLv: [1],
    medNote: '黄精可能让血糖再低一点,吃降糖药的人留意低血糖的表现' },
  { id: 'wumei', name: '乌梅', alias: '酸梅、熏梅', nature: '酸、涩,平', feel: '平和', effect: '敛肺,涩肠,生津,安蛔', amount: '1–2 枚', catalog: 'ML2002',
    caution: '感冒发烧、刚开始咳嗽的人不宜;胃酸多的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'yiyiren', name: '薏苡仁', alias: '薏米', nature: '甘、淡,凉', feel: '偏凉', effect: '利水渗湿,健脾止泻,除痹,排脓,解毒散结', amount: '9–15 克',
    catalog: 'ML2002', caution: '孕妇慎用;口干、大便干结的人不宜;要煮烂才好消化', medTags: [], medLv: [], medNote: '' },
  { id: 'juju', name: '菊苣', alias: '菊苣根', nature: '微苦、咸,凉', feel: '偏凉', effect: '清肝利胆,健胃消食,利尿消肿', amount: '6–9 克', catalog: 'ML2002',
    caution: '脾胃虚寒、容易腹泻的人不宜', medTags: [], medLv: [], medNote: '' },
  { id: 'gancao', name: '甘草', alias: '生甘草、粉草', nature: '甘,平', feel: '平和', effect: '补脾益气,清热解毒,祛痰止咳,缓急止痛,调和诸药', amount: '2–3 克',
    catalog: 'ML2002', caution: '高血压、水肿、血钾偏低的人不宜长期喝;孕妇慎用', medTags: ['bp', 'digoxin', 'ksparing'], medLv: [2, 2, 1],
    medNote: '甘草会让血压升高、身体存水、排钾(用药说明里写明可能让降压药效果变差):吃降压药的人要先问医生;吃地高辛、容易低血钾的人也要问' },
  // 日常食物(不在药食同源目录里)
  { id: 'lvcha', name: '绿茶', alias: '茶叶', nature: '日常饮品', feel: '平和', effect: '提神醒脑(含咖啡因)', amount: '2–3 克', catalog: 'SZ',
    caution: '容易失眠的人、胃反酸的人少喝;血压高的人别喝浓茶(高血压食养指南不推荐浓茶、浓咖啡)', medTags: ['caffeine'], medLv: [2],
    medNote: '茶里有咖啡因和单宁:别用茶水送药,和吃药隔开 1–2 小时;下午 4 点以后别喝(影响睡眠、心慌);吃左甲状腺素、铁剂的人尤其要隔开' },
  { id: 'puer', name: '熟普洱茶', alias: '普洱熟茶', nature: '日常饮品', feel: '平和', effect: '消食解腻(含咖啡因)', amount: '3–5 克', catalog: 'SZ',
    caution: '容易失眠的人少喝;血压高的人别喝浓茶(高血压食养指南不推荐浓茶、浓咖啡)', medTags: ['caffeine'], medLv: [2],
    medNote: '茶里有咖啡因和单宁:别用茶水送药,和吃药隔开 1–2 小时;下午 5 点以后别喝(影响睡眠);吃左甲状腺素、铁剂的人尤其要隔开' },
  { id: 'ningmeng', name: '柠檬', alias: '柠檬片', nature: '日常水果', feel: '平和', effect: '生津、增进食欲(含维生素C)', amount: '2 片', catalog: 'SZ',
    caution: '胃酸多、反酸的人空腹别喝', medTags: [], medLv: [], medNote: '' },
  { id: 'xueli', name: '雪梨', alias: '梨', nature: '日常水果', feel: '偏凉', effect: '润燥、生津', amount: '1/2 个(去核切块)',
    catalog: 'SZ', caution: '血糖高的人控制量;痰多稀白(风寒咳嗽)的人不宜', medTags: [], medLv: [], medNote: '' }
];

const ALL_SEASONS: string[] = ['春', '夏', '秋', '冬'];
const ELDER_BOTH: string[] = ['elder', 'worker'];
const WORKER_BOTH: string[] = ['worker', 'elder'];
// 普通搭配:notFor 之外还可以带官方原方的说明(off / official / 额外的出处)
const T = (id: string, name: string, need: string, need2: string, forText: string, effect: string, parts: TeaPart[], extra: string,
  method: string[], drink: string, notFor: string, seasons: string[], audience: string[], warm: number, tags: string[],
  off: boolean, official: string, sources: string[]): Tea => {
  const t: Tea = {
    id: id, name: name, need: need, need2: need2, forText: forText, effect: effect, parts: parts, extra: extra, method: method,
    drink: drink, notFor: notFor, seasons: seasons, audience: audience, warm: warm, tags: tags, off: off, official: official,
    sources: sources
  };
  return t;
};
// 自己搭配的日常茶(材料都在目录里,不是官方配方)
const N = (id: string, name: string, need: string, need2: string, forText: string, effect: string, parts: TeaPart[], extra: string,
  method: string[], drink: string, notFor: string, seasons: string[], audience: string[], warm: number, tags: string[]): Tea => {
  return T(id, name, need, need2, forText, effect, parts, extra, method, drink, notFor, seasons, audience, warm, tags, false, '', []);
};

const TEAS: Tea[] = [
  // ================= 养气血 =================
  N('hongzao_gouqi', '红枣枸杞茶', 'qixue', 'yanmu', '气色差、容易累、眼干的中老年人;经常熬夜的人', '补气养血、滋补肝肾',
    [{ herb: 'dazao', amount: '3 枚(掰开去核)' }, { herb: 'gouqi', amount: '6 克' }], '',
    ['红枣掰开去核,和枸杞一起放进杯里', '开水冲入,盖上焖 10 分钟', '可以续水 2–3 次,最后把枸杞吃了'],
    '上午、下午各一杯;一周喝 4–5 天,肚子胀、上火的那几天停',
    '血糖高的人少喝(红枣、枸杞都带糖);感冒发烧、拉肚子、舌苔厚腻时停', ALL_SEASONS, ELDER_BOTH, 0, ['sugar']),
  N('guiyuan_hongzao', '桂圆红枣茶', 'qixue', 'shuimian', '心慌、睡不踏实、健忘、气色差', '补益心脾、养血安神',
    [{ herb: 'longyan', amount: '5 克(鲜桂圆 4 颗)' }, { herb: 'dazao', amount: '3 枚(掰开去核)' }], '',
    ['桂圆去壳,红枣掰开去核', '开水焖 15 分钟,或者小火煮 10 分钟'],
    '下午到傍晚喝,别在睡前大量喝;一周 3–4 次',
    '容易上火(口干、咽痛、长口疮)的人;血糖高的人;感冒发烧时', ALL_SEASONS, ELDER_BOTH, 1, ['sugar']),
  N('huangqi_hongzao', '黄芪红枣茶', 'qixue', 'pilao', '说话没力气、动一动就出汗、容易感冒、常觉得累', '补气升阳、固表止汗',
    [{ herb: 'huangqi', amount: '6 克' }, { herb: 'dazao', amount: '3 枚(掰开去核)' }], '',
    ['黄芪、红枣放进锅里,加水 500 毫升', '小火煮 15 分钟(或保温杯开水焖 30 分钟)'],
    '上午喝;一周 3–5 次,连喝两周歇几天',
    '感冒发烧、嗓子疼、上火时;手脚心发热、夜里盗汗的人', ALL_SEASONS, ['elder'], 1, ['sugar']),
  N('dangshen_hongzao', '党参红枣茶', 'qixue', 'wei', '胃口差、没力气、面色发黄、说话多了就累', '健脾益肺、养血生津',
    [{ herb: 'dangshen', amount: '6 克' }, { herb: 'dazao', amount: '3 枚(掰开去核)' }], '',
    ['党参切成小段,红枣掰开去核', '小火煮 15 分钟'],
    '上午一杯;一周 3–5 次',
    '感冒发烧时;肚子胀、胸闷的人', ALL_SEASONS, ELDER_BOTH, 0, ['sugar']),
  N('sangshen_gouqi', '桑椹枸杞茶', 'qixue', 'shuimian', '头晕、睡不踏实、头发早白、口干', '滋阴补血、生津润燥',
    [{ herb: 'sangshen', amount: '6 克(干)' }, { herb: 'gouqi', amount: '6 克' }], '',
    ['桑椹、枸杞放进杯里', '开水焖 15 分钟'],
    '下午一杯;一周 3–4 次',
    '容易腹泻的人;血糖高的人控制量', ALL_SEASONS, ELDER_BOTH, -1, ['sugar']),
  N('hongzao_shengjiang', '红枣生姜茶', 'qixue', 'wei', '手脚发凉、胃里怕冷、气血不足', '温中散寒、补气养血',
    [{ herb: 'dazao', amount: '3 枚(掰开去核)' }, { herb: 'shengjiang', amount: '2 片' }], '',
    ['红枣掰开去核,姜切薄片', '小火煮 10 分钟'],
    '上午喝;一周 3–4 次,秋冬更合适',
    '咽喉肿痛、上火、痰黄的人;胃溃疡、痔疮出血的人;晚上少喝', ['秋', '冬', '春'], ['elder'], 1, ['sugar']),
  N('huangjing', '黄精茶', 'pilao', 'qixue', '长期疲累、口干、没力气、腰膝发软', '补气养阴、健脾润肺',
    [{ herb: 'huangjing', amount: '5 克(切片)' }], '',
    ['制黄精切片,加水 500 毫升', '小火煮 15 分钟'],
    '一天 1 杯;一周 3–4 次',
    '感冒发烧时;痰多、舌苔厚、容易腹泻的人', ALL_SEASONS, ELDER_BOTH, 0, []),
  // 食养指南原方(《成人肥胖食养指南(2024年版)》附录4):补气理气
  T('o_huangqi_jupi', '黄芪橘皮饮', 'qixue', 'wei', '说话没力气、吃得少、肚子胀的人', '补气、理气健脾',
    [{ herb: 'huangqi', amount: '10 克' }, { herb: 'jupi', amount: '5 克' }], '',
    ['黄芪、橘皮放进锅里,加水 600 毫升', '小火煮 20 分钟,去渣'],
    '代茶饮,温着喝;一周 3–4 次',
    '感冒发烧、上火时;孕妇、哺乳期不推荐', ALL_SEASONS, ['elder', 'worker'], 1, [], true, '《成人肥胖食养指南(2024年版)》附录4',
    ['SYZN24']),
  // 食养指南原方(《成人高血压食养指南(2023年版)》附录4,气血两虚证)
  T('o_lianzi_baihe_zao', '莲子百合枣羹', 'qixue', 'shuimian', '容易累、心慌、睡不踏实、气色差的高血压人群', '补益心脾、养血安神',
    [{ herb: 'lianzi', amount: '15 克(去心)' }, { herb: 'baihe', amount: '12 克' }, { herb: 'dazao', amount: '5 枚(掰开去核)' }],
    '糯米 50 克',
    ['莲子、百合、大枣和糯米一起淘洗干净', '加水煮成粥', '原方加少量冰糖,血糖高的人不加'],
    '当加餐或代替一部分主食,佐餐食用;一周 2–3 次',
    '血糖高的人不加糖、少吃;肚子胀的人;风寒咳嗽的人', ALL_SEASONS, ['elder'], 0, ['sugar'], true,
    '《成人高血压食养指南(2023年版)》附录4(气血两虚证)', ['SYZN23']),

  // ================= 解疲累 =================
  N('xiyangshen_gouqi', '西洋参枸杞茶', 'pilao', 'yanmu', '熬夜后口干、没精神、心里烦躁;久坐用眼多', '补气养阴、清热生津',
    [{ herb: 'xiyangshen', amount: '3 克(切片)' }, { herb: 'gouqi', amount: '6 克' }], '',
    ['参片、枸杞放进杯里', '开水焖 10–15 分钟,或者小火煮 10 分钟', '参片可以嚼着吃掉'],
    '上午喝;一周 2–3 次,别天天喝',
    '怕冷、手脚凉、大便稀的人;感冒发烧时;吃华法林等抗凝药的人先问医生', ALL_SEASONS, WORKER_BOTH, -1, []),
  N('dangshen_maidong', '党参麦冬茶', 'pilao', '', '熬夜后口干舌燥、心慌、没力气', '益气养阴、生津',
    [{ herb: 'dangshen', amount: '6 克' }, { herb: 'maidong', amount: '5 克' }], '',
    ['党参切小段,和麦冬一起放进杯里', '开水焖 15 分钟'],
    '下午一杯;一周 3–4 次',
    '感冒发烧时;大便稀、肚子怕凉的人', ALL_SEASONS, WORKER_BOTH, 0, []),
  N('lingzhi_hongzao', '灵芝红枣茶', 'pilao', 'shuimian', '长期疲累、睡不踏实、容易醒;病后体虚', '补气安神',
    [{ herb: 'lingzhi', amount: '3 克(切片)' }, { herb: 'dazao', amount: '2 枚(掰开去核)' }], '',
    ['灵芝切片,红枣掰开去核', '加水 600 毫升,小火煮 20 分钟(灵芝要煮才出味)'],
    '傍晚喝;一周 3 次',
    '手术前一周停喝;器官移植后吃抗排异药的人、有自身免疫病的人先问医生', ALL_SEASONS, ELDER_BOTH, 0, ['sugar']),
  N('huangqi_gouqi', '黄芪枸杞茶', 'pilao', 'yanmu', '久坐、容易累、眼干、提不起劲的上班族', '补气、益精明目',
    [{ herb: 'huangqi', amount: '6 克' }, { herb: 'gouqi', amount: '6 克' }], '',
    ['黄芪、枸杞放进保温杯', '开水冲入,焖 30 分钟'],
    '上午喝;一周 3–5 次',
    '感冒发烧、上火、咽痛时;夜里盗汗、手脚心热的人', ALL_SEASONS, ['worker'], 0, []),
  N('gouqi_juhua', '枸杞菊花茶', 'yanmu', 'pilao', '看屏幕久了眼干、眼涩、头昏眼花', '清肝明目、滋补肝肾',
    [{ herb: 'gouqi', amount: '6 克' }, { herb: 'juhua', amount: '3 克' }], '',
    ['枸杞、菊花放进杯里', '开水冲入,焖 5–8 分钟'],
    '上午、下午各一杯;一周喝 4–5 天',
    '平时怕冷、容易拉肚子的人;对菊花、蒿草过敏的人', ALL_SEASONS, WORKER_BOTH, -1, []),
  N('heye_shanzha', '荷叶山楂茶', 'pilao', '', '吃得油腻、久坐、肚子胀、血脂偏高', '消食化浊、行气散瘀',
    [{ herb: 'heye', amount: '3 克' }, { herb: 'shanzha', amount: '3 克' }], '',
    ['荷叶撕小片,和山楂一起放进杯里', '开水焖 10 分钟'],
    '饭后一杯;一周 3–4 次',
    '胃酸多、胃溃疡、反酸的人;瘦弱、气血不足的人;吃抗凝药的人先问医生', ALL_SEASONS, WORKER_BOTH, 0, []),
  N('bohe_lvcha', '薄荷绿茶', 'pilao', 'xinqing', '下午犯困、头昏脑涨、胸口发闷', '疏散风热、清利头目',
    [{ herb: 'bohe', amount: '2 克' }, { herb: 'lvcha', amount: '2 克' }], '',
    ['薄荷叶、绿茶放进杯里', '80℃ 左右的水冲泡 3 分钟'],
    '只在上午、午后喝;下午 4 点以后别喝',
    '容易失眠的人;胃反酸的人;哺乳期;心跳快、血压高的人别喝浓的', ['夏', '春'], ['worker'], -1, ['caffeine']),
  N('jupi_puer', '橘皮普洱茶', 'wei', 'xinqing', '吃完饭肚子胀、痰多、油腻吃多了', '理气健脾、消食解腻',
    [{ herb: 'jupi', amount: '3 克' }, { herb: 'puer', amount: '3 克' }], '',
    ['开水先洗一遍茶,倒掉', '再冲入开水,泡 3 分钟'],
    '饭后半小时一杯;下午 5 点以后别喝(影响睡眠)',
    '容易失眠的人;胃里有烧灼感的人;干咳无痰的人', ALL_SEASONS, ELDER_BOTH, 0, ['caffeine']),
  // 食养指南原方(《成人高脂血症食养指南(2023年版)》附录4)
  T('o_shanzha_juhua_jueming', '山楂菊花决明子茶', 'wei', 'yanmu', '吃得多、身体发沉、眼睛发干、血脂偏高的人', '消食化浊、清肝明目',
    [{ herb: 'shanzha', amount: '9 克' }, { herb: 'juhua', amount: '6 克' }, { herb: 'juemingzi', amount: '9 克(炒过)' }], '',
    ['三味一起放进锅里,加适量水', '煮开后再小火煮 10 分钟,去渣'],
    '分多次当茶喝(这是一天的量);一周 3–4 次',
    '孕妇慎用;胃酸多、胃溃疡的人;吃抗凝药的人先问医生', ALL_SEASONS, ['worker', 'elder'], 0, [], true,
    '《成人高脂血症食养指南(2023年版)》附录4', ['SYZN23']),
  T('o_jianpi_yin', '健脾饮', 'wei', 'pilao', '吃得油腻、肚子胀、身体发沉、血脂偏高的人', '健脾、消食化浊',
    [{ herb: 'jupi', amount: '6 克' }, { herb: 'heye', amount: '6 克' }, { herb: 'shanzha', amount: '3 克' }, { herb: 'maiya', amount: '10 克' }],
    '',
    ['四味一起放进锅里,加适量水', '煮开后再小火煮 15 分钟,去渣留汁'],
    '分多次当茶喝(这是一天的量);一周 3–4 次',
    '孕妇慎用;哺乳期(麦芽会回奶);胃酸多的人', ALL_SEASONS, ['worker', 'elder'], 0, [], true,
    '《成人高脂血症食养指南(2023年版)》附录4', ['SYZN23']),
  T('o_shanyao_fuling', '山药茯苓茶', 'wei', 'pilao', '胃口差、身体发沉、没力气、大便偏稀的人', '健脾、渗湿',
    [{ herb: 'shanyao', amount: '9 克(干片)' }, { herb: 'fuling', amount: '9 克' }, { herb: 'yiyiren', amount: '9 克' },
      { herb: 'baihe', amount: '6 克' }, { herb: 'dazao', amount: '3 克(掰开去核)' }],
    '',
    ['薏苡仁提前泡 1 小时(不然煮不烂)', '全部材料加水 800 毫升,煮开', '小火煮 30 分钟,去渣'],
    '分多次温着喝(这是一天的量);一周 3–4 次',
    '孕妇慎用;口干、尿少的人;肚子胀的人', ALL_SEASONS, ['elder', 'worker'], 0, [], true,
    '《成人高尿酸血症与痛风食养指南(2024年版)》附录5', ['SYZN24']),
  T('o_shanzha_jupi', '山楂橘皮茶', 'wei', 'pilao', '吃得油腻、肚子胀、想控制体重的人', '消食化积、理气健脾',
    [{ herb: 'shanzha', amount: '10 克' }, { herb: 'jupi', amount: '3 克' }], '',
    ['山楂、橘皮放进锅里,加适量水', '煮开后再小火煮 10 分钟'],
    '代茶饮,温着喝、分多次喝(这是一天的量);一周 3–4 次',
    '孕期要听医生的;胃酸多、胃溃疡的人;吃抗凝药的人先问医生', ALL_SEASONS, ['worker', 'elder'], 0, [], true,
    '《成人肥胖食养指南(2024年版)》附录4', ['SYZN24']),

  // ================= 睡得稳 =================
  N('suanzaoren_baihe', '酸枣仁百合茶', 'shuimian', '', '躺下睡不着、多梦、容易惊醒、心烦', '养心安神、清心除烦',
    [{ herb: 'suanzaoren', amount: '5 克(拍碎)' }, { herb: 'baihe', amount: '5 克' }], '',
    ['酸枣仁用刀背拍碎', '和百合一起加水 500 毫升,小火煮 15 分钟'],
    '睡前 1–2 小时喝;一周 4–5 次',
    '容易腹泻的人;正在吃安眠药的人先问医生(叠加会更困)', ALL_SEASONS, ELDER_BOTH, 0, []),
  N('guiyuan_lianzi', '桂圆莲子茶', 'shuimian', 'qixue', '心慌、健忘、睡不踏实、没胃口', '养心安神、补益心脾',
    [{ herb: 'longyan', amount: '3 克' }, { herb: 'lianzi', amount: '6 克(去心)' }], '',
    ['莲子先煮 15 分钟', '再加桂圆煮 5 分钟'],
    '傍晚喝;一周 3–4 次',
    '容易上火的人;大便干结、腹胀的人;血糖高的人', ALL_SEASONS, ['elder'], 0, ['sugar']),
  N('baihe_lianzi', '百合莲子茶', 'shuimian', '', '心烦、睡不安稳、口干、没力气', '清心安神、补脾',
    [{ herb: 'baihe', amount: '5 克' }, { herb: 'lianzi', amount: '6 克(去心)' }], '',
    ['百合、莲子加水 500 毫升', '小火煮 15 分钟'],
    '傍晚一杯;一周 3–4 次',
    '风寒咳嗽(痰白稀)的人;大便干结、腹胀的人', ALL_SEASONS, ELDER_BOTH, -1, []),
  // 食养指南原方(《成人糖尿病食养指南(2023年版)》华东地区食谱;食谱里的方子,不是降糖方)
  T('o_longyan_suanzaoren_qianshi', '龙眼枣仁芡实汤', 'shuimian', 'qixue', '心慌、睡不踏实、容易累的人', '养心安神、补益心脾',
    [{ herb: 'longyan', amount: '6 克' }, { herb: 'suanzaoren', amount: '10 克(炒过、拍碎)' }, { herb: 'qianshi', amount: '12 克' }],
    '',
    ['芡实提前泡 1 小时', '三味一起加水 600 毫升,煮开', '小火煮 30 分钟'],
    '傍晚喝一碗;一周 2–3 次',
    '容易上火的人;血糖高的人控制量;正在吃安眠药的人先问医生', ALL_SEASONS, ['elder', 'worker'], 0, ['sugar'], true,
    '《成人糖尿病食养指南(2023年版)》华东地区食谱', ['SYZN23']),

  // ================= 脾胃好 =================
  N('fuling_shanyao', '茯苓山药茶', 'wei', '', '胃口差、大便稀、身体发沉、没力气', '健脾、渗湿',
    [{ herb: 'fuling', amount: '5 克' }, { herb: 'shanyao', amount: '10 克(干片)' }], '',
    ['茯苓、山药片加水 600 毫升', '小火煮 20 分钟'],
    '饭后半小时喝;一周 3–5 次',
    '口干、尿少的人;肚子胀的人', ALL_SEASONS, ['elder'], 0, []),
  N('jupi_shengjiang', '橘皮生姜茶', 'wei', '', '胃口差、肚子胀、恶心、受凉后胃不舒服', '理气健脾、温中止呕',
    [{ herb: 'jupi', amount: '3 克' }, { herb: 'shengjiang', amount: '2 片' }], '',
    ['橘皮撕小块,姜切薄片', '小火煮 10 分钟'],
    '饭前或饭后半小时;一周 3–5 次',
    '咽喉肿痛、痰黄、胃里有烧灼感的人;晚上少喝', ['秋', '冬', '春'], ['elder'], 1, []),
  N('shanzha_maiya', '山楂麦芽茶', 'wei', '', '肉吃多了、积食、肚子胀、没胃口', '消食化积',
    [{ herb: 'shanzha', amount: '3 克' }, { herb: 'maiya', amount: '10 克(炒)' }], '',
    ['山楂、炒麦芽加水 500 毫升', '小火煮 10 分钟'],
    '饭后半小时喝;积食好了就停,别长期喝',
    '胃酸多、胃溃疡、反酸的人;哺乳期(麦芽会回奶);空腹别喝', ALL_SEASONS, ELDER_BOTH, 0, []),
  N('lianzi_qianshi', '莲子芡实茶', 'wei', '', '大便稀、没力气、夜尿偏多', '补脾止泻、益肾固精',
    [{ herb: 'lianzi', amount: '6 克(去心)' }, { herb: 'qianshi', amount: '6 克' }], '',
    ['莲子、芡实加水 600 毫升', '小火煮 20 分钟'],
    '傍晚喝;一周 3–4 次',
    '大便干结、腹胀的人;感冒发烧时', ALL_SEASONS, ['elder'], 0, []),

  // ================= 眼睛亮 =================
  // 食养指南原方(《成人高尿酸血症与痛风食养指南(2024年版)》附录5)
  T('o_sangye_juhua', '桑叶菊花茶', 'yanmu', '', '眼睛发红发干、看东西模糊;熬夜后头昏', '清肝明目',
    [{ herb: 'sangye', amount: '3 克' }, { herb: 'juhua', amount: '3 克' }], '',
    ['桑叶、菊花放进杯里', '开水焖 5–10 分钟'],
    '一天 1–2 杯;连喝不超过一周',
    '脾胃虚寒、大便稀的人;对菊花、蒿草过敏的人', ALL_SEASONS, WORKER_BOTH, -1, [], true,
    '《成人高尿酸血症与痛风食养指南(2024年版)》附录5', ['SYZN24']),
  // 食养指南原方(《成人高血压食养指南(2023年版)》附录4)
  T('o_gouqi_juhua_jueming', '枸杞菊花决明饮', 'yanmu', 'qixue', '头昏、眼睛发干的高血压人群', '滋补肝肾、清肝明目',
    [{ herb: 'gouqi', amount: '10 克' }, { herb: 'juhua', amount: '10 克' }, { herb: 'juemingzi', amount: '15 克(炒过)' }], '',
    ['三味一起放进锅里,加适量水', '煮开后再小火煮 10 分钟,去渣取汁', '原方调入冰糖,血糖高的人不加'],
    '当茶喝(这是一天的量);一周 2–3 次',
    '平时怕冷、容易腹泻的人;血压偏低的人;吃华法林的人留意', ALL_SEASONS, ['elder', 'worker'], -1, [], true,
    '《成人高血压食养指南(2023年版)》附录4', ['SYZN23']),
  N('juemingzi', '决明子茶', 'yanmu', 'pilao', '眼睛干涩、大便干、血脂偏高', '清热明目、润肠通便',
    [{ herb: 'juemingzi', amount: '5 克(炒过)' }], '',
    ['炒决明子放进杯里', '开水焖 10 分钟'],
    '饭后一杯;一周 3–4 次;大便变稀就停',
    '容易腹泻、血压偏低的人;夜尿多的老人别在晚上喝', ALL_SEASONS, WORKER_BOTH, -1, []),

  // ================= 嗓子润 =================
  N('luohanguo', '罗汉果茶', 'hou', '', '嗓子干、嗓子哑、干咳、大便干', '清热润肺、利咽开音',
    [{ herb: 'luohanguo', amount: '1/4 个(掰碎)' }], '',
    ['罗汉果掰碎,取 1/4 个放进杯里', '开水焖 10 分钟', '可以反复续水,喝到没味为止'],
    '一天 1–2 杯;连喝不超过一周',
    '容易腹泻、怕冷的人;夜尿多的老人别在晚上喝', ['秋', '冬'], ELDER_BOTH, -1, []),
  N('pangdahai', '胖大海茶', 'hou', '', '用嗓多、声音哑、咽喉肿痛(短期)', '清热润肺、利咽开音',
    [{ herb: 'pangdahai', amount: '1–2 枚' }], '',
    ['胖大海放进杯里', '开水焖 10–15 分钟,泡开后连水喝'],
    '一天 1 次;连喝不超过 3–5 天',
    '脾胃虚寒、容易腹泻的人;血压偏低、年纪大的人慎用;别长期当保健茶', ALL_SEASONS, ['worker'], -1, []),
  N('fengmi_ningmeng', '蜂蜜柠檬水', 'hou', '', '嗓子干、口干、大便干', '生津润燥',
    [{ herb: 'fengmi', amount: '1 勺(约 10 克)' }, { herb: 'ningmeng', amount: '2 片' }], '',
    ['柠檬片放进杯里,温水(60℃ 以下)冲入', '等水不烫了再加蜂蜜搅匀'],
    '上午或下午一杯',
    '血糖高的人;1 岁以下婴儿(蜂蜜);胃酸多、反酸的人空腹别喝', ALL_SEASONS, ELDER_BOTH, 0, ['sugar']),
  N('yuzhu_maidong', '玉竹麦冬茶', 'hou', '', '秋冬口干咽干、干咳少痰、皮肤干', '养阴润燥、生津止渴',
    [{ herb: 'yuzhu', amount: '5 克' }, { herb: 'maidong', amount: '3 克' }], '',
    ['玉竹、麦冬加水 500 毫升', '小火煮 15 分钟'],
    '一天 1 杯;一周 3–5 次;秋冬喝',
    '容易腹泻、肚子怕凉的人;痰多的人', ['秋', '冬'], ['elder'], -1, []),
  N('jinyinhua', '金银花茶', 'hou', '', '咽喉肿痛、口舌生疮、上火(短期)', '清热解毒',
    [{ herb: 'jinyinhua', amount: '3 克' }], '',
    ['金银花放进杯里', '开水焖 5 分钟'],
    '一天 1 杯;连喝不超过 3 天;不上火就不喝',
    '脾胃虚寒、平时怕冷的人;月经期;老人别长期喝', ['夏'], ELDER_BOTH, -1, []),
  N('juhua_jinyinhua', '菊花金银花茶', 'hou', 'yanmu', '眼睛红、嗓子疼、口苦、上火', '清热解毒、清肝明目',
    [{ herb: 'juhua', amount: '3 克' }, { herb: 'jinyinhua', amount: '3 克' }], '',
    ['菊花、金银花放进杯里', '开水焖 5 分钟'],
    '一天 1 杯;连喝不超过 3 天',
    '脾胃虚寒、容易腹泻的人;血压偏低的人', ['夏'], ['worker'], -1, []),
  N('shihu_maidong', '石斛麦冬茶', 'hou', 'pilao', '熬夜后咽干口燥、声音哑、虚火', '益胃生津、滋阴清热',
    [{ herb: 'shihu', amount: '3 克' }, { herb: 'maidong', amount: '3 克' }], '',
    ['石斛、麦冬加水 600 毫升', '小火煮 20 分钟'],
    '一天 1 杯;一周 2–3 次',
    '脾胃虚寒、大便稀的人;感冒初期', ALL_SEASONS, ['worker'], -1, []),
  N('baihe_xueli', '百合雪梨水', 'hou', '', '秋冬干咳、咽干、口渴', '养阴润肺、生津润燥',
    [{ herb: 'baihe', amount: '5 克' }, { herb: 'xueli', amount: '1/2 个(去核切块)' }], '',
    ['百合先泡 10 分钟', '和梨块一起加水 600 毫升,小火煮 15 分钟'],
    '温着喝;一天 1 杯,一周 3–4 次',
    '痰多稀白(风寒咳嗽)的人;血糖高的人控制量', ['秋', '冬'], ELDER_BOTH, -1, ['sugar']),
  N('wumei', '乌梅茶', 'hou', 'pilao', '夏天口干、没胃口、出汗多', '生津止渴',
    [{ herb: 'wumei', amount: '2 枚' }], '',
    ['乌梅加水 500 毫升', '小火煮 10 分钟'],
    '放凉了当饮料喝;一周 3–4 次',
    '感冒发烧、刚开始咳嗽的人;胃酸多的人', ['夏'], ELDER_BOTH, 0, []),
  // 食养指南原方(《成人高尿酸血症与痛风食养指南(2024年版)》附录5)。里面有甘草:吃降压药、地高辛的人先问医生
  T('o_jinyinhua_heye', '金银花荷叶茶', 'hou', '', '尿酸偏高、口干口苦、容易上火的人', '清热解毒、化浊',
    [{ herb: 'jinyinhua', amount: '6 克' }, { herb: 'heye', amount: '6 克' }, { herb: 'juju', amount: '6 克' },
      { herb: 'yiyiren', amount: '9 克' }, { herb: 'gancao', amount: '3 克' }],
    '',
    ['薏苡仁提前泡 1 小时', '全部材料加适量水,先泡 30 分钟', '煮开后再小火煮 15 分钟,去渣'],
    '分多次当茶喝(这是一天的量);一周 2–3 次',
    '孕妇慎用;脾胃虚寒、容易腹泻的人;高血压、水肿的人(里有甘草)', ['春', '夏'], ['worker', 'elder'], -1, [], true,
    '《成人高尿酸血症与痛风食养指南(2024年版)》附录5', ['SYZN24']),

  // ================= 心情好 =================
  N('meigui', '玫瑰花茶', 'xinqing', '', '压力大、心情闷、胸口发堵、爱叹气', '行气解郁',
    [{ herb: 'meigui', amount: '3 克' }], '',
    ['玫瑰花放进杯里', '开水焖 5 分钟'],
    '上午、下午各一杯',
    '孕妇;月经量多的那几天;口干、手足心热的人少喝', ALL_SEASONS, ELDER_BOTH, 0, []),
  N('foshou', '佛手茶', 'xinqing', 'wei', '生气后胸口堵、吃不下饭、肚子胀', '疏肝理气、和胃止痛',
    [{ herb: 'foshou', amount: '3 克' }], '',
    ['佛手片放进杯里', '开水焖 10 分钟'],
    '饭后一杯;一周 3–4 次',
    '口干、手足心热(阴虚火旺)的人少喝', ALL_SEASONS, ELDER_BOTH, 0, [])
];

export class CareDB {
  // 药物标签的大白话名字(茶饮详情页"和药的关系"用)
  static tagName(tag: string): string {
    if (tag === 'warfarin') { return '华法林'; }
    if (tag === 'anticoag') { return '抗凝药'; }
    if (tag === 'antiplatelet') { return '阿司匹林等抗血小板药'; }
    if (tag === 'hypoglyc') { return '降糖药'; }
    if (tag === 'sedative') { return '安眠、镇静类药'; }
    if (tag === 'caffeine') { return '怕茶和咖啡因的药(安眠药、茶碱类、铁剂、左甲状腺素等)'; }
    if (tag === 'immunosuppress') { return '抗排异药'; }
    if (tag === 'digoxin') { return '地高辛'; }
    if (tag === 'bp') { return '降压药'; }
    if (tag === 'ksparing') { return '容易血钾偏高的药(某些降压药、补钾剂)'; }
    return tag;
  }

  static needs(): TeaNeed[] {
    return NEEDS;
  }

  static sources(): CareSource[] {
    return SOURCES;
  }

  static teas(): Tea[] {
    return TEAS;
  }

  static herbs(): Herb[] {
    return HERBS;
  }

  static herb(id: string): Herb | null {
    for (const h of HERBS) {
      if (h.id === id) {
        return h;
      }
    }
    return null;
  }

  static tea(id: string): Tea | null {
    for (const t of TEAS) {
      if (t.id === id) {
        return t;
      }
    }
    return null;
  }

  static need(id: string): TeaNeed | null {
    for (const n of NEEDS) {
      if (n.id === id) {
        return n;
      }
    }
    return null;
  }

  static needName(id: string): string {
    const n: TeaNeed | null = CareDB.need(id);
    return n !== null ? n.name : '';
  }

  static source(id: string): CareSource | null {
    for (const s of SOURCES) {
      if (s.id === id) {
        return s;
      }
    }
    return null;
  }

  // 材料的一句话:"枸杞 6 克、红枣 3 枚"
  static partsText(t: Tea, withAmount: boolean): string {
    const out: string[] = [];
    for (const p of t.parts) {
      const h: Herb | null = CareDB.herb(p.herb);
      out.push(h !== null ? (withAmount ? `${h.alias.split('、')[0]} ${p.amount}` : h.name) : p.herb);
    }
    if (t.extra.length > 0) {
      out.push(t.extra);
    }
    return out.join('、');
  }

  // 这款茶的资料依据:食养指南(原方才有)→ 每味材料的目录依据 → 《中国药典》
  static sourcesOf(t: Tea): string[] {
    const out: string[] = [];
    for (const s of t.sources) {
      if (!out.includes(s)) {
        out.push(s);
      }
    }
    for (const p of t.parts) {
      const h: Herb | null = CareDB.herb(p.herb);
      if (h !== null && h.catalog.length > 0 && !out.includes(h.catalog)) {
        out.push(h.catalog);
      }
    }
    if (!out.includes('ZD')) {
      out.push('ZD');
    }
    return out;
  }

  // 茶里有没有 2023 / 2024 年新增的目录物质(官方解读:孕妇、哺乳期妇女及婴幼儿等特殊人群不推荐食用)
  static hasNewHerb(t: Tea): boolean {
    for (const p of t.parts) {
      const h: Herb | null = CareDB.herb(p.herb);
      if (h !== null && (h.catalog === 'ML2023' || h.catalog === 'ML2024')) {
        return true;
      }
    }
    return false;
  }

  // "不适合谁"的全句:茶饮自己写的 + 按材料自动补上的孕妇、哺乳期
  static notForOf(t: Tea): string {
    const extra: string = '孕妇、哺乳期不推荐(国家卫健委公告)';
    if (!CareDB.hasNewHerb(t)) {
      return t.notFor;
    }
    return t.notFor.length > 0 ? `${t.notFor};${extra}` : extra;
  }

  // 一年里的季节(按月份):3–5 春,6–8 夏,9–11 秋,12–2 冬
  static seasonNow(month: number): string {
    if (month >= 3 && month <= 5) {
      return '春';
    }
    if (month >= 6 && month <= 8) {
      return '夏';
    }
    if (month >= 9 && month <= 11) {
      return '秋';
    }
    return '冬';
  }

  static inSeason(t: Tea, season: string): boolean {
    return t.seasons.length >= 4 || t.seasons.indexOf(season) >= 0;
  }

  static forAudience(t: Tea, audience: string): boolean {
    return t.audience.length === 0 || t.audience.indexOf(audience) >= 0;
  }

  static matchesNeed(t: Tea, need: string): boolean {
    return need.length === 0 || t.need === need || t.need2 === need;
  }

  // 距离 1970-1-1 有多少天(每天轮换一款用)。CareCheck.dayIndex 是同一个算式;这里也放一份是因为
  // 桌面「今日养生茶」卡片的进程里只能引这一个文件(不引 CareCheck,它带着药库)
  static dayIndexOf(now: Date): number {
    return Math.floor(now.getTime() / 86400000);
  }

  // 今天推荐哪一杯:当季、适合这个人群、不在 blocked(和"在吃的药"要"先问医生"的茶,见 CareCheck.askTeas)里的茶,
  // 按日期轮换;没有合适的返回 null。算法只有这一份:App 里(CareCheck.today)和桌面卡片都用它,两边推荐的才是同一杯
  static pickToday(season: string, audience: string, dayIndex: number, blocked: string[]): Tea | null {
    const pool: Tea[] = [];
    for (const t of CareDB.teas()) {
      if (CareDB.inSeason(t, season) && CareDB.forAudience(t, audience) && !blocked.includes(t.id)) {
        pool.push(t);
      }
    }
    if (pool.length === 0) {
      return null;
    }
    const idx: number = ((dayIndex % pool.length) + pool.length) % pool.length;
    return pool[idx];
  }

  // "偏温 / 平和 / 偏凉"
  static warmText(warm: number): string {
    return warm > 0 ? '偏温' : (warm < 0 ? '偏凉' : '平和');
  }

  // ---------- 茶类的颜色 ----------
  // 2026-12-20 晚用户说"茶类颜色不要看起来都是统一的 看起来很怪":一个茶类一个颜色。茶饮详情页的茶类小标、茶类页的筛选、
  // 养生页茶类卡上的款数都用它。写死的十六进制颜色(不是资源):它们都压在白底或照片上,深色模式里也这样用
  static toneOf(id: string): string {
    switch (id) {
      case 'qixue':
        return '#D9483B';      // 养气血:红
      case 'pilao':
        return '#B9651E';      // 解疲累:橙棕
      case 'shuimian':
        return '#7058D6';      // 睡得稳:靛紫
      case 'wei':
        return '#C7971A';      // 脾胃好:金黄
      case 'yanmu':
        return '#2C9A62';      // 眼睛亮:绿
      case 'hou':
        return '#2A8FD4';      // 嗓子润:天蓝
      case 'xinqing':
        return '#D9578F';      // 心情好:玫红
      default:
        return '#0E9E96';      // 全部茶饮:养生的青绿
    }
  }

  // 同一个颜色冲淡的底色(约 13% 不透明,压在白卡上是一层很淡的色)。
  // ArkUI 的八位十六进制是 #AARRGGBB(透明度在前):写成 #RRGGBBAA 会被当成另一种深色(2026-12-20 晚在模拟器上看到选中的那一行变成深褐色)
  static tintOf(id: string): string {
    return `#22${CareDB.toneOf(id).substring(1)}`;
  }

  // 同一个颜色加深、基本不透明(横幅底下的渐变用)
  static deepOf(id: string): string {
    return `#D9${CareDB.toneOf(id).substring(1)}`;
  }

  // "偏温 / 平和 / 偏凉"小标的颜色:偏温偏橙、偏凉偏蓝、平和是养生的青绿
  static warmTone(warm: number): string {
    return warm > 0 ? '#C96A12' : (warm < 0 ? '#2A8FD4' : '#0E9E96');
  }

  // ---------- 茶饮 × 在吃的药 ----------
  // 一种药(用它在药库里的标签)和一款茶对得上的所有提醒(每味材料最多一条)。medTags 来自 DrugInfo.tags
  static cautionsForTags(t: Tea, medName: string, medTags: string[]): MedCaution[] {
    const out: MedCaution[] = [];
    if (medTags.length === 0) {
      return out;
    }
    const seen: string[] = [];
    for (const p of t.parts) {
      const h: Herb | null = CareDB.herb(p.herb);
      if (h === null || h.medTags.length === 0) {
        continue;
      }
      let lv: number = 0;
      for (let i: number = 0; i < h.medTags.length; i++) {
        if (medTags.indexOf(h.medTags[i]) >= 0) {
          lv = Math.max(lv, i < h.medLv.length ? h.medLv[i] : 1);
        }
      }
      if (lv > 0 && !seen.includes(p.herb)) {
        seen.push(p.herb);
        const c: MedCaution = { medName: medName, herbName: h.name, note: h.medNote, level: lv };
        out.push(c);
      }
    }
    // 含糖较多的茶:吃降糖药、血糖高的人要留意
    if (t.tags.indexOf('sugar') >= 0 && medTags.indexOf('hypoglyc') >= 0) {
      const c: MedCaution = {
        medName: medName, herbName: '含糖材料', note: '这款茶里的红枣、桂圆、蜂蜜、糯米都带糖:吃降糖药的人少喝,喝了要留意血糖', level: 1
      };
      out.push(c);
    }
    return out;
  }
}
