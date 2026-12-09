#!/usr/bin/env bash
# Regenerates the audio metadata fixtures in this folder with ffmpeg.
#
# Each tagged fixture is one second of mono silence with the tags title
# "Fixture Title", artist "Fixture Author", album "Fixture Album" and track 1.
# Raw ADTS AAC cannot carry tags, so tagged.aac is untagged by design.
#
# Cover fixtures embed a generated 64x64 PNG ("small") or a 3000x2000 JPEG
# ("large", to exercise downscaling). Other variants: an album-artist-only
# file, per-format untagged files, an MP3 without a Xing header (duration by
# walking frames), and an MP3 whose title is invalid UTF-8.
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

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i color=c=0x3060a0:s=64x64 \
  -frames:v 1 "$WORK/small.png"
"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i "color=c=0xc08040:s=3000x2000,drawbox=x=500:y=400:w=2000:h=1200:color=0x203060:t=fill" \
  -frames:v 1 -q:v 5 "$WORK/large.jpg"

SILENCE=(-f lavfi -i anullsrc=r=16000:cl=mono -t 1)
BARE=(-fflags +bitexact -map_metadata -1)

# Untagged variants (no encoder tag either).
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" "${BARE[@]}" \
  -c:a aac -b:a 16k -ac 1 untagged.m4a
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" "${BARE[@]}" \
  -c:a flac -ac 1 untagged.flac
"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=48000:cl=mono -t 1 "${BARE[@]}" \
  -c:a libopus -b:a 12k -ac 1 untagged.opus
"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i anullsrc=r=8000:cl=mono -t 1 "${BARE[@]}" \
  -c:a pcm_s16le -ac 1 untagged.wav

# MP3 with no Xing/Info header: duration needs a frame walk.
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" "${BARE[@]}" \
  -c:a libmp3lame -b:a 16k -ac 1 -write_xing 0 -id3v2_version 0 untagged-noxing.mp3

# Album artist only (no artist tag).
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" -fflags +bitexact -map_metadata -1 \
  -metadata title="Fixture Title" -metadata album_artist="Fixture Album Artist" -metadata composer="Fixture Narrator" -metadata date=2021 -metadata disc=2 \
  -c:a libmp3lame -b:a 16k -ac 1 albumartist-only.mp3
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" -fflags +bitexact -map_metadata -1 \
  -metadata title="Fixture Title" -metadata album_artist="Fixture Album Artist" -metadata composer="Fixture Narrator" -metadata date=2021 -metadata disc=2 \
  -c:a flac -ac 1 albumartist-only.flac

# Title that is not valid UTF-8 inside an ID3v2.4 UTF-8 frame.
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" -fflags +bitexact -map_metadata -1 \
  -id3v2_version 4 -metadata title=$'\xff\xfe\x80\xc3' -metadata artist=$'Fixture\xff' \
  -c:a libmp3lame -b:a 16k -ac 1 badtags.mp3

# Embedded covers.
for variant in small large; do
  if [ "$variant" = small ]; then COVER="$WORK/small.png"; else COVER="$WORK/large.jpg"; fi
  "$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" -i "$COVER" -map 0:a -map 1:v \
    -c:a libmp3lame -b:a 16k -ac 1 -t 1 -c:v copy -id3v2_version 3 "${TAGS[@]}" \
    -metadata:s:v title="Cover" -metadata:s:v comment="Cover (front)" "cover-$variant.mp3"
done
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" -i "$WORK/small.png" -map 0:a -map 1:v \
  -c:a aac -b:a 16k -ac 1 -t 1 -c:v copy -disposition:v attached_pic "${TAGS[@]}" cover-small.m4a
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" -i "$WORK/large.jpg" -map 0:a -map 1:v \
  -c:a aac -b:a 16k -ac 1 -t 1 -c:v copy -disposition:v attached_pic -f ipod "${TAGS[@]}" cover-large.m4b
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" -i "$WORK/small.png" -map 0:a -map 1:v \
  -c:a flac -ac 1 -t 1 -c:v copy -disposition:v attached_pic "${TAGS[@]}" cover-small.flac
"$FFMPEG" -hide_banner -loglevel error -y "${SILENCE[@]}" -i "$WORK/large.jpg" -map 0:a -map 1:v \
  -c:a flac -ac 1 -t 1 -c:v copy -disposition:v attached_pic "${TAGS[@]}" cover-large.flac

# 64 zero bytes: not a valid MP3 stream.
head -c 64 /dev/zero > corrupt.mp3
# A FLAC cut off inside its stream header.
head -c 20 tagged.flac > truncated.flac

for f in $(ls | grep -v -e generate.sh -e manifest.json); do
  printf '%s %s bytes sha256 %s\n' "$f" "$(wc -c < "$f" | tr -d ' ')" "$(shasum -a 256 "$f" | cut -d' ' -f1)"
done
