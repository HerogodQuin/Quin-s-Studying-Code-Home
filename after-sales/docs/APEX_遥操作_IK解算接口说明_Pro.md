# APEX 遥操作 IK 解算接口说明（Pro 专用）

- 适用：Apex Pro 14 轴双臂（Pro 1.0.7.79 / 1.0.8.4pro / 1.1.7.x）
- 整理日期：2026-12-11
- 默认命名空间：`/tj`
- 消息包：`marvin_msgs`
- 说明：不同版本、不同机型的 topic/参数可能略有差异，请以现场 `ros2 topic list -t`、`ros2 param list` 的实际输出为准。

---

## 1. 接口定位

Pro 遥操作里的“IK 解算接口”指：

```text
VR 手柄/身体输入 → controller_udp
                → teleop_manager_v2（motion_node，Pro 14 轴）
                → IKRequest
                → ik_request_mux
                → qp_controller 求解
                → 左右臂关节命令
```

Pro 只有 14 轴双臂，没有 Gento 的 body/head/lift。`IKRequest` 中身体、头部、骨盆、脚、膝等槽位在 Pro 下不使用；实际有效的是**左右手**（以及版本相关的肘部字段）。

`IKRequest` 是“目标位姿请求”，不是直接关节命令，也不等于运动授权；运动还取决于 Robot Ready、Mode、使能、来源/会话权限、反馈新鲜度和 QP 可运动状态。

---

## 2. 数据流（Pro）

```text
头显
  │  UDP/TCP
  ▼
controller_udp（Pro：pro_arm_hooks=true，position_scale=1.1）
  │  control/target_poseL/R、control/enableL/R
  ▼
teleop_manager_v2（motion_node）
  │  control/ik_request/vr（IKRequest）
  │  control/ik_request/vr/envelope（IKInputEnvelope，来源/会话校验）
  ▼
ik_request_mux（source 1 = teleop）
  │  control/ik_request
  ▼
qp_controller（Pro14）
  │  control/qp_controller/joint_cmd_A、joint_cmd_B
  ▼
joint_cmd_mux
  │  control/joint_cmd_A、joint_cmd_B
  ▼
marvin_robot_node → 控制器 / SDK
```

`ik_request_mux` 的候选来源（Pro launch）：

| 索引 | 来源 | Topic |
|---|---|---|
| 0 | idle | — |
| 1 | teleop（VR） | `control/ik_request/vr` |
| 2 | VLA | `control/ik_request/vla` |
| 3 | replay | `control/ik_request/replay` |

Pro launch 默认 `active_source=1`（teleop）。

---

## 3. Pro 遥操输入接口

| Topic | 类型 | 说明 |
|---|---|---|
| `control/target_poseL` | `geometry_msgs/PoseStamped` | 左手柄/左臂目标位姿 |
| `control/target_poseR` | `geometry_msgs/PoseStamped` | 右手柄/右臂目标位姿 |
| `control/enableL` | `std_msgs/Bool` | 左臂使能/握持 |
| `control/enableR` | `std_msgs/Bool` | 右臂使能/握持 |
| `info/joint_feedback` | `marvin_msgs/Jointfeedback` | 14 轴关节反馈 |
| `info/vr_connected` | `std_msgs/Bool` | VR 连接门控；Pro launch 默认启用 |

控制类 topic 的 QoS 一般为：

```text
Best effort / Volatile / Keep last 1
```

以 `ros2 topic info -v <topic>` 为准。

### 3.1 `target_poseL/R`

- 位置单位：米（m）；姿态：四元数 `x, y, z, w`；
- `header.frame_id` 必须在 TF 树中存在，常见为 `tracking_base_link`；
- 节点内部会通过 TF 转换到 `base_link`；
- Pro 的 `ik_request_frame` 在 launch 中设为 `base_link`，所以最终 `IKRequest.header.frame_id = base_link`。

### 3.2 `enableL/R`

- `true`：按下/握持，允许该侧手臂接管；
- `false`：松开，撤销该侧接管；
- 左右臂**独立**使能；一侧松开或位姿超时不影响另一侧；
- 追踪超时后，该侧需要**先松开、再重新按下**；
- 切换来源/模式、VR 重连后，通常需要重新走松开/握持序列。

---

## 4. IKRequest（Pro 有效字段）

Pro 的 `IKRequest` 仍使用通用消息，但只有左右手（以及版本相关的肘部）槽位有效：

| 字段 | 说明 |
|---|---|
| `header` | `stamp` 使用原始输入采样时间；`frame_id` 为 `base_link`（Pro launch） |
| `left_hand_pose` | 左臂末端目标 |
| `right_hand_pose` | 右臂末端目标 |
| `left_elbow_pose` / `right_elbow_pose` | 肘部参考；Pro 当前实现默认不使用 |
| `torso_pose` / `head_pose` / `pelvis_pose` | Pro 不适用 |
| `left_foot_pose` / `right_foot_pose` / `left_knee_pose` / `right_knee_pose` | Pro 不适用 |
| `available` | `bool[11]`，Pro 通常只有 `[0]`、`[1]` 为 true |
| `joint_state` | IK 初值/种子；`position` 为 Pro 14 轴顺序 |

### 4.1 `available[11]`（Pro 视角）

| 索引 | 含义 | Pro |
|---|---|---|
| 0 | 左手 | 有效 |
| 1 | 右手 | 有效 |
| 2 | 左肘 | 当前实现默认不置位 |
| 3 | 右肘 | 当前实现默认不置位 |
| 4 | 躯干 | 不适用 |
| 5 | 头 | 不适用 |
| 6 | 骨盆 | 不适用 |
| 7 | 左脚 | 不适用 |
| 8 | 右脚 | 不适用 |
| 9 | 左膝 | 不适用 |
| 10 | 右膝 | 不适用 |

> 不同 Pro 版本可能对肘部/其他槽位有差异；以现场 `ros2 topic echo /tj/control/ik_request --once` 为准。

### 4.2 `joint_state` 种子

- `joint_state.position` 长度为 14；
- 顺序：左 `Joint1_L..Joint7_L`，右 `Joint1_R..Joint7_R`；
- 单位：rad；
- 不要自行重排或只填部分关节。

---

## 5. IK 输出（Pro）

### 5.1 QP 输出

| Topic | 类型 | 说明 |
|---|---|---|
| `control/qp_controller/joint_cmd_A` | `marvin_msgs/JointcmdArm` | 左臂 7 轴命令 |
| `control/qp_controller/joint_cmd_B` | `marvin_msgs/JointcmdArm` | 右臂 7 轴命令 |

### 5.2 最终关节命令

| Topic | 类型 | 说明 |
|---|---|---|
| `control/joint_cmd_A` | `marvin_msgs/JointcmdArm` | `joint_cmd_mux` 选择后的左臂命令 |
| `control/joint_cmd_B` | `marvin_msgs/JointcmdArm` | 右臂命令 |

关节顺序：`Joint1_L..Joint7_L`、`Joint1_R..Joint7_R`；单位 rad。

### 5.3 `control/ik_result`

- 通用文档中 QP 可发布 `control/ik_result`（`marvin_msgs/IKResult`）；
- **Pro launch 默认 `publish_ik_result=false`**，所以现场不一定有该 topic；
- 以 `ros2 topic list -t | grep ik_result` 为准。没有时请直接看关节命令/反馈。

### 5.4 EEF / 显示

| Topic | 类型 | 说明 |
|---|---|---|
| `control/eef_cmd_A/B` | `PoseStamped` | teleop 侧 EEF 命令/调试位姿 |
| `info/eef_left/right` | `PoseStamped` | 机器人反馈 FK 的 EEF 位姿，`base_link` |
| `info/teleop_eef_left/right` | `PoseStamped` | 给头显显示用的映射位姿，不等于物理 TCP |
| `info/teleop_motion_mode` | `std_msgs/Int32` | 当前遥操运动模式（reliable/transient-local） |

---

## 6. Pro 控制模式与关键参数

### 6.1 增量 / 绝对

参数：`use_incremental_hand_targets`

| 值 | 行为 |
|---|---|
| `true`（Pro 常见默认） | 以接管瞬间的机器人 EEF 位姿为锚点，只叠加之后的控制器位移；不会因手柄绝对位置跳变 |
| `false` | 绝对目标映射；接管时需要手柄靠近当前末端 |

Pro launch 的默认值来自 `APEX_TELEOP_CONFIG_FILE` 的 `use_incremental_control`；没有生成配置时默认为 `true`。以现场 launch/配置为准。

相关参数：

| 参数 | 说明 |
|---|---|
| `tcp_hook_thres` | 绝对模式接管距离阈值；节点默认 `0.15 m`，以 `ros2 param get /tj/motion_node tcp_hook_thres` 为准；只看位置，没有姿态门槛 |
| `position_scale` | Pro UDP 手部平移比例，默认 `1.1`；收到的手部平移乘一次，EEF 反馈逆映射一次；不要和 manager 倍率重复叠加 |
| `pro_arm_hooks` | Pro 专用独立双臂接管；Pro launch 固定 `true` |
| `incremental_hand_translation_scale` | 该倍率主要面向 Gento 增量模式；Pro 由 `position_scale` 处理，不要重复设置 |

### 6.2 接管规则（Pro）

- 左右手独立检测使能按下/松开；每侧必须观察到自己的释放、再按下；
- 未授权的另一侧手臂由 QP 保持/输出保护，不会因为一侧接管而获得权限；
- 接管失败（反馈未就绪、位姿无效、绝对距离不满足）后需要**松开再按**，持续握持不会在条件恢复后自动接管；
- 一侧追踪超时只撤销该侧，恢复后该侧重新松开/按下；
- 不把“命令停止”当成“机械臂立即停止”；实际停止还取决于跟随滞后和负载。

### 6.3 运动模式服务

`control/set_teleop_motion_mode`（`marvin_msgs/srv/Int`）在通用版本中定义 0–3 模式；Pro 没有 body/head，这些模式的身体/头部分支不适用。是否需要调用、支持哪些值，请以现场版本的服务返回和 `ros2 service list -t` 为准。

---

## 7. Pro 来源/会话（IKInputEnvelope）

Pro 除 `IKRequest` 外还会发布：

```text
control/ik_request/vr/envelope  (marvin_msgs/IKInputEnvelope)
```

字段：

```text
IKRequest request
uint8 target_semantics      # LEGACY=0 / BASE_ABSOLUTE=1
int32 source
string owner_epoch
uint64 selection_revision
uint64 sequence
bool provenance_verified    # 由 mux 入口赋值，不要伪造
```

用途：

- mux/QP 用它做来源、会话、序号、时间戳校验；
- `source=1` 表示 teleop/VR；
- 外部程序不应自行伪造 `owner_epoch`、`selection_revision`、`provenance_verified`；
- Pro 的运动授权还涉及 Robot 状态、SDK 就绪、QP/Mux 权限，单独一个 `IKRequest` 不会让机器人运动。

---

## 8. 观测与排查

```bash
ros2 topic list -t | grep -E 'target_pose|enable|ik_request|ik_result|joint_cmd|eef'
```

查看输入/输出：

```bash
ros2 topic echo /tj/control/target_poseL --once
ros2 topic echo /tj/control/enableL --once
ros2 topic echo /tj/control/ik_request/vr --once
ros2 topic echo /tj/control/ik_request --once
ros2 topic echo /tj/control/joint_cmd_A --once
ros2 topic echo /tj/control/joint_cmd_B --once
```

频率与发布者：

```bash
ros2 topic hz /tj/control/target_poseL
ros2 topic hz /tj/control/ik_request/vr
ros2 topic info -v /tj/control/ik_request
```

关键参数：

```bash
ros2 param get /tj/motion_node use_incremental_hand_targets
ros2 param get /tj/motion_node tcp_hook_thres
ros2 param get /tj/motion_node ik_request_frame
ros2 param get /tj/VR_reader position_scale
```

常见判断：

| 现象 | 优先检查 |
|---|---|
| 有 `target_pose` 无 `ik_request` | 使能/握持、VR 连接、输入是否新鲜、`input_mode`/mux 来源 |
| 有 `ik_request` 无 `joint_cmd_A/B` | QP 是否可运动、Robot Ready/Mode、反馈是否新鲜、IK 任务/模型 |
| 有 `joint_cmd_A/B` 但反馈不动 | Robot/SDK、控制模式、使能、控制器/硬件 |
| 只有一侧不动 | 该侧 enable、位姿时效、QP 授权、`joint_cmd` 与反馈对比 |

---

## 9. 外部接入注意事项

1. **不要在生产环境直接向 `control/ik_request` 发布**：该 topic 由 `ik_request_mux` 输出；多个发布者会破坏来源选择。
2. Pro 的 A07/A08 链路使用 `IKInputEnvelope`、source、owner epoch、selection revision 做授权；单纯发布 `IKRequest` 不代表会被执行。
3. 需要自定义目标时，使用 Apex 支持的 VLA/Replay/Custom 来源，或联系 Apex 确认来源/会话协议。
4. **IKRequest 不是运动授权**：还需要 Robot Ready、正确 Mode、使能、反馈新鲜和 QP 可运动状态。
5. 任何使能、运动、模式切换、参数修改都必须按现场授权流程执行；保持急停可达；先在仿真/低速空载验证。

---

## 10. 版本与平台差异

- Pro 14 轴，无 body/head/lift；
- 不同 Pro 版本的 `ik_request_frame`、`publish_ik_result`、`use_incremental_hand_targets`、`tcp_hook_thres` 默认值可能不同；
- 旧版本可能没有 `IKInputEnvelope`、`pro_arm_hooks`；
- 以现场输出为准：

```bash
ros2 topic list -t
ros2 interface show marvin_msgs/msg/IKRequest
ros2 param list /tj/motion_node
```

---

## 11. 附录：Pro 相关消息

### `marvin_msgs/msg/IKRequest`

```text
std_msgs/Header header
geometry_msgs/Pose left_hand_pose
geometry_msgs/Pose right_hand_pose
geometry_msgs/Pose left_elbow_pose
geometry_msgs/Pose right_elbow_pose
geometry_msgs/Pose torso_pose
geometry_msgs/Pose head_pose
geometry_msgs/Pose pelvis_pose
geometry_msgs/Pose left_foot_pose
geometry_msgs/Pose right_foot_pose
geometry_msgs/Pose left_knee_pose
geometry_msgs/Pose right_knee_pose
bool[11] available
sensor_msgs/JointState joint_state
```

### `marvin_msgs/msg/IKInputEnvelope`

```text
uint8 LEGACY=0
uint8 BASE_ABSOLUTE=1
IKRequest request
uint8 target_semantics
int32 source
string owner_epoch
uint64 selection_revision
uint64 sequence
bool provenance_verified
```

### `marvin_msgs/msg/Jointfeedback`（Pro 前 14 轴）

```text
std_msgs/Header header  # 顺序 L1..L7, R1..R7
float64[14] arm_positions
float64[14] arm_velocities
float64[14] arm_efforts
float64[6] body_positions
float64[6] body_velocities
float64[6] body_efforts
float64[3] head_positions
float64[3] head_velocities
float64[3] head_efforts
```

### `marvin_msgs/msg/JointcmdArm`

```text
std_msgs/Header header
float64[7] positions
```

---

> 本文是接口说明，不构成运动授权。现场使能、运动、改配置、重启服务，均需按授权流程执行。
