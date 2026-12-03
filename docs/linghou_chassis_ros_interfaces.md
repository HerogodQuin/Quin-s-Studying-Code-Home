# 灵猴底盘 ROS 2 接口速查

> 依据厂商《通用机器人使用说明文档》整理（2026-12）。
> 原手册给出的接口清单来自实机 `ros2 topic list -t` / `ros2 service list -t` 示例，**实际接口随硬件配置（前后雷达、相机等）和软件版本略有差异**；字段定义请以实机 `ros2 interface show` 为准。

## 1. 通信约定

| 项目 | 说明 |
| --- | --- |
| ROS 版本 | ROS 2（手册示例环境为 Humble） |
| DDS | CycloneDDS（`rmw_cyclonedds_cpp`），需与底盘大版本一致 |
| ROS_DOMAIN_ID | 默认 `0`，两端必须一致 |
| 网络 | 底盘 DDS 走 `eth1`；控制端与底盘同网段，可 ping 通 |
| 大包传输 | `net.core.rmem_max/wmem_max` 等调至 32 MB，避免雷达/相机丢帧 |
| 防火墙 | 关闭或放行 DDS 端口段 `7400–7500/UDP` |
| 验证 | `ros2 topic list` / `ros2 service list -t` / `ros2 action list -t` |

接口分三类：**Topic**（持续数据，多对多）、**Service**（一问一答，一次性操作）、**Action**（长任务，可反馈进度、可取消）。

## 2. 节点清单

| 节点 | 职责 |
| --- | --- |
| `/driver_node` | 底盘驱动 |
| `/controller_node` | 运动控制 |
| `/steward` | 参数 / 告警 / 设备管理 |
| `/robot_server` | 机器人业务服务端 |
| `/navigation_node` | 导航 |
| `/loca_mapping_node` | 局部建图 |
| `/global_mapping_node` | 全局建图 |
| `/board_location_node` | 定位 |
| `/lidar_location_node` | 雷达定位 |

## 3. Topic 接口

> 除标注“下行”的命令话题外，其余均为机器人侧发布，客户端一般只订阅。

### 3.1 底盘状态与驱动

| 话题 | 消息类型 | 说明 |
| --- | --- | --- |
| `/chassis_info` | `chassis_msgs/msg/ChassisInfo` | 底盘信息 |
| `/driver/State` | `driver/msg/State` | 底盘状态 |
| `/driver/battery/Data` | `driver/msg/BatteriesData` | 电池电压 / 电流 / 温度 |
| `/driver/motor/Data` | `driver/msg/MotorsData` | 电机状态 |
| `/driver/motor/SetMotorCmd` | `driver/msg/SetMotorCmd` | 电机命令（内部 / 调试） |
| `/driver/shaft/motor/Data` | `driver/msg/ShaftStateData` | 举升轴状态 |
| `/driver/shaft/motor/SetMotorCmd` | `driver/msg/SetShaftMotorCmd` | 举升轴命令（`/steward` 发布） |
| `/driver/stm32/Data` | `driver/msg/Stm32Data` | STM32 数据 |
| `/driver/io/Data` | `driver/msg/IoData` | IO 状态 |
| `/driver/imu/Data` | `sensor_msgs/msg/Imu` | IMU 数据 |
| `/driver/imu/RawData` | `driver/msg/ImuData` | IMU 原始数据 |
| `/driver/radar/Data` | `driver/msg/RadarsData` | 毫米波雷达数据 |
| `/driver/radar/Points` | `driver/msg/RadarPoints` | 毫米波雷达点 |

### 3.2 传感器

| 话题 | 消息类型 | 说明 |
| --- | --- | --- |
| `/driver/camera/camera_front/image/Data` | `sensor_msgs/msg/Image` | 前相机图像 |
| `/driver/camera/camera_front/point_cloud/Data` | `sensor_msgs/msg/PointCloud2` | 前相机点云 |
| `/driver/camera/point_cloud/Data` | `sensor_msgs/msg/PointCloud2` | 相机点云 |
| `/driver/lidar/point_cloud/Data` | `sensor_msgs/msg/PointCloud2` | 雷达点云 |
| `/driver/lidar/point_cloud_2d/Data` | `sensor_msgs/msg/LaserScan` | 雷达 2D 扫描 |
| `/driver/lidar/lidar_front/point_cloud/Data` | `sensor_msgs/msg/PointCloud2` | 前雷达点云 |
| `/driver/lidar/lidar_front/imu/Data` | `sensor_msgs/msg/Imu` | 前雷达 IMU |
| `/driver/lidar/lidar_back/point_cloud/Data` | `sensor_msgs/msg/PointCloud2` | 后雷达点云 |
| `/driver/lidar/lidar_back/imu/Data` | `sensor_msgs/msg/Imu` | 后雷达 IMU |
| `/imu_base` | `sensor_msgs/msg/Imu` | 融合 IMU |

### 3.3 定位、建图与地图

| 话题 | 消息类型 | 说明 |
| --- | --- | --- |
| `/controller/odom` | `nav_msgs/msg/Odometry` | 里程计 |
| `/odomAftUpdate` | `nav_msgs/msg/Odometry` | 更新后里程计 |
| `/initialpose` | `geometry_msgs/msg/PoseWithCovarianceStamped` | 初始位姿（下行，用于重定位） |
| `/location_info` | `location_msgs/msg/Location` | 定位置信度等信息 |
| `/slam/LocationData` | `slam/msg/LocationData` | SLAM 定位数据 |
| `/global_map` | `sensor_msgs/msg/PointCloud2` | 全局地图 |
| `/cloudRegistered` | `sensor_msgs/msg/PointCloud2` | 配准后点云 |
| `/loop_src` / `/loop_tar` | `sensor_msgs/msg/PointCloud2` | 回环源 / 目标点云 |
| `/map_cmap` | `sensor_msgs/msg/PointCloud2` | 当前地图 |
| `/map_init` | `sensor_msgs/msg/PointCloud2` | 初始地图 |
| `/map_path` | `sensor_msgs/msg/PointCloud2` | 路径地图 |
| `/map_pmap` | `sensor_msgs/msg/PointCloud2` | 概率地图 |
| `/map_scan` | `sensor_msgs/msg/PointCloud2` | 扫描地图 |
| `/map_true` | `sensor_msgs/msg/PointCloud2` | 真值地图 |

### 3.4 运动控制

| 话题 | 消息类型 | 说明 |
| --- | --- | --- |
| `/move/ManualMoveCmd` | `geometry_msgs/msg/TwistStamped` | **手动速度指令（下行）** |
| `/move/AutoMoveCmd` | `geometry_msgs/msg/TwistStamped` | 自动速度指令（机器人内部） |
| `/move/State` | `move/msg/State` | 运动状态 |

### 3.5 业务与系统

| 话题 | 消息类型 | 说明 |
| --- | --- | --- |
| `/server/State` | `server/msg/State` | 机器人 / 任务状态 |
| `/steward/alarm/Data` | `steward/msg/AlarmsData` | 告警数据 |
| `/tf` | `tf2_msgs/msg/TFMessage` | 坐标变换 |
| `/rosout` | `rcl_interfaces/msg/Log` | 日志 |
| `/parameter_events` | `rcl_interfaces/msg/ParameterEvent` | 参数事件 |

## 4. Service 接口

| 服务 | 类型 | 说明 |
| --- | --- | --- |
| `/driver/ControlPower` | `driver/srv/ControlPower` | 电源控制 |
| `/driver/Reset` | `driver/srv/Reset` | 复位（可硬复位） |
| `/driver/SetScram` | `driver/srv/SetScram` | 急停 |
| `/driver/chassis/GetDeviceInfo` | `driver/srv/GetChassisDeviceInfo` | 底盘设备信息 |
| `/driver/camera/GetCameraInfo` | `driver/srv/GetCameraInfo` | 相机信息 |
| `/driver/io/SetOutput` | `driver/srv/SetIoOutput` | IO 输出控制 |
| `/driver/light/SetLight` | `driver/srv/SetLight` | 灯光控制 |
| `/driver/shaft/ZeroMarking` | `driver/srv/ShaftZeroMarking` | 举升轴零点标定 |
| `/steward/GetDeviceInfo` | `steward/srv/GetDeviceInfo` | 设备信息查询 |
| `/steward/GetSensorsExtrinsic` | `steward/srv/GetSensorsExtrinsic` | 传感器外参查询 |
| `/server/GetMapInfo` | `server/srv/GetMapInfo` | 地图信息查询（返回地图数据） |

另有 ROS 2 标准参数服务：`/driver_node/{describe,get,set,list}_parameters`、`/steward/{get,set}_parameters` 等。

**示例结构** —— `/driver/Reset`：

```text
bool is_hard_reset   # 请求：是否硬复位
---
bool success         # 响应
string message
```

## 5. Action 接口

| Action | 类型 | 说明 |
| --- | --- | --- |
| `/server/ExecuteTaskById` | `server/action/ExecuteTaskById` | 按站点 ID 下发任务（支持多目标、限速） |
| `/server/StopMapping` | `server/action/StopMapping` | 停止建图，反馈建图进度 |

`/server/ExecuteTaskById` 目标示例：

```yaml
navigation_mode: 0
max_speed: 0.5
target_list:
  - target_id: 10013
    action_type: 1
    action_param: 7.0
```

`/server/StopMapping` 结构：

```text
# Goal：无字段
---
uint32 error_code   # Result
string error_msg
---
float64 progress    # Feedback
```

## 6. 常用能力总览

| 能力 | 接口 | 类型 |
| --- | --- | --- |
| 状态查询 | `server/State`、`move/State`、`steward/alarm/Data` | Topic |
| 任务控制 | `server/ExecuteTaskById`、`server/ExecuteTaskByPose`、`server/CancelTask`、`server/CancelWaiting` | Action / 以实机为准 |
| 地图与建图 | `server/StartMapping`、`server/StopMapping`、`server/SwitchMap`、`slam/SetMap`、`server/GetMapInfo` | Action / Service |
| 运动控制 | `move/SetControlMode`（自动/手动切换）、`move/RelativeMove`（相对移动） | 以实机为准 |
| 异常与诊断 | `driver/SetScram`、`driver/Reset`、`steward/alarm/Data`、`server/State` | Service / Topic |
| 设备与传感器 | `steward/GetDeviceInfo`、`steward/GetSensorsExtrinsic`、`/driver/*` 数据话题 | Service / Topic |

> 手册未逐条标注 `ExecuteTaskByPose`、`CancelTask`、`StartMapping`、`SwitchMap` 等的具体类型，接入前用 `ros2 action list -t`、`ros2 service list -t` 确认。

## 7. 调用示例

```bash
# 订阅状态
ros2 topic echo --once /driver/State
ros2 topic hz /driver/radar/Data

# 手动控制（0.2 m/s 前进）
ros2 topic pub --once /move/ManualMoveCmd geometry_msgs/msg/TwistStamped "
{header: {frame_id: 'base_link'},
 twist: {linear: {x: 0.2}, angular: {z: 0.0}}}"

# 查询地图信息
ros2 service call /server/GetMapInfo server/srv/GetMapInfo "{map_type: 0}"

# 下发任务并查看反馈
ros2 action send_goal /server/ExecuteTaskById server/action/ExecuteTaskById "
{navigation_mode: 0, max_speed: 0.5,
 target_list: [{target_id: 10013, action_type: 1, action_param: 7.0}]}" --feedback

# 查看字段定义
ros2 interface show driver/msg/RadarsData
ros2 interface show driver/srv/Reset
ros2 interface show server/action/StopMapping
```

`driver/msg/RadarsData` 字段示例：

```text
std_msgs/Header header
uint16 count
float32[] angle
float32[] range
float32[] intensity
```

## 8. 注意事项

- **安全**：远程控制前确认周边无人/无障碍；运动控制、模式切换、急停、复位、建图等操作需受训人员执行。
- 手动控制类接口建议仅用于调试、维护和故障处理，不作为常规生产调度方式。
- 急停、取消任务、切换地图等接口会中断当前业务流程，调用前确认现场允许中断。
- `/move/ManualMoveCmd` 的消息类型以实机为准：文档示例中发布的是 `geometry_msgs/msg/Twist`，而话题列表显示为 `TwistStamped`，接入前请 `ros2 topic info -v` 核对。
- 话题/服务随硬件配置变化（前后雷达、相机数量等），完整清单以实机 `ros2 topic list -t` 为准。
