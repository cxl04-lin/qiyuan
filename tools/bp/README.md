# 取米家血压计的绑定密钥

App 读的是米家智能电子血压计(ihealth.bpm.bpx1)**测完以后广播出来的加密读数**,解密要用这台血压计的绑定密钥(bindkey)。
这个目录里的脚本用你自己的小米账号登录一次,从小米云把这把密钥取下来。**只需要做一次。**

> 前提:这台血压计已经绑在你的小米账号里(在米家 App 里能看到它)。

## 步骤(Windows)

1. 在工程根目录建一个虚拟环境、装依赖(只需要做一次):

   ```bat
   py -m venv .venv
   .venv\Scripts\activate
   pip install -r requirements.txt
   ```

2. 运行脚本:

   ```bat
   cd tools\bp
   python mi-fetch-key.py
   ```

3. 它会在当前目录生成一张登录二维码 `mikey-login-qr.png`(打不开图片的话,同一个链接也写在 `mikey-login-url.txt` 里),用**米家 App**(不是微信)扫一扫并确认登录。脚本最多等 6 分钟,要等更久就 `python mi-fetch-key.py 10`。

4. 成功后在当前目录得到 `bp_bindkey.txt`,里面三行:`key=`(32 位的密钥)、`mac=`(血压计的蓝牙地址)、`did=`(设备编号)。

5. 打开 `bp_bindkey.txt`,复制 `key=` 后面那一串。打开 App → 健康页 → 测血压 → 「用血压计直接传」→「绑定米家血压计」,把它填到「密钥」里;设备地址可以空着(开着血压计等几秒,App 会自己认出来)。之后每次量完,读数会自动填进 App。密钥只存在这台手机的 App 里,不同步给别的设备。

## 这些文件不要外发

`mikey-login-qr.png`、`mikey-login-url.txt`、`mikey-auth.json`、`bp_bindkey.txt` 四个文件只留在你自己电脑上:

- `mikey-auth.json` 是小米账号的**登录态**,拿到它的人可以以你的身份访问米家云;
- `bp_bindkey.txt` 是血压计的密钥。

工程根目录的 `.gitignore` 已经把它们挡在仓库外,`tools/export-repo.py` 导出时也不会带上。如果不小心把它们交了出去:改一次小米账号密码(登录态就失效了),再重新跑一遍这个脚本。

## 说明

- 用的是小米没有公开的接口(开源社区通行的做法),小米那边一改,脚本就会失效。依赖的开源库是 [mijia-api](https://github.com/Do1e/mijia-api)。
- 广播的格式和加密方式(AES-CCM)参考了开源项目 [mijia-bp-health-bridge](https://github.com/gainaixiaobing/mijia-bp-health-bridge)(MIT 许可,iOS 端的同类实现);App 这边的实现在 `entry/src/main/ets/common/MiBeacon.ets` 和 `BleBp.ets`,有电脑上的用例(`node tools/run-tests.cjs mibeacon bp`)。
- App 里同时写了标准蓝牙血压服务的读取路径(Bluetooth SIG 的 Blood Pressure Service `0x1810`,比如 A&D UA-651BLE 这类血压计),这一条只用电脑上的模拟数据验过,没有拿真机量过。
