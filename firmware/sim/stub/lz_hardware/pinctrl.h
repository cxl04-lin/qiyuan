/* RK2206 引脚复用 / 上下拉 / 驱动档接口的桩 */
#ifndef SIM_LZ_PINCTRL_H
#define SIM_LZ_PINCTRL_H

#include "iot_gpio.h"

typedef enum {
    MUX_FUNC0 = 0,
    MUX_FUNC1 = 1
} MuxFunc;

typedef enum {
    PULL_NONE = 0,
    PULL_UP = 1,
    PULL_DOWN = 2,
    PULL_KEEP = 3
} PullType;

typedef enum {
    DRIVE_KEEP = 0,
    DRIVE_LEVEL0,
    DRIVE_LEVEL1,
    DRIVE_LEVEL2,
    DRIVE_LEVEL3,
    DRIVE_LEVEL4,
    DRIVE_LEVEL5,
    DRIVE_LEVEL6,
    DRIVE_LEVEL7
} DriveLevel;

unsigned int PinctrlSet(GpioID gpio, MuxFunc mux, PullType pull, DriveLevel drive);

#endif
