#!/bin/bash
# Test clips for the pretend provider: H.264 and HEVC channels, an MP4 movie, and an MKV with two audio tracks and subtitles.
set -euo pipefail
out=$1; mkdir -p "$out"
src() { echo "-f lavfi -i testsrc2=size=$1:rate=25:duration=$2 -f lavfi -i sine=frequency=440:sample_rate=48000:duration=$2"; }
h264="-c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 25 -b:v 1500k"
hevc="-c:v libx265 -preset ultrafast -pix_fmt yuv420p -x265-params keyint=25:log-level=error -tag:v hvc1 -b:v 1200k"
q="-hide_banner -loglevel error -y"
ffmpeg $q $(src 1280x720 60) $h264 -c:a aac -ac 2 -f mpegts "$out/h264-long.ts"
ffmpeg $q $(src 1280x720 60) ${hevc/-tag:v hvc1/} -c:a aac -ac 2 -f mpegts "$out/hevc-long.ts"
for c in h264 hevc; do ffmpeg $q -i "$out/$c-long.ts" -c copy -f segment -segment_time 4 -segment_format mpegts "$out/$c-seg%d.ts"; done
ffmpeg $q $(src 1280x720 120) $h264 -c:a aac -ac 2 -movflags +faststart "$out/movie.mp4"
printf '1\n00:00:01,000 --> 00:01:50,000\nTest subtitle\n' > "$out/s.srt"
ffmpeg $q $(src 1280x720 120) -f lavfi -i sine=frequency=880:sample_rate=48000:duration=120 -i "$out/s.srt" -map 0:v -map 1:a -map 2:a -map 3:s $hevc -c:a ac3 -c:s srt \
  -metadata:s:a:0 language=eng -metadata:s:a:0 title=English -metadata:s:a:1 language=spa -metadata:s:a:1 title=Spanish -metadata:s:s:0 language=eng "$out/movie.mkv"
ls -la "$out" | head -60
