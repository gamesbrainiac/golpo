#!/usr/bin/env bash
# Regenerates the audio metadata fixtures in this folder with ffmpeg.
#
# Each tagged fixture is one second of mono silence with the tags title
# "Fixture Title", artist "Fixture Author", album "Fixture Album" and track 1.
# Raw ADTS AAC cannot carry tags, so tagged.aac is untagged by design.
#
# Regenerating changes the bytes: update manifest.json (sizeBytes and sha256)
# to match the lines printed at the end.
set -euo pipefail

FFMPEG="${FFMPEG:-ffmpeg}"
cd "$(dirname "$0")"

TAGS=(
  -metadata title="Fixture Title"
  -metadata artist="Fixture Author"
  -metadata album="Fixture Album"
  -metadata track=1
)

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=16000:cl=mono -t 1 \
  -c:a libmp3lame -b:a 16k -ac 1 "${TAGS[@]}" tagged.mp3

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=16000:cl=mono -t 1 \
  -c:a aac -b:a 16k -ac 1 "${TAGS[@]}" tagged.m4a

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=16000:cl=mono -t 1 \
  -c:a aac -b:a 16k -ac 1 -f ipod "${TAGS[@]}" tagged.m4b

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=48000:cl=mono -t 1 \
  -c:a libopus -b:a 12k -ac 1 "${TAGS[@]}" tagged.opus

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=16000:cl=mono -t 1 \
  -c:a flac -ac 1 "${TAGS[@]}" tagged.flac

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=8000:cl=mono -t 1 \
  -c:a pcm_s16le -ac 1 "${TAGS[@]}" tagged.wav

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=16000:cl=mono -t 1 \
  -c:a aac -b:a 16k -ac 1 -f adts tagged.aac

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=16000:cl=mono -t 1 \
  -c:a libmp3lame -b:a 16k -ac 1 -map_metadata -1 untagged.mp3

# 64 zero bytes: not a valid MP3 stream.
head -c 64 /dev/zero > corrupt.mp3

for f in tagged.mp3 tagged.m4a tagged.m4b tagged.opus tagged.flac tagged.wav tagged.aac untagged.mp3 corrupt.mp3; do
  printf '%s %s bytes sha256 %s\n' "$f" "$(wc -c < "$f" | tr -d ' ')" "$(shasum -a 256 "$f" | cut -d' ' -f1)"
done
