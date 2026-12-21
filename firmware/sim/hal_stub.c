/* yian 固件主机仿真:SDK / 网络接口的桩 + 时间线。
 *
 * 固件的 4 个源文件(yian_security_example.c / src/mq2.c / src/yian_drivers.c / src/yian_iot.c)
 * 一字不改地编译进来,这里只实现它们调用的外部函数:
 *   · LiteOS 任务 / 消息队列 / 延时  → pthread,固件时间比真实时间快 TIME_SCALE 倍
 *   · ADC / GPIO / PWM / LCD          → 读数按用例脚本给;蜂鸣器、报警灯、面板记进时间线
 *   · MQTT(paho)/ WiFi 配置           → 一连就通;发到 yian/sensor 的帧记进时间线,
 *                                       yian/control 上 App 的指令按脚本喂给固件的收包回调
 * 每一拍(500ms)都落在固件时间的整格上,所以按拍数算的东西(60s 灯亮窗 = 120 拍)在仿真里是准的。 */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <time.h>
#include <errno.h>

#include "los_task.h"
#include "los_queue.h"
#include "iot_gpio.h"
#include "iot_pwm.h"
#include "iot_adc.h"
#include "iot_errno.h"
#include "lz_hardware/pinctrl.h"
#include "los_interrupt.h"
#include "MQTTClient.h"
#include "config_network.h"
#include "cmsis_os2.h"
#include "lcd.h"
#include "yian_security.h"
#include "sim.h"

extern void (*const sim_app_init_ptr)(void);

#define TIME_SCALE 10.0     /* 固件时间比真实时间快多少倍:固件跑 1 秒,真实只用 0.1 秒 */

static const scenario_t *g_sc;
static double g_start;      /* 真实时间起点 */
static int g_produced;      /* 传感器线程已经产出了多少拍 */
static int g_verbose;

/* ---------------- 时间 ---------------- */
static double now_s(void)
{
    struct timespec ts;

    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

/* 固件时间(秒):上电起算 */
static double vt(void)
{
    return (now_s() - g_start) * TIME_SCALE;
}

static void to_timespec(double real, struct timespec *dl)
{
    dl->tv_sec = (time_t)real;
    dl->tv_nsec = (long)((real - (double)dl->tv_sec) * 1e9);
}

/* ---------------- 时间线 ---------------- */
#define EV_MAX 40000
static ev_t g_ev[EV_MAX];
static int g_nev;
static pthread_mutex_t g_ev_mx = PTHREAD_MUTEX_INITIALIZER;

static void rec(int kind, int a, int b, int c, int d, int e, const char *text)
{
    pthread_mutex_lock(&g_ev_mx);
    if (g_nev < EV_MAX) {
        ev_t *x = &g_ev[g_nev];
        char line[160];

        x->t = vt();
        x->tick = g_produced;
        x->kind = kind;
        x->a = a;
        x->b = b;
        x->c = c;
        x->d = d;
        x->e = e;
        snprintf(x->text, sizeof(x->text), "%s", text != NULL ? text : "");
        g_nev++;

        line[0] = '\0';
        switch (kind) {
            case EV_BEEP:
                snprintf(line, sizeof(line), a ? "蜂鸣器 响" : "蜂鸣器 停");
                break;
            case EV_LIGHT:
                if (g_verbose) {
                    snprintf(line, sizeof(line), a ? "报警灯 亮" : "报警灯 灭");
                }
                break;
            case EV_PANEL:
                snprintf(line, sizeof(line), "面板 %s", x->text);
                break;
            case EV_PUB:
                if (a == PUB_ALERT) {
                    if (b != 0) {
                        snprintf(line, sizeof(line), "告警帧 %s severe=1 cause=%s rounds=%d secs=%d", x->text,
                                 c == 1 ? "key" : "time", e, d);
                    } else {
                        snprintf(line, sizeof(line), "告警帧 %s severe=0(第一次报警)", x->text);
                    }
                } else if (a == PUB_ACK) {
                    snprintf(line, sizeof(line), "消警回执 %s", x->text);
                }
                break;
            case EV_CMD:
                snprintf(line, sizeof(line), "App → 板子 %s", x->text);
                break;
            case EV_KEY:
                snprintf(line, sizeof(line), "按键按下");
                break;
            default:
                break;
        }
        if (line[0] != '\0') {
            fprintf(stderr, "  %6.1fs %4d  %s\n", x->t, x->tick, line);
        }
    }
    pthread_mutex_unlock(&g_ev_mx);
}

int ev_n(void)
{
    return g_nev;
}

const ev_t *ev_at(int i)
{
    return (i >= 0 && i < g_nev) ? &g_ev[i] : NULL;
}

int ev_find(int kind, int a, int from)
{
    int i;

    for (i = from < 0 ? 0 : from; i < g_nev; i++) {
        if (g_ev[i].kind == kind && (a < 0 || g_ev[i].a == a)) {
            return i;
        }
    }
    return -1;
}

int ev_last(int kind, int a)
{
    int i, hit = -1;

    for (i = 0; i < g_nev; i++) {
        if (g_ev[i].kind == kind && (a < 0 || g_ev[i].a == a)) {
            hit = i;
        }
    }
    return hit;
}

int ev_count(int kind, int a)
{
    int i, n = 0;

    for (i = 0; i < g_nev; i++) {
        if (g_ev[i].kind == kind && (a < 0 || g_ev[i].a == a)) {
            n++;
        }
    }
    return n;
}

int ev_state_at_tick(int kind, int tick)
{
    int i, st = -1;

    for (i = 0; i < g_nev; i++) {
        if (g_ev[i].tick > tick) {
            break;
        }
        if (g_ev[i].kind == kind) {
            st = g_ev[i].a;
        }
    }
    return st;
}

int ev_state_at_t(int kind, double t)
{
    int i, st = -1;

    for (i = 0; i < g_nev; i++) {
        if (g_ev[i].t > t) {
            break;
        }
        if (g_ev[i].kind == kind) {
            st = g_ev[i].a;
        }
    }
    return st;
}

int ev_between(int kind, int a, int tick_lo, int tick_hi)
{
    int i, n = 0;

    for (i = 0; i < g_nev; i++) {
        if (g_ev[i].tick > tick_hi) {
            break;
        }
        if (g_ev[i].tick > tick_lo && g_ev[i].kind == kind && (a < 0 || g_ev[i].a == a)) {
            n++;
        }
    }
    return n;
}

/* ---------------- 结束 ---------------- */
static void sim_finish(void)
{
    static pthread_mutex_t fin_mx = PTHREAD_MUTEX_INITIALIZER;
    int fails;

    pthread_mutex_lock(&fin_mx);
    fprintf(stderr, "  ---- 检查 ----\n");
    fails = g_sc->check();
    fprintf(stderr, "  ==== %s ====\n\n", fails != 0 ? "FAIL" : "PASS");
    fflush(stderr);
    fflush(stdout);
    exit(fails != 0 ? 1 : 0);
}

/* ---------------- LiteOS:任务 / 时间 ---------------- */
static void *task_tramp(void *p)
{
    TSK_ENTRY_FUNC fn = (TSK_ENTRY_FUNC)p;

    fn(NULL);
    return NULL;
}

unsigned int LOS_TaskCreate(unsigned int *taskId, TSK_INIT_PARAM_S *param)
{
    pthread_t th;
    pthread_attr_t attr;

    pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    if (pthread_create(&th, &attr, task_tramp, (void *)param->pfnTaskEntry) != 0) {
        return 1;
    }
    *taskId = 1;
    return LOS_OK;
}

void LOS_Msleep(unsigned int ms)
{
    double now = vt();
    struct timespec dl;

    deliver_due();
    if (now >= g_sc->run_s) {
        sim_finish();
    }
    /* 睡到固件时间的下一个整格:每一拍都落在格点上,跑再久也不会漂 */
    to_timespec(g_start + (floor(now / (double)ms) + 1.0) * (double)ms / TIME_SCALE, &dl);
    while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &dl, NULL) == EINTR) {
    }
}

void LOS_UDelay(unsigned int usecs)
{
    (void)usecs;
}

UINT64 LOS_TickCountGet(void)
{
    return (UINT64)(vt() * 2.0);    /* 真机一拍 1ms */
}

unsigned int LOS_IntLock(void)
{
    return 0;
}

unsigned int LOS_IntRestore(unsigned int lock)
{
    (void)lock;
    return 0;
}

/* ---------------- LiteOS:消息队列 ---------------- */
#define QLEN 16
static struct {
    unsigned char *buf;
    unsigned int size;
    int head;
    int count;
} g_q;
static pthread_mutex_t g_q_mx = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_q_cv;

unsigned int LOS_QueueCreate(const char *queueName, unsigned int len, unsigned int *queueId,
                             unsigned int flags, unsigned int size)
{
    (void)queueName;
    (void)flags;
    pthread_condattr_t ca;

    g_q.buf = calloc(len > QLEN ? QLEN : len, size);
    g_q.size = size;
    g_q.head = 0;
    g_q.count = 0;
    pthread_condattr_init(&ca);
    pthread_condattr_setclock(&ca, CLOCK_MONOTONIC);
    pthread_cond_init(&g_q_cv, &ca);
    *queueId = 1;
    return LOS_OK;
}

unsigned int LOS_QueueWriteCopy(unsigned int queueId, void *bufferAddr, unsigned int bufferSize,
                                unsigned int timeOut)
{
    (void)queueId;
    (void)timeOut;
    pthread_mutex_lock(&g_q_mx);
    memcpy(g_q.buf + (unsigned int)g_q.head * g_q.size + (unsigned int)g_q.count * g_q.size, bufferAddr,
           bufferSize < g_q.size ? bufferSize : g_q.size);
    g_q.count++;
    g_produced++;
    pthread_cond_broadcast(&g_q_cv);
    pthread_mutex_unlock(&g_q_mx);
    return LOS_OK;
}

unsigned int LOS_QueueReadCopy(unsigned int queueId, void *bufferAddr, unsigned int *bufferSize,
                               unsigned int timeOut)
{
    unsigned int ret = LOS_OK;
    struct timespec dl;

    (void)queueId;
    to_timespec(now_s() + (double)timeOut / TIME_SCALE / 1000.0, &dl);
    pthread_mutex_lock(&g_q_mx);
    while (g_q.count == 0 && timeOut != LOS_WAIT_FOREVER) {
        if (pthread_cond_timedwait(&g_q_cv, &g_q_mx, &dl) == ETIMEDOUT) {
            break;
        }
    }
    if (g_q.count == 0) {
        ret = 1;
    } else {
        memcpy(bufferAddr, g_q.buf + (unsigned int)g_q.head * g_q.size,
               *bufferSize < g_q.size ? *bufferSize : g_q.size);
        *bufferSize = g_q.size;
        g_q.head = (g_q.head + 1) % QLEN;
        g_q.count--;
    }
    pthread_mutex_unlock(&g_q_mx);
    return ret;
}

/* ---------------- ADC / GPIO / PWM / 引脚 ---------------- */
static IotGpioDir g_dir[64];
static IotGpioValue g_val[64];
static int g_key_down;

unsigned int IoTAdcInit(unsigned int channel)
{
    (void)channel;
    return IOT_SUCCESS;
}

unsigned int IoTAdcGetVal(unsigned int channel, unsigned int *val)
{
    double t = vt();

    if (channel == MQ2_ADC_CHANNEL) {
        *val = g_sc->mq2_code(t);
    } else if (channel == KEY_ADC_CHANNEL) {
        *val = g_sc->key_code(t);
        if (*val < 900u && !g_key_down) {
            g_key_down = 1;
            rec(EV_KEY, 0, 0, 0, 0, 0, NULL);
        } else if (*val >= 900u) {
            g_key_down = 0;
        }
    } else {
        *val = 0;
    }
    return IOT_SUCCESS;
}

unsigned int IoTGpioInit(unsigned int id)
{
    if (id < 64) {
        g_dir[id] = IOT_GPIO_DIR_IN;
    }
    return IOT_SUCCESS;
}

unsigned int IoTGpioSetDir(unsigned int id, IotGpioDir dir)
{
    if (id < 64) {
        g_dir[id] = dir;
    }
    return IOT_SUCCESS;
}

unsigned int IoTGpioGetDir(unsigned int id, IotGpioDir *dir)
{
    *dir = (id < 64) ? g_dir[id] : IOT_GPIO_DIR_IN;
    return IOT_SUCCESS;
}

unsigned int IoTGpioSetOutputVal(unsigned int id, IotGpioValue val)
{
    if (id < 64) {
        g_val[id] = val;
    }
    if (id == ALARM_LIGHT_GPIO) {
        rec(EV_LIGHT, val == IOT_GPIO_VALUE1, 0, 0, 0, 0, NULL);
    }
    return IOT_SUCCESS;
}

unsigned int IoTGpioGetOutputVal(unsigned int id, IotGpioValue *val)
{
    *val = (id < 64) ? g_val[id] : IOT_GPIO_VALUE0;
    return IOT_SUCCESS;
}

unsigned int IoTGpioGetInputVal(unsigned int id, IotGpioValue *val)
{
    if (id == FLAME2_GPIO) {
        *val = g_sc->flame_level(vt()) != 0u ? IOT_GPIO_VALUE1 : IOT_GPIO_VALUE0;
    } else {
        *val = IOT_GPIO_VALUE0;
    }
    return IOT_SUCCESS;
}

unsigned int PinctrlSet(GpioID gpio, MuxFunc mux, PullType pull, DriveLevel drive)
{
    (void)gpio;
    (void)mux;
    (void)pull;
    (void)drive;
    return 0;
}

unsigned int IoTPwmInit(unsigned int port)
{
    (void)port;
    return IOT_SUCCESS;
}

unsigned int IoTPwmStart(unsigned int port, unsigned short duty, unsigned int freq)
{
    (void)port;
    (void)duty;
    (void)freq;
    rec(EV_BEEP, 1, 0, 0, 0, 0, NULL);
    return IOT_SUCCESS;
}

unsigned int IoTPwmStop(unsigned int port)
{
    (void)port;
    rec(EV_BEEP, 0, 0, 0, 0, 0, NULL);
    return IOT_SUCCESS;
}

/* 温湿度:这份固件只做遥测,给个固定值 */
void sht30_init(void)
{
}

void sht30_read_data(double *dat)
{
    dat[0] = 25.0;
    dat[1] = 50.0;
}

/* ---------------- 面板(LCD)桩 ---------------- */
/* 只记"哪个位置画了什么字、什么颜色":每一页画完(最后一次调用是"按任意键消警")时整理成一行
 *   燃气:报警(红)|火情:正常(绿)|底部:发现火情(红)
 * 两行的字 / 页面变了才记一条;报警页底部一闪一闪不每拍都记,只记最近一次"画出来了 / 没画"的拍号 */
#define CELL_MAX 64
typedef struct {
    int x, y;
    char text[40];
    unsigned color;
} cell_t;
static cell_t g_cell[CELL_MAX];
static int g_ncell;
static int g_page = -1;        /* -1 还没画过 / 0 正常页 / 1 报警页 */
static char g_sig[160];        /* 上一次记进时间线的面板特征 */
static int g_footer_tick[2];   /* [1] 报警页最近一次画出底部报警字的那一拍;[0] 最近一次没画(闪灭)的那一拍 */

static const char *color_name(unsigned c)
{
    switch (c) {
        case LCD_RED:
            return "红";
        case LCD_GREEN:
            return "绿";
        case LCD_BLUE:
            return "蓝";
        case LCD_BLACK:
            return "黑";
        case LCD_WHITE:
            return "白";
        default:
            return "其它";
    }
}

static void cell_clear(int y1, int y2)
{
    int i, n = 0;

    for (i = 0; i < g_ncell; i++) {
        if (g_cell[i].y < y1 || g_cell[i].y >= y2) {
            g_cell[n++] = g_cell[i];
        }
    }
    g_ncell = n;
}

static void cell_put(int x, int y, const char *s, unsigned color)
{
    int i;

    if (*s == '\0') {
        return;
    }
    for (i = 0; i < g_ncell; i++) {
        if (g_cell[i].x == x && g_cell[i].y == y) {
            break;
        }
    }
    if (i == g_ncell) {
        if (g_ncell >= CELL_MAX) {
            return;
        }
        g_ncell++;
        g_cell[i].x = x;
        g_cell[i].y = y;
    }
    snprintf(g_cell[i].text, sizeof(g_cell[i].text), "%s", s);
    g_cell[i].color = color;
}

static const cell_t *cell_find(int y_lo, int y_hi, int x_min)
{
    int i;

    for (i = 0; i < g_ncell; i++) {
        if (g_cell[i].y >= y_lo && g_cell[i].y < y_hi && g_cell[i].x >= x_min) {
            return &g_cell[i];
        }
    }
    return NULL;
}

static int is_normal_footer(const char *s)
{
    return strcmp(s, "环境正常") == 0 || strcmp(s, "设备启动") == 0 || strcmp(s, "危险请检查环境") == 0;
}

static void panel_snapshot(void)
{
    const cell_t *gas = cell_find(50, 66, 200);
    const cell_t *fire = cell_find(94, 110, 200);
    const cell_t *foot = cell_find(148, 192, 0);
    char sig[160];
    char text[120];
    int page = g_page;

    if (foot != NULL) {
        page = is_normal_footer(foot->text) ? 0 : 1;
    }
    g_page = page;
    if (page == 1) {
        g_footer_tick[foot != NULL] = g_produced;
    }
    snprintf(sig, sizeof(sig), "%d|%s %s|%s %s", page,
             gas != NULL ? gas->text : "-", gas != NULL ? color_name(gas->color) : "",
             fire != NULL ? fire->text : "-", fire != NULL ? color_name(fire->color) : "");
    if (strcmp(sig, g_sig) != 0) {
        snprintf(text, sizeof(text), "燃气:%s(%s)|火情:%s(%s)|底部:%s",
                 gas != NULL ? gas->text : "-", gas != NULL ? color_name(gas->color) : "-",
                 fire != NULL ? fire->text : "-", fire != NULL ? color_name(fire->color) : "-",
                 foot != NULL ? foot->text : (page == 1 ? "(闪灭)" : "-"));
        rec(EV_PANEL, page, 0, 0, 0, 0, text);
        snprintf(g_sig, sizeof(g_sig), "%s", sig);
    }
}

int sim_footer_tick(int present)
{
    return g_footer_tick[present != 0];
}

void lcd_init(void)
{
}

void lcd_fill(uint16_t xsta, uint16_t ysta, uint16_t xend, uint16_t yend, uint16_t color)
{
    (void)xsta;
    (void)xend;
    (void)color;
    cell_clear(ysta, yend);
}

void lcd_draw_line(uint16_t x1, uint16_t y1, uint16_t x2, uint16_t y2, uint16_t color)
{
    (void)x1;
    (void)y1;
    (void)x2;
    (void)y2;
    (void)color;
}

void lcd_show_string(uint16_t x, uint16_t y, const uint8_t *p, uint16_t fc, uint16_t bc, uint8_t sizey,
                     uint8_t mode)
{
    (void)bc;
    (void)sizey;
    (void)mode;
    cell_put(x, y, (const char *)p, fc);
}

void lcd_show_chinese(uint16_t x, uint16_t y, uint8_t *s, uint16_t fc, uint16_t bc, uint8_t sizey, uint8_t mode)
{
    (void)bc;
    (void)sizey;
    (void)mode;
    cell_put(x, y, (const char *)s, fc);
    if (strcmp((const char *)s, "按任意键消警") == 0) {
        panel_snapshot();   /* 两个画页函数都是最后画这一行:到这里一页就画完了 */
    }
}

/* ---------------- WiFi / MQTT 桩 ---------------- */
int FlashInit(void)
{
    return 0;
}

int VendorSet(int id, const char *value, int len)
{
    (void)id;
    (void)value;
    (void)len;
    return 0;
}

int SetWifiModeOff(void)
{
    return 0;
}

int SetWifiModeOn(void)
{
    return 0;
}

void osDelay(uint32_t ticks)
{
    LOS_Msleep(ticks);
}

void NetworkInit(Network *n)
{
    memset(n, 0, sizeof(*n));
}

int NetworkConnect(Network *n, const char *addr, int port)
{
    (void)n;
    (void)addr;
    (void)port;
    return 0;
}

int NetworkDisconnect(Network *n)
{
    (void)n;
    return 0;
}

int MQTTConnect(MQTTClient *c, MQTTPacket_connectData *options)
{
    (void)c;
    (void)options;
    return 0;
}

int MQTTDisconnect(MQTTClient *c)
{
    (void)c;
    return 0;
}

int MQTTYield(MQTTClient *c, int milliseconds)
{
    (void)c;
    (void)milliseconds;
    return 0;
}

static MQTTMessageHandler g_handler;    /* 固件订阅 yian/control 时登记的收包回调 */

int MQTTSubscribe(MQTTClient *c, const char *topicFilter, QoS qos, MQTTMessageHandler messageHandler)
{
    (void)c;
    (void)qos;
    if (strcmp(topicFilter, "yian/control") == 0) {
        g_handler = messageHandler;
    }
    return 0;
}

static int json_int(const char *s, const char *key)
{
    char pat[32];
    const char *p;

    snprintf(pat, sizeof(pat), "\"%s\":", key);
    p = strstr(s, pat);
    return p != NULL ? atoi(p + strlen(pat)) : -1;
}

static int json_is(const char *s, const char *key, const char *value)
{
    char pat[48];

    snprintf(pat, sizeof(pat), "\"%s\":\"%s\"", key, value);
    return strstr(s, pat) != NULL;
}

int MQTTPublish(MQTTClient *c, const char *topic, MQTTMessage *message)
{
    char payload[256];
    char brief[120];
    int kind, b = 0, cc = 0, d = 0, e = 0;

    (void)c;
    snprintf(payload, sizeof(payload), "%s", (const char *)message->payload);
    if (json_int(payload, "state") == 1) {
        kind = PUB_ALERT;
        b = json_int(payload, "severe");
        if (b < 0) {
            b = 0;      /* 旧固件的告警帧没有 severe 字段 = 第一次报警 */
        }
        if (b != 0) {
            cc = json_is(payload, "cause", "key") ? 1 : 2;
            d = json_int(payload, "secs");
            e = json_int(payload, "rounds");
        }
        snprintf(brief, sizeof(brief), "%s", strstr(payload, "\"type\":\"") != NULL
                 ? strstr(payload, "\"type\":\"") + strlen("\"type\":\"") : "?");
        if (strchr(brief, '"') != NULL) {
            *strchr(brief, '"') = '\0';
        }
    } else if (json_int(payload, "ack") == 1) {
        kind = PUB_ACK;
        snprintf(brief, sizeof(brief), "%s", payload);
    } else if (json_is(payload, "type", "env")) {
        kind = PUB_ENV;
        snprintf(brief, sizeof(brief), "env");
    } else {
        kind = PUB_HINT;
        snprintf(brief, sizeof(brief), "hint");
    }
    rec(EV_PUB, kind, b, cc, d, e, brief);
    return 0;
}

/* App 发到 yian/control 的指令:到点了就按 MQTT 收包的方式交给固件的回调(和真机走的是同一段解析) */
void deliver_due(void)
{
    static int next;
    static pthread_mutex_t due_mx = PTHREAD_MUTEX_INITIALIZER;

    pthread_mutex_lock(&due_mx);
    if (g_handler != NULL && g_sc->cmds != NULL) {
        while (g_sc->cmds[next] != NULL) {
            const char *payload = g_sc->cmds[next + 1];

            if (vt() < atof(g_sc->cmds[next])) {
                break;
            }
            {
                MQTTMessage msg;
                MessageData md;

                memset(&msg, 0, sizeof(msg));
                msg.payload = (void *)payload;
                msg.payloadlen = strlen(payload);
                md.topicName = "yian/control";
                md.message = &msg;
                rec(EV_CMD, 0, 0, 0, 0, 0, payload);
                g_handler(&md);
            }
            next += 2;
        }
    }
    pthread_mutex_unlock(&due_mx);
}

/* ---------------- 入口 ---------------- */
int main(int argc, char **argv)
{
    const scenario_t *sc;
    int i;

    setvbuf(stdout, NULL, _IOLBF, 0);
    setvbuf(stderr, NULL, _IOLBF, 0);
    if (argc >= 2 && strcmp(argv[1], "--list") == 0) {
        for (i = 0; sc == NULL || i < 0; i++) {
            sc = sim_scenario_idx(i);
            if (sc == NULL) {
                break;
            }
            printf("%s\n", sc->name);
        }
        return 0;
    }
    if (argc < 2 || (sc = sim_scenario(argv[1])) == NULL) {
        fprintf(stderr, "用法: yian_sim <用例名>   (--list 列出用例)\n");
        return 2;
    }
    g_sc = sc;
    g_verbose = getenv("SIM_VERBOSE") != NULL;
    g_start = now_s();
    fprintf(stderr, "=== %s:%s(跑 %.0f 秒)===\n", sc->name, sc->desc, sc->run_s);
    sim_app_init_ptr();     /* = 固件开机的 yian_security_example():建队列、起传感器 / 报警 / 物联网务 */
    for (;;) {
        struct timespec ts = {60, 0};
        nanosleep(&ts, NULL);    /* 结束由 LOS_Msleep 里的 sim_finish() 来做 */
    }
}
