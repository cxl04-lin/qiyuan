/* IoT GPIO 接口的桩(RK2206 版:带 IoTGpioGetDir / IoTGpioGetOutputVal;引脚号用 GPIO0_PA0 这种名字) */
#ifndef SIM_IOT_GPIO_H
#define SIM_IOT_GPIO_H

typedef unsigned int GpioID;

typedef enum {
    IOT_GPIO_DIR_IN = 0,
    IOT_GPIO_DIR_OUT = 1
} IotGpioDir;

typedef enum {
    IOT_GPIO_VALUE0 = 0,
    IOT_GPIO_VALUE1 = 1
} IotGpioValue;

enum {
    GPIO0_PA0 = 0, GPIO0_PA1, GPIO0_PA2, GPIO0_PA3, GPIO0_PA4, GPIO0_PA5, GPIO0_PA6, GPIO0_PA7,
    GPIO0_PB0, GPIO0_PB1, GPIO0_PB2, GPIO0_PB3, GPIO0_PB4, GPIO0_PB5, GPIO0_PB6, GPIO0_PB7,
    GPIO0_PC0, GPIO0_PC1, GPIO0_PC2, GPIO0_PC3, GPIO0_PC4, GPIO0_PC5, GPIO0_PC6, GPIO0_PC7,
    GPIO0_PD0,
    GPIO1_PA0 = 32, GPIO1_PA1, GPIO1_PA2, GPIO1_PA3, GPIO1_PA4, GPIO1_PA5, GPIO1_PA6, GPIO1_PA7,
    GPIO1_PB0, GPIO1_PB1, GPIO1_PB2, GPIO1_PB3, GPIO1_PB4, GPIO1_PB5, GPIO1_PB6, GPIO1_PB7,
    GPIO1_PC0, GPIO1_PC1, GPIO1_PC2, GPIO1_PC3, GPIO1_PC4, GPIO1_PC5, GPIO1_PC6, GPIO1_PC7,
    GPIO1_PD0
};

unsigned int IoTGpioInit(unsigned int id);
unsigned int IoTGpioSetDir(unsigned int id, IotGpioDir dir);
unsigned int IoTGpioGetDir(unsigned int id, IotGpioDir *dir);
unsigned int IoTGpioSetOutputVal(unsigned int id, IotGpioValue val);
unsigned int IoTGpioGetOutputVal(unsigned int id, IotGpioValue *val);
unsigned int IoTGpioGetInputVal(unsigned int id, IotGpioValue *val);

#endif
