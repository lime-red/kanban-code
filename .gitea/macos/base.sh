#!/bin/bash
# Base VM for kanban-code's macOS CI: the Xcode image plus what the tests need and the
# image lacks. Run once per change of this file by common/macos-ci's bin/tart-ci, which
# names the base after a hash of it (so editing this rebuilds the base on the next run).
set -euo pipefail
# tmux, for the real-tmux launch tests.
HOMEBREW_NO_AUTO_UPDATE=1 brew install tmux
/opt/homebrew/bin/tmux -V
