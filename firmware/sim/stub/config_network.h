/* RK2206 WiFi 配置接口的桩 */
#ifndef SIM_CONFIG_NETWORK_H
#define SIM_CONFIG_NETWORK_H

enum {
    VENDOR_ID_WIFI_MODE = 0,
    VENDOR_ID_WIFI_ROUTE_SSID,
    VENDOR_ID_WIFI_ROUTE_PASSWD
};

int FlashInit(void);
int VendorSet(int id, const char *value, int len);
int SetWifiModeOff(void);
int SetWifiModeOn(void);

#endif
