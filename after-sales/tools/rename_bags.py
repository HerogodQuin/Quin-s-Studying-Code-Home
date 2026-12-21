#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 bag 目录按录制时间顺序重命名为 bag0、bag1、bag2 ...

存储路径自动从当前 Core 配置 config.yaml 的 storage.bag_storage_root 读取，
实际扫描 <bag_storage_root>/recorded_bags/。

用法:
    python3 rename_bags.py            # 先预览，确认后重命名
    python3 rename_bags.py --dry-run  # 只预览，不改名
    python3 rename_bags.py -y         # 直接重命名，不询问
    python3 rename_bags.py --config /path/to/config.yaml
"""

from __future__ import annotations

import argparse
import os
import re
import shlex
import sys
from datetime import datetime
from pathlib import Path

ENV_FILES = ("/etc/apex/apex.env", "/etc/apex/apex-stack.env")
CONFIG_CANDIDATES = (
    "~/.tj_config/apex-beta/config.yaml",
    "~/.tj_config/apex/config.yaml",
    "~/.tj_config/apex-core/config.yaml",
)
# 按优先级尝试从目录名中解析录制开始时间
TIME_PATTERNS = (
    (r"\d{4}-\d{2}-\d{2}-\d{2}-\d{2}-\d{2}-\d{6}", "%Y-%m-%d-%H-%M-%S-%f"),
    (r"\d{4}-\d{2}-\d{2}-\d{2}-\d{2}-\d{2}", "%Y-%m-%d-%H-%M-%S"),
    (r"\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}", "%Y-%m-%d_%H-%M-%S"),
    (r"\d{8}_\d{6}", "%Y%m%d_%H%M%S"),          # ik_request_20261217_093249
    (r"\d{2}-\d{2}-\d{2}-\d{2}-\d{2}-\d{2}", "%y-%m-%d-%H-%M-%S"),  # my_bag-26-12-17-09-32-49
)


def read_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return values
    for raw in lines:
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[7:].lstrip()
        try:
            fields = shlex.split(line, comments=True, posix=True)
        except ValueError:
            continue
        if len(fields) == 1 and "=" in fields[0]:
            key, value = fields[0].split("=", 1)
            values[key] = value
    return values


def find_config(explicit: str | None) -> Path:
    if explicit:
        return Path(explicit).expanduser()

    if os.environ.get("APEX_CONFIG_FILE", "").strip():
        return Path(os.environ["APEX_CONFIG_FILE"].strip()).expanduser()

    config_dir = os.environ.get("APEX_CONFIG_DIR", "").strip()
    if not config_dir:
        for env_file in ENV_FILES:
            config_dir = read_env_file(Path(env_file)).get("APEX_CONFIG_DIR", "").strip()
            if config_dir:
                break
    if config_dir:
        return Path(config_dir).expanduser() / "config.yaml"

    for candidate in CONFIG_CANDIDATES:
        path = Path(candidate).expanduser()
        if path.is_file():
            return path
    # sudo 运行时 HOME 会变成 /root，回退扫描 /home/* 下的默认配置
    for pattern in (
        "/home/*/.tj_config/apex-beta/config.yaml",
        "/home/*/.tj_config/apex/config.yaml",
        "/home/*/.tj_config/apex-core/config.yaml",
    ):
        for path in sorted(Path("/").glob(pattern.lstrip("/"))):
            if path.is_file():
                return path
    return Path(CONFIG_CANDIDATES[0]).expanduser()


def load_bag_root(config_path: Path) -> str:
    if not config_path.is_file():
        raise SystemExit(f"[错误] 未找到配置文件: {config_path}\n请用 --config 指定当前生效的 config.yaml")

    text = config_path.read_text(encoding="utf-8")
    try:
        import yaml

        data = yaml.safe_load(text) or {}
        root = ((data.get("storage") or {}).get("bag_storage_root") or "").strip()
    except ImportError:
        root = ""
    except Exception as exc:  # YAML 语法异常时退回简单匹配
        print(f"[提示] PyYAML 解析失败（{exc}），尝试直接匹配 bag_storage_root", file=sys.stderr)
        root = ""

    if not root:
        match = re.search(
            r"^\s*bag_storage_root\s*:\s*[\"']?([^\"'#\n]+)", text, re.MULTILINE
        )
        root = match.group(1).strip() if match else ""

    if not root:
        raise SystemExit(f"[错误] {config_path} 中没有 storage.bag_storage_root")
    return root


def bag_storage_dir(root: str) -> Path:
    path = Path(root).expanduser()
    if path.name == "recorded_bags":
        return path
    return path / "recorded_bags"


def parse_time(folder: Path) -> float:
    for pattern, fmt in TIME_PATTERNS:
        match = re.search(pattern, folder.name)
        if match:
            try:
                return datetime.strptime(match.group(0), fmt).timestamp()
            except ValueError:
                pass
    return folder.stat().st_mtime


def classify(folder: Path) -> str:
    """返回 'bag' / 'incomplete' / 'other'。"""
    has_data = False
    has_metadata = False
    for path in folder.rglob("*"):
        if path.is_file():
            if path.name == "metadata.yaml":
                has_metadata = True
            elif path.suffix.lower() in {".mcap", ".db3"}:
                has_data = True
        if has_metadata and has_data:
            return "bag"
    if has_data and not has_metadata:
        return "incomplete"
    return "other"


def plan_renames(bag_dir: Path, prefix: str) -> tuple[list[tuple[Path, str]], list[Path]]:
    existing = []
    candidates = []
    for entry in sorted(bag_dir.iterdir(), key=lambda p: p.name.lower()):
        if not entry.is_dir() or entry.name.startswith("."):
            continue
        if re.fullmatch(rf"{re.escape(prefix)}\d+", entry.name):
            existing.append(int(entry.name[len(prefix):]))
            continue
        kind = classify(entry)
        if kind == "bag":
            candidates.append(entry)
        elif kind == "incomplete":
            print(f"[跳过] {entry.name}：缺少 metadata.yaml（可能仍在录制或录制未正常结束）")

    candidates.sort(key=lambda p: (parse_time(p), p.name))
    next_index = max(existing) + 1 if existing else 0
    plan = []
    for folder in candidates:
        plan.append((folder, f"{prefix}{next_index}"))
        next_index += 1
    return plan, candidates


def main() -> int:
    parser = argparse.ArgumentParser(
        description="按录制时间将 bag 目录重命名为 bag0、bag1、bag2 ...（路径自动读取 config.yaml）"
    )
    parser.add_argument("--config", help="指定 Core 配置 config.yaml 路径（默认自动探测）")
    parser.add_argument("--dir", help="直接指定 recorded_bags 目录，跳过读取 config.yaml")
    parser.add_argument("--prefix", default="bag", help="新名称前缀，默认 bag")
    parser.add_argument("--dry-run", action="store_true", help="只预览，不实际改名")
    parser.add_argument("-y", "--yes", action="store_true", help="不询问，直接改名")
    args = parser.parse_args()

    if args.dir:
        bag_dir = Path(args.dir).expanduser()
        source = args.dir
    else:
        config_path = find_config(args.config)
        root = load_bag_root(config_path)
        bag_dir = bag_storage_dir(root)
        source = f"{config_path} -> storage.bag_storage_root: {root}"

    if not bag_dir.is_dir():
        raise SystemExit(f"[错误] bag 目录不存在: {bag_dir}\n来源: {source}")

    print(f"配置来源: {source}")
    print(f"bag 目录: {bag_dir}")

    plan, _ = plan_renames(bag_dir, args.prefix)
    if not plan:
        print("没有需要重命名的 bag。")
        return 0

    print(f"\n共 {len(plan)} 个 bag 待重命名（按时间顺序）:")
    for old, new in plan:
        print(f"  {old.name}  ->  {new}")

    if args.dry_run:
        print("\n[预览模式] 未修改任何文件。")
        return 0

    if not args.yes:
        try:
            answer = input("\n确认重命名? [y/N] ").strip().lower()
        except EOFError:
            answer = ""
        if answer not in {"y", "yes"}:
            print("已取消。")
            return 0

    # 两阶段改名，避免任何意外同名冲突
    temp_names = []
    for old, new in plan:
        tmp = old.with_name(f".rename_{os.getpid()}_{old.name}")
        old.rename(tmp)
        temp_names.append((tmp, new))

    done = 0
    for tmp, new in temp_names:
        target = tmp.with_name(new)
        tmp.rename(target)
        done += 1
        print(f"  {target.name}  [OK]")

    print(f"\n完成: 已重命名 {done} 个 bag。")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except PermissionError as exc:
        print(f"[错误] 权限不足: {exc}\n请确认对 recorded_bags 目录有写权限，或以 sudo 运行。", file=sys.stderr)
        sys.exit(1)
    except KeyboardInterrupt:
        print("\n已取消。")
        sys.exit(130)
