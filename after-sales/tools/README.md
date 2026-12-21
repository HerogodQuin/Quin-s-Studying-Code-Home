# 售后工具

## set_tool_dynamics.sh

适用：Apex **1.1.7.2 之前**的版本（该版本起请直接在 ApexTeleop 配置页面修改 tool 参数）。

用途：按机型自动修改 `marvin_ros_control` 的 `robot_param_*.yaml` 中 `left_tool` / `right_tool` 动力学参数。

支持的旧版文件：

- 旧版 Gento：`robot_param_luna.yaml` / `robot_param_max.yaml` / `robot_param_skye.yaml`
- 旧版 Pro：`robot_param_common.yaml` / `robot_param_m6.yaml` / `robot_param_m3.yaml`
- 自动探测 `marvin_ros_control` 或 `marvin_ros2_control` 的配置目录

用法：

```bash
sudo bash set_tool_dynamics.sh --model luna --same "v1,...,v10" --dry-run
sudo bash set_tool_dynamics.sh --model luna --same "v1,...,v10" --restart
```

说明：

- 10 个值按该版本现有 YAML 的顺序传入，第 1 个是质量；不同版本单位/顺序可能不同；
- 自动备份、显示 diff、确认后写入；只改 `left_tool` / `right_tool` 两行；
- `kernelmind-apex >= 1.1.7.2` 默认拒绝，提示改用 ApexTeleop 配置页面；`--force` 可强制；
- 修改/重启前保持机器人未使能，按现场授权流程执行。

## rename_bags.py

适用：Gento（含 Luna）1.1.7.4 等 Core 版本，把 `recorded_bags/` 下录制生成的长名称 bag 目录，按录制时间顺序重命名为 `bag0`、`bag1`、`bag2` ...

用法：

```bash
python3 rename_bags.py --dry-run   # 只预览不改名
python3 rename_bags.py             # 预览后确认改名
python3 rename_bags.py -y          # 直接改名
python3 rename_bags.py --config /home/nvidia/.tj_config/apex-beta/config.yaml
```

说明：

- 自动读取当前 Core 配置 `config.yaml` 中的 `storage.bag_storage_root`，扫描 `<bag_storage_root>/recorded_bags/`；探测顺序为 `--config` → 环境变量 `APEX_CONFIG_FILE` / `APEX_CONFIG_DIR` → `/etc/apex/apex.env` 的 `APEX_CONFIG_DIR` → `~/.tj_config/apex-beta/config.yaml` 等默认路径；
- 按目录名内嵌时间戳排序（如 `ik_request_YYYYMMDD_HHMMSS`、`my_bag-YY-MM-DD-HH-MM-SS`），无法解析时回退目录修改时间；
- 只处理包含 `metadata.yaml` 和 `.mcap/.db3` 的完整 bag；缺少 `metadata.yaml` 的目录视为仍在录制或未正常结束并跳过；
- 已有的 `bagN` 保持不动，后续新 bag 从当前最大编号 +1 继续编号，重复运行安全；
- 仅重命名目录本身，bag 内 `metadata.yaml` 使用相对路径，重命名后回放扫描不受影响；建议先停止录制/回放再执行。


## zero_force_sensor.sh / zero_force_sensor.py

适用：Gento / FX SDK **04 版本（0407 / 4.7.x）**，末端力传感器清零（EtherCAT SDO，Write SDO）。

用途：复现 FXPlatform 的 **EtherCAT SDO → Write SDO** 操作。`master` 0 = 左臂 (Arm0)、1 = 右臂 (Arm1)；其余参数两臂相同：`slave=8`、`index=0x2021`、`subindex=0x2E`、`int32`、`value=0x100`。只发送 SDO 清零指令，不下发任何运动指令。

用法：

```bash
./zero_force_sensor.sh          # 双臂依次清零（master 0 → 1）
./zero_force_sensor.sh 0        # 只清左臂 (left)
./zero_force_sensor.sh 1        # 只清右臂 (right)
./zero_force_sensor.sh both     # 同无参数
./zero_force_sensor.sh --ip 6.6.7.190
python zero_force_sensor.py 0   # 直接运行 Python
```

说明：

- 脚本默认连接控制器 `6.6.7.190`，可在命令行用 `--ip` 覆盖；`--slave/--index/--subindex/--value` 也可覆盖；
- SDK 路径自动探测（`GENTO_SDK_ROOT` 环境变量或脚本相对路径），也可手动设置 `GENTO_SDK_ROOT` 指向包含 `PYTHON_SDK/GentoRobot.py` 的目录；
- `.sh` 自动查找 Python 3（`python3` / `python` / `py -3`）并透传参数，Windows 下用 Git Bash 运行；
- 退出码：`0` 全部成功；`1` 连接失败；`2` 至少一条臂写入失败；
- 清零时确保末端空载、无外力；脚本已做语法/加载检查，首次实机运行请在急停随手可及的情况下确认结果。
