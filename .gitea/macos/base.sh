#!/bin/bash
# Base VM for kanban-code's macOS CI: the Xcode image plus what the tests need and the
# image lacks. Run once per change of this file by common/macos-ci's bin/tart-ci, which
# names the base after a hash of it (so editing this rebuilds the base on the next run).
set -euo pipefail
# tmux, for the real-tmux launch tests; node and pnpm, for the app bundle's CLI and web
# client (ci.sh, BUILD_APP=1).
HOMEBREW_NO_AUTO_UPDATE=1 brew install tmux node pnpm
/opt/homebrew/bin/tmux -V
/opt/homebrew/bin/node --version
/opt/homebrew/bin/pnpm --version
