# matez

Compress MailMate email with APFS transparent compression (LZFSE) to keep
`.eml` file sizes down on your local disk.

`matez` is a single command with four subcommands:

| Command         | Purpose                                                           |
| --------------- | ----------------------------------------------------------------- |
| `matez init`    | Set up: install deps, compress existing mail, install the watcher |
| `matez start`   | Start the watcher LaunchAgent                                     |
| `matez stop`    | Stop the watcher LaunchAgent                                      |
| `matez watch`   | Run the watcher in the foreground (normally launched by launchd)  |
| `matez -V`      | Print the installed `matez` version                               |

The watcher uses `fswatch` to notice new mail and `afsctool` to apply LZFSE
compression to `.eml` files that are not yet compressed, without changing
their modification times.

## Requirements

- macOS (the tool uses `launchctl`, `stat`/`find` APFS flags, and `afsctool`).
- Bash 5.0 or newer (`brew install bash`). macOS's built-in `/bin/bash` (3.2)
  is not supported and `matez` exits with an error if invoked under an older
  shell.
- [Homebrew](https://brew.sh), used to install `bash`, `afsctool`, and
  `fswatch`.
- A MailMate `Messages` folder on an APFS volume.

## Install

`matez` can be installed with [mise](https://mise.jdx.dev),
[basher](https://github.com/basherpm/basher), or [bpkg](https://github.com/bpkg/bpkg).

### mise

Install the latest stable semantic version release:

```sh
mise use -g github:disaac/matez
```

Install a specific version tag:

```sh
mise use -g github:disaac/matez@0.1.0
```

Install the rolling `nightly` prerelease built from `main`:

```sh
mise use -g 'github:disaac/matez[prerelease=true]@nightly'
```

Refresh an already installed `nightly` build to the latest commit on `main`:

```sh
mise install -f 'github:disaac/matez[prerelease=true]@nightly'
```

Declarative `mise.toml` examples:

```toml
[tools]
# Latest stable release
"github:disaac/matez" = "latest"

# Or pin a specific semantic version
# "github:disaac/matez" = "0.1.0"

# Or track the rolling nightly prerelease from main
# "github:disaac/matez" = { version = "nightly", prerelease = true }
```

### basher

```sh
basher install disaac/matez
```

### bpkg

```sh
bpkg install disaac/matez -g
```

`matez` declares `"global": "true"`, so the `-g` flag is optional. A global
install places the `matez` command in `${PREFIX}/bin` (`~/.local/bin` by
default).

## Usage

```sh
matez init          # install deps, compress existing mail, install the watcher
matez start         # start watching for new mail
matez stop          # stop watching
matez --version     # print version
```

`matez init` is idempotent and safe to re-run:

- it installs `afsctool` and `fswatch` only if missing
- it quits MailMate only if it is running (and reopens it). MailMate often
  takes a while to quit because it closes its IMAP connections first. `matez`
  waits up to 180 seconds; set `MATEZ_QUIT_SECONDS` to wait longer
- it pauses the watcher while it works
- it compresses only `.eml` files that are not compressed yet
- it installs the watcher copy and LaunchAgent only when they differ from
  what is already on disk

### Options

```sh
matez init -d "path/to/Messages"   # custom MailMate Messages folder
matez init -j 8                    # use 8 afsctool worker threads
```

## How it works

`matez init` installs a copy of itself to `~/.local/bin/matez` and creates a
LaunchAgent at `~/Library/LaunchAgents/local.matez.plist` that runs
`matez watch` in the background using the modern Bash executable detected
during setup. The agent keeps running (`KeepAlive`) and re-scans recent `.eml`
files after each batch of changes.

## Development

Development and CI share the same pinned tools via `mise.toml` (`arbitre`,
`bats`, `prek`, `shellcheck`, and `shfmt`).

```sh
mise install          # install dev tools declared in mise.toml
prek install          # enable pre-commit hooks from prek.toml
mise run check        # run shellcheck, shfmt, arbitre, and bats tests
```

Useful tasks:

- `mise run test`: run the BATS test suite (`bats tests/`)
- `mise run lint`: run `shellcheck`, `shfmt -d`, and `arbitre`
- `mise run fmt`: format shell scripts in place with `shfmt`
- `prek run --all-files`: run all configured pre-commit hooks manually

## Releases

GitHub Actions (`.github/workflows/ci-release.yml`) runs linting and macOS
tests before publishing releases:

- **Nightly (`nightly`)**: automatically updated as a rolling prerelease on
  pushes to `main` (and on a daily schedule when `main` advances).
- **Versioned (`vMAJOR.MINOR.PATCH`)**: published when a Semantic Versioning
  tag reachable from `main` is pushed. SemVer prerelease tags (for example
  `v1.0.0-rc.1`) are marked as prereleases.

Each release publishes `matez-<tag>.tar.gz` and `SHA256SUMS.txt` so `mise`
can install and verify the release automatically.
