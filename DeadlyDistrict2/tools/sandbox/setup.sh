#!/bin/bash
# Deadly District 2: инструменты в «песочнице» (Debian 12 без видеокарты, без прав администратора
# и без доступа к файлам релизов GitHub).  Всё берётся из служебных ссылок refs/dd2-tools/* этого
# репозитория — их наполняет сценарий .github/workflows/dd2-tools.yml.
#
#   bash DeadlyDistrict2/tools/sandbox/setup.sh        поставить всё и запустить виртуальный экран
#   . ~/.cache/dd2/env.sh                              окружение (после этого: $GODOT --path ... )
#
# Что получается: официальный Godot 4.7.2 (редактор) и шаблоны экспорта для Windows и Linux,
# Xvfb (экран в памяти) и Mesa 25 — программный Vulkan (lavapipe) и OpenGL (llvmpipe).
set -e
C=/home/user/.cache/dd2
REPO=https://github.com/MatronixOwner/DeadlyDistrict.git
mkdir -p $C && cd $C
if [ ! -d relay ]; then git init -q relay; fi
fetch() {   # fetch <ref> <dir>
    if [ ! -d "$2" ]; then
        (cd relay && git fetch -q --depth 1 $REPO "refs/dd2-tools/$1" && mkdir -p "../$2" && git archive FETCH_HEAD | tar -x -C "../$2")
    fi
}
fetch godot godot-relay
fetch debs debs-relay
(cd godot-relay && sha256sum -c --quiet SHA256SUMS)
if [ ! -x godot/godot ]; then
    mkdir -p godot && (cd godot && unzip -q -o ../godot-relay/godot-editor-linux.zip && ln -sf "$(ls $C/godot/Godot_v*_linux.x86_64)" godot)
fi
T=/home/user/.local/share/godot/export_templates/4.7.2.stable
if [ ! -f $T/windows_release_x86_64.exe ]; then
    mkdir -p $T && unzip -q -o godot-relay/template-windows.zip -d $T && unzip -q -o godot-relay/template-linux.zip -d $T
fi
R=$C/root
if [ ! -x $R/usr/bin/Xvfb.dd2 ]; then
    rm -rf $R && mkdir -p $R
    for d in debs-relay/bookworm/*.deb debs-relay/backports/*.deb; do dpkg-deb -x "$d" $R/; done
    # Xvfb ищет xkbcomp строго в /usr/bin, куда без прав администратора ничего не положить:
    # путь в самой программе заменяется на /tmp/xkb (той же длины), а там — ссылка на наш каталог
    python3 - <<PY
src = open('$R/usr/bin/Xvfb', 'rb').read()
assert src.count(b'/usr/bin\0') == 1
open('$R/usr/bin/Xvfb.dd2', 'wb').write(src.replace(b'/usr/bin\0', b'/tmp/xkb\0'))
PY
    chmod +x $R/usr/bin/Xvfb.dd2
    cp $R/usr/share/vulkan/icd.d/lvp_icd.json $C/lvp_icd.json
fi
cat > $C/env.sh <<ENV
R=$R
export LD_LIBRARY_PATH=\$R/usr/lib/x86_64-linux-gnu:\$R/lib/x86_64-linux-gnu\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}
export LIBGL_DRIVERS_PATH=\$R/usr/lib/x86_64-linux-gnu/dri
export __EGL_VENDOR_LIBRARY_DIRS=\$R/usr/share/glvnd/egl_vendor.d
export VK_DRIVER_FILES=$C/lvp_icd.json
export VK_ICD_FILENAMES=$C/lvp_icd.json
export XKB_CONFIG_ROOT=\$R/usr/share/X11/xkb
export XDG_RUNTIME_DIR=/tmp/xdg-dd2
export DISPLAY=:99
export GODOT=$C/godot/godot
export PY=/home/user/.venvs/dd2/bin/python
mkdir -p \$XDG_RUNTIME_DIR && chmod 700 \$XDG_RUNTIME_DIR
ENV
. $C/env.sh
ln -sfn $R/usr/bin /tmp/xkb
if ! pgrep -f "[X]vfb.dd2 :99" > /dev/null; then
    (nohup $R/usr/bin/Xvfb.dd2 :99 -screen 0 1920x1080x24 -xkbdir $R/usr/share/X11/xkb -nolisten tcp > /tmp/xvfb.log 2>&1 &)
    sleep 2
fi
if [ ! -x /home/user/.venvs/dd2/bin/python ]; then
    python3 -m venv /home/user/.venvs/dd2
    /home/user/.venvs/dd2/bin/python -m pip install -q --upgrade pip
    /home/user/.venvs/dd2/bin/python -m pip install -q numpy pillow scipy bpy
fi
$GODOT --headless --version
$R/usr/bin/vulkaninfo --summary 2>/dev/null | grep -E "deviceName|driverInfo" | head -2
echo "DD2 sandbox ready"
