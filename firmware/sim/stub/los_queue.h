/* LiteOS-M 消息队列接口的桩(只列固件用到的) */
#ifndef SIM_LOS_QUEUE_H
#define SIM_LOS_QUEUE_H

#define LOS_WAIT_FOREVER 0xFFFFFFFFu
#define LOS_MS2Tick(ms) (ms)

unsigned int LOS_QueueCreate(const char *queueName, unsigned int len, unsigned int *queueId,
                             unsigned int flags, unsigned int size);
unsigned int LOS_QueueWriteCopy(unsigned int queueId, void *bufferAddr, unsigned int bufferSize,
                                unsigned int timeOut);
unsigned int LOS_QueueReadCopy(unsigned int queueId, void *bufferAddr, unsigned int *bufferSize,
                               unsigned int timeOut);

#endif
