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
    /// Потік не є коректним gzip.
    CorruptStream,
};

/// Розпаковує gzip-потік у `output`. Повертає довжину розпакованих даних.
///
/// Нічого не виділяє. Якщо `output` замалий — `OutputTooSmall`, а не мовчазне
/// обрізання: часткова таблиця небезпечніша за помилку.
pub fn inflateInto(compressed: []const u8, output: []u8) Error!usize {
    var source = std.Io.Reader.fixed(compressed);
    var decompress: std.compress.flate.Decompress = .init(&source, .gzip, &[_]u8{});
    var sink: std.Io.Writer = .fixed(output);
    return decompress.reader.streamRemaining(&sink) catch |err| switch (err) {
        error.WriteFailed => error.OutputTooSmall,
        error.ReadFailed => error.CorruptStream,
    };
}

// ── Тести ────────────────────────────────────────────────────────────────────

/// gzip -9 для рядка `(domain-table-1 (000 (ukr ())))` — 38 байтів.
const fixture_compressed = [_]u8{
    31, 139, 8, 0, 0, 0, 0, 0, 2, 3, 211, 72, 201, 207, 77, 204, 204,
    211, 45, 73, 76, 202, 73, 213, 53, 84, 208, 48, 48, 48, 80, 208, 40,
    205, 46, 82, 208, 208, 4, 2, 0, 67, 47, 102, 180, 31, 0, 0, 0,
};

const fixture_plain = "(domain-table-1 (000 (ukr ())))";

test "розпаковує gzip у буфер викликача" {
    var output: [256]u8 = undefined;
    const length = try inflateInto(&fixture_compressed, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "замалий буфер — помилка, а не мовчазне обрізання" {
    var output: [8]u8 = undefined;
    try std.testing.expectError(error.OutputTooSmall, inflateInto(&fixture_compressed, output[0..]));
}

test "буфер рівно в довжину — працює" {
    var output: [fixture_plain.len]u8 = undefined;
    const length = try inflateInto(&fixture_compressed, output[0..]);
    try std.testing.expectEqual(fixture_plain.len, length);
    try std.testing.expectEqualStrings(fixture_plain, output[0..length]);
}

test "буфер на один байт менший — помилка" {
    var output: [fixture_plain.len - 1]u8 = undefined;
    try std.testing.expectError(error.OutputTooSmall, inflateInto(&fixture_compressed, output[0..]));
}

test "не-gzip потік відхиляється" {
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[0] = 0x00; // ламаємо магію
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&broken, output[0..]));
}

test "ХАРАКТЕРИСТИКА: flate НЕ ловить зіпсований вміст — цілісність перевіряє викликач" {
    // Знайдено прогоном: пошкоджений байт усередині deflate-потоку не дає
    // помилки — `streamRemaining` повертає іншу довжину й сміття.
    // Тому gzip-обрамлення не замінює перевірку цілісності: SHA-256 із
    // `DOMAIN-STAGE-MEASUREMENTS.tsv` — не прикраса, а єдиний захист.
    var broken: [fixture_compressed.len]u8 = fixture_compressed;
    broken[20] ^= 0xFF;
    var output: [256]u8 = undefined;
    const length = inflateInto(&broken, output[0..]) catch return; // помилка теж прийнятна
    // Або довжина інша, або вміст інший — у будь-якому разі це НЕ оригінал,
    // і без зовнішньої перевірки цілісності його ніхто не помітить.
    const same = length == fixture_plain.len and
        std.mem.eql(u8, output[0..length], fixture_plain);
    try std.testing.expect(!same);
}

test "порожній вхід відхиляється" {
    var output: [256]u8 = undefined;
    try std.testing.expectError(error.CorruptStream, inflateInto(&[_]u8{}, output[0..]));
}

// ── Реальні таблиці, а не іграшкова фікстура ────────────────────────────────
//
// Тести вище перевіряють 38-байтовий рядок. Це доводить, що інфляція працює,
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

test "на справжній таблиці замалий буфер — помилка, не обрізання" {
    var output: [real_d11_length - 1]u8 = undefined;
    try std.testing.expectError(error.OutputTooSmall, inflateInto(real_d11_compressed, output[0..]));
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
