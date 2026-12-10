#!/bin/zsh
# Checks the speech tracker against simulated speech.
set -e
cd "$(dirname "$0")"
out=$(mktemp -d)
swiftc -O Tracking.swift Tests/check/main.swift -o "$out/check" && "$out/check"
