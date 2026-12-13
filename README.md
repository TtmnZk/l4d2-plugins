# L4D2 SourceMod 插件合集 (`l4d2-plugins`)

收录自用与适配优化的 **Left 4 Dead 2** SourceMod 服务端插件源码、双平台 C++ 扩展、编译工作流与可直接解压部署的成品包。

---

## 收录插件一览

| 插件目录 | 版本 | 平台支持 | 简介 | 详细文档 |
| :--- | :---: | :--- | :--- | :--- |
| `plugins/l4d_machine` | **v1.23** | Linux & Windows (SM 1.12+) | **智能机枪（魔改适配版）**：特感 5% / Tank 20% 背负自瞄加特林机枪掉落（机身涂装+顶部核心光点+开火时枪口红色红外激光，掉落时高亮描边、背起时无轮廓）；`!machine`/`!mg` 默认无个人上限，全图 256 个 | [l4d_machine 说明文档](plugins/l4d_machine/README.md) |
| `plugins/l4d2_voice_audio` | **1.4.0** | Linux 32-bit (`.so`) & Windows 32-bit (`.dll`) | **连麦语音点歌（完整项目源码 + 扩展）**：包含 C++ 扩展源码、`Dockerfile.linux`、构建脚本与 SourceMod 插件，支持网易云 / osu! / Bilibili / 直链，客户端零下载 | [l4d2_voice_audio 说明文档](plugins/l4d2_voice_audio/README.md) |
| `plugins/l4d2_wheelchair` | **v1.2.1** | Linux & Windows (SM 1.12+) | **电动轮椅载具（零下载）**：原版轮椅模型驾驶，原生预测零卡顿第一人称持枪+准星绑定转向+原版坐姿替身（第一人称隐藏无遮挡、第三人称与队友视角自动可见），常规 `338`/轻按 `Shift` 氮气 `468`（扎针 `1.3x`/`1.8x`）、`Space` 跳跃、`F` 大灯、中键鸣笛、高速撞击碾压、安全屋每名生还者独立 `10%` 刷新（最多 2 辆） | [l4d2_wheelchair 说明文档](plugins/l4d2_wheelchair/README.md) |
| `plugins/l4d2_dual_magnum` | **v1.0.0** | Linux & Windows (SM 1.12+) | **双持马格南（零下载）**：基于原版 `weapon_pistol_magnum` 扩展，保留原版沙鹰枪模与纯正枪声，支持按 `E` 拾取第二把升级双持、8+8（16 发）双弹匣独立副手火力、交替连发/双发齐射/手动中键副手三种模式、3 目标多层穿透与部位倍率、第三人称与队友视角左手真沙鹰模型、倒地双持与跨章节保留 | [l4d2_dual_magnum 说明文档](plugins/l4d2_dual_magnum/README.md) |

---

## 快速安装（Releases 压缩包）

前往本仓库 **[Releases](https://github.com/TtmnZk/l4d2-plugins/releases)** 下载对应压缩包，直接解压覆盖到服务端 **`left4dead2/`** 根目录即可（压缩包内已按 `addons/` 和 `cfg/` 标准目录结构打包）：

| 发布包 | 包含内容 | 适用场景 |
| :--- | :--- | :--- |
| `l4d2-plugins-all.zip` | 全部插件（含 Linux `.so` + Windows `.dll`） | 双平台通用完整合集 |
| `l4d2-plugins-linux.zip` | 全部插件（仅含 Linux `.so`） | Linux 专用服务器 |
| `l4d2-plugins-windows.zip` | 全部插件（仅含 Windows `.dll`） | Windows 专用服 / 本地服 |
| `l4d_machine-v1.23.zip` | 智能机枪、源码和配置（含公共头文件） | 单独安装/升级智能机枪 |
| `l4d2_voice_audio-all.zip` | 仅连麦语音点歌插件（双平台扩展） | 单独安装语音点歌 |
| `l4d2_wheelchair-v1.2.1.zip` | 电动轮椅、源码和配置（含公共头文件） | 单独安装/升级电动轮椅 |
| `l4d2_dual_magnum-v1.0.0.zip` | 双持马格南、源码和配置（含公共头文件） | 单独安装/升级双持马格南 |

### 部署后检查

1. **语音点歌（`l4d2_voice_audio`）** 建议在 `left4dead2/cfg/server.cfg` 中添加：
   ```cfg
   sv_voiceenable 1
   sv_voicecodec vaudio_speex
   ```
   > Linux 服务端需确保系统存在 32 位 `libcurl`（大多数面板镜像已内置；Debian/Ubuntu 可安装 `libcurl4:i386`）。
2. 重启地图或在控制台执行：
   ```text
   sm plugins list
   ```
   确认列表中出现 `Machine`（`1.23`）、`L4D2 Voice Audio Streamer`、`[L4D2] Electric Wheelchair`（`1.2.1`）和 `[L4D2] Dual Magnum`（`1.0.0`）即表示安装成功。

---

## 常用指令速查

### 1. 智能机枪 (`l4d_machine`)

- `!machine` / `!mg`（`0`=加特林，`1`=.50 重机枪）：默认无个人上限，全图 256 个，冷却 0.5 秒
- `!removemachine` / `!rmg`：准星对准移除机枪（`!smartmg` 为管理员测试生成自瞄机枪）
- **特感自动掉落**：非 Tank 特感 **5%**、Tank **20%** 概率背负燃烧弹自瞄机枪（Witch 不背）；击杀后贴地掉落亮青色战利品
- **蹲下 (`Ctrl`) + 右键推**（生还者）/ **蹲下 + `E`**（特感）：背起自瞄机枪并开启 **背上自动护航**
- **长按 `E` (> 0.5s)**：放下机枪（切换为地面手动机枪，不自动索敌）
- **对准弹药堆按 `E`**：背着机枪时补满弹药

### 2. 连麦语音点歌 (`l4d2_voice_audio`)

- `!wy <ID或网址>` / `!wy roll [标签]`：播放网易云音乐 / 随机 Roll
- `!bili <BV或网址> [分P]` / `!bili roll [标签]`：播放 B 站音频 / 随机 Roll
- `!osu <谱面ID或网址>` / `!osu roll [标签]`：播放 osu! 谱面试听 / 随机 Roll
- `!roll [osu|wy|bili] [标签]`：全站随机或按关键词点歌
- `!skip` / `!stop` / `!queue` / `!vol <0.1~2.0>` / `!muteradio` / `!radiohelp`

### 3. 电动轮椅载具 (`l4d2_wheelchair`)

- `!wc` / `!wheelchair` / `!bike` / `!car`：在前方召唤一辆电动轮椅（安全屋开局每名生还者独立 10% 概率刷新，最多 2 辆）
- `!rmwc` / `!delwc`：移除准星指向或自己召唤的轮椅
- `!wcpose <0~4>`：只切换自己在队友视角下的轮椅坐姿动作（`1`=靠坐举枪、`2`=靠坐休闲、`3`=小黑屋蜷坐、`4`=半蹲持枪、`0`=关闭）
- **驾驶操控**：`E` 上下车、**第一人称满帧持枪 + 鼠标控制车头朝向**、`WASD` 丝滑行驶、**轻按 `Shift` 开关氮气冲刺**、`Space` 跳跃（静止/移动/冲刺均可跳）、`F` 车头大灯、中键鸣笛

### 4. 双持马格南 (`l4d2_dual_magnum`)

- **自然拾取升级**：手持单把马格南时，对准地上或刷新点上的第二把马格南按 `E` 直接升级双持（8+8 共 16 发）
- `!dmag` / `!dualmag` / `!dualmagnum`：直接领取或升级双持马格南（可配仅管理员或冷却）
- `!dmagmode [0|1|2]` / `!dm [0|1|2]`：切换开火模式（`0`=交替连发、`1`=双发齐射、`2`=手动中键副手）
- `!dropmag` / `!splitmag`：拆分并丢出第二把马格南给队友；`!dmaghelp` 查看说明
- **按键操控**：`鼠标左键` 按当前模式开火、`鼠标中键` 随时独立发射左枪（不冲突右键推）、`R` 双枪同步换弹（右枪满弹时可单独换左枪）

---

## 本地编译与打包

在仓库根目录用 SourceMod 1.12 编译机枪、轮椅和双持马格南时，给 `spcomp` 加上 `-i shared/include`。发布包已将公共头文件放入 `addons/sourcemod/scripting/include`。运行时可选安装 [Left 4 DHooks](https://github.com/SilvDev/Left4DHooks)，无需单独下载其编译头文件。

- **GitHub Actions 云编译与自动发布**：推送代码到 `main` 后 `.github/workflows/build-release.yml` 会自动编译 Linux `.so`、Windows `.dll` 与全部 `.smx` 并上传 Artifact；推送 `v*` 标签（如 `git tag v1.4.1 && git push origin v1.4.1`）还会自动创建或更新对应的 GitHub Release 并附带全部 7 个压缩包。
- **仅重新打包现有插件与配置**：
  ```bash
  python scripts/package.py
  ```
  生成的压缩包会输出到 `dist/` 目录中。
- **单独重新编译 `l4d2_voice_audio` 扩展**：
  - Linux (Docker)：在 `plugins/l4d2_voice_audio/` 下执行 `docker build -f Dockerfile.linux -t l4d2-voice-audio-builder .`
  - Windows (MSVC Win32)：执行 `.\plugins\l4d2_voice_audio\scripts\build_windows.ps1`
