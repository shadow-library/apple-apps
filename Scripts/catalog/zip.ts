import { deflateRawSync, inflateRawSync } from 'node:zlib';

const END_SIGNATURE = 0x06054b50;
const CENTRAL_SIGNATURE = 0x02014b50;
const LOCAL_SIGNATURE = 0x04034b50;
const DOS_DATE = 0x21;

const TABLE = Array.from({ length: 256 }, (_, index) => {
  let value = index;
  for (let bit = 0; bit < 8; bit += 1) value = value & 1 ? 0xedb88320 ^ (value >>> 1) : value >>> 1;
  return value >>> 0;
});

export function crc32(data: Uint8Array): number {
  let crc = 0xffffffff;
  for (const byte of data) crc = TABLE[(crc ^ byte) & 0xff] ^ (crc >>> 8);
  return (crc ^ 0xffffffff) >>> 0;
}

export interface ZipMember {
  name: string;
  isDirectory: boolean;
  isSymbolicLink: boolean;
  data: Buffer;
}

export function writeZip(name: string, data: Buffer, compression: 'deflate' | 'stored' = 'deflate'): Buffer {
  const deflated = compression === 'stored' ? data : deflateRawSync(data, { level: 9 });
  const method = deflated.length < data.length ? 8 : 0;
  const body = method === 8 ? deflated : data;
  const nameBytes = Buffer.from(name, 'utf8');
  const crc = crc32(data);

  const local = Buffer.alloc(30);
  local.writeUInt32LE(LOCAL_SIGNATURE, 0);
  local.writeUInt16LE(20, 4);
  local.writeUInt16LE(method, 8);
  local.writeUInt16LE(DOS_DATE, 12);
  local.writeUInt32LE(crc, 14);
  local.writeUInt32LE(body.length, 18);
  local.writeUInt32LE(data.length, 22);
  local.writeUInt16LE(nameBytes.length, 26);

  const central = Buffer.alloc(46);
  central.writeUInt32LE(CENTRAL_SIGNATURE, 0);
  central.writeUInt16LE(20, 4);
  central.writeUInt16LE(20, 6);
  central.writeUInt16LE(method, 10);
  central.writeUInt16LE(DOS_DATE, 14);
  central.writeUInt32LE(crc, 16);
  central.writeUInt32LE(body.length, 20);
  central.writeUInt32LE(data.length, 24);
  central.writeUInt16LE(nameBytes.length, 28);

  const localSize = local.length + nameBytes.length + body.length;
  const end = Buffer.alloc(22);
  end.writeUInt32LE(END_SIGNATURE, 0);
  end.writeUInt16LE(1, 8);
  end.writeUInt16LE(1, 10);
  end.writeUInt32LE(central.length + nameBytes.length, 12);
  end.writeUInt32LE(localSize, 16);
  return Buffer.concat([local, nameBytes, body, central, nameBytes, end]);
}

export class ZipFormatError extends Error {}

export function readZip(archive: Buffer, maximumEntries = 4, maximumBytes = 32 << 20): ZipMember[] {
  const floor = Math.max(0, archive.length - 22 - 0xffff);
  let end = -1;
  for (let offset = archive.length - 22; offset >= floor; offset -= 1) {
    if (archive.readUInt32LE(offset) === END_SIGNATURE) {
      end = offset;
      break;
    }
  }
  if (end < 0) throw new ZipFormatError('no end of central directory');
  const count = archive.readUInt16LE(end + 10);
  const size = archive.readUInt32LE(end + 12);
  const start = archive.readUInt32LE(end + 16);
  if (count > maximumEntries) throw new ZipFormatError('too many entries');
  if (count === 0xffff || size === 0xffffffff || start === 0xffffffff) throw new ZipFormatError('zip64 is not supported');
  if (start + size > end) throw new ZipFormatError('the central directory is out of bounds');

  const members: ZipMember[] = [];
  let cursor = start;
  for (let index = 0; index < count; index += 1) {
    if (cursor + 46 > end || archive.readUInt32LE(cursor) !== CENTRAL_SIGNATURE) throw new ZipFormatError('a central directory record is damaged');
    const flags = archive.readUInt16LE(cursor + 8);
    const method = archive.readUInt16LE(cursor + 10);
    const crc = archive.readUInt32LE(cursor + 16);
    const compressed = archive.readUInt32LE(cursor + 20);
    const expanded = archive.readUInt32LE(cursor + 24);
    const nameLength = archive.readUInt16LE(cursor + 28);
    const extraLength = archive.readUInt16LE(cursor + 30);
    const commentLength = archive.readUInt16LE(cursor + 32);
    const madeBy = archive.readUInt16LE(cursor + 4);
    const attributes = archive.readUInt32LE(cursor + 38);
    const offset = archive.readUInt32LE(cursor + 42);
    const name = archive.subarray(cursor + 46, cursor + 46 + nameLength).toString('utf8');
    if (cursor + 46 + nameLength + extraLength + commentLength > end) throw new ZipFormatError('a central directory record is out of bounds');
    cursor += 46 + nameLength + extraLength + commentLength;
    if (flags & 1) throw new ZipFormatError('encrypted entries are not supported');
    if (expanded > maximumBytes) throw new ZipFormatError('an entry is too large');
    if (offset + 30 > start || archive.readUInt32LE(offset) !== LOCAL_SIGNATURE) throw new ZipFormatError('a local header is damaged');
    const dataStart = offset + 30 + archive.readUInt16LE(offset + 26) + archive.readUInt16LE(offset + 28);
    if (dataStart + compressed > start) throw new ZipFormatError('an entry is out of bounds');
    const body = archive.subarray(dataStart, dataStart + compressed);
    let data: Buffer;
    if (method === 0) data = Buffer.from(body);
    else if (method === 8) data = inflateRawSync(body, { maxOutputLength: Math.max(1, maximumBytes) });
    else throw new ZipFormatError(`method ${method} is not supported`);
    if (data.length !== expanded || crc32(data) !== crc) throw new ZipFormatError('an entry does not match its checksum');
    const isSymbolicLink = madeBy >>> 8 === 3 && ((attributes >>> 16) & 0xf000) === 0xa000;
    members.push({ name, isDirectory: name.endsWith('/'), isSymbolicLink, data });
  }
  return members;
}
