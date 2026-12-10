import { createHash } from 'node:crypto';

/**
 * Deterministic test audio, generated without any encoder or third-party content.
 *
 * Format: MP3 (MPEG-1 Layer III, 44.1 kHz) built by hand from valid CBR frames whose side information
 * and main data are all zero. A decoder reads such a frame as 1152 samples of digital silence, so every
 * player and tool that accepts an MP3 accepts these files (verified with ffprobe and ffmpeg, see README).
 * Each file starts with a small ID3v2.3 tag that names the title, chapter and quality, which makes every
 * file (and its SHA-256) unique while the audio itself stays silent. Same inputs give the same bytes.
 *
 * Qualities: `standard` is 64 kbps mono (208 bytes per 26.1 ms frame, about 8 KB per second) and `high` is
 * 128 kbps stereo (417 bytes per frame, about 16 KB per second).
 */
export const QUALITIES = ['standard', 'high'] as const;
export type Quality = (typeof QUALITIES)[number];

export const AUDIO_MIME_TYPE = 'audio/mpeg';

const SAMPLE_RATE = 44100;
const SAMPLES_PER_FRAME = 1152;

export interface QualitySpec {
  readonly bitrateKbps: number;
  readonly channels: 1 | 2;
  readonly frameBytes: number;
  /** Bytes 1 to 3 of the frame header (byte 0 is 0xFF). */
  readonly header: readonly [number, number, number];
}

const SPECS: Readonly<Record<Quality, QualitySpec>> = {
  // 0xFB: MPEG-1, layer III, no CRC. 0x50: 64 kbps, 44.1 kHz, no padding. 0xC4: mono, original.
  standard: { bitrateKbps: 64, channels: 1, frameBytes: 208, header: [0xfb, 0x50, 0xc4] },
  // 0x90: 128 kbps, 44.1 kHz, no padding. 0x04: stereo, original.
  high: { bitrateKbps: 128, channels: 2, frameBytes: 417, header: [0xfb, 0x90, 0x04] },
};

export function qualitySpec(quality: Quality): QualitySpec {
  return SPECS[quality];
}

export function isQuality(value: string): value is Quality {
  return (QUALITIES as readonly string[]).includes(value);
}

/** Longest tag text kept; the tag is ASCII only (ISO-8859-1 text encoding). */
const TAG_TEXT_MAX = 200;

function uint32(n: number): Buffer {
  const b = Buffer.alloc(4);
  b.writeUInt32BE(n);
  return b;
}

function id3Tag(text: string): Buffer {
  const ascii = text
    .normalize('NFKD')
    .replace(/[^\x20-\x7e]/g, '?')
    .slice(0, TAG_TEXT_MAX);
  // TIT2 frame: encoding byte 0 (ISO-8859-1) followed by the text.
  const body = Buffer.concat([Buffer.from([0]), Buffer.from(ascii, 'latin1')]);
  const frame = Buffer.concat([Buffer.from('TIT2', 'latin1'), uint32(body.length), Buffer.from([0, 0]), body]);
  // Tag header: "ID3", version 2.3.0, no flags, synchsafe size.
  const size = frame.length;
  const header = Buffer.from([0x49, 0x44, 0x33, 3, 0, 0, (size >> 21) & 0x7f, (size >> 14) & 0x7f, (size >> 7) & 0x7f, size & 0x7f]);
  return Buffer.concat([header, frame]);
}

export function framesFor(durationSeconds: number): number {
  return Math.ceil((durationSeconds * SAMPLE_RATE) / SAMPLES_PER_FRAME);
}

/** Length of the audio in seconds as a decoder computes it (whole frames, so up to 26 ms over). */
export function exactSeconds(durationSeconds: number): number {
  return (framesFor(durationSeconds) * SAMPLES_PER_FRAME) / SAMPLE_RATE;
}

/** A silent MP3 of at least `durationSeconds` (whole frames) in the given quality, tagged with `label`. */
export function generateMp3(quality: Quality, durationSeconds: number, label: string): Buffer {
  const spec = SPECS[quality];
  const frames = framesFor(durationSeconds);
  const frame = Buffer.alloc(spec.frameBytes);
  frame[0] = 0xff;
  frame[1] = spec.header[0];
  frame[2] = spec.header[1];
  frame[3] = spec.header[2];
  const tag = id3Tag(label);
  const out = Buffer.alloc(tag.length + frames * spec.frameBytes);
  tag.copy(out, 0);
  for (let i = 0; i < frames; i++) frame.copy(out, tag.length + i * spec.frameBytes);
  return out;
}

export interface FileInfo {
  readonly sizeBytes: number;
  readonly sha256: string;
}

export function sha256Hex(data: Uint8Array): string {
  return createHash('sha256').update(data).digest('hex');
}

export function describeFile(data: Buffer): FileInfo {
  return { sizeBytes: data.length, sha256: sha256Hex(data) };
}
