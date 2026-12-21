/* yian 固件主机仿真:仿真程序和用例之间的接口。
 * 固件的 4 个源文件原样编译进来(主程序 / mq2.c / yian_drivers.c / yian_iot.c),
 * SDK 和网络接口由 hal_stub.c 实现:传感器读数、按键、远程指令按用例脚本给,
 * 蜂鸣器 / 报警灯 / 面板 / MQTT 发出来的帧都记成一条时间线,跑完由用例检查。 */
#ifndef SIM_H
#define SIM_H

/* 时间线上的一条 */
typedef struct {
    double t;          /* 固件时间(秒) */
    int tick;          /* 此时传感器线程已经产出了多少拍(500ms 一拍) */
    int kind;          /* EV_xxx */
    int a, b, c, d;    /* 参数,含义随 kind */
    int e;
    char text[120];    /* 附加文字 */
} ev_t;

enum { EV_BEEP, EV_LIGHT, EV_PANEL, EV_PUB, EV_CMD, EV_KEY, EV_LOG };

/* EV_PUB 的 a:发到 yian/sensor 的是哪种帧
 *   告警帧:b = severe(0 第一次报警 / 1 严重报警),c = cause(0 无 / 1 key / 2 time),d = secs,e = rounds,
 *           text = 类型(gas / fire)
 *   消警回执:text = 整帧 */
#define PUB_ALERT 1
#define PUB_ACK   2
#define PUB_ENV   3
#define PUB_HINT  4

/* 一个用例:传感器怎么变、什么时候按键、App 什么时候发什么指令、跑多久、怎么检查 */
typedef struct {
    const char *name;
    const char *desc;
    double run_s;                            /* 跑多久(固件时间,秒) */
    unsigned int (*mq2_code)(double t);      /* MQ-2 ADC 码值(干净空气约 300) */
    unsigned int (*flame_level)(double t);   /* 火焰模块 B0 原始电平(0 = 有火) */
    unsigned int (*key_code)(double t);      /* 键盘 ADC 码值(约 1000 松开 / 500 按下) */
    const char *const *cmds;                 /* App 发到 yian/control 的指令:{"秒","载荷",…,NULL} */
    int (*check)(void);                      /* 跑完后检查时间线,返回没通过的条数 */
} scenario_t;

const scenario_t *sim_scenario(const char *name);

/* ---- 时间线查询(用例的 check 里用) ---- */
int ev_n(void);
const ev_t *ev_at(int i);
int ev_find(int kind, int a, int from);          /* 下标 ≥ from 的第一条;没有 = -1 */
int ev_last(int kind, int a);                    /* 最后一条;没有 = -1 */
int ev_count(int kind, int a);                   /* 一共几条 */
int ev_state_at_tick(int kind, int tick);        /* 这一拍(含)之前最后一次事件的 a;没有 = -1 */
int ev_state_at_t(int kind, double t);           /* 这个时刻(含)之前最后一次事件的 a;没有 = -1 */
int ev_between(int kind, int a, int tick_lo, int tick_hi);   /* tick ∈ (lo, hi) 的有几条 */
int sim_footer_tick(int present);                /* 最近一次报警页画出(1)/ 没画(0)底部报警字的那一拍 */

#endif
