//! Різні записи одного точного значення мусять давати той самий потік тритів.
//!
//! Це ловить клас дефектів, який тест «1,25 → 5/4» пропускав: обидва операнди
//! там однозначні, тож перевертання цифр у `u256ToDecimal` було невидимим —
//! `1000` ставало `0001`, і `1е-3` давало `1/1` замість `1/1000`.
//!
//! Issue #6383, критерій побайтової еквівалентності: перевіряємо не магічні
//! рядки тритів, а рівність двох незалежних записів одного значення.
//!
//! Запуск: zig test translator_equivalence_test.zig

const std = @import("std");
const translator = @import("translator.zig");

fn expectSameTrits(left: []const u8, right: []const u8) !void {
    var first: [4096]translator.Trit = undefined;
    var second: [4096]translator.Trit = undefined;

    const left_len = try translator.Translator.translate(left, first[0..]);
    const right_len = try translator.Translator.translate(right, second[0..]);

    try std.testing.expectEqualSlices(
        translator.Trit,
        second[0..right_len],
        first[0..left_len],
    );
}

test "десятковий запис дорівнює явному частковому" {
    try expectSameTrits("1,25", "(частка 5 4)");
    try expectSameTrits("1,250", "(частка 5 4)");
}

test "від'ємний показник дорівнює явному знаменнику" {
    try expectSameTrits("1е-3", "(частка 1 1000)");
    try expectSameTrits("1e-3", "(частка 1 1000)");
    try expectSameTrits("1е-2", "(частка 1 100)");
}

test "багатозначний знаменник скорочується до точного" {
    try expectSameTrits("2е-3", "(частка 1 500)");
    try expectSameTrits("5е-3", "(частка 1 200)");
}
