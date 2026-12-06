//! Розпакування стиснутих доменних таблиць у буфер викликача.
//!
//! Навіщо окремий модуль: `translator.zig` без алокатора — «пам'ять належить
//! викликачеві». Тому розпакування не може виділити буфер саме; воно пише
//! у наданий зріз і повертає довжину.
//!
//! Це дослідницький transport adapter для майбутнього loader-а #6383.
//! `domain_stage.zig` визначає потрібну глибину, а цей модуль декодує окремий
//! payload у caller-owned буфер. Сума raw D1–D6 дорівнює 19 123 Б із 662 233 Б
//! для всієї драбини; це розміри джерел, не замір фактичного RSS або інтеграції.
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
    /// Не канонічний member: помилковий header/deflate/trailer або хвостові байти.
    CorruptStream,
    /// Розпаковані байти не відповідають очікуваному SHA-256.
    ChecksumMismatch,
};

/// Внутрішня реалізація канонічної односегментної gzip-декомпресії.
///
/// Профіль вбудованих доменних payload-ів навмисно вузький: 10-байтовий
/// gzip header із FLG=0, один завершений member, жодних хвостових байтів.
/// CRC32 та ISIZE перевіряються відносно фактично розпакованого payload.
/// Optional gzip fields (FEXTRA/FNAME/FCOMMENT/FHCRC/FTEXT) і reserved bits
/// відхиляються, бо generated fixtures їх не використовують.
///
/// Це accidental-corruption gate для transport bytes, не захист від
/// ворожої підміни й не семантична ідентичність SENS.
fn inflateCanonicalInto(compressed: []const u8, output: []u8) Error!usize {
    // Zig stdlib пропускає optional gzip fields і FHCRC, а reserved FLG bits
    // не відхиляє. Для канонічного артефакту приймаємо лише FLG=0.
    if (compressed.len < 10 or
        compressed[0] != 0x1f or
        compressed[1] != 0x8b or
        compressed[2] != 0x08 or
        compressed[3] != 0x00)
    {
        return error.CorruptStream;
    }

    var source = std.Io.Reader.fixed(compressed);
    var decompress: std.compress.flate.Decompress = .init(&source, .gzip, &[_]u8{});
    var sink: std.Io.Writer = .fixed(output);
    const length = decompress.reader.streamRemaining(&sink) catch |err| switch (err) {
        error.WriteFailed => return error.OutputTooSmall,
        error.ReadFailed => return error.CorruptStream,
    };

    // Після одного gzip trailer жоден suffix або другий member не є
    // частиною payload-слота таблиці.
    if (source.bufferedLen() != 0) return error.CorruptStream;

    // Decompress читає CRC32/ISIZE, але не порівнює їх із output.
    const trailer = decompress.container_metadata.gzip;
    var hasher = std.compress.flate.Container.Hasher.init(.gzip);
    hasher.update(output[0..length]);
    if (trailer.crc != hasher.gzip.crc.final() or
        trailer.count != hasher.gzip.count)
    {
        return error.CorruptStream;
    }

    return length;
}

/// Розпаковує gzip у caller-owned буфер.
///
/// На будь-якій помилці очищає весь output: частковий або неперевірений
/// payload не залишається доступним як випадково придатна таблиця.
pub fn inflateInto(compressed: []const u8, output: []u8) Error!usize {
    return inflateCanonicalInto(compressed, output) catch |err| {
        @memset(output, 0);
        return err;
    };
}

/// Необов'язковий дослідницький digest-gate поверх канонічного gzip decode.
///
/// Очікуваний SHA-256 стосується лише raw transport payload. Він не є
/// доменною ідентичністю, семантичним доказом або обов'язковою передумовою
/// TableLoader; довірений вбудований gzip payload перевіряється CRC32/ISIZE.
/// При mismatch output очищається перед поверненням помилки.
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

/// Детермінований gzip fixture для `(domain-table-1 (000 (ukr ()))` — 48 байтів.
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

fn expectOutputCleared(output: []const u8) !void {
    for (output) |byte| {
        try std.testing.expectEqual(@as(u8, 0), byte);
    }
}

fn expectCorruptAndCleared(compressed: []const u8) !void {
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(error.CorruptStream, inflateInto(compressed, output[0..]));
    try expectOutputCleared(output[0..]);
}

test "відхиляє таблицю з невідповідною очікуваною контрольною сумою та очищає буфер" {
    var wrong_sha256 = fixture_sha256;
    wrong_sha256[0] ^= 0x01;
    var output: [256]u8 = [_]u8{0xaa} ** 256;
    try std.testing.expectError(
        error.ChecksumMismatch,
        inflateVerifiedInto(&fixture_compressed, wrong_sha256, output[0..]),
    );
    try expectOutputCleared(output[0..]);
}

test "пошкоджений deflate payload відхиляється за CRC32 і очищає буфер" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[20] ^= 0xFF;
    try expectCorruptAndCleared(&broken);
}

test "пошкоджений CRC32 у gzip trailer відхиляється" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[fixture_compressed.len - 8] ^= 0x01;
    try expectCorruptAndCleared(&broken);
}

test "пошкоджений ISIZE у gzip trailer відхиляється" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[fixture_compressed.len - 1] ^= 0x01;
    try expectCorruptAndCleared(&broken);
}

test "додаткові gzip header flags відхиляються за канонічним профілем FLG=0" {
    const flags = [_]u8{ 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0xe0 };
    for (flags) |flag| {
        var broken: [fixture_compressed.len]u8 = fixture_compressed;
        broken[3] = flag;
        try expectCorruptAndCleared(&broken);
    }
}

test "хвостовий байт після gzip member відхиляється" {
    var with_suffix: [fixture_compressed.len + 1]u8 = undefined;
    @memcpy(with_suffix[0..fixture_compressed.len], &fixture_compressed);
    with_suffix[fixture_compressed.len] = 0xaa;
    try expectCorruptAndCleared(&with_suffix);
}

test "другий gzip member після таблиці відхиляється" {
    var concatenated: [fixture_compressed.len * 2]u8 = undefined;
    @memcpy(concatenated[0..fixture_compressed.len], &fixture_compressed);
    @memcpy(concatenated[fixture_compressed.len..], &fixture_compressed);
    try expectCorruptAndCleared(&concatenated);
}

test "замалий буфер очищається перед поверненням OutputTooSmall" {
    var output: [8]u8 = [_]u8{0xaa} ** 8;
    try std.testing.expectError(error.OutputTooSmall, inflateInto(&fixture_compressed, output[0..]));
    try expectOutputCleared(output[0..]);
}
test "буфер рівно в довжину — працює" {
    var output: [fixture_plain.len]u8 = undefined;
    const length = try inflateInto(&fixture_compressed, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "буфер на один байт менший — помилка і повне очищення" {
    var output: [fixture_plain.len - 1]u8 = [_]u8{0xaa} ** (fixture_plain.len - 1);
    try std.testing.expectError(error.OutputTooSmall, inflateInto(&fixture_compressed, output[0..]));
    try expectOutputCleared(output[0..]);
}

test "не-gzip потік відхиляється і очищає буфер" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[0] = 0x00; // ламаємо magic
    try expectCorruptAndCleared(&broken);
}

test "порожній вхід відхиляється і очищає буфер" {
    try expectCorruptAndCleared(&[_]u8{});
}

// ── Реальні таблиці, а не іграшкова фікстура ────────────────────────────────
//
// Тести вище перевіряють 48-байтовий gzip fixture. Це доводить, що інфляція працює,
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

test "на справжній таблиці замалий буфер — помилка й очищення, не обрізання" {
    var output: [real_d11_length - 1]u8 = [_]u8{0xaa} ** (real_d11_length - 1);
    try std.testing.expectError(error.OutputTooSmall, inflateInto(real_d11_compressed, output[0..]));
    try expectOutputCleared(output[0..]);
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
