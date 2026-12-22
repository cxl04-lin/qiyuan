# 配图是怎么来的、怎么处理的

App 里的茶饮照片和药盒照片,底图都是 **Pexels 上的免费实拍照片**(Pexels 许可:可商用、免署名),不是自己拍的。照片编号都记在各版的清单里(`tea/round*/manifest.json`),编号就是照片页地址 `https://www.pexels.com/photo/<编号>/`。

> 这些图只是"示意":茶饮的照片是同类茶的实拍,不是按配方冲出来的那一杯;药盒照片是拿不带品牌的药盒照片加工出来的,盒面上的药名由界面印上去,**不是某种药自己的包装**。

## 目录里有什么

| 位置 | 做什么 |
| --- | --- |
| `tea/install-roundN.cjs` | 把第 N 版出好的图装进 `entry/src/main/resources/base/media/`(同名覆盖;`--dry` 只打印不动文件)。换这一版的原因写在文件开头 |
| `tea/roundN/tools/build.py` | 第 N 版的裁切和调色脚本:读 `roundN/tea-orig/<照片编号>.jpg`,写到 `roundN/final/` |
| `tea/roundN/manifest.json` | 第 N 版用了哪些照片、每一张怎么裁的 |
| `tea/round1-manifest.json` | 最早一批(每款茶一张)的清单 |
| `tea/round4-notes.md` | 第四版选图时记的笔记 |
| `medbox/boxshot.py` | 药盒照(现在用的 36 张):从两张不带品牌的药盒照片出发,把盒面摆正、擦掉原来的外文、重印一个干净的版面,药名那一块留白 |
| `medbox/install-boxshot.cjs` | 把出好的药盒照装进工程(`--dry` 只打印) |
| `medbox/gen_ets.py` | 把 36 张图和每张图上「药名留白」的位置写进 `common/MedPics.ets`(SHOTS / LABELS 两个数组) |
| `medbox/manifest.json` | 最近一次出图的清单 |
| `medbox/history/` | 前三版药盒图的做法和笔记(散装药片、画出来的盒子、样机盒),界面已经不用 |

这些都是开发工作目录里那一套的副本,`py -3 tools/export-repo.py` 导出时会自动同步。原图和出好的图不在仓库里(每个版本几十到上百 MB)。

## 重新出图

茶饮(以第五版为例):

```bat
py -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
cd tools\images\tea\round5
:: 按清单里的照片编号到 Pexels 下载原图,放进 tea-orig\<编号>.jpg
py -3 -I tools\build.py
cd ..\..
node install-round5.cjs --dry
```

`--dry` 只看会覆盖哪些,去掉它才真的装进工程(被覆盖的旧图留底在 `roundN/backup-before/`)。

药盒照:

```bat
cd tools\images\medbox
:: 两张底图:9227786(正对)、9227784(斜放),下载成 orig\box_9227786.jpg、orig\box_9227784.jpg
py -3 -I boxshot.py
node install-boxshot.cjs --dry
py -3 -I gen_ets.py
node ..\..\run-tests.cjs medpics
```

## 用了哪些照片

- **茶饮**:前后换过好几版,每一版换了哪些、为什么换,写在对应的 `install-roundN.cjs` 开头和 `roundN/manifest.json` 里。工程里是最新一版装上去以后的图:每款茶一张方图,四季轮播四张横图。
- **药盒**:两张底图(Pexels 9227786 正对、9227784 斜放)× 三种版面 × 六种颜色 = 36 张。`media/med_*.jpg` 是第一版散装药片的图,界面已经不用,还没删。
- **其它**:应用图标和界面里的小图标是自己画的;`design-preview/` 里是页面的设计稿。
