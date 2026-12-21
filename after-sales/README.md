# APEX 售后技术支持问答存档

本目录按 **ISO 周**（周一至周日）归档 APEX 系列机器人的售后技术支持问答，完整记录问题与排查过程，供后续复盘和学习参考。

## 覆盖范围

| 项目 | 内容 |
|---|---|
| 产品线 | Apex Pro / Gento Skye / Luna |
| 版本 | Pro 1.0.7.79、Pro 1.0.8.4pro、Gento 1.1.7.4g、Unified 1.1.7.6 |
| 主题 | 遥操、相机/视频、录制/回放、夹爪/工具、配置、升级、网络、上位机 UI 等 |

## 目录结构

```text
after-sales/
├── README.md        # 本说明
├── INDEX.md         # 周索引
├── faq/
│   └── README.md    # 高频问题与解决方案（按症状分类）
├── tools/
│   ├── set_tool_dynamics.sh   # 旧版 Tool 动力学参数修改脚本
│   ├── rename_bags.py         # bag 目录按时间顺序重命名为 bag0/bag1/bag2
│   ├── zero_force_sensor.sh   # 力传感器清零脚本（04 SDK，EtherCAT SDO）
│   └── zero_force_sensor.py   # 力传感器清零 Python 实现
├── docs/
│   ├── APEX_遥操作_IK解算接口说明_Pro.md
│   └── APEX_遥操作_IK解算接口说明_Pro.pdf
└── 2026/
    ├── 2026-W49.md  # 每周记录
    ├── 2026-W51.md  # 每周记录
    └── 2026-W52.md  # 每周记录
```

## 记录格式

每周一个文件，每条问答包含：

1. **问题**：现场描述、版本信息与复现步骤
2. **答复**：排查过程、结论与可执行步骤
3. **证据等级**：已确认 / 实机观察 / 版本相关 / 推测 / 待验证
4. **引用**：相关日志、topic、源码路径或文档位置
5. **后续**：待验证项、需要回传的信息或授权事项

## 高频问题速查

按症状分类的故障排查文档，覆盖启动/依赖、ROS 与网络、遥操控制链、夹爪、相机、录制回放、头显底盘：

- [高频问题与解决方案](faq/README.md)

## 接口文档

- [APEX 遥操作 IK 解算接口说明（Pro）](docs/APEX_遥操作_IK解算接口说明_Pro.md)
- [PDF 版](docs/APEX_遥操作_IK解算接口说明_Pro.pdf)

## 工具

- [set_tool_dynamics.sh](tools/set_tool_dynamics.sh) — 旧版（< 1.1.7.2）Tool 动力学参数修改脚本
- [rename_bags.py](tools/rename_bags.py) — 按录制时间顺序把 bag 目录重命名为 bag0、bag1、bag2（自动读取 YAML 存储路径）
- [zero_force_sensor.sh](tools/zero_force_sensor.sh) / [zero_force_sensor.py](tools/zero_force_sensor.py) — 力传感器清零（04 SDK，EtherCAT SDO，master 0/1）

## 索引

见 [`INDEX.md`](INDEX.md)。
