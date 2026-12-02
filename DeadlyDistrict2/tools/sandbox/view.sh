#!/bin/bash
# Посмотреть модель: bash tools/sandbox/view.sh МОДЕЛЬ.glb КАРТИНКА.png [анимация [секунда]]
. /home/user/.cache/dd2/env.sh
D="$(cd "$(dirname "$0")" && pwd)"
timeout 300 $GODOT --path "$D/modelview" --rendering-driver vulkan --audio-driver Dummy --resolution 1600x900 -- "$@" 2>&1 | grep -v "^$\|xkbcommon\|^Godot Engine\|Vulkan 1"
