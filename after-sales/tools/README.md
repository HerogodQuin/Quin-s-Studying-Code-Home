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
