# 电动轮椅载具 (`l4d2_wheelchair`) v1.0.5 使用说明

一款专为 **Left 4 Dead 2** 打造的纯 SourcePawn（SM 1.12+）零下载载具插件。使用游戏原版内置医院轮椅模型（`models/props_unique/wheelchair01.mdl`）与全部原版音效粒子，**强制第一人称持枪视角、轮椅正前方实时绑定鼠标准星**，支持安全屋按生还者独立概率刷新（默认每人每回合 `10%` 概率，每回合最多 `2` 辆）与聊天指令召唤，具备惯性漂移手感、移动/冲刺电动弹跳、氮气加速、车头大灯、喇叭车铃、高速撞击碾压与战损爆车等完整机制。

---

## 一、核心特性

- **客户端零下载 & 零外置扩展硬依赖**：100% 复用 L4D2 原版模型与内置音效（电机、车铃、大灯、电弧、撞击、爆炸）；可选对接 `left4dhooks` 触发原生特感踉跄。
- **第一人称持枪 + 准星绑定转向 + 原版坐姿替身**：上车后强制保持第一人称持枪视角，轮椅车头正前方实时同步鼠标准星方向；在队友视角下自动生成 8 位生还者全适配的原版坐姿替身（默认 `Idle_Incap_Pistol` 靠坐举枪，支持 `!wcpose <0~4>` 实时切换 4 种动作并可微调座椅偏移），驾驶者自身第一人称完全无遮挡。
- **高速加速 + 移动/冲刺可跳跃**：`W/S` 顺滑加速/刹车倒车，`A/D` 侧向漂移/平移，`Shift` 电动氮气冲刺，以及在**静止、行驶或氮气冲刺中按 `Space` 电动弹跳**飞跃尸群与矮障碍。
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

执行 `sm plugins list` 看到 `[L4D2] Electric Wheelchair`（`1.0.5`）即表示加载成功。

---

## 三、常用指令清单

| 指令（聊天框 `!` / `/`） | 控制台指令 | 权限 | 说明 |
| :--- | :--- | :--- | :--- |
| `!wc` / `!wheelchair` / `!bike` / `!car` | `sm_wc` 等 | 默认所有生还者（可配） | 在前方地面召唤一辆电动轮椅 |
| `!rmwc` / `!delwc` | `sm_rmwc` / `sm_delwc` | 召唤者或管理员 | 移除准星指向的（或自己召唤的）轮椅 |
| `!horn` / `!wchorn` | `sm_horn` / `sm_wchorn` | 驾驶中玩家 | 鸣笛 / 按车铃 |
| `!wclight` | `sm_wclight` | 驾驶中玩家 | 开关车头大灯 |
| `!wcpose <0~4>` | `sm_wcpose` | 默认所有人（可配） | 实时切换队友视角下的坐姿动画（0=关 1=靠坐举枪 2=靠坐休闲 3=小黑屋蜷坐 4=半蹲持枪） |
| `!wchelp` | `sm_wchelp` | 所有玩家 | 在聊天栏显示按键与指令提示 |

---

## 四、游戏内操控按键

| 按键 | 功能 | 说明 |
| :--- | :--- | :--- |
| `E` | 上车 / 下车 | 停放时准星对准轮椅（亮青色描边）按 `E` 上车；驾驶时按 `E` 下车 |
| `鼠标` | 车头转向 | **第一人称持枪视角**，轮椅车头正前方实时跟随鼠标准星方向 |
| `W` / `S` | 前进加速 / 刹车倒车 | 沿准星正前方惯性加速、急刹与倒车 |
| `A` / `D` | 侧向平移 / 甩尾漂移 | 配合鼠标大角度甩尾可触发侧滑漂移 |
| `Shift` | 电动氮气冲刺 | 消耗氮气电量大幅提速，松开后自动回充 |
| `Space` | 电动弹跳 | **静止、正常行驶与氮气冲刺过程中均可按空格起跳**（氮气冲刺跳跃带额外助推） |
| `F` | 车头大灯开关 | 同步手电筒按键，照亮前方道路并点亮双前灯 |
| `鼠标中键` | 车铃 / 喇叭 | 默认清脆车铃，可在配置中切换为大喇叭 |
| `左键` / `右键` / `R` | 开火 / 推搡 / 换弹 | 与步行完全一致，支持边开边打 |

---

## 五、全部 ConVar 参数列表（共 35 项）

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
| `l4d2_wheelchair_max_speed` | `338.0` | 普通行驶最高前进速度（扎针奔跑 `260` 的 `1.3` 倍） |
| `l4d2_wheelchair_reverse_speed` | `190.0` | 倒车最高速度 |
| `l4d2_wheelchair_boost_speed` | `468.0` | 按住 `Shift` 氮气加速最高速度（扎针奔跑 `260` 的 `1.8` 倍） |
| `l4d2_wheelchair_accel` | `720.0` | 前进加速度 |
| `l4d2_wheelchair_brake` | `960.0` | 刹车减速度 |
| `l4d2_wheelchair_friction` | `320.0` | 松油门滑行阻尼减速度 |
| `l4d2_wheelchair_strafe_scale` | `0.70` | `A/D` 侧向速度相对最高车速的比例（`0.0`～`1.0`） |
| `l4d2_wheelchair_grip` | `6.0` | 侧向抓地力（越小甩尾越明显） |
| `l4d2_wheelchair_jump_force` | `320.0` | `Space` 弹跳垂直起跳速度 |
| `l4d2_wheelchair_jump_cooldown` | `1.0` | 弹跳冷却时间（秒） |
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

---

## 六、常用调参示例

- **校准轮椅模型正前方朝向（若进服发现轮椅朝左/朝后走）**：
  ```cfg
  sm_cvar l4d2_wheelchair_model_yaw "90.0" // 或 -90.0 / 180.0
  ```
- **开启“秋名山漂移飙车”模式**：
  ```cfg
  l4d2_wheelchair_max_speed "520.0"
  l4d2_wheelchair_boost_speed "780.0"
  l4d2_wheelchair_grip "3.2"
  ```
- **切换为重型汽车大喇叭并禁用安全屋自动刷车（仅指令召唤）**：
  ```cfg
  l4d2_wheelchair_horn_type "1"
  l4d2_wheelchair_autospawn "0"
  ```
