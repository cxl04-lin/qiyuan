/* LiteOS-M 任务接口的桩(只列固件用到的) */
#ifndef SIM_LOS_TASK_H
#define SIM_LOS_TASK_H

typedef unsigned long long UINT64;

typedef void (*TSK_ENTRY_FUNC)(void *arg);
typedef struct tagTskInitParam {
    TSK_ENTRY_FUNC pfnTaskEntry;
    unsigned short usTaskPrio;
    unsigned int uwStackSize;
    char *pcName;
    unsigned int uwResved;
} TSK_INIT_PARAM_S;

#define LOS_OK 0

unsigned int LOS_TaskCreate(unsigned int *taskId, TSK_INIT_PARAM_S *taskInitParam);
void LOS_Msleep(unsigned int msecs);
void LOS_UDelay(unsigned int usecs);
UINT64 LOS_TickCountGet(void);

#endif
