#!/bin/bash
# Draws the window into a file with made-up data: screenshot.sh OUTPUT.png [options of scripts/screenshot/main.swift]
set -euo pipefail
cd "$(dirname "$0")/.."
tools=build/screenshot.noindex
mkdir -p "$tools"
swiftc -swift-version 6 -parse-as-library -emit-library -static -emit-module -module-name DietCore \
	-emit-module-path "$tools/DietCore.swiftmodule" -o "$tools/libDietCore.a" Sources/DietCore/*.swift
swiftc -swift-version 6 -I "$tools" -L "$tools" -lDietCore -o "$tools/screenshot" \
	Sources/Diet/{PanelView,FooterIcons,DietFile,Logo,Shortcut,JumpRope}.swift scripts/screenshot/*.swift
exec "$tools/screenshot" "$@"
