#!/bin/bash
# Downloads VLCKit for tvOS (TVVLCKit, VideoLAN, LGPL 2.1 or later) into Vendor/, checks it against VideoLAN's
# published SHA-256, and points Vendor/vlc-appletvos and Vendor/vlc-appletvsimulator at its framework folders.
# Nightdial plays channels and movies Apple's player can't show with it (HEVC or MPEG-2 channels, MKV movies).
set -euo pipefail
cd "$(dirname "$0")"
VERSION=3.7.4
URL="https://download.videolan.org/cocoapods/prod/TVVLCKit-3.0-20260930-0854.tar.xz"
SHA256=07892cae8e59e95a23f1fcf11692f802eae106312aa5ad9782faa2556b2d65d5
mkdir -p Vendor
if [ ! -d Vendor/TVVLCKit.xcframework ]; then
  curl -fL --retry 3 --retry-delay 5 -o Vendor/vlckit.tar.xz "$URL"
  echo "$SHA256  Vendor/vlckit.tar.xz" | shasum -a 256 -c -
  mkdir -p Vendor/unpack
  tar -xJf Vendor/vlckit.tar.xz -C Vendor/unpack
  fw=$(find Vendor/unpack -type d -name TVVLCKit.xcframework -prune | head -1)
  [ -n "$fw" ] || { echo "TVVLCKit.xcframework not found in the download"; exit 1; }
  mv "$fw" Vendor/TVVLCKit.xcframework
  find Vendor/unpack -maxdepth 3 -iname 'COPYING*' -exec cp {} Vendor/VLCKit-COPYING.txt \; || true
  rm -rf Vendor/unpack Vendor/vlckit.tar.xz
fi
device=$(find Vendor/TVVLCKit.xcframework -mindepth 1 -maxdepth 1 -type d -name 'tvos-*' ! -name '*simulator*' | head -1)
simulator=$(find Vendor/TVVLCKit.xcframework -mindepth 1 -maxdepth 1 -type d -name 'tvos-*simulator*' | head -1)
[ -n "$device" ] || { echo "no Apple TV slice in TVVLCKit.xcframework"; ls Vendor/TVVLCKit.xcframework; exit 1; }
ln -sfn "TVVLCKit.xcframework/$(basename "$device")" Vendor/vlc-appletvos
[ -n "$simulator" ] && ln -sfn "TVVLCKit.xcframework/$(basename "$simulator")" Vendor/vlc-appletvsimulator
echo "VLCKit $VERSION ready: $(ls Vendor/vlc-appletvos)"
