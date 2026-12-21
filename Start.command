#!/bin/bash
set -eu
cd "$(dirname "$0")"
./build.sh
open "build/SEU Calendar.app"
