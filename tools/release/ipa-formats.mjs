// Readers for the two file formats the IPA check looks inside (add-open-distribution task 3.2): property lists (XML and
// binary `bplist00`, which Xcode writes for device builds) and Mach-O binaries (thin and fat), down to the code signature.
// No dependency and no macOS tool, so the fixture tests run anywhere.

// ------------------------------------------------------------------------------------------------ property lists

const XML_ENTITIES = { '&lt;': '<', '&gt;': '>', '&amp;': '&', '&quot;': '"', '&apos;': "'" };
const unescapeXml = (s) => s.replace(/&(lt|gt|amp|quot|apos);/g, (m) => XML_ENTITIES[m]);

function parseXmlPlist(text) {
  const tokens = [...text.replace(/<!--[\s\S]*?-->/g, '').matchAll(/<(\/?)([A-Za-z]+)(?:\s[^>]*?)?(\/?)>([^<]*)/g)];
  let i = tokens.findIndex((t) => t[2] === 'plist' && !t[1]) + 1;
  if (i === 0) throw new Error('not a property list (no <plist> element)');
  const value = () => {
    const [, close, tag, selfClose, rest] = tokens[i++];
    if (close) throw new Error(`unexpected </${tag}>`);
    if (tag === 'dict' || tag === 'array') {
      const out = tag === 'dict' ? {} : [];
      if (selfClose) return out;
      for (;;) {
        const next = tokens[i];
        if (!next) throw new Error(`<${tag}> is not closed`);
        if (next[1] && next[2] === tag) {
          i += 1;
          return out;
        }
        if (tag === 'dict') {
          if (next[2] !== 'key') throw new Error(`a dict holds <${next[2]}> where a <key> belongs`);
          i += 1;
          if (tokens[i] && tokens[i][1] && tokens[i][2] === 'key') i += 1;
          out[unescapeXml(next[4])] = value();
        } else {
          out.push(value());
        }
      }
    }
    const skipClose = () => {
      if (!selfClose && tokens[i] && tokens[i][1] && tokens[i][2] === tag) i += 1;
    };
    skipClose();
    if (tag === 'true') return true;
    if (tag === 'false') return false;
    if (tag === 'integer') return Number(rest.trim());
    if (tag === 'real') return Number(rest.trim());
    return selfClose ? '' : unescapeXml(rest);
  };
  return value();
}

function parseBinaryPlist(buf) {
  const trailer = buf.length - 32;
  const offsetSize = buf[trailer + 6];
  const refSize = buf[trailer + 7];
  const objectCount = Number(buf.readBigUInt64BE(trailer + 8));
  const topObject = Number(buf.readBigUInt64BE(trailer + 16));
  const tableOffset = Number(buf.readBigUInt64BE(trailer + 24));
  const readUInt = (at, size) => {
    let n = 0;
    for (let k = 0; k < size; k += 1) n = n * 256 + buf[at + k];
    return n;
  };
  const objectAt = (n) => {
    if (n >= objectCount) throw new Error('binary property list: object reference out of range');
    return readUInt(tableOffset + n * offsetSize, offsetSize);
  };
  const lengthAt = (at, low) => {
    if (low !== 0xf) return { length: low, start: at + 1 };
    const size = 1 << (buf[at + 1] & 0xf);
    return { length: readUInt(at + 2, size), start: at + 2 + size };
  };
  const parse = (n, depth) => {
    if (depth > 64) throw new Error('binary property list: nested too deeply');
    const at = objectAt(n);
    const type = buf[at] >> 4;
    const low = buf[at] & 0xf;
    switch (type) {
      case 0x0: return low === 0x9 ? true : low === 0x8 ? false : null;
      case 0x1: return readUInt(at + 1, 1 << low);
      case 0x2: return low === 3 ? buf.readDoubleBE(at + 1) : buf.readFloatBE(at + 1);
      case 0x3: return buf.readDoubleBE(at + 1);
      case 0x4: {
        const { length, start } = lengthAt(at, low);
        return buf.subarray(start, start + length);
      }
      case 0x5: {
        const { length, start } = lengthAt(at, low);
        return buf.toString('latin1', start, start + length);
      }
      case 0x6: {
        const { length, start } = lengthAt(at, low);
        return Buffer.from(buf.subarray(start, start + length * 2)).swap16().toString('utf16le');
      }
      case 0xa: {
        const { length, start } = lengthAt(at, low);
        return Array.from({ length }, (_, k) => parse(readUInt(start + k * refSize, refSize), depth + 1));
      }
      case 0xd: {
        const { length, start } = lengthAt(at, low);
        const out = {};
        for (let k = 0; k < length; k += 1) {
          out[parse(readUInt(start + k * refSize, refSize), depth + 1)] = parse(readUInt(start + (length + k) * refSize, refSize), depth + 1);
        }
        return out;
      }
      default: throw new Error(`binary property list: unknown object type 0x${type.toString(16)}`);
    }
  };
  return parse(topObject, 0);
}

/** A property list (XML or binary) as plain JavaScript values. Throws an Error with the reason. */
export function parsePlist(buf) {
  if (buf.subarray(0, 8).toString('latin1') === 'bplist00') return parseBinaryPlist(buf);
  return parseXmlPlist(buf.toString('utf8'));
}

// ---------------------------------------------------------------------------------------------------- Mach-O

export const CPU_ARM64 = 0x0100000c;
export const CPU_X86_64 = 0x01000007;
const CPU_NAMES = new Map([[CPU_ARM64, 'arm64'], [CPU_X86_64, 'x86_64'], [12, 'arm'], [7, 'i386'], [0x0200000c, 'arm64_32']]);
/** Mach-O `platform` values (LC_BUILD_VERSION): 2 is a real iPhone or iPad, 7 the iOS simulator. */
export const PLATFORM_IOS = 2;
const PLATFORM_NAMES = new Map([[1, 'macOS'], [2, 'iOS'], [3, 'tvOS'], [4, 'watchOS'], [5, 'bridgeOS'], [6, 'Mac Catalyst'], [7, 'iOS simulator'], [8, 'tvOS simulator'], [9, 'watchOS simulator'], [10, 'DriverKit'], [11, 'visionOS'], [12, 'visionOS simulator']]);
export const platformName = (p) => PLATFORM_NAMES.get(p) ?? `platform ${p}`;

const LC_CODE_SIGNATURE = 0x1d;
const LC_VERSION_MIN_IPHONEOS = 0x25;
const LC_VERSION_MIN_MACOSX = 0x24;
const LC_BUILD_VERSION = 0x32;
const CSMAGIC_EMBEDDED_SIGNATURE = 0xfade0cc0;
const CSMAGIC_CODEDIRECTORY = 0xfade0c02;
const CS_ADHOC = 0x2;
const CS_LINKER_SIGNED = 0x20000;
const SLOT_NAMES = new Map([[0, 'code directory'], [1, 'requirements'], [2, 'resource directory'], [3, 'application'], [4, 'entitlements (plist)'], [5, 'DER entitlements'], [7, 'DER entitlements'], [0x1000, 'alternate code directory'], [0x10000, 'CMS signature']]);

const version = (n) => `${n >>> 16}.${(n >>> 8) & 0xff}${n & 0xff ? `.${n & 0xff}` : ''}`;

/** What a Mach-O thin slice (the bytes from its own start) says: arch, platform, minimum OS, signature. */
function sliceFacts(buf, base) {
  const magic = buf.readUInt32LE(base);
  if (magic !== 0xfeedfacf && magic !== 0xfeedface) throw new Error('not a Mach-O slice');
  const header = magic === 0xfeedfacf ? 32 : 28;
  const cputype = buf.readInt32LE(base + 4) >>> 0;
  const ncmds = buf.readUInt32LE(base + 16);
  const facts = { arch: CPU_NAMES.get(cputype) ?? `cpu ${cputype}`, cputype, platform: null, minos: null, signature: null };
  let p = base + header;
  for (let i = 0; i < ncmds; i += 1) {
    const cmd = buf.readUInt32LE(p);
    const size = buf.readUInt32LE(p + 4);
    if (size < 8) throw new Error('broken load command');
    if (cmd === LC_BUILD_VERSION) {
      facts.platform = buf.readUInt32LE(p + 8);
      facts.minos = version(buf.readUInt32LE(p + 12));
    } else if (cmd === LC_VERSION_MIN_IPHONEOS && facts.platform === null) {
      facts.platform = PLATFORM_IOS;
      facts.minos = version(buf.readUInt32LE(p + 8));
    } else if (cmd === LC_VERSION_MIN_MACOSX && facts.platform === null) {
      facts.platform = 1;
      facts.minos = version(buf.readUInt32LE(p + 8));
    } else if (cmd === LC_CODE_SIGNATURE) {
      facts.signature = readSignature(buf, base + buf.readUInt32LE(p + 8), buf.readUInt32LE(p + 12));
    }
    p += size;
  }
  return facts;
}

/** The embedded signature blob: its slots, the code directory flags and team id, and whether a CMS signature has content. */
function readSignature(buf, at, size) {
  const sig = { slots: [], flags: null, adhoc: false, linkerSigned: false, teamId: null, cms: false, entitlements: false, problem: null };
  if (size === 0 || at + 12 > buf.length) return { ...sig, problem: 'the signature load command points outside the file' };
  if (buf.readUInt32BE(at) !== CSMAGIC_EMBEDDED_SIGNATURE) return { ...sig, problem: 'the signature is not an embedded signature super blob' };
  const count = buf.readUInt32BE(at + 8);
  for (let i = 0; i < count; i += 1) {
    const type = buf.readUInt32BE(at + 12 + i * 8);
    const offset = buf.readUInt32BE(at + 16 + i * 8);
    const blob = at + offset;
    const length = blob + 8 <= buf.length ? buf.readUInt32BE(blob + 4) : 0;
    sig.slots.push(SLOT_NAMES.get(type) ?? `slot 0x${type.toString(16)}`);
    if (type === 0 && buf.readUInt32BE(blob) === CSMAGIC_CODEDIRECTORY) {
      const codeVersion = buf.readUInt32BE(blob + 8);
      sig.flags = buf.readUInt32BE(blob + 12);
      sig.adhoc = (sig.flags & CS_ADHOC) !== 0;
      sig.linkerSigned = (sig.flags & CS_LINKER_SIGNED) !== 0;
      if (codeVersion >= 0x20200 && length >= 52) {
        const teamOffset = buf.readUInt32BE(blob + 48);
        if (teamOffset) sig.teamId = buf.toString('latin1', blob + teamOffset, buf.indexOf(0, blob + teamOffset));
      }
    }
    if (type === 0x10000 && length > 8) sig.cms = true; // an empty CMS blob (8 bytes) is what ad hoc signing writes
    if (type === 4 || type === 5 || type === 7) sig.entitlements = true;
    // The entitlements as the XML property list the signer embedded (blob magic 0xfade7171), for the isolation check.
    if (type === 5 && length > 8 && buf.readUInt32BE(blob) === 0xfade7171) sig.entitlementsPlist = buf.subarray(blob + 8, blob + length);
  }
  return sig;
}

/** True when the first bytes make it a Mach-O or a fat (universal) file. */
export function looksLikeMachO(buf) {
  if (buf.length < 8) return false;
  const be = buf.readUInt32BE(0);
  const le = buf.readUInt32LE(0);
  if (le === 0xfeedfacf || le === 0xfeedface) return true;
  return (be === 0xcafebabe || be === 0xcafebabf) && buf.readUInt32BE(4) > 0 && buf.readUInt32BE(4) < 20;
}

/** The slices of a Mach-O (one for a thin file): [{ arch, cputype, platform, minos, signature }]. Throws an Error. */
export function readMachO(buf) {
  const be = buf.readUInt32BE(0);
  if (be === 0xcafebabe || be === 0xcafebabf) {
    const wide = be === 0xcafebabf;
    const count = buf.readUInt32BE(4);
    const slices = [];
    for (let i = 0; i < count; i += 1) {
      const at = 8 + i * (wide ? 32 : 20);
      const offset = wide ? Number(buf.readBigUInt64BE(at + 8)) : buf.readUInt32BE(at + 8);
      slices.push(sliceFacts(buf, offset));
    }
    return slices;
  }
  return [sliceFacts(buf, 0)];
}
