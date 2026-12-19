模拟数据JSON统一放本目录(赛前生成,现场直接打包进HAP):
  elder.json            老人档案+紧急联系人
  medications.json      药品+21天打卡记录(含漏服)
  health_30d.json       30天血压/心率/体温(含两段异常期)
  alerts.json           历史告警
  sensors.json          烟雾/燃气/水浸读数+活动事件流
  health_knowledge.json AI话术库(12-15个意图)
  common_meds.json      常见药品库(20种慢病常用药)
首启检测空库 -> 一键导入;设置页留"重置演示数据"。
