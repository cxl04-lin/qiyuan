/* LiteOS-M 中断开关的桩(水浸快速微窗用;这份固件 WATER_ENABLE = 0,实际编不到调用) */
#ifndef SIM_LOS_INTERRUPT_H
#define SIM_LOS_INTERRUPT_H

unsigned int LOS_IntLock(void);
unsigned int LOS_IntRestore(unsigned int lock);

#endif
