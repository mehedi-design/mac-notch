#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc Sources/GoogleCalendarAPI.swift Tests/main.swift -o build/tests
./build/tests
