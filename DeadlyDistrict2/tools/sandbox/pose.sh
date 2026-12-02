#!/bin/bash
# Человек в позах: bash tools/sandbox/pose.sh КАРТИНКА.png ЧЕЛОВЕК анимация@секунда ... [side]
. /home/user/.cache/dd2/env.sh
cd "$(dirname "$0")/../.."
timeout 400 $GODOT --path . --rendering-driver vulkan --audio-driver Dummy --resolution 1600x700 res://tests/pose_view.tscn -- "$@" 2>&1 | grep -v "^$\|xkbcommon\|^Godot Engine\|Vulkan 1"
