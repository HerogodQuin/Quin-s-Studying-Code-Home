# 售后问答存档索引

按 ISO 周归档（周一为一周起点），每周一个文件。

| 周 | 周期 | 问题数 | 主要主题 | 文件 |
|---|---|---|---|---|
| 2026-W49 | 2026-11-30 ~ 2026-12-06 | 3 | Q1 OPEN：Pro 绝对模式 3cm 映射偏移（暂停）；Q2 RESOLVED：apex-robot 启动缺库（cap_sys_nice + ld.so.conf）；Q3 DELIVERED：旧版 Tool 参数修改脚本 | [2026/2026-W49.md](2026/2026-W49.md) |
| 2026-W51 | 2026-12-14 ~ 2026-12-20 | 2 | Q1 RESOLVED：Skye Thor 腕部相机 GMSL 线束异常导致 VI/RTCPU 恢复失败、系统失去响应；Q2 OPEN（待验证）：Luna camera_stream_codec h264→mjpeg 修改位置与数采卡顿日志分析 | [2026/2026-W51.md](2026/2026-W51.md) |
| 2026-W52 | 2026-12-21 ~ 2026-12-27 | 2 | Q1 DELIVERED：力传感器清零操作（04 SDK，EtherCAT SDO 写 master 0/1、slave 8、0x2021:0x2E、int32、0x100），交付 sh + py 脚本；Q2 DELIVERED：Luna 1.1.7.4 bag 名称过长，提供按时间顺序重命名为 bag0/bag1/bag2 的脚本（自动读取 config.yaml 存储路径） | [2026/2026-W52.md](2026/2026-W52.md) |

## 文档

- [APEX 遥操作 IK 解算接口说明（Pro）](docs/APEX_遥操作_IK解算接口说明_Pro.md) — [PDF](docs/APEX_遥操作_IK解算接口说明_Pro.pdf)

## 工具

- [set_tool_dynamics.sh](tools/set_tool_dynamics.sh) — 旧版（< 1.1.7.2）Tool 动力学参数修改脚本
- [rename_bags.py](tools/rename_bags.py) — 按录制时间顺序把 bag 目录重命名为 bag0、bag1、bag2（自动读取 YAML 存储路径）
