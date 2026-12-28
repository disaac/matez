# shellcheck shell=bash
# shellcheck disable=SC2034
# basher package metadata
# https://github.com/basherpm/basher
#
# The only executable is `bin/matez`; basher installs it on PATH as `matez`.
# It provides the `init`, `start`, `stop`, and `watch` subcommands.
BINS="bin/matez"

# No runtime dependencies on other shell packages.
DEPS=""
