#!/bin/bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_PATH="$ROOT_DIR/bika.xcodeproj"
SCHEME_NAME="bika"
TEST_PLAN_NAME="bika"
MAC_SCHEME_NAME="${MAC_SCHEME_NAME:-BikaMacos}"
BUILD_CONFIGURATION="${BUILD_CONFIGURATION:-Debug}"
SIMULATOR_NAME="${SIMULATOR_NAME:-iPhone 17}"
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-/tmp/bika-derived}"
MAC_DERIVED_DATA_PATH="${MAC_DERIVED_DATA_PATH:-/tmp/bika-derived-mac}"
RESULTS_DIR="${RESULTS_DIR:-$ROOT_DIR/artifacts/test-results}"
# On a failure xcodebuild otherwise runs a sysdiagnose-like collection that can take up to
# ten minutes before the run reports anything. Set to on-failure to get those diagnostics.
TEST_DIAGNOSTICS="${TEST_DIAGNOSTICS:-never}"
DESTINATION="platform=iOS Simulator,name=${SIMULATOR_NAME},OS=latest"
MAC_DESTINATION="${MAC_DESTINATION:-platform=macOS}"

usage() {
  cat <<'EOF'
用法:
  scripts/test.sh unit            运行单元测试
  scripts/test.sh ui-smoke        运行 UI Smoke
  scripts/test.sh mac-unit        运行 macOS 单元测试
  scripts/test.sh all             先 build-for-testing，再运行 Unit + UI Smoke + macOS Unit
  scripts/test.sh build-for-testing
  scripts/test.sh clean           清理 DerivedData 和测试结果

可选环境变量:
  SIMULATOR_NAME       默认 iPhone 17
  DERIVED_DATA_PATH    默认 /tmp/bika-derived
  MAC_DERIVED_DATA_PATH 默认 /tmp/bika-derived-mac
  RESULTS_DIR          默认 <repo>/artifacts/test-results
  BUILD_CONFIGURATION  默认 Debug
  MAC_SCHEME_NAME      默认 BikaMacos
  MAC_DESTINATION      默认 platform=macOS
  TEST_DIAGNOSTICS     默认 never；设为 on-failure 时失败会收集详细诊断（最多约 10 分钟）
EOF
}

ensure_simulator_exists() {
  if ! xcrun simctl list devices available | grep -F "$SIMULATOR_NAME" >/dev/null; then
    echo "未找到可用模拟器: $SIMULATOR_NAME" >&2
    echo "请先安装对应 Simulator Runtime，或用 SIMULATOR_NAME 覆盖。" >&2
    exit 1
  fi
}

# Runtimes are listed oldest first; the last match is the one OS=latest runs the tests on.
resolve_simulator_udid() {
  xcrun simctl list devices available | awk -v device="$SIMULATOR_NAME" '
    index($0, device " (") {
      count = split($0, parts, /[()]/)
      if (count >= 3) {
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", parts[2])
        udid = parts[2]
      }
    }
    END { print udid }
  '
}

prepare_ui_simulator() {
  local simulator_udid
  simulator_udid="$(resolve_simulator_udid)"

  if [[ -z "$simulator_udid" ]]; then
    echo "无法解析模拟器 UDID: $SIMULATOR_NAME" >&2
    exit 1
  fi

  # Left running, a simulator nobody is looking at can keep raising crash reports.
  # One that was already open is left open.
  if ! xcrun simctl list devices booted | grep -F "$simulator_udid" >/dev/null; then
    PREPARED_SIMULATOR_UDID="$simulator_udid"
    trap 'xcrun simctl shutdown "$PREPARED_SIMULATOR_UDID" >/dev/null 2>&1 || true' EXIT
  fi

  xcrun simctl shutdown "$simulator_udid" >/dev/null 2>&1 || true
  xcrun simctl boot "$simulator_udid" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$simulator_udid" -b
  xcrun simctl terminate "$simulator_udid" com.noasse.bika >/dev/null 2>&1 || true
  xcrun simctl terminate "$simulator_udid" com.noasse.bikaUITests.xctrunner >/dev/null 2>&1 || true
}

prepare_directories() {
  mkdir -p "$RESULTS_DIR"
}

run_xcodebuild() {
  xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$SCHEME_NAME" \
    -testPlan "$TEST_PLAN_NAME" \
    -configuration "$BUILD_CONFIGURATION" \
    -destination "$DESTINATION" \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    CODE_SIGNING_ALLOWED=NO \
    "$@"
}

run_mac_xcodebuild() {
  xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$MAC_SCHEME_NAME" \
    -configuration "$BUILD_CONFIGURATION" \
    -destination "$MAC_DESTINATION" \
    -derivedDataPath "$MAC_DERIVED_DATA_PATH" \
    CODE_SIGNING_ALLOWED=NO \
    "$@"
}

build_for_testing() {
  ensure_simulator_exists
  prepare_directories
  run_xcodebuild build-for-testing
}

run_unit_without_building() {
  rm -rf "$RESULTS_DIR/unit.xcresult"
  run_xcodebuild \
    test-without-building \
    -collect-test-diagnostics "$TEST_DIAGNOSTICS" \
    -only-test-configuration Unit \
    -only-testing:bikaTests \
    -resultBundlePath "$RESULTS_DIR/unit.xcresult"
}

run_ui_smoke_without_building() {
  prepare_ui_simulator
  rm -rf "$RESULTS_DIR/ui-smoke.xcresult"
  run_xcodebuild \
    test-without-building \
    -collect-test-diagnostics "$TEST_DIAGNOSTICS" \
    -only-test-configuration "UI Smoke" \
    -only-testing:bikaUITests \
    -resultBundlePath "$RESULTS_DIR/ui-smoke.xcresult"
}

run_mac_unit() {
  prepare_directories
  rm -rf "$RESULTS_DIR/macos-unit.xcresult"
  run_mac_xcodebuild \
    test \
    -collect-test-diagnostics "$TEST_DIAGNOSTICS" \
    -only-testing:BikaMacosTests \
    -resultBundlePath "$RESULTS_DIR/macos-unit.xcresult"
}

run_unit() {
  build_for_testing
  run_unit_without_building
}

run_ui_smoke() {
  build_for_testing
  run_ui_smoke_without_building
}

run_all() {
  build_for_testing
  run_unit_without_building
  run_ui_smoke_without_building
  run_mac_unit
}

clean_outputs() {
  rm -rf "$DERIVED_DATA_PATH" "$MAC_DERIVED_DATA_PATH" "$RESULTS_DIR"
}

COMMAND="${1:-all}"

case "$COMMAND" in
  unit)
    run_unit
    ;;
  ui-smoke)
    run_ui_smoke
    ;;
  mac-unit)
    run_mac_unit
    ;;
  all)
    run_all
    ;;
  build-for-testing)
    build_for_testing
    ;;
  clean)
    clean_outputs
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    usage
    exit 1
    ;;
esac
