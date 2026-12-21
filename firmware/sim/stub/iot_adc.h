/* IoT ADC 接口的桩 */
#ifndef SIM_IOT_ADC_H
#define SIM_IOT_ADC_H

unsigned int IoTAdcInit(unsigned int channel);
unsigned int IoTAdcGetVal(unsigned int channel, unsigned int *val);

#endif
