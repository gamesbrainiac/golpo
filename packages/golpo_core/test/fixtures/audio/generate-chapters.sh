#!/usr/bin/env bash
# Regenerates the chapter fixtures in this folder with ffmpeg.
#
# Each is three seconds of mono silence titled "The Hobbit" by
# "J. R. R. Tolkien" with three chapters:
#   0.000 "An Unexpected Party", 1.000 "Roast Mutton", 2.250 "A Short Rest".
# chapters-v23.mp3 uses ID3v2.3 and leaves the second chapter untitled.
#
# ffmpeg writes both chapter forms of MP4 (a QuickTime chapter text track and
# a Nero chpl atom), ID3v2 CHAP frames with a CTOC table of contents for MP3,
# and CHAPTERnnn Vorbis comments for Opus. Its FLAC muxer writes no chapters,
# so chapters.flac gets the same comments as plain tags. chapters.m4b also
# embeds a 64x64 cover.
#
# Regenerating changes the bytes: update manifest.json (sizeBytes and sha256)
# to match the lines printed at the end. The other fixtures come from
# generate.sh.
set -euo pipefail

FFMPEG="${FFMPEG:-ffmpeg}"
cd "$(dirname "$0")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

chapters() {
  local second_title="$1"
  printf ';FFMETADATA1\ntitle=The Hobbit\nartist=J. R. R. Tolkien\n'
  printf '\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=1000\ntitle=An Unexpected Party\n'
  printf '\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=1000\nEND=2250\n'
  if [ -n "$second_title" ]; then printf 'title=%s\n' "$second_title"; fi
  printf '\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=2250\nEND=3000\ntitle=A Short Rest\n'
}
chapters "Roast Mutton" > "$WORK/meta.txt"
chapters "" > "$WORK/untitled.txt"

"$FFMPEG" -hide_banner -loglevel error -y -f lavfi -i color=c=0x3060a0:s=64x64 \
  -frames:v 1 "$WORK/small.png"

Q=(-hide_banner -loglevel error -y -fflags +bitexact)
SILENCE=(-f lavfi -t 3 -i anullsrc=r=16000:cl=mono)
META=(-map_metadata 1 -map_chapters 1)

"$FFMPEG" "${Q[@]}" "${SILENCE[@]}" -i "$WORK/meta.txt" -i "$WORK/small.png" \
  -map 0:a -map 2:v "${META[@]}" -c:a aac -b:a 16k -ac 1 -c:v copy \
  -disposition:v attached_pic -f ipod chapters.m4b
"$FFMPEG" "${Q[@]}" "${SILENCE[@]}" -i "$WORK/meta.txt" -map 0:a "${META[@]}" \
  -c:a libmp3lame -b:a 16k -ac 1 -id3v2_version 4 chapters.mp3
"$FFMPEG" "${Q[@]}" "${SILENCE[@]}" -i "$WORK/untitled.txt" -map 0:a "${META[@]}" \
  -c:a libmp3lame -b:a 16k -ac 1 -id3v2_version 3 chapters-v23.mp3
# ffmpeg's FLAC muxer does not write chapters, so the comments are set as
# plain tags (in the same CHAPTERnnn form other taggers write).
"$FFMPEG" "${Q[@]}" "${SILENCE[@]}" -map_metadata -1 \
  -metadata title="The Hobbit" -metadata artist="J. R. R. Tolkien" \
  -metadata CHAPTER001=00:00:00.000 -metadata CHAPTER001NAME="An Unexpected Party" \
  -metadata CHAPTER002=00:00:01.000 -metadata CHAPTER002NAME="Roast Mutton" \
  -metadata CHAPTER003=00:00:02.250 -metadata CHAPTER003NAME="A Short Rest" \
  -c:a flac -ac 1 chapters.flac
"$FFMPEG" "${Q[@]}" -f lavfi -t 3 -i anullsrc=r=48000:cl=mono -i "$WORK/meta.txt" \
  -map 0:a "${META[@]}" -c:a libopus -b:a 12k -ac 1 chapters.opus

for f in chapters.m4b chapters.mp3 chapters-v23.mp3 chapters.flac chapters.opus; do
  printf '%s %s bytes sha256 %s\n' "$f" "$(wc -c < "$f" | tr -d ' ')" "$(shasum -a 256 "$f" | cut -d' ' -f1)"
done
