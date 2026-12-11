<?php
// Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
//
// ext/zlib is compiled into the standard PHP builds (Windows zip, Debian/Ubuntu, Homebrew).
// gzdecode() would do everything in one call but exposes neither the FNAME header field nor the
// trailer, so the header is parsed by hand and the raw deflate stream is inflated incrementally
// with inflate_init(ZLIB_ENCODING_RAW) / inflate_add() in 1 MiB input chunks.
// inflate_get_read_len() says where the deflate data ended, i.e. where the 8-byte trailer
// (CRC-32 and size mod 2^32, little-endian) starts. Raw inflate does not check the trailer, so
// tasks/gunzip/README.md asks for the CRC-32 the way fileio computes it: the same hand-written
// table loop over unpack('C*'), not hash('crc32b') or crc32().
declare(strict_types=1);

const FHCRC = 2, FEXTRA = 4, FNAME = 8, FCOMMENT = 16;
const CHUNK = 1 << 20;
const CRC_SLICE = 65536;

/** @return int[] the 256-entry CRC-32 (IEEE, reflected 0xEDB88320) lookup table */
function make_table(): array
{
    $table = [];
    for ($n = 0; $n < 256; $n++) {
        $c = $n;
        for ($k = 0; $k < 8; $k++) {
            $c = ($c & 1) ? (0xEDB88320 ^ ($c >> 1)) : ($c >> 1);
        }
        $table[] = $c;
    }
    return $table;
}

function main(string $path): void
{
    $data = file_get_contents($path);
    if (substr($data, 0, 3) !== "\x1f\x8b\x08") {
        fwrite(STDERR, "not a gzip/deflate file\n");
        exit(1);
    }
    $flags = ord($data[3]);
    $pos = 10;
    if ($flags & FEXTRA) {
        $pos += 2 + unpack('v', $data, $pos)[1];
    }
    $name = '';
    if ($flags & FNAME) {
        $end = strpos($data, "\0", $pos);
        $name = substr($data, $pos, $end - $pos);
        $pos = $end + 1;
    }
    if ($flags & FCOMMENT) {
        $pos = strpos($data, "\0", $pos) + 1;
    }
    if ($flags & FHCRC) {
        $pos += 2;
    }

    $ctx = inflate_init(ZLIB_ENCODING_RAW);
    $table = make_table();
    $crc = 0xFFFFFFFF;
    $size = $lines = 0;
    $len = strlen($data);
    for ($start = $pos; $start < $len; $start += CHUNK) {
        $out = inflate_add($ctx, substr($data, $start, CHUNK), ZLIB_SYNC_FLUSH);
        if ($out === false) {
            fwrite(STDERR, "inflate failed\n");
            exit(1);
        }
        $size += strlen($out);
        $lines += substr_count($out, "\n");
        // 64 KiB slices, like fileio: unpack('C*') on a whole multi-MB output would build a huge array.
        $outLen = strlen($out);
        for ($o = 0; $o < $outLen; $o += CRC_SLICE) {
            foreach (unpack('C*', substr($out, $o, CRC_SLICE)) as $b) {
                $crc = $table[($crc ^ $b) & 0xFF] ^ ($crc >> 8);
            }
        }
        if (inflate_get_status($ctx) === ZLIB_STREAM_END) {
            break;
        }
    }
    if (inflate_get_status($ctx) !== ZLIB_STREAM_END) {
        fwrite(STDERR, "truncated deflate stream\n");
        exit(1);
    }
    [, $wantCrc, $wantSize] = unpack('V2', $data, $pos + inflate_get_read_len($ctx));
    $crc ^= 0xFFFFFFFF;
    if ($wantCrc !== $crc || $wantSize !== $size % (1 << 32)) {
        fwrite(STDERR, "gzip trailer mismatch\n");
        exit(1);
    }

    echo "name=$name\n";
    echo "bytes=$size\n";
    echo "lines=$lines\n";
    printf("crc32=%08x\n", $wantCrc);
}

main($argv[1]);
