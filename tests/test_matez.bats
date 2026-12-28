#!/usr/bin/env bats

# Tests for the `matez` command and release packaging. These run against stub
# external commands and fake email files in per-test temp directories, so they
# never touch a user's real MailMate Messages folder, MailMate app, Homebrew,
# or LaunchAgents.

REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
MATEZ="${REPO_ROOT}/bin/matez"
PACKAGE_RELEASE="${REPO_ROOT}/scripts/package-release.sh"
FIXTURES_BIN="$(cd "${BATS_TEST_DIRNAME}/fixtures/bin" && pwd)"

setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$HOME" "$TMPDIR"

  export MATEZ_TEST_AFSCTOOL_LOG="$BATS_TEST_TMPDIR/afsctool.log"
  export MATEZ_TEST_LAUNCHCTL_LOG="$BATS_TEST_TMPDIR/launchctl.log"
  export MATEZ_TEST_OSASCRIPT_LOG="$BATS_TEST_TMPDIR/osascript.log"
  export MATEZ_TEST_OPEN_LOG="$BATS_TEST_TMPDIR/open.log"
  export MATEZ_TEST_BREW_LOG="$BATS_TEST_TMPDIR/brew.log"
  export MATEZ_TEST_FSWATCH_LOG="$BATS_TEST_TMPDIR/fswatch.log"
  export MATEZ_TEST_AGENT_LOADED=0
  export MATEZ_TEST_FS_TYPE=apfs
  unset MATEZ_TEST_AGENT_STATE_FILE
  unset MATEZ_TEST_MAILMATE_STATE_FILE
  unset MATEZ_TEST_FSWATCH_CREATE_EML
  unset MATEZ_SETTLE_SECONDS
  unset MATEZ_RECENT_MINUTES
  unset MATEZ_QUIT_SECONDS
  unset MATEZ_TEST_OSASCRIPT_CANCEL
  : >"$MATEZ_TEST_AFSCTOOL_LOG"
  : >"$MATEZ_TEST_LAUNCHCTL_LOG"
  : >"$MATEZ_TEST_OSASCRIPT_LOG"
  : >"$MATEZ_TEST_OPEN_LOG"
  : >"$MATEZ_TEST_BREW_LOG"
  : >"$MATEZ_TEST_FSWATCH_LOG"

  # Stub external commands first on PATH; real binaries remain for the rest.
  export PATH="$FIXTURES_BIN:$PATH"

  export MESSAGES_DIR="$BATS_TEST_TMPDIR/messages"
  mkdir -p "$MESSAGES_DIR"
}

@test "fails cleanly when invoked with legacy /bin/bash (< 5.0)" {
  local sys_major
  sys_major="$(/bin/bash -c 'printf "%s" "${BASH_VERSINFO[0]}"')"
  if ((sys_major >= 5)); then
    skip "/bin/bash on this host is already Bash ${sys_major}"
  fi

  run /bin/bash "$MATEZ" --help
  [ "$status" -eq 1 ]
  [[ "$output" == *"requires Bash 5.0 or newer"* ]]
  [[ "$output" == *"brew install bash"* ]]
}

@test "fails cleanly when invoked with /bin/sh" {
  run /bin/sh "$MATEZ" --help
  [ "$status" -eq 1 ]
  [[ "$output" == *"requires Bash 5.0 or newer"* ]]
}

@test "prints version with --version, -V, and version" {
  run "$MATEZ" --version
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^matez\ [0-9]+\.[0-9]+\.[0-9]+ ]]

  run "$MATEZ" -V
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^matez\ [0-9]+\.[0-9]+\.[0-9]+ ]]

  run "$MATEZ" version
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^matez\ [0-9]+\.[0-9]+\.[0-9]+ ]]
}

@test "prints usage with --help" {
  run "$MATEZ" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"matez init"* ]]
}

@test "prints usage with no arguments" {
  run "$MATEZ"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
}

@test "unknown command exits with status 2" {
  run "$MATEZ" bogus
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown command: bogus"* ]]
}

@test "init -h prints init usage" {
  run "$MATEZ" init -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: matez init"* ]]
}

@test "init rejects a non-positive -j, missing option arg, unknown flag, and extra args" {
  run "$MATEZ" init -j 0
  [ "$status" -eq 2 ]

  run "$MATEZ" init -d
  [ "$status" -eq 2 ]
  [[ "$output" == *"requires an argument"* ]]

  run "$MATEZ" init -z
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown option"* ]]

  run "$MATEZ" init -d "$MESSAGES_DIR" extra
  [ "$status" -eq 2 ]
  [[ "$output" == *"unexpected argument: extra"* ]]
}

@test "start, stop, and watch accept --help and reject unexpected arguments" {
  for subcmd in start stop watch; do
    run "$MATEZ" "$subcmd" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: matez ${subcmd}"* ]]

    run "$MATEZ" "$subcmd" extra
    [ "$status" -eq 2 ]
    [[ "$output" == *"unexpected argument"* ]]
  done
}

@test "start before init prints an error and fails" {
  run "$MATEZ" start
  [ "$status" -eq 1 ]
  [[ "$output" == *"not set up yet"* ]]
}

@test "init compresses only .eml files in the target directory including names with spaces" {
  printf 'one' >"$MESSAGES_DIR/a.eml"
  printf 'two' >"$MESSAGES_DIR/my mail 2.eml"
  printf 'text' >"$MESSAGES_DIR/c.txt"
  printf 'notes' >"$MESSAGES_DIR/notes.md"
  printf 'outside' >"$BATS_TEST_TMPDIR/outside.eml"

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]

  grep -qF "$MESSAGES_DIR/a.eml" "$MATEZ_TEST_AFSCTOOL_LOG"
  grep -qF "$MESSAGES_DIR/my mail 2.eml" "$MATEZ_TEST_AFSCTOOL_LOG"
  ! grep -qF "c.txt" "$MATEZ_TEST_AFSCTOOL_LOG"
  ! grep -qF "notes.md" "$MATEZ_TEST_AFSCTOOL_LOG"
  ! grep -qF "outside.eml" "$MATEZ_TEST_AFSCTOOL_LOG"
}

@test "init skips empty files, hides afsctool stdout, and reports files left uncompressed" {
  printf 'one' >"$MESSAGES_DIR/a.eml"
  printf 'two' >"$MESSAGES_DIR/b.eml"
  : >"$MESSAGES_DIR/empty.eml"

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]

  grep -qF "$MESSAGES_DIR/a.eml" "$MATEZ_TEST_AFSCTOOL_LOG"
  ! grep -qF "empty.eml" "$MATEZ_TEST_AFSCTOOL_LOG"
  [[ "$output" == *"compressing 2 .eml files"* ]]
  [[ "$output" != *"Unable to compress"* ]]
  # The stub never compresses, so the rescan must report both files.
  [[ "$output" == *"2 .eml files are still uncompressed"* ]]
}

@test "init is idempotent and releases its lock" {
  printf 'one' >"$MESSAGES_DIR/a.eml"

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]
  [ ! -d "$TMPDIR/matez-init.lock" ]

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]
  [ ! -d "$TMPDIR/matez-init.lock" ]
}

@test "init fails cleanly when another init holds the lock" {
  mkdir -p "$TMPDIR/matez-init.lock"

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 1 ]
  [[ "$output" == *"another setup is running"* ]]
  # Must not remove another running process's lock.
  [ -d "$TMPDIR/matez-init.lock" ]
  rmdir "$TMPDIR/matez-init.lock"
}

@test "init writes a valid LaunchAgent plist using modern bash instead of /bin/bash" {
  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]

  local plist="$HOME/Library/LaunchAgents/local.matez.plist"
  [ -f "$plist" ]

  plutil -lint -s "$plist" >/dev/null
  [ "$?" -eq 0 ]

  grep -qF "local.matez" "$plist"
  grep -qF "$MESSAGES_DIR" "$plist"
  ! grep -qF "<string>/bin/bash</string>" "$plist"
}

@test "init escapes special XML characters in messages dir and HOME paths" {
  export HOME="$BATS_TEST_TMPDIR/Home & User"
  mkdir -p "$HOME"
  local weird="$BATS_TEST_TMPDIR/Mail & More"
  mkdir -p "$weird"
  printf 'x' >"$weird/a.eml"

  run "$MATEZ" init -d "$weird"
  [ "$status" -eq 0 ]

  local plist="$HOME/Library/LaunchAgents/local.matez.plist"
  plutil -lint -s "$plist" >/dev/null
  [ "$?" -eq 0 ]
  grep -qF "Mail &amp; More" "$plist"
  grep -qF "Home &amp; User" "$plist"
  ! grep -qF "Mail & More" "$plist"
}

@test "init pauses and resumes a running watcher and quits and reopens MailMate safely" {
  # First init installs the plist.
  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]

  export MATEZ_TEST_AGENT_STATE_FILE="$BATS_TEST_TMPDIR/agent.state"
  export MATEZ_TEST_MAILMATE_STATE_FILE="$BATS_TEST_TMPDIR/mailmate.state"
  printf '1\n' >"$MATEZ_TEST_AGENT_STATE_FILE"
  printf '1\n' >"$MATEZ_TEST_MAILMATE_STATE_FILE"
  : >"$MATEZ_TEST_LAUNCHCTL_LOG"

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]

  grep -qF "bootout" "$MATEZ_TEST_LAUNCHCTL_LOG"
  grep -qF "bootstrap" "$MATEZ_TEST_LAUNCHCTL_LOG"
  grep -qF "quit" "$MATEZ_TEST_OSASCRIPT_LOG"
  grep -qF -- "-a MailMate" "$MATEZ_TEST_OPEN_LOG"
}

@test "init continues when MailMate cancels the Quit Apple event but still exits" {
  export MATEZ_TEST_MAILMATE_STATE_FILE="$BATS_TEST_TMPDIR/mailmate.state"
  export MATEZ_TEST_OSASCRIPT_CANCEL=1
  printf '1\n' >"$MATEZ_TEST_MAILMATE_STATE_FILE"
  printf 'x' >"$MESSAGES_DIR/a.eml"

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"closes IMAP connections"* ]]
  [[ "$output" != *"User canceled"* ]]
  grep -qF "a.eml" "$MATEZ_TEST_AFSCTOOL_LOG"
  grep -qF -- "-a MailMate" "$MATEZ_TEST_OPEN_LOG"
  [ -f "$HOME/Library/LaunchAgents/local.matez.plist" ]
}

@test "init fails when MailMate does not quit within MATEZ_QUIT_SECONDS" {
  export MATEZ_TEST_MAILMATE_STATE_FILE="$BATS_TEST_TMPDIR/mailmate.state"
  export MATEZ_TEST_OSASCRIPT_CANCEL=1
  export MATEZ_QUIT_SECONDS=1
  printf '1\n' >"$MATEZ_TEST_MAILMATE_STATE_FILE"
  # Keep MailMate "running" by making the state file unwritable to the stub.
  chmod 444 "$MATEZ_TEST_MAILMATE_STATE_FILE"

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 1 ]
  [[ "$output" == *"did not quit within 1 seconds"* ]]
  [ ! -d "$TMPDIR/matez-init.lock" ]
}

@test "init fails when the target is not APFS and still releases the lock" {
  export MATEZ_TEST_FS_TYPE=hfs
  printf 'x' >"$MESSAGES_DIR/a.eml"

  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not APFS"* ]]
  [ ! -d "$TMPDIR/matez-init.lock" ]
}

@test "start bootstraps the watcher after init" {
  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]

  export MATEZ_TEST_AGENT_LOADED=0
  run "$MATEZ" start
  [ "$status" -eq 0 ]
  grep -qF "bootstrap" "$MATEZ_TEST_LAUNCHCTL_LOG"
}

@test "start restarts the watcher when already running" {
  run "$MATEZ" init -d "$MESSAGES_DIR"
  [ "$status" -eq 0 ]

  export MATEZ_TEST_AGENT_LOADED=1
  run "$MATEZ" start
  [ "$status" -eq 0 ]
  grep -qF "kickstart" "$MATEZ_TEST_LAUNCHCTL_LOG"
}

@test "stop is a no-op when the watcher is not running" {
  export MATEZ_TEST_AGENT_LOADED=0
  run "$MATEZ" stop
  [ "$status" -eq 0 ]
  [[ "$output" == *"not running"* ]]
}

@test "stop boots out the watcher when running" {
  export MATEZ_TEST_AGENT_LOADED=1
  run "$MATEZ" stop
  [ "$status" -eq 0 ]
  grep -qF "bootout" "$MATEZ_TEST_LAUNCHCTL_LOG"
}

@test "watch fails when the messages directory is missing" {
  export MAILMATE_MESSAGES_DIR="$BATS_TEST_TMPDIR/nonexistent"
  run "$MATEZ" watch
  [ "$status" -eq 1 ]
  [[ "$output" == *"folder not found"* ]]
}

@test "watch runs a full pass, filters fswatch to .eml only, and compresses event batches" {
  printf 'x' >"$MESSAGES_DIR/initial.eml"
  export MAILMATE_MESSAGES_DIR="$MESSAGES_DIR"
  export MATEZ_SETTLE_SECONDS=0
  export MATEZ_TEST_FSWATCH_CREATE_EML="$MESSAGES_DIR/arrived.eml"

  run "$MATEZ" watch
  [ "$status" -eq 0 ]

  grep -qF -- "--exclude .*" "$MATEZ_TEST_FSWATCH_LOG"
  grep -qF -- "--include \\.eml\$" "$MATEZ_TEST_FSWATCH_LOG"
  grep -qF "$MESSAGES_DIR/initial.eml" "$MATEZ_TEST_AFSCTOOL_LOG"
  grep -qF "$MESSAGES_DIR/arrived.eml" "$MATEZ_TEST_AFSCTOOL_LOG"
}

@test "package-release.sh builds mise-compatible semver and nightly tarballs with checksums" {
  local dist_semver="$BATS_TEST_TMPDIR/dist-semver"
  local dist_nightly="$BATS_TEST_TMPDIR/dist-nightly"
  local extract_dir="$BATS_TEST_TMPDIR/extract"
  mkdir -p "$extract_dir/semver" "$extract_dir/nightly"

  run "$PACKAGE_RELEASE" v1.2.3 "$dist_semver" 1.2.3
  [ "$status" -eq 0 ]
  [ -f "$dist_semver/matez-v1.2.3.tar.gz" ]
  [ -f "$dist_semver/SHA256SUMS.txt" ]
  (cd "$dist_semver" && shasum -a 256 -c SHA256SUMS.txt >/dev/null)

  tar -xzf "$dist_semver/matez-v1.2.3.tar.gz" -C "$extract_dir/semver"
  [ -x "$extract_dir/semver/matez-v1.2.3/bin/matez" ]
  run "$extract_dir/semver/matez-v1.2.3/bin/matez" --version
  [ "$status" -eq 0 ]
  [ "$output" = "matez 1.2.3" ]

  run "$PACKAGE_RELEASE" nightly "$dist_nightly" nightly+abc1234
  [ "$status" -eq 0 ]
  [ -f "$dist_nightly/matez-nightly.tar.gz" ]
  [ -f "$dist_nightly/SHA256SUMS.txt" ]
  (cd "$dist_nightly" && shasum -a 256 -c SHA256SUMS.txt >/dev/null)

  tar -xzf "$dist_nightly/matez-nightly.tar.gz" -C "$extract_dir/nightly"
  [ -x "$extract_dir/nightly/matez-nightly/bin/matez" ]
  run "$extract_dir/nightly/matez-nightly/bin/matez" --version
  [ "$status" -eq 0 ]
  [ "$output" = "matez nightly+abc1234" ]
}
