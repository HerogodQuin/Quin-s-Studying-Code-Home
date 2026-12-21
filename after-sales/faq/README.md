# APEX 高频问题与解决方案

> 整理自 `APEX_AFTER_SALES_QUICKREF.md`（2026-11-26 版）中的售后问答、已知问题模式与模块化排障手册。
> 定位：现场 / 远程支持时的快速查阅文档。先只读排查；涉及使能、运动、改配置、重启服务，必须取得现场单独授权。

## 阅读说明

### 证据等级

| 标签 | 含义 |
|---|---|
| **已确认** | 源码、配置或目标机数据直接支持 |
| **实机验证** | 在明确版本 + 硬件组合上复现或测量 |
| **公开文档** | 文档中心已公开 |
| **历史经验** | 多次问题中高频出现，仍需目标机验证 |
| **待验证** | 合理候选，不能直接写成根因 |

### 使用原则

1. 先定层级：版本/依赖、网络/DDS、模块生命周期、控制链、相机、Tool、录制回放。
2. 先找“最后一个正常环节”和“第一个异常环节”。
3. 不把“命令停止”写成“机械臂立即停止”；不把单个 bag 当稳定性结论。
4. 任何主动动作前确认：工作区无人无障碍、急停可触及、只有一个控制源。

---

## 0. 通用起手式

### 0.1 最小信息集

回传问题时至少包含：

```text
1. 主体、机械臂、控制器、末端
2. Ubuntu/ROS、主包/Teleop/Tool/SDK/APK 版本
3. 完整复现步骤和预期/实际结果
4. 第一条真实错误及对应服务最近 200 行日志
5. /etc/apex/apex.env 中脱敏后的机型、Domain、命名空间、机器人 IP
6. 相关 Topic 的类型、发布者/订阅者数量和一次消息
7. 是否必现、左右侧、冷启动/热启动差异
8. 涉及动作时的视频与急停/故障状态
```

### 0.2 只读快照

```bash
source /etc/apex/apex_ros_env.sh 2>/dev/null || true

echo '=== SYSTEM ==='
uname -a
cat /etc/os-release | grep -E '^(PRETTY_NAME|VERSION_ID)='
echo "ROS_DISTRO=${ROS_DISTRO:-unset} ROS_DOMAIN_ID=${ROS_DOMAIN_ID:-unset} RMW=${RMW_IMPLEMENTATION:-unset}"
dpkg --print-architecture

echo '=== APEX CONFIG ==='
grep -E '^(APEX_|ROS_DOMAIN_ID|ROS_LOCALHOST_ONLY|RMW_IMPLEMENTATION|BAG_STORAGE_ROOT)=' /etc/apex/apex.env 2>/dev/null || true

echo '=== PACKAGES ==='
dpkg-query -W -f='${Package} ${Version} ${Architecture}\n' 2>/dev/null | \
  grep -Ei 'kernelmind|apex|teleop|marvin|gento|pinocchio|eiquadprog' | sort

echo '=== NETWORK ==='
ip -brief address
ip route

echo '=== SERVICES ==='
systemctl --no-pager --full status \
  apex-backend.service apex-robot.service apex-teleop.service \
  apex-camera.service apex-tool.service 2>&1 | tail -n 160
```

### 0.3 证据与安全纪律

- “已确认”必须有目标机日志、实测或 topic 数据支撑。
- 单次 `ros2 topic hz`、单个 bag、单个视频不等于稳定性结论。
- 涉及抓包、strace、perf、gdb、内核参数、重启、安装，先说明目的和风险并取得授权。
- 不把客户日志、视频、配置上传到外部服务。

---

## 1. 快速定位表

| 现象 | 优先怀疑 | 章节 |
|---|---|---|
| 服务启动但 ROS Topic 全空 | 环境未加载 / Domain / RMW / localhost / 命名空间 | [3.1](#31-服务启动但-ros-topic-全空) |
| 头显能连、夹爪能动、机械臂不动 | enable / IK / QP / Ready / 输入源 | [3.3](#33-头显-tcp-在线但-udp-无数据连接但不动)、[4.1](#41-双臂控制链分层定位) |
| 松开侧键后还在动 | QP 重入 ramp + 命令/关节欠账 + CPU 负载 | [4.2](#42-松开侧键后仍在动) |
| 手不动，机械臂自己动 | QP 目标异常 / 输入源 / 重入 ramp | [4.3](#43-手不动机械臂自己动) |
| `exit code 127`、`libpinocchio... not found` | Pinocchio ABI 不匹配 | [2.1](#21-pinocchio-小版本导致节点退出) |
| `libeiquadprog.so` 找不到 | Jazzy 缺 eiquadprog | [2.2](#22-jazzy-缺-eiquadprog) |
| `libnppicc.so.13 not found` | Thor/Jazzy 缺 NPP | [2.3](#23-thorjazzy-缺-libnppiccso13) |
| 切 Cyclone 后 Backend 崩溃、上位机连不上 | RMW 库未安装 | [2.5](#25-切-cyclone-dds-后-backend-崩溃--上位机连不上) |
| 夹爪不动、`vcan0/vcan1` 不存在 | Robot 透传未建立 / 未使用 Apex 链 | [5.1](#51-vcan-不存在) |
| Camera 启动但没有 ROS 原始图 | GMSL 走 H264/WebRTC，未启用 ROS 图 | [6.1](#61-camera-启动但没有-ros-原始图) |
| 录制目录有 MCAP 没有 metadata | 未正常停止 / 断电 / 磁盘 / 空间 | [7.1](#71-有-mcap-但无-metadata) |
| 底盘停止有拖尾 | 死区/释放值、滤波、超时 | [8.3](#83-底盘遥操停止有明显拖尾) |

---

## 2. 启动、依赖与版本

### 2.1 Pinocchio 小版本导致节点退出

**症状**

- Teleop / QP 启动后 `exit code 127`。
- 提示指定的 `libpinocchio_default.so.3.9.0`（或其他精确 SO 版本）不存在。
- 安装“系统最新包”后仍不解决。

**机制**

二进制在构建时链接了特定 ABI；系统包更新到另一小版本后，库名/ABI 改变。只安装“包名正确”不代表二进制兼容。

**当前要求**

- Pro / Gento 运行时要求 Pinocchio `>=4.0.0,<4.1.0`。
- C++ 库与 Python binding 必须来自同一个 Debian 包。

**检查**

```bash
python3 - <<'PY'
try:
    import pinocchio
    print('pinocchio:', pinocchio.__version__, pinocchio.__file__)
except Exception as exc:
    print('pinocchio import failed:', repr(exc))
PY
dpkg -l | grep -E 'pinocchio|eiquadprog'
ldconfig -p | grep -E 'pinocchio|eiquadprog'
apt-cache policy "ros-${ROS_DISTRO}-pinocchio"
```

**处理**

- 使用配套版本或由研发重新构建。
- **禁止**用软链接把旧库名指向新 ABI。

**证据**：实现确认、历史经验。

---

### 2.2 Jazzy 缺 eiquadprog

**症状**：`libeiquadprog.so: cannot open shared object file`，QP 退出。

**处理**

1. 核对 ROS 为 Jazzy、架构为 arm64。
2. 安装/重装 `ros-jazzy-eiquadprog`。
3. `ldconfig` 后用 `ldd` 验证。

```bash
apt-cache policy "ros-${ROS_DISTRO}-eiquadprog"
sudo apt install --reinstall "ros-${ROS_DISTRO}-pinocchio" "ros-${ROS_DISTRO}-eiquadprog"
sudo ldconfig
```

若处理后又变成 Pinocchio 精确版本缺失，说明 eiquadprog 已解决，需单独处理 Pinocchio ABI（见 2.1）。

**证据**：公开文档、实机验证。

---

### 2.3 Thor/Jazzy 缺 libnppicc.so.13

**症状**：四目 quickview `exit code 127`，`ldd` 显示 `libnppicc.so.13 => not found`。

**先确认版本**

```bash
dpkg --print-architecture
dpkg-query -W kernelmind-apex
cat /etc/nv_tegra_release 2>/dev/null || true
apt-cache policy libnpp-13-0 libnpp-dev-13-0
find /usr -name 'libnppicc.so*' 2>/dev/null
```

**处理方向**

- Pro `v1.0.8.4pro` 的 Thor/Jazzy 目标包设计为随包携带所需 NPP 运行库。
- 该版本仍缺库时，先核对实际安装版本、包完整性、是否仍有旧进程，**不要先改系统 CUDA 源**。
- 旧版本需要系统 NPP 时，候选必须是 arm64 / Jetson 源。

```bash
sudo apt install libnpp-13-0 libnpp-dev-13-0
sudo ldconfig
```

**错误方向**：添加 Ubuntu x86_64 CUDA 源（见 2.4）。

**证据**：实机验证、公开文档。

---

### 2.4 arm64 误接 x86 CUDA 源

**症状**

- apt 计划安装 `:amd64` 的 CUDA/NPP，并移除 JetPack/L4T 元包。
- 随后 `dpkg` 报 `package architecture (amd64) does not match system (arm64)`。

**机制**：添加了 `ubuntu2404/x86_64` NVIDIA 仓库。apt 在解包前可能已执行冲突包移除，“安装失败”不代表系统完全没变化。

**处理原则**

1. 立即停止，**不要** `apt autoremove`。
2. 禁用错误源，清理缓存，恢复 dpkg 一致性。
3. 启用 Jetson 对应 arm64 源。
4. 按 apt 历史日志恢复被移除的 JetPack/L4T/CUDA 组件和正确 NPP。

**证据**：实机验证、公开文档。

---

### 2.5 切 Cyclone DDS 后 Backend 崩溃 / 上位机连不上

**症状**

- `/etc/apex/apex.env` 中 `APEX_DDS=cyclone`。
- `apex-backend.service` 反复崩溃重启（曾见 `NRestarts=519`）。
- `8080` 无监听，上位机连不上。

**根因（已确认）**

目标机没有安装 Cyclone DDS 的 ROS RMW 库，但配置已切到 cyclone。journal 首条错误：

```text
[rcl]: Error getting RMW implementation identifier / RMW implementation not installed
(expected identifier of 'rmw_cyclonedds_cpp') ... librmw_cyclonedds_cpp.so: cannot open shared object file
```

**检查**

```bash
grep -E '^APEX_DDS=' /etc/apex/apex.env
apt-cache policy ros-humble-rmw-cyclonedds-cpp
ros2 pkg prefix rmw_cyclonedds_cpp
journalctl -u apex-backend.service -n 100 --no-pager | head -40
ss -ltnp | grep 8080
```

**修复（需授权）**

```bash
sudo apt-get update
sudo apt-get install -y ros-humble-rmw-cyclonedds-cpp
sudo systemctl restart apex-backend
```

验证：

1. `ros2 pkg prefix rmw_cyclonedds_cpp` 正常返回；
2. `apex-backend` active/running，journal 无 RMW 错误；
3. `ss -ltnp | grep 8080` 有监听；
4. `ros2 node list` / `ros2 topic list` 正常；
5. 上位机可连接。

回退：任一验证失败，改回 `APEX_DDS=fastdds` 并重启（需再次授权）。

**版本边界**：1.0.7.79o 的安装器允许选择 cyclone，但依赖里没有该 RMW 包，手改配置和重装重选都不会自动安装。

**证据**：已确认（实机案例 2026-11-26）。

---

### 2.6 Pro 1.0.8.4pro 升级后的变化与排查

当前 Pro `v1.0.8.4pro` 的支持要点：

- 机型名改为 `pro_<arm>_<base>`。
- 支架尺寸进入 Teleop/QP 模型。
- 所有 Pro 臂型有 `position_scale`，默认 1.1；增量遥操仍是默认。
- 新增 X/Y/A/B 按键状态接口。
- 增加 VLA 与 VR 人工接管。
- Backend 采用随包离线镜像和安装时 smoke test。
- GMSL 组件更新，相机稳定性和 Thor CUDA 运行库交付有变化。

升级后出现模型姿态、末端偏差、Home/IK 异常时，**先查旧机型命名和支架尺寸**；Backend 问题先查宿主服务和容器健康，不直接进入容器改文件。

**证据**：实现确认。

---

## 3. ROS 图、IP 与网络

### 3.1 服务启动但 ROS Topic 全空

**高频原因**

- 没有加载统一环境。
- `ROS_DOMAIN_ID` 不一致。
- `ROS_LOCALHOST_ONLY=1`。
- RMW 不一致。
- 模块实际未启动。
- 查看了错误的命名空间。

**检查**

```bash
source /etc/apex/apex_ros_env.sh
echo "ROS_DOMAIN_ID=$ROS_DOMAIN_ID"
echo "ROS_LOCALHOST_ONLY=${ROS_LOCALHOST_ONLY:-unset}"
echo "RMW_IMPLEMENTATION=${RMW_IMPLEMENTATION:-unset}"
ros2 daemon stop >/dev/null 2>&1 || true
timeout 8 ros2 node list --no-daemon | sort
timeout 8 ros2 topic list -t --no-daemon | sort
```

**判定顺序**

环境文件 → ROS_DISTRO → Domain → RMW → localhost/discovery → 模块进程 → 命名空间。

`ROS_LOCALHOST_ONLY is deprecated but still honored` 是警告，不会单独导致节点退出；但若为 `1`，跨主机发现会被限制。

**证据**：历史经验。

---

### 3.2 机器人 IP 与 SDK 连接

`robot_ip` 应是机器人/运动控制器实际地址，不是主控自己的地址；两端需可路由，广播/配置网段一致。

```bash
grep -E '^(APEX_ROBOT_IP|ROBOT_IP|APEX_ROBOT_MODEL)=' /etc/apex/apex.env 2>/dev/null || true
ip -brief address
ip route
ros2 topic echo /tj/info/robot_info --once 2>/dev/null || ros2 topic echo /info/robot_info --once
ros2 topic echo /tj/info/robot_state --once 2>/dev/null || ros2 topic echo /info/robot_state --once
ros2 topic echo /tj/info/joint_feedback --once 2>/dev/null || ros2 topic echo /info/joint_feedback --once
```

**判定**

| 观察 | 可能原因 |
|---|---|
| 无 RobotInfo | Robot 未启动、环境/Domain/命名空间错误，或节点启动即退出 |
| 有 RobotInfo 无 Jointfeedback | SDK 与控制器通信异常、机器人未上电、版本/模式不匹配 |
| 先 `Robot connection lost` 后 `Robot is ready` 且能遥操 | 前一段是启动期/短时掉线记录；关注是否反复出现并伴随下使能 |

修改 IP 仍失败时，检查：配置是否是服务实际读取的文件、改后是否重启 Robot、主控网卡掩码/路由、物理链路、目标地址冲突。

**证据**：实现确认、历史经验。

---

### 3.3 头显 TCP 在线但 UDP 无数据（“连接但不动”）

**含义**：头显 TCP 会话/心跳正常，但 VR 姿态流没有转成 ROS 话题。夹爪能动不代表 Teleop 全链路正常——夹爪可绕过 IK/QP。

**检查**

```bash
source /etc/apex/apex_ros_env.sh
ros2 topic info -v /tj/info/vr_connected --no-daemon 2>/dev/null || true
ros2 topic info -v /tj/control/target_poseL --no-daemon 2>/dev/null || true
ros2 topic info -v /tj/control/enableL --no-daemon 2>/dev/null || true
ros2 topic echo /tj/info/vr_connected --once 2>/dev/null || true
timeout 8 ros2 topic echo /tj/control/target_poseL --once 2>/dev/null || true
ss -lunp | grep -E ':900[0-9]\b' || true
ss -ltnp | grep -E ':9010\b' || true
```

让测试人员移动手柄并按使能，观察：

| 观察 | 判断 |
|---|---|
| 全无发布者 | Teleop/头显接收节点未启动或命名空间不符 |
| 有发布者无消息 | 头显网络、应用、端口、TCP 门控或数据解析 |
| 位姿变化但 enable 不变 | 按键映射/手柄输入问题 |
| 输入正常但 IK 请求无数据 | Teleop 安全门控、坐标/TF、状态或进程异常 |

**补充**

- Skye 某些版本不以 TCP 状态门控，不能只看 `vr_connected`；目标位姿和 enable 更关键。
- `controller_udp connect failed` 重点查：控制器网卡地址、广播地址、头显是否同网段、端口占用、防火墙、APK 是否进入运行界面、是否要求 TCP 9010 会话。
- 现场可用 `tcpdump` 确认 UDP 9000/9001/9004 是否真的收到头显包（需授权）。

**证据**：实现确认、历史经验。

---

### 3.4 只在 7 网段可遥操

**典型原因**：配置写死广播地址、Host IP、路由或防火墙规则，而不是“网段数字不支持”。

对比三个网段的网卡地址/掩码、广播、头显目标地址、监听端口和实际 UDP 包。配置必须随现场子网计算，不能照抄 `x.x.7.255`。

**证据**：历史问题模式。

---

## 4. 遥操与控制链

### 4.1 双臂控制链分层定位

```bash
source /etc/apex/apex_ros_env.sh
for t in \
  /tj/control/target_poseL \
  /tj/control/enableL \
  /tj/control/ik_request/vr \
  /tj/control/teleop/ik_request \
  /tj/control/ik_request \
  /tj/control/qp_controller/joint_cmd_A \
  /tj/control/joint_cmd_A \
  /tj/info/joint_feedback; do
  echo "===== $t ====="
  ros2 topic info -v "$t" --no-daemon 2>/dev/null | sed -n '1,30p' || true
done

ros2 topic echo /tj/control/input_mode --once 2>/dev/null || true
ros2 topic echo /tj/info/robot_state --once 2>/dev/null || true
```

**链路定位**

| 观察 | 结论 |
|---|---|
| `target_pose` / `enable` 有数据 | 头显输入正常 |
| Pro 看 `ik_request/vr`，Gento 看 `teleop/ik_request`；无数据 | Teleop / Motion 门控异常 |
| 仲裁后的 `ik_request` 无数据 | IK 来源未选对 |
| QP 输出无数据 | Ready/Home、模型、Pinocchio/eiquadprog、机器人反馈、任务有效性或 QP 状态 |
| QP 有输出、最终 `joint_cmd` 无数据 | Joint 输入源或 Mux |
| 最终命令有数据、反馈不动 | Robot/SDK、控制模式、使能、机械臂控制器或硬件 |

只有一侧不动时，对比左右 target、enable、QP 输出、最终命令和关节反馈，**不要先改全局参数**。

**证据**：实现确认、历史经验。

---

### 4.2 松开侧键后仍在动

**先区分三种情况**

1. **门控失效**：`enable=false` 后最终命令仍在更新。
2. **命令欠账**：门控已停，但松开瞬间“命令 − 实际关节”差值大，臂要追完最后一条命令。
3. **目标本身在走**：手端输入已静止，QP 目标仍继续移动。

**判定方法**

- 同时记录 `/tj/control/enableL/R`、`/tj/control/joint_cmd_A/B`、`/tj/info/joint_feedback`、`input_mode`。
- 计算：松键时刻、命令停止时间、反馈停止时间、松开瞬间命令与反馈差值。

**实机数据（1084pro 案例）**

- `enableR` 变 false 后 `joint_cmd_B` 在 **0–4 ms** 内停止 → 门控本身正常。
- 松开瞬间命令比实际关节超前 **0.18–0.32 rad**；臂继续走约 **10–12 cm / 0.2 s**。
- QP 日志每次按键出现 `Ramping joint command output for 0.500s: Right hand teleop re-engaged`。
- QP 500 Hz，机器人节点 200 Hz（mode 3），命令→关节跟随延迟约 **0.10–0.13 s**。
- 现场 load average **24.11**（12 核 Orin），VR 输入被饿到 7 Hz；客户降低 CPU 占用后恢复正常。

**处理方向**

1. 先看现场 CPU/load 和 `top`，排查 ToDesk、UI、录包、backend 等抢占。
2. 再查 QP 重入 ramp 和命令/反馈欠账。
3. 不把问题直接归因于侧键门控或 DDS。
4. 复现包必须包含 `enable`、`target_pose`、`joint_cmd`、`joint_feedback`、`input_mode`、`ik_request_mux/active_source`。

**证据**：实机验证、已确认（2026-11-24 案例）。

---

### 4.3 手不动，机械臂自己动

**典型现象**

手端 `ik_request.right_hand_pose` 位置/姿态基本静止时，`joint_cmd` / QP 输出仍持续移动。

**排查**

1. 确认 `input_mode=1`（teleop）、`ik_request_mux/active_source=1`（VR）。
2. 检查是否有其他输入源（VLA、replay、Custom）在竞争。
3. 查 QP 日志是否出现 `Ramping joint command output ... teleop re-engaged`。
4. 对比手端输入、IK 请求、QP 输出、最终命令四者时间戳。

**判定**

- 手端静止而 QP 目标仍移动 → 异常，需 QP debug（q/target/feedback sync/mux source）。
- 用户长按菜单/圆圈重置后虚拟定位远跳 → 检查重定位锚点与增量限幅。

**证据**：实机观察。

---

### 4.4 手柄方向前后/左右交换

**原因**：坐标系、头显重定位、初始锚点或追踪原点异常。

**处理**

- **不要**通过交换机器人关节方向临时修复。
- 复现时同时保存：头显姿态、目标位姿、映射后 EEF 命令、重置操作时间。
- 确认是输入坐标变化，还是 Retargeting 变换变化。

**证据**：历史问题模式。

---

### 4.5 手柄离开视野或重定位后目标跳变

追踪重新获取时，两次位姿可能不连续；直接作为绝对/增量目标可能产生速度和加速度突变。

**检查**

- `available` / `valid` 标志。
- 重新锚定逻辑。
- 速度/增量限幅。
- 安全门控和重定位按键行为。

用户长按菜单/圆圈重置后虚拟定位远跳属于同类高风险问题，应保留操作时刻和前后位姿数据。

**证据**：实现机制、历史问题模式。

---

### 4.6 Gento 举手、前倾或双臂伸展时 BODY 抖动

**常见原因**

- 全身任务冲突。
- 接近奇异位形。
- 身体/末端任务权重竞争。
- 关节限位。
- 目标不连续或模型/支架参数不匹配。

**排查顺序**

1. 切到“仅双臂”与“全身”对比。
2. 观察碰撞状态、IK 请求、QP 输出和 BODY 命令。
3. 检查模型/支架参数。

**不要**第一步就增大 Kp 或提高频率。

**证据**：实现机制、历史问题模式。

---

### 4.7 需要 Standby/SetMode 才能控制

说明头显输入可能存在，但 Robot Ready、阻抗模式、状态机或控制源未完成。

**检查**

- `robot_state` 与 mode 反馈。
- 启动时序。
- 服务返回。

**注意**：每次都需要额外点击才能恢复时，应采集启动时序和服务返回，不能把重复操作当作正常流程。

**证据**：历史问题模式。

---

### 4.8 非打包姿态执行 Home 发生碰撞

Home 是轨迹/关节目标动作，**不保证**从任意初始姿态都无碰撞。

**高风险场景**：出厂打包姿态、支架或末端不同、当前关节离 Home 较远。

**执行前确认**

- 当前姿态。
- 机型/支架。
- 规划起点。
- 周围空间。

必要时先用批准的 MoveJ/中间安全点。客户现场不能在未知姿态反复点击 Home 试错。

**证据**：历史问题模式、安全边界。

---

### 4.9 Custom/User 接口不执行

**必须同时满足**

- Robot Ready。
- 正确控制模式。
- 必要时完成 Home。
- Input 为 Custom/User。
- 完整左右/BODY/HEAD 命令符合机型。
- 时间戳新鲜。
- 目标连续且在限位内。

```bash
ros2 topic info -v /tj/control/user/joint_cmd_A --no-daemon
ros2 topic echo /tj/control/input_mode --once
ros2 topic echo /tj/info/joint_cmd_mux/active_source --once 2>/dev/null || true
ros2 topic echo /tj/info/robot_state --once
```

只发布 User Topic 而 Input 仍是 None/Teleop 时不执行，是正常设计。

**证据**：实现确认。

---

### 4.10 脚踏/使能延迟、松开后仍在控制

**症状**：前几次踩踏无反应、输入模式延迟切换、松开后 `enable` 仍为 true、远程桌面下感知到明显延迟。

**排查**

同时记录：

- `/tj/control/footkey`
- 左右 `enable`
- `input_mode`
- 最终命令时间戳

**优先区分**

1. USB/脚踏硬件抖动。
2. 输入节点阻塞。
3. 网络/远程桌面显示延迟。
4. ROS 发布延迟。
5. 模式仲裁延迟。

**安全要求**：只要松开后最终命令继续更新，立即停止遥操，按控制链排查；不能归因于界面刷新慢。

**证据**：历史问题模式。

---

## 5. 夹爪与 Tool

### 5.1 vcan 不存在

**症状**：DM 驱动绑定 `vcan0/vcan1` 报 `Errno 19 No such device`。

**机制**

完整 Apex 中，vcan 是 Robot/SDK/末端板透传的软件端点。Robot 未启动、透传未建立，或客户根本未使用 Apex/SDK 时，驱动无法绑定/通信。

**边界**

- 创建空 vcan 只能让 socket bind 成功，**无法连接外部夹爪**。
- 只购买机械臂和末端板的客户，需要硬件接口说明、末端板通信/透传协议、CAN ID/波特率/帧格式和自己的桥接实现。

**证据**：实现确认、公开文档。

---

### 5.2 夹爪疯狂开合或抖动

**先录包，不要只看视频。**

录包至少包含：控制值、反馈、错误/状态、发布者信息，最好同步原始 CAN。没有命令数据无法判断是上游下发还是下游自主异常。

**优先排查**

1. 多个发布者或 Tool/手动驱动并发。
2. 上游目标快速跳变或头显输入噪声。
3. 目标频率高但不稳定，Linux 调度造成间隔抖动。
4. Kp/Kd、阻尼、限位附近饱和或目标尺度不合适。
5. CAN 丢帧、供电压降、末端板/线束。
6. 电机或机械结构。

**证据**：实机分析。

---

### 5.3 设 1000 Hz，实际只有 315/800 Hz

完全可能。需区分：

1. 驱动内部循环频率。
2. ROS 控制 Topic 的上游发布频率。
3. ROS 反馈定时器频率。
4. CAN 实际收发频率。
5. DDS 订阅端实际接收频率。

Linux 调度、Python、DDS、CPU、同机相机/录包、CAN 带宽和消息处理都会造成差异。

**建议**：以 200 Hz 作为夹爪 ROS 层保守基线，在满负载下测 120 秒，再逐级提高；不要用内部 1000 Hz 标称代替 ROS 验收。

**证据**：实现确认、历史经验。

---

### 5.4 Tool 停止时 KeyboardInterrupt / exit -2

如果日志顺序是：服务停止 → 节点收到 `KeyboardInterrupt` → `process has died exit code -2` → 服务 Deactivated/Stopped，这通常是**正常 SIGINT 停止过程**。

后续重启出现 `Motors enabled` 和 `Waiting joint states`，表示新进程已启动。

判断重点：停止之前为何触发、重启后是否有持续错误。

**证据**：实机验证。

---

### 5.5 DM/ZY 夹爪不动：分层排查

```bash
source /etc/apex/apex_ros_env.sh
systemctl is-active apex-robot.service apex-tool.service
grep '^APEX_TOOL_TYPE=' /etc/apex/apex.env 2>/dev/null || true
ip -details link show vcan0 2>/dev/null || true
ip -details link show vcan1 2>/dev/null || true
ros2 topic list -t --no-daemon | grep -E 'gripper|hand'
ros2 topic info -v /tj/control/gripperValueL --no-daemon 2>/dev/null || true
ros2 topic info -v /tj/info/gripper_feedback_L --no-daemon 2>/dev/null || true
journalctl -u apex-tool.service -b -n 200 --no-pager
```

| 观察 | 判断 |
|---|---|
| `sock.bind(... vcan0 ...) No such device` | 软件 CAN 端点不存在或 Robot 透传链未建立 |
| 控制 Topic 无发布者 | 头显/客户程序未发送 |
| 有发布者但 Tool 无订阅者 | Tool 未启动、类型错误、命名空间不一致 |
| Tool 订阅正常但无 CAN | vcan、Robot 末端透传、SDK 或末端板 |
| 有 CAN 命令无反馈 | 供电、线束、CAN ID、波特率、终端电阻、设备使能、反馈协议 |
| 一侧通电但不能使能，另一侧未上电 | 优先互换左右硬件/线束做隔离，检查末端板供电和左右通道，不要先调 Kp/Kd |
| 左右单独正常、同时抖动 | 电源压降、总线负载、重复驱动/发布者、两侧 ID、控制循环竞争 |

主动测试必须停止其他控制源，并按 ApexTool 安全测试流程执行。

**证据**：实现确认、公开文档。

---

## 6. 相机与视频

### 6.1 Camera 启动但没有 ROS 原始图

GMSL 视频主要可能走 H264/WebRTC，ROS 压缩图由配置决定。

没有 `/usb_cam_0/image_raw` 或 `/quad_tile/...` **不一定**说明视频链路故障。分别检查：

1. Argus 帧。
2. 编码。
3. WebRTC。
4. ROS 图像发布。

**证据**：实现确认、公开文档。

---

### 6.2 四宫格偶发黑屏

可能层级：

- 单路 GMSL/Argus 失帧。
- 采集进程卡死。
- H264 编码无输出。
- WebRTC 会话失效。
- 前端解码/渲染。

**要求**：黑屏发生时同时保存 Camera 日志、相机进程、视频 Topic/编码状态和客户端会话，不能只记录“重启后好了”。

反复需要断电恢复，更偏向驱动、供电、线缆或相机硬件。

**证据**：历史问题模式。

---

### 6.3 暖光下画面变绿 / 多相机色差

优先检查：白平衡、自动曝光、相机模组差异、通道配置、环境光谱。

通常是图像质量/ISP 问题，与 WebRTC 网络无直接因果。GMSL 组件已加入白平衡配置，但具体参数需在对应相机和光源下标定。

**证据**：实现确认、历史问题模式。

---

### 6.4 四路相机 ROS Topic 只有约 15 Hz

先确认控制器和相机版本。传感器、拼接 JPEG、H264/WebRTC 和 MCAP 落盘的帧率可能不同；Orin 与 Thor 的处理能力和交付配置也可能不同。

测量时确认：单一发布者、消息时间戳、分辨率、四路同步、CPU/GPU、磁盘负载。

**证据**：历史问题模式。

---

### 6.5 `argus_camera -d 0` core dump

1. 先排除 Apex Camera 或其他 Argus 客户端占用。
2. 再单独运行。
3. 仍崩溃时优先查驱动、GMSL 映射、相机硬件、传感器编号和 Argus 状态。

注意：重启 `nvargus-daemon` 会影响所有相机进程。

**证据**：历史经验。

---

### 6.6 相机链路分层排查

```bash
systemctl is-active apex-camera.service
ps -eo pid,etimes,cmd | grep -E '[a]rgus|[q]uad_csi|[w]ebrtc|[g]st-launch'
ls -l /dev/video* 2>/dev/null || true

source /etc/apex/apex_ros_env.sh 2>/dev/null || true
ros2 topic list -t --no-daemon | grep -Ei 'camera|image|compressed|quad|usb_cam' || true

journalctl -u apex-camera.service -b -n 240 --no-pager
```

**分层判断**

| 观察 | 方向 |
|---|---|
| Argus core dump / buffer timeout | 相机供电、线缆、GMSL 映射、驱动、相机编号、Argus 服务占用 |
| 相机进程和 H264 正常、WebRTC 信令失败 | 信令地址、端口、网络、客户端会话 |
| 信令成功但黑屏 | 编码输出、codec 协商、客户端 H264 解码、视频轨道 |
| ROS 图像 Topic 缺失但 WebRTC 正常 | 可能未启用 ROS 压缩图发布，不是相机必然故障 |
| WebRTC 正常但 ROS 录包无图 | 图像 Topic、相机录制开关、白名单 |

重新初始化前可先执行（会中断全部 Argus 客户端，现场确认后执行）：

```bash
sudo systemctl restart nvargus-daemon
sudo systemctl restart apex-camera.service
```

**证据**：实现确认、公开文档。

---

## 7. 录制与回放

### 7.1 有 MCAP 但无 metadata

常见于：未正常停止、断电、磁盘掉线、空间不足、Recorder 崩溃。

需保留**整个 bag 目录**、日志和存储状态。只拿单个 MCAP 可能无法完整恢复上下文。

```bash
find /media "$HOME" -maxdepth 5 -name metadata.yaml 2>/dev/null | tail -n 20
ros2 bag info <bag-directory>
df -h
```

**证据**：历史经验、公开文档。

---

### 7.2 白名单加入后仍录不到

**高频原因**

1. 源 Topic 不存在。
2. 写错 `/tj` 前缀。
3. 改了非运行配置。
4. Recorder 未重启。
5. 启动选择列表未选。
6. 消息 QoS 不匹配。

**关键原则**：白名单不会创建 Topic。

排查顺序：源 Topic 是否存在 → 是否有发布者和消息 → 运行时名称是否带 `/tj` → 对应白名单是否精确包含 → 改的是否为节点实际读取的配置 → 重启服务并短时录制验证。

**证据**：实现确认、公开文档。

---

### 7.3 回放卡顿、抽搐或漏夹爪

**卡顿可能来自**

- 录制时间戳不均。
- 回放节拍。
- 输入源切换。
- 命令平滑。
- 数据不完整。
- 系统负载。

**漏夹爪优先检查**

- 录制白名单。
- 实际夹爪 Topic 命名空间。
- 回放白名单/映射。
- Tool 是否启动。

应同时验证 bag 内确有控制 Topic，而不是只看回放动作。

**证据**：历史问题模式。

---

### 7.4 客户要 30 Hz，实际约 15 Hz

先区分：

1. 传感器采集。
2. 拼接/压缩 Topic。
3. WebRTC FPS。
4. Recorder 落盘 FPS。

检查单路/四路配置、编码负载、DDS、磁盘和录制白名单。不能用前端显示流畅度推断 ROS Topic 频率。

**证据**：历史问题模式。

---

## 8. 头显与底盘

### 8.1 X/Y/A/B Topic 有时不变化

**分层确认**

1. 头显端是否产生字段。
2. 网络包是否收到。
3. 主控是否解析。
4. ROS Joy/VrButtons 是否发布。

当前 Pro 新版已有合并的按键状态接口，但旧 APK、Gento 版本或企业版 Pico 可能使用不同字段/映射。

抓取时同时记录：APK、主控包版本、具体按下/松开时刻。

**证据**：实现确认、历史问题模式。

---

### 8.2 企业版 Pico 或安全边界影响遥操

企业版权限、系统按键、边界策略和应用签名可能与普通版不同。

长程底盘超出边界后失去追踪/控制时，需由头显产品策略与安全要求共同评估，**不能**简单建议永久关闭安全边界。

先确认：是应用未收到输入、追踪暂停，还是主控门控。

**证据**：历史问题模式。

---

### 8.3 底盘遥操停止有明显拖尾

对比原厂手柄与 Pico 输入，依次检查：

1. 摇杆死区/释放值。
2. UDP 更新。
3. 命令滤波/加速度限制。
4. 底盘控制器减速参数。
5. 超时。

**记录三个时间点**：松开摇杆 → 输入 Topic 归零 → 底盘命令归零 → 实际速度归零。

**证据**：历史问题模式。

---

### 8.4 底盘 Ready 确认

确认底盘支持条件、只读状态和失联停止预期。

**证据**：公开文档。

---

## 9. 实机案例摘要

### 9.1 1084pro：遥操卡顿 / 松侧键仍动 / 手不动臂后侧动

**现场**：Pro，Orin arm64，Ubuntu 22.04.5，`kernelmind-apex 1.0.8.4pro`，`pro_m6s_696_new`，`ROS_DOMAIN_ID=24`；`apexteleop 1.0.42`、`gento-apex-tool 1.0.7.81`、`marvin-sdk 100343014`、APK `1.1.0.2_ovr_261018`。

**结论**：客户解决现场 CPU 占用后恢复正常，案例结项。

**关键证据**

| 层级 | 观察 | 判定 |
|---|---|---|
| 侧键/门控 | `enableR=false` 后 `joint_cmd_B` 2–4 ms 停止 | 正常 |
| QP 重入 ramp | 每次按键 `Ramping ... 0.500s`；按键 0.19/0.43 s 短于 ramp | 放大松键残余 |
| QP 目标 | 手端静止时 QP 输出/目标仍移动 | 异常，需 QP debug |
| 控制环 | QP 500 Hz，机器人节点 200 Hz、mode 3 | 放大跟随滞后 |
| DDS | Fast DDS 与 Cyclone 都复现；无 IKRequest 超时 | 非本次主因 |
| CPU | load 24.11 / 12 核；ToDesk+UI+backend+录包抢占 | **现场主导触发因素** |

**复现包必须包含**：`joint_cmd_B`、`enableR`、`target_poseR`、`joint_feedback`、`input_mode`、`ik_request_mux/active_source`。

**后续产品改进建议（未执行）**：QP 重入时从当前位姿到当前输入目标起坡；松键增加停止 ramp；评估 200 Hz 控制环与 500 Hz QP 的匹配。

---

### 9.2 1.0.7.79o：切 Cyclone 后 Backend 异常 / 上位机连不上

**现场**：`kernelmind-apex 1.0.7.79o`，arm64，Ubuntu 22.04.5，ROS Humble，`ROS_DOMAIN_ID=24`；`apexteleop 1.0.39`、`kernelmind-apex-tool 1.0.7.74`、`marvin-sdk 100343014`。

**根因（已确认）**：`APEX_DDS=cyclone`，但 `ros-humble-rmw-cyclonedds-cpp` 未安装。Backend 因 RMW 缺失崩溃重启（`NRestarts=519`），8080 无监听，上位机连不上。

**修复**：安装 `ros-humble-rmw-cyclonedds-cpp` → 重启 `apex-backend` → 验证 RMW/8080/ROS 图/上位机。

**回退**：任一验证失败，改回 `APEX_DDS=fastdds` 并重启（需再次授权）。

**第二阶段**：DDS 修复后遥操仍不动，检查发现头显 TCP 在线但 UDP 姿态流为零；后续按规范操作（松开再按、双手同时挂钩）后恢复，与 Cyclone DDS 无因果关系。

**产品建议（未执行）**：切换 DDS 前预检 `rmw_cyclonedds_cpp` 可加载，或把该包加入依赖/推荐。

---

## 10. 需求 vs 故障边界

以下常被当作故障，但可能是版本能力或新增需求：

- 自定义手柄按键。
- 保存多名操作者的比例 profile。
- 无限同步距离。
- 双 Tracker。
- 外部 IKRequest。
- 非 Apex 自定义夹爪。
- 底盘新映射。
- 企业版 Pico 行为。

支持人员应先确认当前公开接口和交付范围，再登记需求；**不得**通过修改内部 Topic 或绕过安全门控临时实现。

---

## 11. 接口与版本类高频问答（附录）

| 问题 | 回答要点 | 证据 |
|---|---|---|
| VLA 动作请求返回成功，手臂没动？ | 区分请求受理、源授权和实际反馈；给只读检查 | 公开文档 |
| VLA Joint / EEF Absolute / Delta 用哪个？ | 按当前合同说明入口、坐标、单位和示例 | 公开文档 |
| SDK 4.7.1 与当前 Runtime 兼容吗？ | 区分构建 SDK、现场 SDK/ABI 和 Runtime | 版本矩阵 |
| Camera 在 Orin 和 Thor 能用同一个包吗？ | 核对独立 Camera 版本、平台/BSP 与 ROS 条件 | 版本矩阵 |
| Core 升级后 Tool 起不来？ | 核对独立 Tool 版本、Core 组合及适配 | 历史案例（有条件参考） |
| Backend healthy 但 Robot 模块停止？ | 分开 Backend 健康和 Robot 生命周期 | 实现确认 |
| 模块启动报 422？ | 用当前 API 公开错误码或诊断 ID 查询 | 公开文档 |
| 有录制目录，MCAP 怎么判断完整？ | 看计数、结束状态、metadata 和 `ros2 bag info` | 公开文档 |
| 旧 Bag 能在新版回放吗？ | 按验证过的组合说明格式、预定位和运动前置 | 公开文档 |
| 回放肘部姿态与录制不同，RC5 解决了吗？ | 查实际版本；有修复验收证据才声明解决 | 待验证 |
| 615 / 696 / 750 的限位能互用吗？ | 精确 profile + 模型来源，禁止推算 | 版本矩阵 |
| 接口里的关节角是 rad 还是度？ | 按具体接口、字段及版本给单位 | 公开文档 |
| 升级失败后怎么确认已恢复？ | 分别看 dpkg 与 active release，再查健康 | 失败恢复 SOP |
| 升级后能直接降级吗？ | 核对支持矩阵、备份、旧包身份和数据相容；未验组合不给步骤 | 公开文档 |
| 卸载 Core 会保留配置和录制吗？ | 按维护合同说明范围和前置备份 | 公开文档 |
| 两个 Core 包名一样，源码版本一样吗？ | 看安装版本、架构、active manifest 和构建身份 | 实现确认 |

---

## 12. 现场安全与授权清单

### 任何主动动作前

- 工作区无人、无障碍。
- 急停可触及。
- 机械臂和夹爪只保留一个控制源。
- 从低幅、单次指令开始。
- 首次排障优先只读检查。

### 需要单独授权

- 机器人使能、Home、MoveJ、遥操运动、标定。
- 修改配置、重启服务、安装/卸载包。
- 改网络、改 ROS domain、任何 `sudo` 写操作。
- 抓包、strace、perf、gdb、内核参数调整。

### 绝不默认执行

- 清除错误、恢复出厂。
- 绕过安全门控。
- 把客户数据上传外部服务。
- 在客户机器保存密码、token、私钥或长期后门。


---

## 13. 天机 SDK / Skye MIT 相关

以下为天机 FX/Gento SDK 支持资料，放在本目录便于统一检索：

- [普通 MIT 与 User MIT 的区别](mit-vs-user-mit.md)
- [天机 SDK 工具负载参数读写最小方案](tool-payload-read-write.md)
- [力传感器清零（EtherCAT SDO）](force-sensor-zero.md)
- [Skye MIT 完整教程](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/SKYE_MIT/SKYE_MIT_TUTORIAL.md)
- [Skye MIT Q&A](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/SKYE_MIT/SKYE_MIT_FAQ.md)
- [Skye MIT 示例代码](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/SKYE_MIT/example_skye_mit.py)

---

> 本文件整理自售后知识包；如现场版本与本文行为不符，以目标机 `dpkg`、日志和 topic 数据为准。
