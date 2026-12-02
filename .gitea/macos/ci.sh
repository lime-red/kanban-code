#!/bin/bash
# kanban-code's macOS build and test, run inside a throwaway Tart VM on the build Mac by
# common/macos-ci (bin/tart-ci), from .gitea/workflows/macos.yml. cwd = the source.
set -euo pipefail

# Suites whose waits are tight enough (the vault broker allows 2 s per approval;
# ImageSender's waitForReady polls a fake pane for a few seconds) that the VM's slower,
# shared CPUs fail them when the whole suite runs in parallel. They pass reliably one at
# a time, so they get a second, serial pass. A regex for swift test's --filter / --skip.
# ClaudeTrustPromptTests waits on a fake pane's screens, and RemoteCardSearchTests expects
# slow peers to be dropped within 5 s; both ran out of time in the parallel pass (run 2983).
# ChatRenderingPerformanceTests times a parse against 1 s, and ShellCommandDescriptorTests
# counts the whole process's open descriptors, which parallel tests change (run 2987).
# LocalProcessReadTests forks a shell on a pty; in the parallel pass its output never
# arrived (run 2991), though the reads it checks were right.
SERIAL_TESTS="${SERIAL_TESTS:-Vault|RemoteControlServerTests|ImagePasteTests|ImageSenderMultiAssistant|ClaudeTrustPromptTests|RemoteCardSearchTests|ChatRenderingPerformanceTests|ShellCommandDescriptorTests|LocalProcessReadTests}"
# Skipped in the VM: RemoteControlServerTests' "events pushes at most once per push
# interval" (eventsThrottle) expects a push within 1.2 s of 20 changes made 20 ms apart,
# and in the VM the sleeps alone use up that window; it fails there every time.
# aKeyRefusedAtUseIsStaleOnceMarkedAndReplacedByCreate: the VM reports a Secure Enclave
# (SecureEnclave.isAvailable) but can't make a key in it ("Failed to get bio catacomb UUID").
SKIP_TESTS="${SKIP_TESTS:-eventsThrottle|aKeyRefusedAtUseIsStaleOnceMarkedAndReplacedByCreate}"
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
[ "$status" = 0 ] || exit $status

# The app itself, for installing on a Mac (BUILD_APP=1, set by the workflow on pushes to
# main). tart-ci publishes it as the generic package kanban-code-app; install it with
# common/macos-ci's bin/install-build lime/kanban-code-app. Signed ad hoc here:
# install-build re-signs it with the installing Mac's own identity.
if [ "${BUILD_APP:-}" = 1 ]; then
  echo '== release app bundle'
  # node and pnpm come with the Tart image (Homebrew node@24, pnpm).
  echo "node $(node --version), pnpm $(pnpm --version)"
  # -o install-cli: it would point the VM's ~/.local/bin/kanban at this checkout.
  make -o install-cli app PNPM=pnpm BUNDLE_DIR="$PWD/build/KanbanCode.app"
  ditto -c -k --keepParent build/KanbanCode.app "$CI_ARTIFACTS/KanbanCode.zip"
  echo "== KanbanCode.zip: $(du -h "$CI_ARTIFACTS/KanbanCode.zip" | cut -f1)"
fi
