#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc Sources/GoogleCalendarAPI.swift Sources/GoogleAuth.swift Sources/Format.swift Sources/NotchViewModel.swift Sources/NotificationFeed.swift Tests/main.swift -o build/tests
./build/tests
