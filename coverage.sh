#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# Line-coverage report for the selftest suite (llvm-cov).
# Usage: ./coverage.sh

swift build -Xswiftc -profile-generate -Xswiftc -profile-coverage-mapping >/dev/null

PROFRAW="$(mktemp -d)/quay.profraw"
LLVM_PROFILE_FILE="$PROFRAW" .build/debug/Quay --selftest >/dev/null
PROFDATA="${PROFRAW%.profraw}.profdata"
xcrun llvm-profdata merge -sparse "$PROFRAW" -o "$PROFDATA"

echo "── Per-file"
xcrun llvm-cov report .build/debug/Quay -instr-profile "$PROFDATA" 2>/dev/null |
  grep -E "swift|TOTAL" | awk '{n=$1; sub(".*/","",n); printf "%-30s %s\n", n, $(NF-3)}'

# Logic layer: everything except SwiftUI view files (verified by screenshot,
# not unit tests) and app/window/updater plumbing that needs a live session.
UI_REGEX='(ManageView|EditorView|DoctorView|HistoryView|OnboardingView|HelpView|EmojiTagPicker|HotkeyRecorder|ManageWindowController|Updater|QuayApp|SelfTest)\.swift'
echo "── Logic layer (UI + app plumbing excluded)"
xcrun llvm-cov report .build/debug/Quay -instr-profile "$PROFDATA" \
  --ignore-filename-regex="$UI_REGEX" 2>/dev/null |
  grep TOTAL | awk '{print "TOTAL:", $(NF-3)}'
