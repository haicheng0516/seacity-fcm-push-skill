#!/usr/bin/env bash
# detect_language.sh — 自动检测宿主 iOS 工程是 OC 还是 Swift
#
# 用法:
#   bash detect_language.sh <宿主工程根目录>
#
# 规则（按优先级）:
#   1. 有 AppDelegate.swift → swift
#   2. 有 AppDelegate.m → oc
#   3. pbxproj 含 SWIFT_VERSION 且 target 里 .swift 文件 ≥ 3 → swift
#   4. 退而求次：在 <root>/<TargetName>/ 下统计 .m + .h vs .swift 文件数，多的一方胜出
#
# 输出到 stdout 的最后一行是结论（oc 或 swift），上方是检测依据。
# 返回码: 0 成功  1 无法确定  2 参数错误

set -uo pipefail

ROOT="${1:-}"
if [ -z "$ROOT" ] || [ ! -d "$ROOT" ]; then
  echo "用法: bash detect_language.sh <宿主工程根目录>" >&2
  exit 2
fi

echo "🔍 扫描 $ROOT"

# ---- 规则 1/2: AppDelegate 扩展名 ----
swift_app=$(find "$ROOT" -type f -name 'AppDelegate.swift' -not -path '*/Pods/*' -not -path '*/.git/*' -not -path '*/build/*' 2>/dev/null | head -1)
oc_app=$(find "$ROOT" -type f -name 'AppDelegate.m' -not -path '*/Pods/*' -not -path '*/.git/*' -not -path '*/build/*' 2>/dev/null | head -1)

if [ -n "$swift_app" ] && [ -z "$oc_app" ]; then
  echo "✅ 命中规则 1: 找到 AppDelegate.swift ($swift_app)"
  echo "swift"
  exit 0
fi

if [ -n "$oc_app" ] && [ -z "$swift_app" ]; then
  echo "✅ 命中规则 2: 找到 AppDelegate.m ($oc_app)"
  echo "oc"
  exit 0
fi

# 双存在或双缺失时，降级到统计
echo "⚠️ AppDelegate 不唯一 or 未找到，降级到文件计数"

# ---- 规则 4: 源文件数量统计 ----
m_count=$(find "$ROOT" -type f \( -name '*.m' -o -name '*.h' \) -not -path '*/Pods/*' -not -path '*/.git/*' -not -path '*/build/*' 2>/dev/null | wc -l | tr -d ' ')
swift_count=$(find "$ROOT" -type f -name '*.swift' -not -path '*/Pods/*' -not -path '*/.git/*' -not -path '*/build/*' 2>/dev/null | wc -l | tr -d ' ')

echo "   .m + .h 文件: $m_count"
echo "   .swift 文件: $swift_count"

# ---- 规则 3 辅助: 查 pbxproj SWIFT_VERSION ----
pbxproj=$(find "$ROOT" -type f -name 'project.pbxproj' -not -path '*/Pods/*' 2>/dev/null | head -1)
has_swift_version="no"
if [ -n "$pbxproj" ] && grep -q 'SWIFT_VERSION' "$pbxproj" 2>/dev/null; then
  has_swift_version="yes"
  echo "   pbxproj 含 SWIFT_VERSION"
fi

# 判定
if [ "$swift_count" -gt "$m_count" ]; then
  echo "✅ Swift 文件数更多，判定为 swift"
  echo "swift"
  exit 0
fi

if [ "$m_count" -gt "$swift_count" ]; then
  echo "✅ OC (.m/.h) 文件数更多，判定为 oc"
  echo "oc"
  exit 0
fi

echo "❌ 无法判定（.m/.h 与 .swift 数量一致或均为 0）"
exit 1
