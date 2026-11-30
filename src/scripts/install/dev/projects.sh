#!/bin/bash

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/projects.sh
source "$DIR/../../lib/projects.sh"

run_clone_all
