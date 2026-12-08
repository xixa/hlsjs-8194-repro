#!/bin/sh
# Builds a synthetic fMP4 HLS VOD with the traits behind hls.js #8194:
# separate AAC audio track, elst media_time=2048 @ 48 kHz (-42.67 ms priming),
# and a final audio segment holding a single AAC frame.
set -eu
out="${1:-$(dirname "$0")/stream}"
rm -rf "$out" && mkdir -p "$out" && cd "$out"

font=/System/Library/Fonts/Supplemental/Arial.ttf

# 6.04 s video, keyframes only at 0/2/4 so the last video segment is a normal 4-6.04 s.
ffmpeg -hide_banner -loglevel error -y \
  -f lavfi -i "testsrc2=s=640x360:r=25:d=6.04" \
  -vf "drawtext=fontfile=$font:text='%{pts\:hms}':fontsize=40:fontcolor=white:box=1:boxcolor=black@0.6:x=20:y=20" \
  -c:v libx264 -profile:v main -pix_fmt yuv420p -g 1000 -sc_threshold 0 \
  -force_key_frames "0,2,4" \
  -hls_time 2 -hls_playlist_type vod -hls_segment_type fmp4 \
  -hls_fmp4_init_filename video_init.mp4 -hls_segment_filename 'video_%d.m4s' \
  video.m3u8

# 48 kHz AAC ending one frame past the 6 s boundary.
ffmpeg -hide_banner -loglevel error -y \
  -f lavfi -i "sine=frequency=440:sample_rate=48000:duration=6.003" \
  -c:a aac -b:a 64k \
  -hls_time 2 -hls_playlist_type vod -hls_segment_type fmp4 \
  -hls_fmp4_init_filename audio_init.mp4 -hls_segment_filename 'audio_%d.m4s' \
  audio.m3u8

# Set the audio edit list's media_time to 2048 samples (version-0 elst: type+16).
node -e '
const fs = require("fs");
const b = fs.readFileSync("audio_init.mp4");
const i = b.indexOf("elst");
if (i < 0) throw new Error("no elst box in audio_init.mp4");
if (b[i + 4] !== 0) throw new Error("expected a version-0 elst");
b.writeInt32BE(2048, i + 16);
fs.writeFileSync("audio_init.mp4", b);
'

cat > master.m3u8 <<'EOF'
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-INDEPENDENT-SEGMENTS
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",LANGUAGE="en",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=600000,RESOLUTION=640x360,FRAME-RATE=25.000,CODECS="avc1.4d401e,mp4a.40.2",AUDIO="aud"
video.m3u8
EOF

echo "built $(pwd)"
