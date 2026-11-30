#!/bin/bash
# kanban-code's macOS build and test, run inside a throwaway Tart VM on the build Mac by
# common/macos-ci (bin/tart-ci), from .gitea/workflows/macos.yml. cwd = the source.
set -euo pipefail

# Suites whose waits are tight enough (the vault broker allows 2 s per approval;
# ImageSender's waitForReady polls a fake pane for a few seconds) that the VM's slower,
# shared CPUs fail them when the whole suite runs in parallel. They pass reliably one at
# a time, so they get a second, serial pass. A regex for swift test's --filter / --skip.
SERIAL_TESTS="${SERIAL_TESTS:-Vault|RemoteControlServerTests|ImagePasteTests|ImageSenderMultiAssistant}"
# Skipped in the VM: RemoteControlServerTests' "events pushes at most once per push
# interval" (eventsThrottle) expects a push within 1.2 s of 20 changes made 20 ms apart,
# and in the VM the sleeps alone use up that window; it fails there every time.
SKIP_TESTS="${SKIP_TESTS:-eventsThrottle}"
# One custom pass instead, e.g. "--filter ByteSearch" (workflow input swift_test_args).
SWIFT_TEST_ARGS="${SWIFT_TEST_ARGS:-}"

echo '== swift build --build-tests'
swift build --build-tests

if [ -n "$SWIFT_TEST_ARGS" ]; then
  echo "== swift test $SWIFT_TEST_ARGS"
  # shellcheck disable=SC2086  # word-splitting is the point
  exec swift test --skip-build $SWIFT_TEST_ARGS
fi

status=0
echo '== swift test, in parallel, except the timing-sensitive suites'
swift test --skip-build --skip "$SERIAL_TESTS" --skip "$SKIP_TESTS" || status=1
echo "== swift test, one at a time: $SERIAL_TESTS"
swift test --skip-build --no-parallel --filter "$SERIAL_TESTS" --skip "$SKIP_TESTS" || status=1
exit $status
