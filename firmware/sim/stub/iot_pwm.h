/* IoT PWM 接口的桩 */
#ifndef SIM_IOT_PWM_H
#define SIM_IOT_PWM_H

typedef enum {
    EPWMDEV_PWM5_M0 = 5,
    EPWMDEV_PWM7_M1 = 7
} IotPwmPort;

unsigned int IoTPwmInit(unsigned int port);
unsigned int IoTPwmStart(unsigned int port, unsigned short duty, unsigned int freq);
unsigned int IoTPwmStop(unsigned int port);

#endif
