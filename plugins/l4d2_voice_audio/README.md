# L4D2 Voice Audio (`l4d2_voice_audio`)

一款适用于 **Left 4 Dead 2** 的 AlliedModders 标准格式服务端插件（SourcePawn 主插件 + 跨平台 C++ SourceMod 扩展）。
可将 **网易云音乐**、**osu! 官网谱面试听**、**Bilibili 视频音频** 以及 **MP3 / OGG / M4A 直链** 直接通过 L4D2 内置连麦语音通道（`vaudio_speex` + `SVC_VoiceData`）实时播放给服内玩家。

## 核心特性

- **客户端零下载 / 零 Mod**：玩家无需安装任何创意工坊 Mod，也不用提前下载音频文件。
- **服务端单包解压即用**：内置 HTTPS 拉流、MP3（`dr_mp3`）/ OGG（`stb_vorbis`）/ B站 DASH M4S AAC（`faad2`）解码、重采样及 L4D2 引擎 `vaudio_speex` 编码，**无需额外部署 Python 或 FFmpeg**。
- **同时提供 Linux & Windows 32 位扩展**：
  - Linux 独服：`voice_audio.ext.2.l4d2.so`
  - Windows 独服/本地服：`voice_audio.ext.2.l4d2.dll`
- **不影响正常开麦与个人屏蔽**：支持 `!muteradio` / `!nomusic` 一键静音点歌音频，通过 `clientprefs` 持久化记忆，且完全不影响队友正常开麦交流。
- **点歌队列与投票切歌**：支持多人排队点歌、点歌者/管理员秒切、普通玩家投票切歌、冷却时间与时长/队列上限保护。

---

## 目录结构（标准 AlliedModders 格式）

```text
addons/
└── sourcemod/
    ├── plugins/
    │   └── l4d2_voice_audio.smx
    ├── extensions/
    │   ├── voice_audio.ext.2.l4d2.so      (Linux 32-bit)
    │   ├── voice_audio.ext.2.l4d2.dll     (Windows 32-bit)
    │   └── voice_audio.autoload
    ├── configs/
    │   └── l4d2_voice_audio.cfg
    ├── gamedata/
    │   └── l4d2_voice_audio.games.txt
    ├── translations/
    │   └── l4d2_voice_audio.phrases.txt
    └── scripting/
        ├── l4d2_voice_audio.sp
        └── include/
            └── voice_audio.inc
```

---

## 安装指南

### 1. 服务端依赖要求
- **Metamod:Source**: `1.11+`
- **SourceMod**: `1.10+`（推荐 `1.11` / `1.12`）
- **Linux 服务端运行库**: 需保证系统存在 32 位 `libcurl`（例如 Debian/Ubuntu 执行 `apt install libcurl4:i386` 或 `libcurl3-gnutls:i386`；大多数主流面板镜像已内置）。

### 2. 解压安装
将对应平台发布包（`l4d2_voice_audio-linux.zip`、`l4d2_voice_audio-windows.zip` 或双平台包 `l4d2_voice_audio-all.zip`）中的 `addons/` 文件夹直接解压覆盖到服务器 `left4dead2/` 目录即可。

### 3. 推荐写入 `server.cfg`
```cfg
sv_voiceenable 1
sv_voicecodec vaudio_speex
sv_voicequality 5
```

> **提示**：玩家客户端若设置了 `voice_enable 0` 或 `voice_scale 0` 将听不到任何游戏内语音。请确认游戏设置里开启了语音接收音量（控制台可执行 `voice_enable 1; voice_scale 1`）。

---

## 聊天指令一览

| 指令（聊天框直接输入） | 控制台指令 | 权限 | 功能说明 |
| :--- | :--- | :--- | :--- |
| `!osu <谱面集ID或网址>` / `!osu roll [标签]` | `sm_osu` | 所有玩家 | 试听 osu! 谱面预览，或按标签随机 Roll（如 `!osu roll anime`） |
| `!wy <歌曲ID或网址>` / `!wy roll [标签]` | `sm_wy` / `sm_163` / `sm_netease` | 所有玩家 | 播放网易云音乐，或按关键词/榜单随机 Roll（如 `!wy roll asmr`） |
| `!bili <BV/av或网址> [分P]` / `!bili roll [标签]` | `sm_bili` / `sm_bv` / `sm_bilibili` | 所有玩家 | 播放 Bilibili 视频音频（支持分P与 `b23.tv`），或按关键词随机 Roll（如 `!bili roll 司凤音乐`） |
| `!roll [osu\|wy\|bili] [标签]` | `sm_roll` | 所有玩家 | 全站随机或按标签随机播放（如 `!roll`、`!roll anime`、`!roll wy 东方`） |
| `!play <http/https直链>` | `sm_play` | 默认仅管理员（可配） | 直接播放 MP3 / OGG / M4A 音频直链 |
| `!skip` | `sm_skip` | 点歌者/管理员秒切，其他人投票 | 跳过当前播放的歌曲 |
| `!stop` | `sm_stop` | 管理员 (`ADMFLAG_GENERIC`) | 立即停止播放并清空队列 |
| `!queue` | `sm_queue` | 所有玩家 | 查看当前播放与待播队列 |
| `!vol <0.1~2.0>` | `sm_vol` | 管理员 (`ADMFLAG_GENERIC`) | 实时调整播放音量 |
| `!muteradio` / `!nomusic` | `sm_muteradio` / `sm_nomusic` | 所有玩家 | 个人开关点歌声音（不影响听队友开麦） |
| `!radiohelp` | `sm_radiohelp` | 所有玩家 | 查看指令帮助 |

---

## 进阶配置（网易云 VIP / osu! 国内镜像）

首次加载插件后，会在 `left4dead2/cfg/sourcemod/l4d2_voice_audio.cfg` 自动生成全部参数（也可参考 `addons/sourcemod/configs/l4d2_voice_audio.cfg`）：

- **网易云音乐**：默认使用官方外链 `https://music.163.com/song/media/outer/url?id=%s.mp3`。免费曲目可直接播放；若需要播放 VIP 曲目，可自建 `NeteaseCloudMusicApi` 或直链代理，然后修改：
  ```cfg
  sm_voiceaudio_netease_url "https://你的代理域名/song/url?id=%s"
  ```
- **osu! 国内镜像**：若机房访问 `https://b.ppy.sh/preview/%s.mp3` 较慢或被阻断，可改为国内反代/镜像地址，例如：
  ```cfg
  sm_voiceaudio_osu_url "https://你的osu预览反代/%s.mp3"
  ```

---

## 编译与打包说明

### 方式一：GitHub Actions 一键云编译（推荐）
将本仓库推送到 GitHub 后，Workflow（`.github/workflows/build-release.yml`）会自动完成：
1. 在 Linux（Ubuntu 20.04 容器，32 位 `-m32`）编译 `voice_audio.ext.2.l4d2.so` 与 `l4d2_voice_audio.smx`；
2. 在 Windows（MSVC `Win32`）编译 `voice_audio.ext.2.l4d2.dll`；
3. 自动运行 `scripts/package.py` 生成 3 份标准发布压缩包：
   - `l4d2_voice_audio-linux.zip`
   - `l4d2_voice_audio-windows.zip`
   - `l4d2_voice_audio-all.zip`

### 方式二：Docker 本地编译 Linux 版
```bash
docker build -f Dockerfile.linux -t l4d2-voice-audio-builder .
docker run --rm -v "$PWD/dist:/work/dist" l4d2-voice-audio-builder
```

### 方式三：Windows 本地编译（需 Visual Studio C++ 构建工具）
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build_windows.ps1
```

---

## 音质与兼容说明
- L4D2 引擎内置语音仅支持 `vaudio_speex`（默认 11025Hz 单声道，可通过 `sm_voiceaudio_samplerate` 在 `8000`～`11025` 间微调），音质为清晰可辨的语音通道级别。
- 插件主路径通过标准 `INetChannel::SendNetMsg` 构造并发送 `SVC_VoiceData`，不强依赖易失效的引擎函数 Hook 特征码，跨平台稳定性更高。
