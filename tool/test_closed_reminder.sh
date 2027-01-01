#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ensure_closed() {
  if pgrep -x Memento >/dev/null; then
    echo 'Memento запущен. Проверку после выхода провести нельзя.' >&2
    exit 1
  fi
}
ensure_closed
args=(-workspace macos/Runner.xcworkspace -scheme Runner -configuration Debug
      -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$PWD/build/macos"
      -parallel-testing-enabled NO -only-testing:RunnerTests/RunnerTests/testReminderAcrossLaunches)
export TEST_RUNNER_MEMENTO_PROBE="$(uuidgen)"
TEST_RUNNER_MEMENTO_PHASE=schedule xcodebuild test "${args[@]}"
ensure_closed
export TEST_RUNNER_MEMENTO_CLOSED="$(date +%s)"
echo "Memento closed: $(date -u)"
for ((i=0; i<32; i++)); do
  sleep 1
  ensure_closed
done
export TEST_RUNNER_MEMENTO_REOPEN="$(date +%s)"
echo "Memento reopening: $(date -u)"
TEST_RUNNER_MEMENTO_PHASE=verify xcodebuild test-without-building "${args[@]}"
