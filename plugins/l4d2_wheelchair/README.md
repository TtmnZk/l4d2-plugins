# 电动轮椅载具 (`l4d2_wheelchair`) v1.2.1 使用说明

一款专为 **Left 4 Dead 2** 打造的纯 SourcePawn（SM 1.12+）零下载载具插件。使用游戏原版内置医院轮椅模型（`models/props_unique/wheelchair01.mdl`）与全部原版音效粒子，**原生客户端预测满帧丝滑第一人称持枪驾驶、轮椅正前方实时绑定鼠标准星**，支持安全屋按生还者独立概率刷新（默认每人每回合 `10%` 概率，每回合最多 `2` 辆）与聊天指令召唤，具备轻按 `Shift` 开关氮气冲刺、移动/冲刺 `Space` 弹跳、车头大灯、喇叭车铃、高速撞击碾压与战损爆车等完整机制。

---

## 一、核心特性

- **客户端零下载 & 零外置扩展硬依赖**：100% 复用 L4D2 原版模型与内置音效（电机、车铃、大灯、电弧、撞击、爆炸）；可选对接 `left4dhooks` 触发原生特感踉跄。
- **原生预测驾驶 + 原版坐姿替身**：上车后采用客户端原生可预测移动搭配平滑 `m_flLaggedMovementValue` 提速，第一人称持枪视角满帧无抖动、无回弹；在队友与第三人称视角下自动生成 8 位生还者全适配的原版坐姿替身（默认 `Idle_Incap_Pistol` 靠坐举枪，支持 `!wcpose <0~4>` 实时切换 4 种动作），驾驶者自己在第一人称下自动隐藏替身无遮挡，切换第三人称时自动对自己显示坐姿替身。
- **疾速巡航 + 轻按开关氮气 + 移动/冲刺可跳跃**：`WASD` 原生丝滑走位，**轻按 `Shift` 开关氮气冲刺**（避免长按静步预测冲突），在**静止、行驶或氮气冲刺中按 `Space` 均可丝滑跳跃**。
- **实用互动与安全保护**：`F` 键同步开关车头照明灯与双镜头光晕；中键鸣笛；高速撞飞/碾压普通感染者并击退特感；被特感控住、倒地、挂边或插件卸载时自动安全下车。

---

## 二、安装方法

将本目录文件按以下路径放入游戏服务端：

| 本地文件 | 服务端目标路径 | 说明 |
| :--- | :--- | :--- |
| `addons/sourcemod/plugins/l4d2_wheelchair.smx` | `left4dead2/addons/sourcemod/plugins/l4d2_wheelchair.smx` | 必选，插件主体 |
| `cfg/sourcemod/l4d2_wheelchair.cfg` | `left4dead2/cfg/sourcemod/l4d2_wheelchair.cfg` | 推荐，参数配置文件 |
| `addons/sourcemod/scripting/l4d2_wheelchair.sp` | `left4dead2/addons/sourcemod/scripting/l4d2_wheelchair.sp` | 可选，源码备份 |

部署或更新后，重启地图或在控制台执行：

```text
sm plugins reload l4d2_wheelchair
```

执行 `sm plugins list` 看到 `[L4D2] Electric Wheelchair`（`1.2.1`）即表示加载成功。

---

## 三、常用指令清单

| 指令（聊天框 `!` / `/`） | 控制台指令 | 权限 | 说明 |
| :--- | :--- | :--- | :--- |
| `!wc` / `!wheelchair` / `!bike` / `!car` | `sm_wc` 等 | 默认所有生还者（可配） | 在前方地面召唤一辆电动轮椅 |
| `!rmwc` / `!delwc` | `sm_rmwc` / `sm_delwc` | 召唤者或管理员 | 移除准星指向的（或自己召唤的）轮椅 |
| `!horn` / `!wchorn` | `sm_horn` / `sm_wchorn` | 驾驶中玩家 | 鸣笛 / 按车铃 |
| `!wclight` | `sm_wclight` | 驾驶中玩家 | 开关车头大灯 |
| `!wcpose <0~4>` | `sm_wcpose` | 默认所有人（可配） | 切换自己在队友视角下的坐姿动画（0=关 1=靠坐举枪 2=靠坐休闲 3=小黑屋蜷坐 4=半蹲持枪） |
| `!wchelp` | `sm_wchelp` | 所有玩家 | 在聊天栏显示按键与指令提示 |

---

## 四、游戏内操控按键

| 按键 | 功能 | 说明 |
| :--- | :--- | :--- |
| `E` | 上车 / 下车 | 停放时准星对准轮椅（亮青色描边）按 `E` 上车；驾驶时按 `E` 下车 |
| `鼠标` | 车头转向 | **第一人称持枪视角**，轮椅车头正前方实时跟随鼠标准星方向 |
| `WASD` | 丝滑行驶 | 原生客户端预测，无卡顿回弹，完美过门框楼梯 |
| `轻按 Shift` | 开关氮气冲刺 | 轻按一下开启/关闭电动过载冲刺（电量耗尽自动关闭） |
| `Space` | 跳跃 | **静止、正常行驶与氮气冲刺过程中均可按空格起跳** |
| `F` | 车头大灯开关 | 同步手电筒按键，照亮前方道路并点亮双前灯 |
| `鼠标中键` | 车铃 / 喇叭 | 默认清脆车铃，可在配置中切换为大喇叭 |
| `左键` / `右键` / `R` | 开火 / 推搡 / 换弹 | 与步行完全一致，支持边开边打 |

---

## 五、全部 ConVar 参数列表（共 30 项）

配置文件路径：`left4dead2/cfg/sourcemod/l4d2_wheelchair.cfg`

| 参数名 | 默认值 | 说明 |
| :--- | :---: | :--- |
| `l4d2_wheelchair_enable` | `1` | 插件总开关：`0`=关闭，`1`=启用 |
| `l4d2_wheelchair_adminonly` | `0` | 召唤指令权限：`0`=所有生还者，`1`=仅管理员 |
| `l4d2_wheelchair_max` | `8` | 场上最大轮椅数量（`1`～`32`） |
| `l4d2_wheelchair_player_limit` | `1` | 单名玩家通过指令最多保留的轮椅数量（`1`～`8`） |
| `l4d2_wheelchair_cooldown` | `15.0` | 召唤指令冷却时间（秒） |
| `l4d2_wheelchair_autospawn` | `1` | 回合开始在安全屋内按生还者概率自动刷新轮椅（`0`/`1`） |
| `l4d2_wheelchair_autospawn_count` | `2` | 每回合安全屋内最多自动刷新的轮椅总数（`0`～`8`） |
| `l4d2_wheelchair_autospawn_chance` | `10.0` | 每名存活生还者每回合独立触发刷出轮椅的概率（`0`～`100%`） |
| `l4d2_wheelchair_max_speed` | `338.0` | 普通行驶最高速度（扎针奔跑 `260` 的 `1.3` 倍） |
| `l4d2_wheelchair_boost_speed` | `468.0` | 开启氮气冲刺最高速度（扎针奔跑 `260` 的 `1.8` 倍） |
| `l4d2_wheelchair_accel` | `720.0` | 提速响应速率 |
| `l4d2_wheelchair_brake` | `960.0` | 减速响应速率 |
| `l4d2_wheelchair_boost_drain` | `32.0` | 氮气加速每秒耗电量（总量 `100`） |
| `l4d2_wheelchair_boost_regen` | `18.0` | 非加速状态每秒氮气回充量 |
| `l4d2_wheelchair_ram_min_speed` | `220.0` | 触发高速撞击感染者的最低车速 |
| `l4d2_wheelchair_ram_damage_ci` | `120.0` | 满速撞击普通感染者的基础伤害 |
| `l4d2_wheelchair_ram_damage_si` | `55.0` | 满速撞击特感的基础伤害（Tank 自动降为 `0.45x`） |
| `l4d2_wheelchair_health` | `300.0` | 轮椅最大耐久血量（归零后爆炸并安全下车） |
| `l4d2_wheelchair_rider_absorb` | `0.35` | 骑行时轮椅为驾驶者分摊的感染者伤害比例（`0.0`～`0.8`） |
| `l4d2_wheelchair_ff` | `0` | 是否允许生还者误伤停放中的轮椅（`0`/`1`） |
| `l4d2_wheelchair_explode_damage` | `120.0` | 轮椅爆车时对周围感染者的爆炸伤害 |
| `l4d2_wheelchair_horn_type` | `0` | 鸣笛音效：`0`=清脆车铃，`1`=重型大喇叭 |
| `l4d2_wheelchair_model_yaw` | `0.0` | 轮椅模型朝向偏转微调（度，`-180`～`180`） |
| `l4d2_wheelchair_z_offset` | `0.0` | 轮椅模型垂直高度偏移微调 |
| `l4d2_wheelchair_fwd_offset` | `-4.0` | 轮椅模型相对骑手前后偏移微调 |
| `l4d2_wheelchair_seat_pose` | `1` | 坐姿替身动作：`0`=关闭，`1`=`Idle_Incap_Pistol`（靠坐举枪），`2`=`Idle_Incap`（靠坐），`3`=`Idle_Rescue_01c`（蜷坐），`4`=`Idle_Crouching_Rifle`（半蹲持枪） |
| `l4d2_wheelchair_seat_z` | `18.0` | 坐姿替身垂直高度微调（贴合轮椅坐垫） |
| `l4d2_wheelchair_seat_fwd` | `2.0` | 坐姿替身前后偏移微调 |
| `l4d2_wheelchair_seat_yaw` | `0.0` | 坐姿替身朝向偏转微调（度） |
| `l4d2_wheelchair_seat_self_visible` | `0` | 驾驶者本人可见模式：`0`=自动检测（第一人称隐藏、第三人称显示），`1`=始终可见 |

---

## 六、常用调参示例

- **校准轮椅模型正前方朝向（若进服发现轮椅朝左/朝后走）**：
  ```cfg
  sm_cvar l4d2_wheelchair_model_yaw "90.0" // 或 -90.0 / 180.0
  ```
- **飙车提速调参**：
  ```cfg
  l4d2_wheelchair_max_speed "440.0"
  l4d2_wheelchair_boost_speed "600.0"
  ```
- **切换为重型汽车大喇叭并禁用安全屋自动刷车（仅指令召唤）**：
  ```cfg
  l4d2_wheelchair_horn_type "1"
  l4d2_wheelchair_autospawn "0"
  ```

## 1.2.1 行为变化

- 可选使用 Left 4 DHooks 检查开局生还者位置和轮椅最终落点。若无人处于可识别的起始安全屋，仅在确认无人离开起始区域时回退到附近选点。手动召唤不受此限制。
- 缺少位置接口时沿用附近选点。粒子预缓存优先使用 `L4D_PrecacheParticle`，缺少该接口时使用临时实体。从仓库编译时需添加 `-i shared/include`。

## 1.2.0 行为变化

- 上车前检查角色空间。下车时只移动轮椅，优先停在旁边。找不到无障碍停车位就回收轮椅，被控和挂边时也不会传送玩家。
- `!wcpose` 只影响自己。本次连接未设置坐姿的玩家跟随服务器的 `l4d2_wheelchair_seat_pose` 默认值。
- 车体被外部移除后自动清理替身、灯光和名额。下车恢复原渲染模式和移速，保留其他插件设置的颜色。
