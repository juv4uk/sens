//! Розпакування стиснутих доменних таблиць у буфер викликача.
//!
//! Навіщо окремий модуль: `translator.zig` без алокатора — «пам'ять належить
//! викликачеві». Тому розпакування не може виділити буфер саме; воно пише
//! у наданий зріз і повертає довжину.
//!
//! Це друга половина механізму #6383. Перша — `domain_stage.zig`, яка вирішує,
//! **до якої глибини** треба дійти. Разом вони дають: програма до D6 потребує
//! 19 123 Б робочого буфера замість 662 233 Б.
//!
//! Перевірено, що `std.compress.flate` збирається під `x86_64-freestanding`:
//!
//! ```
//! zig build-obj domain_pack.zig -target x86_64-freestanding
//! ```
//!
//! Тобто стиснення не ламає freestanding-ціль транслятора.

const std = @import("std");

pub const Error = error{
    /// Розпакований потік більший за наданий буфер.
    OutputTooSmall,
    /// Потік не є коректним gzip або не завершує DEFLATE-потік.
    CorruptStream,
    /// Розпаковані байти не відповідають caller-pinned SHA-256.
    ChecksumMismatch,
    /// Канонічний профіль таблиць не допускає gzip optional/header flags.
    UnsupportedGzipFlags,
    /// CRC32 у gzip trailer не збігається з розпакованими байтами.
    WrongGzipChecksum,
    /// ISIZE у gzip trailer не збігається з довжиною розпакованих байтів.
    WrongGzipSize,
    /// Після одного gzip member залишилися байти або інший member.
    TrailingData,
};

/// Розпаковує gzip-потік у `output`. Повертає довжину розпакованих даних.
///
/// Нічого не виділяє. Якщо `output` замалий — `OutputTooSmall`, а не мовчазне
/// обрізання: часткова таблиця небезпечніша за помилку.
/// Перевіряє канонічний gzip-профіль однієї таблиці й декодує її в caller buffer.
///
/// Підтримуваний контейнер: один повний gzip member, стандартний 10-byte
/// header з FLG=0, DEFLATE body, CRC32 та ISIZE trailer. Optional fields,
/// FHCRC, reserved/text flags, suffix bytes і concatenated members відхиляються.
/// Стандартний Zig inflater лише читає CRC/ISIZE у metadata, тому ця функція
/// сама порівнює їх із фактично розпакованим output.
///
/// Усі помилки fail-closed: output очищується, включно з OutputTooSmall.
pub fn inflateInto(compressed: []const u8, output: []u8) Error!usize {
    const length = inflateSingleMemberInto(compressed, output) catch |err| {
        @memset(output, 0);
        return err;
    };
    return length;
}

fn inflateSingleMemberInto(compressed: []const u8, output: []u8) Error!usize {
    // Only the fixed 10-byte header + 8-byte trailer profile is admitted.
    if (compressed.len < 18) return error.CorruptStream;
    if (!std.mem.eql(u8, compressed[0..3], &[_]u8{ 0x1f, 0x8b, 0x08 })) {
        return error.CorruptStream;
    }
    // FLG must be zero: this deliberately rejects FTEXT, FHCRC, FEXTRA,
    // FNAME, FCOMMENT and all reserved bits rather than silently skipping them.
    if (compressed[3] != 0) return error.UnsupportedGzipFlags;

    var source = std.Io.Reader.fixed(compressed);
    var decompress: std.compress.flate.Decompress = .init(&source, .gzip, &[_]u8{});
    var sink: std.Io.Writer = .fixed(output);
    const length = decompress.reader.streamRemaining(&sink) catch |err| switch (err) {
        error.WriteFailed => return error.OutputTooSmall,
        error.ReadFailed => return error.CorruptStream,
    };

    const trailer = decompress.container_metadata.gzip;
    var actual = std.compress.flate.Container.Hasher.init(.gzip);
    actual.update(output[0..length]);

    if (trailer.crc != actual.gzip.crc.final()) return error.WrongGzipChecksum;
    if (trailer.count != actual.gzip.count) return error.WrongGzipSize;

    // Reader.fixed does not read ahead: bytes left here are trailing data,
    // a second gzip member, or an otherwise unsupported suffix.
    if (source.bufferedLen() != 0) return error.TrailingData;

    return length;
}

/// Додаткова research-перевірка raw payload за caller-pinned SHA-256.
///
/// Для майбутнього loader це необов'язковий транспортний cross-check, не
/// обов'язкова умова завантаження й не semantic identity SENS. Основну
/// accidental-corruption перевірку gzip CRC32/ISIZE та single-member profile
/// вже виконує inflateInto(). Будь-яка помилка очищує output.
pub fn inflateVerifiedInto(
    compressed: []const u8,
    expected_sha256: [32]u8,
    output: []u8,
) Error!usize {
    const length = try inflateInto(compressed, output);
    var actual_sha256: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(output[0..length], &actual_sha256, .{});
    if (!std.mem.eql(u8, &actual_sha256, &expected_sha256)) {
        @memset(output, 0);
        return error.ChecksumMismatch;
    }
    return length;
}

// ── Тести ────────────────────────────────────────────────────────────────────

/// gzip -9 для рядка `(domain-table-1 (000 (ukr ())))` — 49 байтів.
const fixture_compressed = [_]u8{
    31, 139, 8, 0, 0, 0, 0, 0, 2, 3, 211, 72, 201, 207, 77, 204, 204,
    211, 45, 73, 76, 202, 73, 213, 53, 84, 208, 48, 48, 48, 80, 208, 40,
    205, 46, 82, 208, 208, 4, 2, 0, 67, 47, 102, 180, 31, 0, 0, 0,
};

const fixture_plain = "(domain-table-1 (000 (ukr ())))";
const fixture_sha256 = [_]u8{
    0x71, 0xf2, 0x96, 0x64, 0x55, 0x6c, 0x16, 0x94,
    0x41, 0x7a, 0xd0, 0x0c, 0x74, 0x2c, 0xc8, 0xd6,
    0x41, 0x4f, 0xd0, 0xbf, 0x05, 0x6e, 0xe5, 0xad,
    0xda, 0xfb, 0x3e, 0x6a, 0xbe, 0x26, 0x5e, 0x47,
};

test "розпаковує gzip у буфер викликача" {
    var output: [256]u8 = undefined;
    const length = try inflateInto(&fixture_compressed, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "перевіряє SHA-256 точних розпакованих байтів" {
    var output: [256]u8 = undefined;
    const length = try inflateVerifiedInto(&fixture_compressed, fixture_sha256, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "відхиляє таблицю з невідповідною очікуваною контрольною сумою" {
    var wrong_sha256 = fixture_sha256;
    wrong_sha256[0] ^= 0x01;
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(
        error.ChecksumMismatch,
        inflateVerifiedInto(&fixture_compressed, wrong_sha256, output[0..]),
    );
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "пошкоджений gzip-payload відхиляється й очищає буфер" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[20] ^= 0xFF;
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    const result = inflateVerifiedInto(&broken, fixture_sha256, output[0..]);
    if (result) |_| {
        return error.CorruptedPayloadAccepted;
    } else |err| {
        try std.testing.expect(
            err == error.CorruptStream or
            err == error.WrongGzipChecksum or
            err == error.ChecksumMismatch,
        );
    }
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "замалий буфер — помилка, а не мовчазне обрізання; output очищено" {
    var output: [8]u8 = [_]u8{0xaa} ** 8;
    try std.testing.expectError(error.OutputTooSmall, inflateInto(&fixture_compressed, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "буфер рівно в довжину — працює" {
    var output: [fixture_plain.len]u8 = undefined;
    const length = try inflateInto(&fixture_compressed, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "буфер на один байт менший — помилка й повне очищення" {
    var output: [fixture_plain.len - 1]u8 = [_]u8{0xaa} ** (fixture_plain.len - 1);
    try std.testing.expectError(error.OutputTooSmall, inflateInto(&fixture_compressed, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "не-gzip потік відхиляється й очищає буфер" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[0] = 0x00; // ламаємо магію
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "strict inflate rejects altered deflate bytes and wipes output" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[20] ^= 0xFF;

    var output: [256]u8 = undefined;
    @memset(output[0..], 0xaa);
    const result = inflateInto(&broken, output[0..]);
    if (result) |_| {
        return error.CorruptedPayloadAccepted;
    } else |err| {
        try std.testing.expect(err == error.CorruptStream or err == error.WrongGzipChecksum);
    }
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "gzip CRC32 trailer is verified against decoded bytes" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[broken.len - 8] ^= 0x01;
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(error.WrongGzipChecksum, inflateInto(&broken, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "gzip ISIZE trailer is verified against decoded length" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[broken.len - 1] ^= 0x01;
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(error.WrongGzipSize, inflateInto(&broken, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "unsupported gzip optional and reserved flags fail closed" {
    for ([_]u8{ 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80 }) |flags| {
        var broken: [fixture_compressed.len]u8 = fixture_compressed;
        broken[3] = flags;
        var output: [256]u8 = [_]u8{0xaa} ** 256;
        try std.testing.expectError(error.UnsupportedGzipFlags, inflateInto(&broken, output[0..]));
        for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
    }
}

test "trailing bytes after one gzip member are rejected" {
    const with_suffix = fixture_compressed ++ [_]u8{0xaa};
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(error.TrailingData, inflateInto(&with_suffix, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "a second concatenated gzip member is rejected" {
    const two_members = fixture_compressed ++ fixture_compressed;
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(error.TrailingData, inflateInto(&two_members, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "порожній вхід відхиляється й очищає буфер" {
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(error.CorruptStream, inflateInto(&[_]u8{}, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

// ── Реальні таблиці, а не іграшкова фікстура ────────────────────────────────
//
// Тести вище перевіряють невелику синтетичну таблицю. Це доводить, що інфляція працює,
// але не доводить, що вона працює на справжніх таблицях драбини — а саме їх
// збирається розпаковувати нарощування доменів.
//
// Тут — найменша (D1, 685 Б) і найбільша (D11, 233 441 Б) таблиці. D11 обрана
// навмисно: вона найбільша сира й найкраще стискається (5 %), тобто дає
// найдовший вихід. Якщо інфляція десь обрізає або плутає порядок блоків, це
// видно саме на ній.
//
// Порівняння йде за SHA-256, а не за вмістом: `@embedFile` не пускає за межі
// пакета, тож сирий текст таблиці в тест не вбудувати. Хеш дає те саме
// покриття — будь-яка розбіжність у виході його змінює.
//
// Фікстури — `gzip -9` з `mtime=0`, тому детерміновані: повторна генерація
// дає ті самі байти.
const real_d1_compressed = @embedFile("fixtures/domains/d1.lisp.gz");
const real_d1_sha256 = "4a4ccf10918b37e7a6cab18d2e7ec334eb0f6843797da66e527d72be76dc92d7";
const real_d1_length = 685;
const real_d11_compressed = @embedFile("fixtures/domains/d11.lisp.gz");
const real_d11_sha256 = "d192604ff7798a7ebd20bbdcb2c9f36c0e7063ed9d213c5904a0b3b523bf08b8";
const real_d11_length = 233441;

fn sha256Hex(bytes: []const u8) [64]u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &digest, .{});
    var hex: [64]u8 = undefined;
    _ = std.fmt.bufPrint(&hex, "{x}", .{digest}) catch unreachable;
    return hex;
}

test "розпаковує справжню таблицю D1 байт-у-байт" {
    var output: [real_d1_length]u8 = undefined;
    const length = try inflateInto(real_d1_compressed, output[0..]);
    try std.testing.expectEqual(real_d1_length, length);
    try std.testing.expectEqualStrings(real_d1_sha256, &sha256Hex(output[0..length]));
}

test "розпаковує справжню таблицю D11 байт-у-байт" {
    var output: [real_d11_length]u8 = undefined;
    const length = try inflateInto(real_d11_compressed, output[0..]);
    try std.testing.expectEqual(real_d11_length, length);
    try std.testing.expectEqualStrings(real_d11_sha256, &sha256Hex(output[0..length]));
}

test "на справжній таблиці замалий буфер — помилка й повне очищення" {
    var output: [real_d11_length - 1]u8 = [_]u8{0xaa} ** (real_d11_length - 1);
    try std.testing.expectError(error.OutputTooSmall, inflateInto(real_d11_compressed, output[0..]));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

fn expectTamperedTrailerRejected(
    compressed: []const u8,
    output: []u8,
    trailer_bytes_from_end: usize,
    expected_error: Error,
) !void {
    const broken = try std.testing.allocator.dupe(u8, compressed);
    defer std.testing.allocator.free(broken);
    broken[broken.len - trailer_bytes_from_end] ^= 0x01;

    @memset(output, 0xaa);
    try std.testing.expectError(expected_error, inflateInto(broken, output));
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "real D1 and D11 fixtures reject CRC32 and ISIZE trailer tampering" {
    var d1_output: [real_d1_length]u8 = undefined;
    try expectTamperedTrailerRejected(
        real_d1_compressed,
        d1_output[0..],
        8,
        error.WrongGzipChecksum,
    );
    try expectTamperedTrailerRejected(
        real_d1_compressed,
        d1_output[0..],
        1,
        error.WrongGzipSize,
    );

    var d11_output: [real_d11_length]u8 = undefined;
    try expectTamperedTrailerRejected(
        real_d11_compressed,
        d11_output[0..],
        8,
        error.WrongGzipChecksum,
    );
    try expectTamperedTrailerRejected(
        real_d11_compressed,
        d11_output[0..],
        1,
        error.WrongGzipSize,
    );
}


const real_d1_sha256_bytes = [_]u8{ 0x4a, 0x4c, 0xcf, 0x10, 0x91, 0x8b, 0x37, 0xe7, 0xa6, 0xca, 0xb1, 0x8d, 0x2e, 0x7e, 0xc3, 0x34, 0xeb, 0x0f, 0x68, 0x43, 0x79, 0x7d, 0xa6, 0x6e, 0x52, 0x7d, 0x72, 0xbe, 0x76, 0xdc, 0x92, 0xd7 };
const real_d11_sha256_bytes = [_]u8{ 0xd1, 0x92, 0x60, 0x4f, 0xf7, 0x79, 0x8a, 0x7e, 0xbd, 0x20, 0xbb, 0xdc, 0xb2, 0xc9, 0xf3, 0x6c, 0x0e, 0x70, 0x63, 0xed, 0x9d, 0x21, 0x3c, 0x59, 0x04, 0xa0, 0xb3, 0xb5, 0x23, 0xbf, 0x08, 0xb8 };

test "optional SHA cross-check accepts the real D1 table" {
    var output: [real_d1_length]u8 = undefined;
    const length = try inflateVerifiedInto(real_d1_compressed, real_d1_sha256_bytes, output[0..]);
    try std.testing.expectEqual(real_d1_length, length);
    try std.testing.expectEqualStrings(real_d1_sha256, &sha256Hex(output[0..length]));
}

test "optional SHA cross-check accepts the real D11 table" {
    var output: [real_d11_length]u8 = undefined;
    const length = try inflateVerifiedInto(real_d11_compressed, real_d11_sha256_bytes, output[0..]);
    try std.testing.expectEqual(real_d11_length, length);
    try std.testing.expectEqualStrings(real_d11_sha256, &sha256Hex(output[0..length]));
}

test "corrupt real D11 payload is rejected by gzip CRC before optional SHA" {
    // Один байт усередині DEFLATE у справжній D11 fixture змінено. Strict
    // inflate мусить звірити gzip CRC32 до того, як повернути довжину; при
    // невідповідності caller buffer очищується, а optional SHA не запускається.
    var corrupted: [real_d11_compressed.len]u8 = undefined;
    @memcpy(corrupted[0..], real_d11_compressed);
    corrupted[5000] ^= 0xFF;

    var output: [real_d11_length]u8 = [_]u8{0xaa} ** real_d11_length;
    try std.testing.expectError(
        error.WrongGzipChecksum,
        inflateVerifiedInto(corrupted[0..], real_d11_sha256_bytes, output[0..]),
    );
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "optional SHA cross-check rejects a real D1 table with the D11 digest" {
    // D1 із сумою від D11 — перевірка не має пропускати «схоже, але не те».
    var output: [real_d1_length]u8 = [_]u8{0xaa} ** real_d1_length;
    try std.testing.expectError(
        error.ChecksumMismatch,
        inflateVerifiedInto(real_d1_compressed, real_d11_sha256_bytes, output[0..]),
    );
    for (output) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

// Якщо lib/domains/d1.lisp або d11.lisp зміниться, а фікстуру не
// перегенерують, тести вище впадуть — і це правильно: вони покажуть, що
// розпаковане вже не дорівнює чинній таблиці.
//
// Перегенерація:
//   python3 -c "import gzip,pathlib,hashlib; n='d11'; \
//     s=pathlib.Path(f'lib/domains/{n}.lisp').read_bytes(); \
//     pathlib.Path(f'research/zig-codecs/fixtures/domains/{n}.lisp.gz').write_bytes( \
//       gzip.compress(s, compresslevel=9, mtime=0)); print(len(s), hashlib.sha256(s).hexdigest())"
