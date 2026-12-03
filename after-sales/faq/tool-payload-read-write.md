# 天机 SDK 工具负载参数读写最小方案

> 适用：FX/Gento L1 SDK 4.7.x（0407 版本），Python `GentoRobot.py`
>
> 结论：**设置用 `runtime_set_tool_d()`，回读用 `get_sg_dict()["arms"][i]["set"]["tool_dyna"]`。不要读 `ROBOT_RT`。**

## 1. 最小可用代码

```python
import time
from PYTHON_SDK.GentoRobot import GentoRobot, FXObjType

robot = GentoRobot()
ret = robot.link(6, 6, 7, 190)
if ret < 0:
    raise SystemExit(f"link failed: {ret}")

# 10 个值：mass, com_x, com_y, com_z, Ixx, Ixy, Ixz, Iyy, Iyz, Izz
d = [1.5, 0.0, 0.0, 0.05, 0.01, 0.0, 0.0, 0.01, 0.0, 0.01]

# 设置 Arm0 负载（Arm1 用 FXObjType.OBJ_ARM1）
ret = robot.runtime_set_tool_d(FXObjType.OBJ_ARM0, d)
print("set ret:", ret)

# 回读：同一连接内，等待 1 个 SG 周期
time.sleep(0.05)
sg = robot.get_sg_dict()
arm0 = sg["arms"][0]["set"]
print("tool_dyna:", arm0["tool_dyna"])
print("set_tags[13]:", arm0["set_tags"][13])       # ToolD 的设置标志
print("update_tags[13]:", arm0["update_tags"][13])
```

如果还要设置 TCP 偏移：

```python
k = [0.0, 0.0, 0.10, 0.0, 0.0, 0.0]  # x, y, z, rx, ry, rz
robot.runtime_set_tool_kd(FXObjType.OBJ_ARM0, k, d)

# 如需同步主机侧 FK/IK：
robot.set_tool(0, robot.xyzabc2matrix(k))
```

## 2. 为什么这么读

| 数据 | 来源 | 说明 |
|---|---|---|
| 工具负载 | `ROBOT_SG.m_ARMS[i].m_ARM_SET.m_ARM_Ctrl_ToolDyna` | `runtime_set_tool_d()` 写入的同一份运行时参数；`get_sg_dict()` 即读它 |
| 工具 TCP | `ROBOT_SG.m_ARMS[i].m_ARM_SET.m_ARM_Ctrl_ToolKine` | 6 个值 |
| `ROBOT_RT` | 没有工具参数 | `get_rt_dict()` 读不到 |
| `USER_FBK_ARMx_INTERNAL_TOOL_D` | 另一路用户反馈源 | 需先配通道，不保证等于 runtime 设置 |

## 3. 常见“读到 0”的原因

1. 读了 `get_rt_dict()` / `ROBOT_RT`：RT 里没有 `m_ARM_SET`。
2. 读了另一条臂：Arm0 是左臂、Arm1 是右臂。
3. 设置后没有在同一连接内回读；`runtime_set_tool_d()` 不持久化，重连/重启后需重新下发。
4. 只调了 `set_tool()`：它只改主机侧运动学，不改控制器重力模型。
5. 用 `USER_FBK_*_INTERNAL_TOOL_D` 验证 `runtime_set_tool_d()`：两者不保证同步。
6. 官方 UI 的工具输入框只在连接时刷新一次（`refresh_params_from_realtime_data()`），设置后不会自动更新，看到的 0 可能是 UI 缓存。

## 4. 判定设置是否生效

| 现象 | 结论 |
|---|---|
| `tool_dyna` 变成设置值 | 设置成功，读 SG 正确 |
| 值不变但 `set_tags[13]` / `update_tags[13]` 置 1 | 控制器已处理，但 SG 未回显数值，按 CT 固件回显问题处理 |
| 值和 tag 都不变 | 命令未落到该臂：检查臂号、连接状态、是否在运动/拖动中设置 |
| 拆掉夹爪后上飘但 `tool_dyna = 0` | 末端质量可能已包含在 `robot.ini` 的 L6/末端连杆 `DYNAMIC` 中，不代表工具参数被设置 |

## 5. C 接口对应

```c
double d[10] = {1.5, 0.0, 0.0, 0.05, 0.01, 0.0, 0.0, 0.01, 0.0, 0.01};
FX_L1_Runtime_SetToolD(1, FX_OBJ_ARM0, d);

const ROBOT_SG *sg = FX_L1_Fbk_GetSG();
// sg->m_ARMS[0].m_ARM_SET.m_ARM_Ctrl_ToolDyna[0..9]
// sg->m_ARMS[0].m_ARM_SET.m_ARM_SET_SetTag[13]
```

也可通过用户数据采集注册同一字段：

```c
FX_L1_Fbk_ResetUserDataSet();
FX_L1_Fbk_RegisterUserDataSet(
    "ROBOT_SG.m_ARMS[0].m_ARM_SET.m_ARM_Ctrl_ToolDyna", FX_float, 0, 10);
FX_L1_Fbk_CheckUserDataSet(sizeof(float) * 10);

float tool_d[10];
FX_L1_Fbk_GetUserData(tool_d);
```

## 6. 参考

- Python：`PYTHON_SDK/GentoRobot.py` 的 `runtime_set_tool_d()`、`get_sg_dict()`
- C：`FX_L1_Runtime_SetToolD()`、`FX_L1_Fbk_GetSG()`
- 字段：`C_SDK/Common/FXCommon.h` 的 `m_ARM_Ctrl_ToolDyna[10]`
- 可注册采样路径：`C_SDK/L1Robot/SampleOffsetTable.h` 的 `ROBOT_SG.m_ARMS[0].m_ARM_SET.m_ARM_Ctrl_ToolDyna`
- ToolD 对应 `settag[13]`：`C_SDK/L0Control/UdpCommon.h`
