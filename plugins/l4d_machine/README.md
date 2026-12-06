# Intelligent Machine Gun (`l4d_machine`) v1.12 使用说明

基于 Pan Xiaohai 原版（v1.07）适配至 **Left 4 Dead 2 / Left 4 Dead** 最新 **SourceMod 1.12 / 1.13** 环境的智能机枪插件。

---

## 一、版本特性（v1.12）

- **全新 SourcePawn 语法与 SM 1.12+ 兼容**：移除旧版废弃 API，修复实体双重释放崩溃、目标名覆盖、越界访问及断线状态残留等隐患。
- **自动索敌触发范围**：
  - **生还者背在背上时**：自动扫描并射击视野范围内的感染者与 Witch（火光与弹道向携带者右肩偏移，不遮挡准星）。
  - **特感（感染者玩家）背在背上时**：已复活的感染者玩家对准机枪按 **`蹲下 (Ctrl) + E`** 即可背起，机枪自动发红光锁定生还者，且**默认使用燃烧弹**（仅特感背起时生效；进入灵魂状态或死亡会自动掉落）。
  - **叛变至感染者阵营时**：发红光并自动锁定攻击生还者（超时无目标进入休眠）。
  - **正常放置在地面时**：**不启用自动索敌**，仅作为固定重机枪供生还者按 `E` 手动操作（也不会自动休眠）。
- **伤害平衡机制**：
  - 自动索敌默认伤害为原生玩家操控 DPS 的 **1/3**（`l4d_machine_auto_damage_scale "0.3333"`）。
  - 内置小数伤害攒批结算，即便把倍率调低至 `0.05`～`0.2`，在写实模式或减伤条件下也不会被引擎截断为 `0` 伤害。
- **平滑动作与快速索敌**：
  - 使用 `OnGameFrame()` 每帧驱动转向与连发状态，消除旧版 `10 Hz` 顿挫感；切目标时当帧多候选筛查快速锁定。

---

## 二、安装方法

将本目录文件按以下路径放入游戏服务端：

| 本地文件 | 服务端目标路径 | 说明 |
| :--- | :--- | :--- |
| `plugins/l4d_machine.smx` | `left4dead2/addons/sourcemod/plugins/l4d_machine.smx` | 必选，插件主体 |
| `cfg/sourcemod/l4d_machine.cfg` | `left4dead2/cfg/sourcemod/l4d_machine.cfg` | 推荐，参数配置文件 |
| `scripting/l4d_machine.sp` | `left4dead2/addons/sourcemod/scripting/l4d_machine.sp` | 可选，源码备份 |

部署或更新 `.smx` 后，重启地图或在服务端控制台执行：

```text
sm plugins reload l4d_machine
```

验证是否加载成功：

```text
sm plugins list
```

看到 `Machine`（版本 `1.12`）即表示已成功运行。

---

## 三、常用指令清单

> 聊天框前缀：`!`（所有人可见）或 `/`（静默执行，仅自己可见）；控制台直接输入 `sm_` 开头的命令。

| 指令 | 说明 |
| :--- | :--- |
| `!machine` / `/machine` / `sm_machine` | 在身前随机生成一架机枪（L4D1 加特林或 L4D2 .50 重机枪） |
| `!machine 0` / `/machine 0` / `sm_machine 0` | 生成 **L4D1 加特林机枪**（`prop_minigun_l4d1`） |
| `!machine 1` / `/machine 1` / `sm_machine 1` | 生成 **L4D2 .50 重机枪**（`prop_minigun`） |
| `!removemachine` / `/removemachine` / `sm_removemachine` | 准星对准机枪将其移除（普通玩家仅能移除自己放置或原主人已死亡/离线的机枪；管理员可移除任意机枪） |

> 生成条件：必须为存活的生还者，且双脚站在地面上。

---

## 四、游戏内操作说明

| 操作方式 | 触发效果 |
| :--- | :--- |
| 准星对准机枪 + **蹲下 (`Ctrl`) + 推 (`右键`)**（生还者） | 背起机枪并开启 **背上自动护航索敌**（同时提示剩余弹药） |
| 准星对准机枪 + **蹲下 (`Ctrl`) + `E`**（已复活特感） | 特感背起机枪并自动锁定攻击生还者（**默认使用燃烧弹**） |
| 背着机枪站在地面 + **长按 `E` 超过 0.5 秒** | 在当前朝向放下机枪（停止自动开火；特感放下的机枪保持红光叛变状态） |
| 对准地面上的机枪按 **`E`** | 亲自上枪架 **手动操作射击**（期间其他玩家无法背走该机枪） |
| 背着机枪对着地图弹药堆按 **`E`** | 补满背上机枪的弹药 |
| 对准 **休眠** 或 **发红光叛变** 的机枪 **右键推一下** | 唤醒休眠机枪，或将叛变机枪拉回生还者阵营并回满血量 |

---

## 五、全部 ConVar 参数列表（共 21 项）

配置文件路径：`left4dead2/cfg/sourcemod/l4d_machine.cfg`（也可在控制台通过 `sm_cvar <参数名> <数值>` 实时修改）。

| 参数名 | 默认值 | 说明 |
| :--- | :---: | :--- |
| `l4d_machine_enable` | `2` | 插件开关：`0`=关闭，`1`=仅合作/写实/生还者等非对抗模式，`2`=全模式启用 |
| `l4d_machine_adminonly` | `0` | 生成权限：`0`=所有生还者可用，`1`=仅管理员可生成 |
| `l4d_machine_maxuser` | `3` | 场上同时存在的最大机枪数量（代码上限 `64`） |
| `l4d_machine_limit` | `1` | 每名玩家每回合最多可生成机枪的次数 |
| `l4d_machine_auto_damage_scale` | `0.3333` | 自动索敌伤害倍率（相对玩家操控伤害的比例，默认 `1/3`；设为 `0` 则无伤害） |
| `l4d_machine_damage_mode` | `0` | 对感染者伤害模式：`0`=按原生玩家操控机枪 DPS × `auto_damage_scale`（L4D1 加特林基于 `z_minigun_damage_rate`，L4D2 .50 基于 `z_health × 8`）；`1`=按 `l4d_machine_damage_to_infected` × `auto_damage_scale` |
| `l4d_machine_damage_to_infected` | `15.0` | 自定义对感染者单发基础伤害（仅在 `l4d_machine_damage_mode "1"` 时生效） |
| `l4d_machine_damage_to_survivor` | `2.0` | 机枪叛变后对生还者的单发基础伤害（实际输出会乘以 `l4d_machine_auto_damage_scale`） |
| `l4d_machine_fire_rate` | `10` | 自动索敌射速：每秒射击次数（范围 `5`～`30`） |
| `l4d_machine_range` | `1000.0` | 自动索敌最大射程 |
| `l4d_machine_overheat` | `10.0` | 自动索敌连续开火过热时间（秒） |
| `l4d_machine_ammo_count` | `2000` | 初始弹药量 / 弹药堆补满后的弹药量 |
| `l4d_machine_ammo_type` | `0` | 自动索敌弹药类型：`0`=普通子弹，`1`=燃烧弹，`2`=高爆弹 |
| `l4d_machine_ammo_refill` | `1` | 弹药堆补弹开关：`0`=禁止，`1`=允许 |
| `l4d_machine_allow_carry` | `1` | 搬运权限：`0`=禁止搬运，`1`=所有人可搬，`2`=仅生成者可搬 |
| `l4d_machine_infected_carry` | `1` | 感染者搬运权限（`蹲下+E`）：`0`=禁止，`1`=可背起任意机枪，`2`=仅可背起已叛变机枪 |
| `l4d_machine_infected_ammo_type` | `1` | 仅感染者背起机枪时的弹药类型：`0`=普通，`1`=燃烧弹（默认），`2`=高爆弹 |
| `l4d_machine_health` | `500.0` | 机枪耐久血量（打空后低头进入休眠状态） |
| `l4d_machine_betray_chance` | `2.0` | 机枪受击时叛变至感染者阵营的概率（`0`～`100`，设为 `0` 可关闭叛变） |
| `l4d_machine_sleep_time` | `300.0` | 叛变机枪无目标时自动进入休眠的等待时间（秒，必须 `> 0`） |
| `l4d_machine_msg` | `1` | 生成机枪后向玩家显示操作提示的次数（`0`=不提示） |

---

## 六、常用调参示例

- **关闭机枪叛变（避免被队友误打或丧尸打到反水）**：
  ```cfg
  l4d_machine_betray_chance "0"
  ```
- **仅允许管理员生成机枪，但所有人都可以背运**：
  ```cfg
  l4d_machine_adminonly "1"
  l4d_machine_allow_carry "1"
  ```
- **将背上自动索敌改为玩家操控伤害的一半，射程 1200**：
  ```cfg
  l4d_machine_auto_damage_scale "0.5"
  l4d_machine_range "1200.0"
  ```
- **使用固定单发伤害（如每发 15 点 × 0.3333 倍率 ≈ 5 点/发）**：
  ```cfg
  l4d_machine_damage_mode "1"
  l4d_machine_damage_to_infected "15.0"
  l4d_machine_auto_damage_scale "0.3333"
  ```
