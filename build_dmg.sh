#!/bin/zsh
set -e
cd "$(dirname "$0")"

APP="sshWatcher"
DMG="sshWatcher.dmg"
TMP_RW="dmg_rw.dmg"
VOL="sshWatcher"
STAGE="dmg_stage"

rm -f "$DMG" "$TMP_RW"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

# 可写镜像 → 挂载 → 设置卷图标 → 卸载 → 转只读压缩
hdiutil create -size 20m -fs HFS+ -volname "$VOL" -ov "$TMP_RW" >/dev/null
hdiutil attach "$TMP_RW" -mountpoint "/tmp/$VOL" -noautofsck >/dev/null
cp -R "$STAGE/$APP.app" "/tmp/$VOL/"
ln -s /Applications "/tmp/$VOL/Applications"
cp AppIcon.icns "/tmp/$VOL/.VolumeIcon.icns"
# 让 Finder 使用自定义卷图标
SetFile -a C "/tmp/$VOL" 2>/dev/null || true
hdiutil detach "/tmp/$VOL" >/dev/null
hdiutil convert "$TMP_RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
rm -f "$TMP_RW"
rm -rf "$STAGE"

echo "Built DMG: $(pwd)/$DMG"
ls -lh "$DMG"
