// 养生页的配图对照:茶饮 / 茶类 / 季节的编号 → 工程里的一张图(只管对照,不管怎么画)。
// 配图在 resources/base/media 里,是按每款茶自己的材料画的图(%P%\xiaoyi\xy-tea-art 生成):
//   tea_<编号>.jpg     一款茶一张
//   need_<编号>.jpg    一个茶类一张(all = 全部茶饮)
//   season_<季节>.jpg  四季轮播的底图(春 / 夏 / 秋 / 冬)
// 要换成实拍照片:拿同名文件覆盖那一张就行,这里和页面都不用改。
export class CarePics {
  // 一款茶的图
  static tea(id: string): Resource {
    switch (id) {
      case 'hongzao_gouqi':
        return $r('app.media.tea_hongzao_gouqi');
      case 'guiyuan_hongzao':
        return $r('app.media.tea_guiyuan_hongzao');
      case 'huangqi_hongzao':
        return $r('app.media.tea_huangqi_hongzao');
      case 'dangshen_hongzao':
        return $r('app.media.tea_dangshen_hongzao');
      case 'sangshen_gouqi':
        return $r('app.media.tea_sangshen_gouqi');
      case 'hongzao_shengjiang':
        return $r('app.media.tea_hongzao_shengjiang');
      case 'huangjing':
        return $r('app.media.tea_huangjing');
      case 'o_huangqi_jupi':
        return $r('app.media.tea_o_huangqi_jupi');
      case 'o_lianzi_baihe_zao':
        return $r('app.media.tea_o_lianzi_baihe_zao');
      case 'xiyangshen_gouqi':
        return $r('app.media.tea_xiyangshen_gouqi');
      case 'dangshen_maidong':
        return $r('app.media.tea_dangshen_maidong');
      case 'lingzhi_hongzao':
        return $r('app.media.tea_lingzhi_hongzao');
      case 'huangqi_gouqi':
        return $r('app.media.tea_huangqi_gouqi');
      case 'gouqi_juhua':
        return $r('app.media.tea_gouqi_juhua');
      case 'heye_shanzha':
        return $r('app.media.tea_heye_shanzha');
      case 'bohe_lvcha':
        return $r('app.media.tea_bohe_lvcha');
      case 'jupi_puer':
        return $r('app.media.tea_jupi_puer');
      case 'o_shanzha_juhua_jueming':
        return $r('app.media.tea_o_shanzha_juhua_jueming');
      case 'o_jianpi_yin':
        return $r('app.media.tea_o_jianpi_yin');
      case 'o_shanyao_fuling':
        return $r('app.media.tea_o_shanyao_fuling');
      case 'o_shanzha_jupi':
        return $r('app.media.tea_o_shanzha_jupi');
      case 'suanzaoren_baihe':
        return $r('app.media.tea_suanzaoren_baihe');
      case 'guiyuan_lianzi':
        return $r('app.media.tea_guiyuan_lianzi');
      case 'baihe_lianzi':
        return $r('app.media.tea_baihe_lianzi');
      case 'o_longyan_suanzaoren_qianshi':
        return $r('app.media.tea_o_longyan_suanzaoren_qianshi');
      case 'fuling_shanyao':
        return $r('app.media.tea_fuling_shanyao');
      case 'jupi_shengjiang':
        return $r('app.media.tea_jupi_shengjiang');
      case 'shanzha_maiya':
        return $r('app.media.tea_shanzha_maiya');
      case 'lianzi_qianshi':
        return $r('app.media.tea_lianzi_qianshi');
      case 'o_sangye_juhua':
        return $r('app.media.tea_o_sangye_juhua');
      case 'o_gouqi_juhua_jueming':
        return $r('app.media.tea_o_gouqi_juhua_jueming');
      case 'juemingzi':
        return $r('app.media.tea_juemingzi');
      case 'luohanguo':
        return $r('app.media.tea_luohanguo');
      case 'pangdahai':
        return $r('app.media.tea_pangdahai');
      case 'fengmi_ningmeng':
        return $r('app.media.tea_fengmi_ningmeng');
      case 'yuzhu_maidong':
        return $r('app.media.tea_yuzhu_maidong');
      case 'jinyinhua':
        return $r('app.media.tea_jinyinhua');
      case 'juhua_jinyinhua':
        return $r('app.media.tea_juhua_jinyinhua');
      case 'shihu_maidong':
        return $r('app.media.tea_shihu_maidong');
      case 'baihe_xueli':
        return $r('app.media.tea_baihe_xueli');
      case 'wumei':
        return $r('app.media.tea_wumei');
      case 'o_jinyinhua_heye':
        return $r('app.media.tea_o_jinyinhua_heye');
      case 'meigui':
        return $r('app.media.tea_meigui');
      case 'foshou':
        return $r('app.media.tea_foshou');
      default:
        return $r('app.media.need_all');
    }
  }

  // 一个茶类的图('' 和没对上的都给"全部茶饮"那张)
  static need(id: string): Resource {
    switch (id) {
      case 'qixue':
        return $r('app.media.need_qixue');
      case 'pilao':
        return $r('app.media.need_pilao');
      case 'shuimian':
        return $r('app.media.need_shuimian');
      case 'wei':
        return $r('app.media.need_wei');
      case 'yanmu':
        return $r('app.media.need_yanmu');
      case 'hou':
        return $r('app.media.need_hou');
      case 'xinqing':
        return $r('app.media.need_xinqing');
      default:
        return $r('app.media.need_all');
    }
  }
}
