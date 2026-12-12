# Intelligent Machine Gun (`l4d_machine`) v1.23 使用说明

基于 Pan Xiaohai 原版（v1.07）适配至 **Left 4 Dead 2 / Left 4 Dead** 最新 **SourceMod 1.12 / 1.13** 环境的智能机枪插件。

---

## 一、版本特性（v1.23）

粒子预缓存优先使用 Left 4 DHooks 的 `L4D_PrecacheParticle`，接口不可用时沿用临时实体方案。从仓库编译时需添加 `-i shared/include`。

- **全新 SourcePawn 语法与 SM 1.12+ 兼容**：移除旧版废弃 API，修复实体双重释放崩溃、目标名覆盖、越界访问及断线状态残留等隐患。
- **原版机枪与自瞄机枪彻底分离**：
  - **`!machine` / `!mg`**：生成**纯游戏原版机枪**（**默认无个人上限，全图 256 个**、不带自瞄、原生灰黑外观，`0`=加特林 / `1`=.50 重机枪），可按 `E` 手动使用，也可用 `!removemachine` / `!rmg` 移除。
  - **特感背负稀有掉落（方案 A）**：普通特感生成时有 **5%** 概率、**Tank** 有 **20%** 概率在背上自带一架**自瞄加特林机枪**（统一使用三管加特林模型 `w_minigun.mdl`；支持 AI Bot 与真人特感，Witch 不会背负；特感背负时使用**燃烧弹**）。击杀该特感后，机枪**垂直贴地掉落为亮青色战利品**，生还者可直接 `Ctrl + 右键推` 背起护航。
- **自瞄机枪四重外观区分（零客户端下载）**：
  - 相比原版灰黑外观，自瞄机枪具备：**高饱和机身涂装**（特感红 / 生还者亮青）、**地面/掉落状态隔墙高亮描边**（背起状态下自动关闭轮廓高亮，避免遮挡视野）、**顶部能量核心光点（`env_sprite`）**、以及**仅在开火时由枪口射向目标的细微红色红外激光**。
- **自动索敌规则与伤害平衡**：
  - **生还者背在背上时**：自动扫描并射击视野范围内的感染者与 Witch（火光与弹道向携带者右肩偏移，不遮挡准星）。
  - **叛变至感染者阵营时**：发红光并自动锁定攻击生还者（超时无目标进入休眠）。
  - **正常放置在地面时**：**不启用自动索敌**，仅作为固定机枪供生还者按 `E` 手动操作。
  - 自动索敌默认伤害为原生玩家操控 DPS 的 **1/3**（`l4d_machine_auto_damage_scale "0.3333"`），并支持低倍率攒批结算。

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

看到 `Machine`（版本 `1.23`）即表示已成功运行。

---

## 三、常用指令清单

> 聊天框前缀：`!`（所有人可见）或 `/`（静默执行，仅自己可见）；控制台直接输入 `sm_` 开头的命令。

| 指令 | 说明 |
| :--- | :--- |
| `!machine` / `!mg` / `sm_machine` / `sm_mg` | 在身前生成**游戏原版机枪**（**可配置上限**；无自瞄、原生外观） |
| `!mg 0` / `!machine 0` | 生成 **L4D1 原版加特林机枪**（`prop_minigun_l4d1`） |
| `!mg 1` / `!machine 1` | 生成 **L4D2 原版 .50 重机枪**（`prop_minigun`） |
| `!removemachine` / `!rmg` / `sm_removemachine` / `sm_rmg` | 准星对准机枪将其移除（支持原版机枪与自瞄机枪） |
| `!smartmg` / `sm_smartmg` | 仅管理员：直接生成一架带特殊外观与自瞄功能的加特林战利品机枪（用于测试） |
| `!mgdebug` / `sm_mgdebug` | 仅管理员：切换全链路调试输出（打印版本号、机关状态、索敌受阻实体、`SKIP`/`WAIT`/`HIT` 与扣血方式 `m=1/2/3/0`） |

> 生成条件：必须为存活的生还者，且双脚站在地面上。

---

## 四、游戏内操作说明

| 操作方式 | 触发效果 |
| :--- | :--- |
| 准星对准自瞄机枪 + **蹲下 (`Ctrl`) + 推 (`右键`)**（生还者） | 背起自瞄机枪并开启 **背上自动护航索敌**（亮青光，同时提示剩余弹药） |
| 准星对准自瞄机枪 + **蹲下 (`Ctrl`) + `E`**（已复活特感） | 特感背起自瞄机枪并自动锁定攻击生还者（炽红光，**默认使用燃烧弹**） |
| 背着自瞄机枪站在地面 + **长按 `E` 超过 0.5 秒** | 在当前朝向放下机枪（停止自动开火） |
| 对准地面上的机枪按 **`E`** | 亲自上枪架 **手动操作射击**（期间其他玩家无法背走该机枪） |
| 背着机枪对着地图弹药堆按 **`E`** | 补满背上机枪的弹药 |
| 对准 **休眠** 或 **发红光叛变** 的机枪 **右键推一下** | 唤醒休眠机枪，或将叛变机枪拉回生还者阵营并回满血量 |

---

## 五、全部 ConVar 参数列表（共 23 项）

配置文件路径：`left4dead2/cfg/sourcemod/l4d_machine.cfg`（也可在控制台通过 `sm_cvar <参数名> <数值>` 实时修改）。

| 参数名 | 默认值 | 说明 |
| :--- | :---: | :--- |
| `l4d_machine_enable` | `2` | 插件开关：`0`=关闭，`1`=仅 coop 和 realism，`2`=全模式启用 |
| `l4d_machine_adminonly` | `0` | 生成权限：`0`=所有生还者可用，`1`=仅管理员可生成 |
| `l4d_machine_maxuser` | `3` | 场上同时存在的最大**自瞄机枪**数量（上限 `64`；`!machine` / `!mg` 原版机枪不受此限制） |
| `l4d_machine_vanilla_max` | `256` | 全图普通生成上限，0 关闭 |
| `l4d_machine_vanilla_personal` | `0` | 每人普通生成上限，0 关闭 |
| `l4d_machine_vanilla_cooldown` | `0.5` | 两次成功生成之间的最短秒数，0 关闭 |
| `l4d_machine_limit` | `1` | 保留兼容参数，不参与计数 |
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
| `l4d_machine_si_spawn_chance` | `5.0` | 普通特感（非 Tank / Witch）生成时背负自瞄机枪的概率（`0`～`100`） |
| `l4d_machine_tank_spawn_chance` | `20.0` | Tank 生成时背负自瞄机枪的概率（`0`～`100`） |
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

普通生成与智能实体分别计数。地图实体达到 1900 时停止创建。禁用插件或离开允许的模式会清理已创建的对象。
