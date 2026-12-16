#!/usr/bin/env bash
# Turns the site's video copies of shows into MP3s. Run by .github/workflows/video-to-audio.yml.
set -euo pipefail
SITE=${SITE:-https://thecallective.com}
BUCKET=callective-clips
if [ -z "${R2_ACCOUNT_ID:-}" ] || [ -z "${AWS_ACCESS_KEY_ID:-}" ]; then echo "R2 secrets aren't set yet; nothing to do."; exit 0; fi
# Constant bitrate and no extra header: the clip tool finds a moment by bytes per second.
convert() { ffmpeg -nostdin -v error -y -i "$1" -vn -map 0:a:0 -ac 2 -ar 44100 -c:a libmp3lame -b:a 96k -write_xing 0 -id3v2_version 0 "$2"; }
len() { ffprobe -v error -show_entries format=duration -of csv=p=0 "$1" | cut -d. -f1; }
for id in $(curl -fsS "$SITE/api/shows" | jq -r '.copies[].id'); do
  type=$(curl -fsS -r 0-15 -o /dev/null -w '%{content_type}' "$SITE/api/show/$id.mp3")
  case "$type" in video/*) ;; *) continue ;; esac
  echo "Show $id is $type: converting"
  curl -fsS --retry 3 -o in.mp4 "$SITE/api/show/$id.mp3"
  convert in.mp4 out.mp3
  a=$(len in.mp4); b=$(len out.mp3)
  if [ $((a > b ? a - b : b - a)) -gt 5 ]; then echo "Show $id: length is off ($a s vs $b s), keeping the video copy"; continue; fi
  aws s3 cp out.mp3 "s3://$BUCKET/shows/$id.mp3" --endpoint-url "https://$R2_ACCOUNT_ID.r2.cloudflarestorage.com" --content-type audio/mpeg --metadata "sec=$b" --only-show-errors
  echo "Show $id: $(du -m in.mp4 | cut -f1) MB video -> $(du -m out.mp3 | cut -f1) MB audio"
  rm -f in.mp4 out.mp3
done
