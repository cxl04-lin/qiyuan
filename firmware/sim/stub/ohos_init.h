/* OpenHarmony lite 启动注册宏的桩:真机上是把它登记进开机自启的列表,
 * 仿真里只是留下函数指针,由仿真程序的 main() 来调 */
#ifndef SIM_OHOS_INIT_H
#define SIM_OHOS_INIT_H

#define APP_FEATURE_INIT(fn) __attribute__((used)) static void (*const sim_app_init_ptr)(void) = (fn)

#endif
