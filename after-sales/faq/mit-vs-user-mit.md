# 天机 Skye：普通 MIT 与 User MIT 的区别

> 适用：FX/Gento L1 SDK 4.7.x（0407 版本），Gento Skye
>
> 结论：**普通 MIT 和 User MIT 是两个不同的控制器状态，不是同一个算法换了个入口。**
> 普通 MIT 只给 K/D，SDK 自动补当前位姿、零速度、重力力矩；User MIT 的 `pos/vel/tor/K/D` 全部由用户提供，SDK 不补。

配套教程：

- [SKYE_MIT_TUTORIAL.md](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/SKYE_MIT/SKYE_MIT_TUTORIAL.md)
- [SKYE_MIT_FAQ.md](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/SKYE_MIT/SKYE_MIT_FAQ.md)
- [example_skye_mit.py](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/SKYE_MIT/example_skye_mit.py)

---

## 1. 核心区别

| 项目 | 普通 MIT | User MIT |
|---|---|---|
| Python 接口 | `switch_to_mit_mode(arm, timeout, K, D)` | `switch_to_user_mit_mode(arm, timeout, pos, vel, tor, K, D)` |
| L1 状态 | `FX_STATE_MIT = 12` | `FX_STATE_USER_MIT = 13` |
| 控制器状态字 | `ARM_STATE_MIT = 4` | `ARM_STATE_USER_MIT = 5` |
| 进入时 `q_des` | SDK 自动取当前关节位置 | 用户传入 |
| 进入时 `qdot_des` | SDK 自动填 0 | 用户传入 |
| 进入时 `tau_ff` | SDK 自动填当前重力补偿力矩 | 用户传入 |
| 控制器过渡状态 | `TRANS_TO_MIT (104)` | `TRANS_TO_USER_MIT (105)` |
| 定位 | 控制器托底，适合快速进入/保持 | 用户全权负责，适合自定义 MIT 律 |

源码依据：

- 普通 MIT 进入时，SDK 内部执行 `pos_cmd = 当前关节位置`、`vel_cmd = 0`、`tor_cmd = 当前重力补偿力矩`，见 `C_SDK/L1Robot/L1Robot.cpp:4413-4421`（ARM0）和 `4437-4445`（ARM1）。
- User MIT 进入时，直接使用调用者传入的 `pos/vel/tor`，见 `L1Robot.cpp:4577`（ARM0）和 `4593`（ARM1）。
- 两边运行期最终都发同一个 `UDP_ARMx_SP_CmdMIT` 包，35 个 float：`pos[7] + vel[7] + tor[7] + k[7] + d[7]`，见 `C_SDK/L0Control/RobotCtrl.cpp:3161-3172`。

---

## 2. 为什么同样的参数，User MIT 会掉

关键认知：

> 接口能接收同样的参数，不等于控制器在两种状态下按同样方式解释这些参数。

- SDK 两边发的包是一样的，差异在控制器状态字 4 / 5；
- 普通 MIT 状态里，控制器还有一层内部补偿/处理，进入时还会自动填当前位姿、零速度、重力力矩；
- User MIT 状态里，控制器把这组参数当成“用户自己算好的 MIT 指令”，不再帮忙补重力/PD；
- 同样的数字，在两种状态下产生的关节力矩不同，所以普通 MIT 能撑住，User MIT 会掉。

尤其是：

> 在普通 MIT 下调用 `runtime_set_joint_mit_cmd` 传 User MIT 的 5 组参数，只是在“普通 MIT 状态”下更新参考，**不会把状态变成 User MIT**。

状态由 `switch_to_mit_mode` / `switch_to_user_mit_mode` 决定，不由传参格式决定。

---

## 3. User MIT 的正确切入方式

```python
q0    = 当前关节位置
tau_g = 当前重力补偿力矩

robot.switch_to_user_mit_mode(
    arm, 3000,
    q0, [0.0] * 7, tau_g,
    K_ENTRY, D_ENTRY
)

while running:
    tau_g = 重新读取当前重力补偿力矩
    robot.runtime_set_joint_mit_cmd(
        arm, q_des, qdot_des, tau_g, K, D
    )
    time.sleep(0.002)
```

要点：

1. `pos` 用切换瞬间的反馈位置；
2. `vel` 全 0；
3. `tor` 用切换瞬间的重力补偿力矩；
4. K/D 先给小值，再在 1 s 内线性爬升；
5. 每 2 ms 更新一次，超过约 10 ms 没更新控制器会原地保持。

如果要在重力上叠加外力/阻抗力矩：

```python
tor_cmd = tau_g + tau_extra
```

---

## 4. 现场排查顺序

如果已经确认 `tor` 传了重力、并且随姿态更新，User MIT 还是“直接就掉”，按下面顺序确认：

1. 是否直接复用了普通 MIT 的 K/D（不建议，需要重新整定）；
2. 普通 MIT 的内部补偿在 User MIT 里没有，同样的 K/D 是否足以单独撑住；
3. `tor` 的符号、单位、关节顺序是否与控制器一致（例如度 vs 弧度、力矩符号相反）；
4. 切入时 `pos` 是否是当前实际位置，`vel` 是否为 0；
5. `tor` 是否用的是进入瞬间的旧值，没有随姿态更新；
6. 掉的时候 `state.cur` 是否变成 `100 Error`、`state.err` / 伺服错误码是什么；
7. `fb_sensor` 实际关节力矩是否接近 0（指令没进驱动器）或方向相反（符号问题）。

---

## 5. 选型建议

| 需求 | 推荐 |
|---|---|
| 快速进入 MIT、保持当前姿态、不想自己算重力 | 普通 MIT |
| 外部控制器自己做 MIT 律、轨迹跟踪、阻抗/力控 | User MIT |
| 第一次上机验证 | 普通 MIT，低增益、小幅度 |
| 末端有负载 | 先设置好工具负载参数；User MIT 还要自己把重力前馈算对 |

---

## 6. 一句话给客户

> 普通 MIT 是“控制器托底的 MIT”，User MIT 是“用户全权负责的 MIT”。接口都能收同样的参数，但控制器对这两种状态的处理不一样，所以同样的参数不会得到同样的效果。
