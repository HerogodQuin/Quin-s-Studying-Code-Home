#!/usr/bin/env bash
# set_tool_dynamics.sh
# 修改 marvin_ros_control 机型 YAML 中的 left_tool / right_tool 动力学参数。
#
# 适用：Apex 1.1.7.2 之前的版本（前端配置页面尚不能直接修改 tool 参数的版本）。
# 1.1.7.2 及之后请直接在 ApexTeleop 配置页面修改；确需强制运行可加 --force。
# 默认修改安装目录：
#   /opt/kernelmind/apex/install/marvin_ros_control/share/marvin_ros_control/config
#
# 用法：
#   sudo ./set_tool_dynamics.sh --same "0.6,0,0,50,0.004,0,0,0.004,0,0.03"
#   sudo ./set_tool_dynamics.sh --left "..." --right "..."
#   sudo ./set_tool_dynamics.sh --model luna --same "..." --restart
#   ./set_tool_dynamics.sh --dry-run --same "..."        # 只显示 diff，不写入
#
# 10 个值按现有 YAML 的顺序原样传入（第 1 个是质量），不要自行增减或改单位。
# 修改前会自动备份为 robot_param_*.yaml.bak.YYYYmmdd-HHMMSS。

set -euo pipefail

CONFIG_DIR="${APEX_ROS_CONTROL_CONFIG_DIR:-/opt/kernelmind/apex/install/marvin_ros_control/share/marvin_ros_control/config}"
CONFIG_DIR_EXPLICIT=0
ENV_FILE="${APEX_ENV_FILE:-/etc/apex/apex.env}"

LEFT_RAW=""
RIGHT_RAW=""
MODEL_ARG=""
FILE_ARG=""
RESTART=0
DRY_RUN=0
ASSUME_YES=0
FORCE=0
NORMALIZED=""
TMP=""

usage() {
  cat <<'EOF'
用法:
  set_tool_dynamics.sh --same "v1,v2,...,v10" [选项]
  set_tool_dynamics.sh --left "..." --right "..." [选项]

参数:
  --same VALUES      左右工具使用同一组 10 个动力学参数
  --left VALUES      左臂工具参数（10 个）
  --right VALUES     右臂工具参数（10 个）
  --model MODEL      机型，如 luna / skye / m6 / m3（1.1.7.2 之前常见命名）
                     不填时从 /etc/apex/apex.env 的 APEX_ROBOT_MODEL 读取
  --file PATH        直接指定 YAML 文件（相对路径按 --config-dir 解析）
  --config-dir DIR   配置目录，默认 /opt/kernelmind/apex/install/marvin_ros_control/share/marvin_ros_control/config
  --restart          写入后重启 apex-robot.service
  --dry-run          只打印 diff，不写文件、不需要 root
  --force            跳过“1.1.7.2 及以上版本请用前端”的版本检查
  -y, --yes          跳过确认
  -h, --help         显示帮助

示例:
  sudo ./set_tool_dynamics.sh --model luna --same "0.6,0,0,50,0.004,0,0,0.004,0,0.03"
  sudo ./set_tool_dynamics.sh --model skye --left "..." --right "..." --restart
  ./set_tool_dynamics.sh --model m6 --same "..." --dry-run

安全:
  工具动力学影响重力补偿和惯性计算。参数错误可能导致动作异常；
  修改/重启前请保持机器人未使能，按现场授权流程执行。

版本兼容:
  仅用于 1.1.7.2 之前的版本（该版本起请直接在 ApexTeleop 配置页面改 tool 参数）。
  旧版 Gento 常见 robot_param_luna.yaml / robot_param_max.yaml；
  旧版 Pro 常见 robot_param_common.yaml / robot_param_m6.yaml / robot_param_m3.yaml。
  脚本会按 APEX_ROBOT_MODEL 自动选择，并自动探测
  marvin_ros_control 或 marvin_ros2_control 的安装目录。

参数顺序:
  10 个值必须与当前 YAML 中的 left_tool/right_tool 顺序一致（第 1 个为质量）；
  不同版本的顺序/单位可能不同，请以该版本现有文件为准，不要自行改变。
EOF
}

log() { printf '[tool-config] %s\n' "$*"; }
die() { printf '[tool-config] ERROR: %s\n' "$*" >&2; exit 1; }

# ---------- 参数解析 ----------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --left)       [[ $# -ge 2 ]] || die "--left 缺少参数";  LEFT_RAW="$2";  shift 2 ;;
    --right)      [[ $# -ge 2 ]] || die "--right 缺少参数"; RIGHT_RAW="$2"; shift 2 ;;
    --same)       [[ $# -ge 2 ]] || die "--same 缺少参数";  LEFT_RAW="$2"; RIGHT_RAW="$2"; shift 2 ;;
    --model)      [[ $# -ge 2 ]] || die "--model 缺少参数"; MODEL_ARG="$2"; shift 2 ;;
    --file)       [[ $# -ge 2 ]] || die "--file 缺少参数";  FILE_ARG="$2";  shift 2 ;;
    --config-dir) [[ $# -ge 2 ]] || die "--config-dir 缺少参数"; CONFIG_DIR="$2"; CONFIG_DIR_EXPLICIT=1; shift 2 ;;
    --restart)    RESTART=1; shift ;;
    --dry-run)    DRY_RUN=1; shift ;;
    --force)      FORCE=1; shift ;;
    -y|--yes)     ASSUME_YES=1; shift ;;
    -h|--help)    usage; exit 0 ;;
    *)            die "未知参数: $1（用 --help 查看用法）" ;;
  esac
done

# 自动探测旧版本的 config 目录（包名可能是 marvin_ros_control 或 marvin_ros2_control）
if [[ "$CONFIG_DIR_EXPLICIT" -eq 0 ]]; then
  for d in \
    /opt/kernelmind/apex/install/marvin_ros_control/share/marvin_ros_control/config \
    /opt/kernelmind/apex/install/marvin_ros2_control/share/marvin_ros2_control/config
  do
    if compgen -G "$d/robot_param_*.yaml" >/dev/null 2>&1; then
      CONFIG_DIR="$d"
      break
    fi
  done
fi

strip_quotes() {
  local v="$1"
  v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"
  printf '%s' "$v"
}

env_value() {
  local key="$1"
  [[ -r "$ENV_FILE" ]] || return 0
  sed -n "s/^[[:space:]]*${key}=//p" "$ENV_FILE" | tail -n 1
}

PLATFORM="$(strip_quotes "${APEX_ROBOT_PLATFORM:-$(env_value APEX_ROBOT_PLATFORM)}")"
MODEL="$(strip_quotes "${MODEL_ARG:-${APEX_ROBOT_MODEL:-$(env_value APEX_ROBOT_MODEL)}}")"

[[ -n "$LEFT_RAW" && -n "$RIGHT_RAW" ]] || die "请用 --left/--right 或 --same 提供 10 个参数"

model_lc="$(printf '%s' "$MODEL" | tr '[:upper:]' '[:lower:]')"
platform_lc="$(printf '%s' "$PLATFORM" | tr '[:upper:]' '[:lower:]')"
if [[ -z "$platform_lc" ]]; then
  case "$model_lc" in
    pro_*|m6*|m3*) platform_lc="pro" ;;
    *)             platform_lc="gento" ;;
  esac
fi
if [[ -z "$model_lc" && "$platform_lc" == "pro" ]]; then
  model_lc="pro"   # 旧版 Pro 可能未写 APEX_ROBOT_MODEL，默认走 common
fi
[[ -n "$model_lc" ]] || die "无法读取 APEX_ROBOT_MODEL；请用 --model 指定机型"

# ---------- 版本门槛：1.1.7.2 及以上请在 ApexTeleop 配置页面修改 ----------
if [[ "$FORCE" -eq 0 ]] && command -v dpkg-query >/dev/null 2>&1 && command -v dpkg >/dev/null 2>&1; then
  apex_ver="$(dpkg-query -W -f='${Version}' kernelmind-apex 2>/dev/null || true)"
  if [[ -n "$apex_ver" ]] && dpkg --compare-versions "$apex_ver" ge "1.1.7.2"; then
    die "检测到 kernelmind-apex ${apex_ver}（>= 1.1.7.2）。该版本请直接在 ApexTeleop 配置页面修改 tool 参数；本脚本仅用于 1.1.7.2 之前的版本。确需强制运行请加 --force。"
  fi
fi

# ---------- 数值校验 ----------
normalize_numbers() {
  local raw="$1" side="$2" v
  raw="${raw//[\[\]]/}"
  raw="${raw//,/ }"
  raw="$(printf '%s' "$raw" | tr '\n\t' '  ')"
  local -a vals=()
  read -r -a vals <<< "$raw"
  [[ ${#vals[@]} -eq 10 ]] || die "$side 需要 10 个数值，当前 ${#vals[@]} 个"
  local joined=""
  for v in "${vals[@]}"; do
    [[ "$v" =~ ^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$ ]] \
      || die "$side 含非法数值: $v"
    if [[ -z "$joined" ]]; then
      joined="$v"
    else
      joined="$joined, $v"
    fi
  done
  NORMALIZED="$joined"
}

normalize_numbers "$LEFT_RAW" "left"
LEFT_STR="$NORMALIZED"
normalize_numbers "$RIGHT_RAW" "right"
RIGHT_STR="$NORMALIZED"

# ---------- 选择配置文件 ----------
FILE="$FILE_ARG"
if [[ -n "$FILE" && "$FILE" != /* ]]; then
  FILE="$CONFIG_DIR/$FILE"
fi

if [[ -z "$FILE" ]]; then
  candidates=()
  if [[ "$platform_lc" == "pro" || "$model_lc" == pro_* ]]; then
    arm_candidate="$model_lc"
    for base in legacy new m6stand m6litestand user; do
      if [[ "$arm_candidate" == *_$base ]]; then
        arm_candidate="${arm_candidate%_$base}"
        break
      fi
    done
    arm_candidate="${arm_candidate#pro_}"
    candidates=(
      "robot_param_common.yaml"
      "robot_param_${arm_candidate}.yaml"
      "robot_param_m6.yaml"
      "robot_param_m3.yaml"
    )
  else
    # 1.1.7.2 之前只有旧文件名；不再匹配新版的 per-model 文件
    case "$model_lc" in
      luna|luna_v2|gento_luna|gento_luna_v2|luna2)
        candidates=("robot_param_luna.yaml") ;;
      skye|skye_v1|gento_skye|gento_skye_v1|sky|max)
        candidates=("robot_param_max.yaml" "robot_param_skye.yaml") ;;
      *)
        candidates=("robot_param_luna.yaml" "robot_param_max.yaml" "robot_param_skye.yaml") ;;
    esac
  fi

  for c in "${candidates[@]}"; do
    if [[ -f "$CONFIG_DIR/$c" ]] && grep -qE '^[[:space:]]*left_tool:' "$CONFIG_DIR/$c"; then
      FILE="$CONFIG_DIR/$c"
      break
    fi
  done
fi

if [[ -z "$FILE" || ! -f "$FILE" ]]; then
  matches="$(grep -lE '^[[:space:]]*left_tool:' "$CONFIG_DIR"/robot_param_*.yaml 2>/dev/null || true)"
  die "找不到含 left_tool 的配置文件（目录: $CONFIG_DIR）。可用 --file 指定。含 left_tool 的文件: ${matches:-无}"
fi
grep -qE '^[[:space:]]*left_tool:'  "$FILE" || die "$FILE 中没有 left_tool"
grep -qE '^[[:space:]]*right_tool:' "$FILE" || die "$FILE 中没有 right_tool"

log "机型: ${MODEL:-$model_lc}（platform=${platform_lc}）"
log "配置: $FILE"
log "当前值:"
grep -nE '^[[:space:]]*(left_tool|right_tool):' "$FILE" | sed 's/^/    /'

# ---------- 生成候选文件 ----------
TMP="$(mktemp)"
trap 'rm -f "$TMP" "${TMP}.crlf"' EXIT

command -v python3 >/dev/null 2>&1 || die "需要 python3 来完成安全替换"
if ! python3 - "$FILE" "$TMP" "$LEFT_STR" "$RIGHT_STR" <<'PY'
import re
import sys

src, dst, left, right = sys.argv[1:5]
with open(src, "r", encoding="utf-8", newline="") as f:
    text = f.read()

text, n1 = re.subn(
    r"(?m)^([ \t]*)left_tool:[ \t]*\[[^\]]*\]",
    lambda m: m.group(1) + "left_tool: [" + left + "]",
    text,
)
text, n2 = re.subn(
    r"(?m)^([ \t]*)right_tool:[ \t]*\[[^\]]*\]",
    lambda m: m.group(1) + "right_tool: [" + right + "]",
    text,
)
if n1 != 1 or n2 != 1:
    sys.exit(3)

with open(dst, "w", encoding="utf-8", newline="") as f:
    f.write(text)
PY
then
  die "替换 left_tool/right_tool 失败（未找到两条内联数组参数）"
fi

grep -Fq "left_tool: [$LEFT_STR]" "$TMP" || die "替换 left_tool 失败"
grep -Fq "right_tool: [$RIGHT_STR]" "$TMP" || die "替换 right_tool 失败"

if cmp -s "$FILE" "$TMP"; then
  log "参数与当前文件相同，无需修改。"
  exit 0
fi

if [[ $DRY_RUN -eq 1 ]]; then
  diff -u "$FILE" "$TMP" || true
  log "dry-run：未写入文件。"
  exit 0
fi

[[ $EUID -eq 0 ]] || die "写入配置需要 root，请用 sudo 运行"

if [[ $ASSUME_YES -eq 0 ]]; then
  diff -u "$FILE" "$TMP" || true
  printf 'Apply these changes? [y/N] '
  answer=""
  read -r answer || true
  [[ "$answer" =~ ^[Yy]$ ]] || { log "已取消。"; exit 0; }
fi

BAK="${FILE}.bak.$(date +%Y%m%d-%H%M%S)"
cp -a "$FILE" "$BAK"
cat "$TMP" > "$FILE"

log "已更新: $FILE"
log "已备份: $BAK"
log "新值:"
grep -nE '^[[:space:]]*(left_tool|right_tool):' "$FILE" | sed 's/^/    /'

if [[ $RESTART -eq 1 ]]; then
  svc=""
  for s in apex-robot.service apex_robot.service; do
    if systemctl list-unit-files --no-pager 2>/dev/null | grep -q "^${s//./\\.}"; then
      svc="$s"
      break
    fi
  done
  if [[ -n "$svc" ]]; then
    log "重启 $svc ..."
    systemctl restart "$svc"
    systemctl --no-pager --full status "$svc" | head -n 20 || true
  else
    log "未找到 apex-robot.service / apex_robot.service；请手动重启 Robot 模块。"
  fi
else
  log "需重启 Robot 模块后生效（常见: sudo systemctl restart apex-robot.service）"
fi

log "完成。"
