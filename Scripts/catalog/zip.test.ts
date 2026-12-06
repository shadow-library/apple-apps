import { describe, expect, test } from 'bun:test';

import { crc32, readZip, writeZip, ZipFormatError } from './zip';

describe('zip', () => {
  test('should round-trip one member, deflated when it helps and stored when it does not', () => {
    const text = Buffer.from('[]\n'.repeat(500));
    const zipped = writeZip('0000.json', text);
    expect(zipped.length).toBeLessThan(text.length);
    expect(readZip(zipped)).toEqual([{ name: '0000.json', isDirectory: false, isSymbolicLink: false, data: text }]);
    const small = Buffer.from('x');
    expect(readZip(writeZip('a.json', small))[0].data).toEqual(small);
  });

  test('should write identical bytes for identical input', () => {
    const data = Buffer.from('{"a":1}'.repeat(100));
    expect(writeZip('a.json', data).equals(writeZip('a.json', data))).toBe(true);
  });

  test('should match the standard CRC-32 check value', () => {
    expect(crc32(Buffer.from('123456789'))).toBe(0xcbf43926);
  });

  test('should refuse a damaged archive', () => {
    const zipped = writeZip('a.json', Buffer.from('hello hello hello hello'));
    const damaged = Buffer.from(zipped);
    damaged[38] ^= 0xff;
    expect(() => readZip(damaged)).toThrow(ZipFormatError);
    expect(() => readZip(Buffer.from('nothing'))).toThrow(ZipFormatError);
  });
});
