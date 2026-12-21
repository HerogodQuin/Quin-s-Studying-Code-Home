# 力传感器清零（EtherCAT SDO）

适用：Gento / FX SDK **04 版本（0407 / 4.7.x）**，双/单臂机器人末端六维力传感器清零。

## 结论

FXPlatform 界面 **EtherCAT SDO → Write SDO** 中填入以下参数即可触发力传感器清零；SDK 对应接口为 `GentoRobot.config_sdo_write_int32()`。

| 字段 | 值 | 说明 |
|---|---|---|
| master | `0` / `1` | 0 = 左臂 (Arm0)，1 = 右臂 (Arm1) |
| slave | `8` | 两条臂相同 |
| index (hex) | `0x2021` | 两条臂相同 |
| subindex (hex) | `0x2E` | 两条臂相同 |
| 类型 | `int32` | 两条臂相同 |
| value | `0x100` | 清零指令，两条臂相同 |

```python
robot.config_sdo_write_int32(master, 8, "0x2021", "0x2E", 0x100)
```

## 脚本

已提供可直接运行的脚本（放在 SDK 示例仓库 `FT_ZERO/` 目录）：

- [zero_force_sensor.py](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/FT_ZERO/zero_force_sensor.py) — 连接控制器（默认 `6.6.7.190`），对指定臂下发清零 SDO
- [zero_force_sensor.sh](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/FT_ZERO/zero_force_sensor.sh) — 自动查找 Python 3 并调用上面的 py 文件
- [README](https://github.com/HerogodQuin/TJ_FX_ROBOT_CONTRL_SDK/blob/main/FT_ZERO/README.md)

用法：

```bash
# 双臂都清零（先 master 0 左臂，再 master 1 右臂）
./zero_force_sensor.sh
# 只清左臂 (master 0) / 只清右臂 (master 1)
./zero_force_sensor.sh 0        # 或 left
./zero_force_sensor.sh 1        # 或 right
# 指定控制器 IP
./zero_force_sensor.sh --ip 6.6.7.190
# 直接运行 Python
python zero_force_sensor.py 0
```

Windows 下用 Git Bash 运行 `.sh`，或直接运行 `python zero_force_sensor.py ...`。
SDK 不在默认路径时，设置环境变量 `GENTO_SDK_ROOT` 指向包含 `PYTHON_SDK/GentoRobot.py` 的目录。

## 输出与返回码

- 每条臂成功打印 `[OK] ...`；结束打印 `[DONE] Force sensor zeroing completed.`
- 退出码：`0` 全部成功；`1` 连接失败；`2` 至少一条臂写入失败。

## 注意

- 该操作只发送 SDO 清零指令，不下发任何运动指令，机械臂保持当前状态。
- 清零后传感器反馈（`ROBOT_RT.m_ARMS[i].m_ARM_OUT.m_ARM_FBK_Flange_FTSensor` / `flange_force`）的零点以当前受力为基准；清零时确保末端空载、无外力。
- 脚本已在 SDK 环境下做语法与加载检查，未对实机执行写入；首次运行请在末端空载、急停随手可及的情况下确认结果。
