/* paho 嵌入式 MQTT 客户端接口的桩(只列 yian_iot.c 用到的类型和函数) */
#ifndef SIM_MQTTCLIENT_H
#define SIM_MQTTCLIENT_H

#include <stddef.h>

typedef enum {
    QOS0 = 0,
    QOS1,
    QOS2,
    ALL_QOS
} QoS;

typedef struct Network {
    int (*read)(struct Network *, unsigned char *, int, int);
    int (*write)(struct Network *, unsigned char *, int, int);
    int (*disconnect)(struct Network *);
    int my_socket;
} Network;

void NetworkInit(Network *n);
int NetworkConnect(Network *n, const char *addr, int port);
int NetworkDisconnect(Network *n);

typedef struct {
    int len;
    const void *data;
} MQTTLenString;

typedef struct {
    char *cstring;
    MQTTLenString lenstring;
} MQTTString;

#define MQTTString_initializer {NULL, {0, NULL}}

typedef struct {
    QoS qos;
    int retained;
    void *payload;
    size_t payloadlen;
} MQTTMessage;

typedef struct {
    const char *topicName;
    MQTTMessage *message;
} MessageData;

typedef void (*MQTTMessageHandler)(MessageData *);

typedef struct {
    int sock;
} MQTTClient;

typedef struct {
    char struct_id[4];
    int struct_version;
    MQTTString clientID;
    unsigned char cleansession;
    unsigned char willFlag;
    MQTTString willTopic;
    MQTTString willMessage;
    unsigned char willQos;
    unsigned char willRetain;
    MQTTString username;
    MQTTString password;
    int keepAliveInterval;
    unsigned char MQTTVersion;
} MQTTPacket_connectData;

#define MQTTPacket_connectData_initializer \
    {{'M', 'Q', 'T', 'T'}, 4, {NULL, {0, NULL}}, 1, 0, {NULL, {0, NULL}}, {NULL, {0, NULL}}, 0, 0, \
     {NULL, {0, NULL}}, {NULL, {0, NULL}}, 60, 4}

int MQTTConnect(MQTTClient *c, MQTTPacket_connectData *options);
int MQTTSubscribe(MQTTClient *c, const char *topicFilter, QoS qos, MQTTMessageHandler messageHandler);
int MQTTYield(MQTTClient *c, int milliseconds);
int MQTTPublish(MQTTClient *c, const char *topic, MQTTMessage *message);
int MQTTDisconnect(MQTTClient *c);

#endif
