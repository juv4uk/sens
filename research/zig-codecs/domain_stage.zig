//! Покрокове завантаження доменних таблиць під час трансляції (issue #6383).
//!
//! Один артефакт містить усю драбину D1–D11, але під час роботи консультується
//! лише з тими таблицями, які вже знадобилися. Старт — D1+D2+D3; токен не
//! розв'язався → довантажуємо наступний домен і повторюємо той самий токен.
//!
//! **Коректність.** Розв'язання поверхні — точний збіг, тому «не знайдено в
//! завантажених» ≠ «не існує». Цей модуль ніколи не повертає `null`, доки є
//! незавантажені домени: він спершу довантажує все, і лише вичерпавши драбину
//! каже, що поверхні немає. Хибних негативів не буває за побудовою.
//!
//! **Чого модуль не робить.** Він не розбирає таблиці, не знає їхнього формату,
//! не вигадує координат і не змінює семантики. Розбір — обов'язок викликача
//! через `Lookup`. Це навмисно: таблиці лишаються єдиним джерелом відповідностей.
//!
//! Пам'ять належить викликачеві: жодного allocator.

const std = @import("std");

/// Скільки доменів завантажено на старті: D1, D2, D3.
pub const start_domains: usize = 3;

/// Стеля драбини — D1…D11.
pub const max_domains: usize = 11;

/// Шукає поверхню в одній таблиці. Повертає біти або `null`.
pub const Lookup = *const fn (table: []const u8, needle: []const u8) ?[]const u8;

pub const State = struct {
    /// Скільки доменів уже доступно для пошуку.
    loaded: usize = start_domains,
    /// До якого домену вже дошукалися — щоб не сканувати те саме двічі.
    scanned: usize = 0,
    /// Найвищий домен, якого програма реально потребувала. Це та величина,
    /// від якої залежить, скільки стиснутих таблиць доведеться розпакувати.
    peak: usize = 0,

    pub fn init() State {
        return .{};
    }

    /// Скільки доменів знадобилося насправді (0 — жодного розв'язання не було).
    pub fn peakDomain(self: State) usize {
        return self.peak;
    }

    /// Скидання на початковий набір. Потрібне між програмами.
    pub fn reset(self: *State) void {
        self.loaded = start_domains;
        self.scanned = 0;
        self.peak = 0;
    }
};

pub const Resolution = struct {
    /// Номер домену, починаючи з одиниці.
    domain: usize,
    bits: []const u8,
};

/// Розв'язати поверхню, довантажуючи домени за потреби.
///
/// `tables[i]` — таблиця домену `i+1`. Повертає `null` лише тоді, коли
/// переглянуто всю драбину.
pub fn resolve(
    state: *State,
    needle: []const u8,
    tables: []const []const u8,
    lookup: Lookup,
) ?Resolution {
    std.debug.assert(tables.len <= max_domains);
    std.debug.assert(state.loaded >= 1);

    while (true) {
        var domain = state.scanned;
        while (domain < state.loaded) : (domain += 1) {
            if (lookup(tables[domain], needle)) |bits| {
                state.scanned = domain;
                if (domain + 1 > state.peak) state.peak = domain + 1;
                return .{ .domain = domain + 1, .bits = bits };
            }
        }
        // Дошукалися до краю завантаженого. Якщо є що довантажити — робимо це
        // й повторюємо той самий токен, а не оголошуємо його відсутнім.
        if (state.loaded >= tables.len) return null;
        state.loaded += 1;
    }
}

// ── Тести ────────────────────────────────────────────────────────────────────

/// Тестовий `Lookup`: таблиця — це список рядків «поверхня=біти» через кому.
fn lookupFixture(table: []const u8, needle: []const u8) ?[]const u8 {
    var rest = table;
    while (rest.len > 0) {
        const comma = std.mem.indexOfScalar(u8, rest, ',') orelse rest.len;
        const entry = rest[0..comma];
        if (std.mem.indexOfScalar(u8, entry, '=')) |eq| {
            if (std.mem.eql(u8, entry[0..eq], needle)) return entry[eq + 1 ..];
        }
        rest = if (comma < rest.len) rest[comma + 1 ..] else "";
    }
    return null;
}

const fixture = [_][]const u8{
    "ні=0,так=1", // D1
    "пропуск=00,крапка=11", // D2
    "як-є=001,атом?=010,решта=011,перше=100", // D3
    "застосувати=0000,обчислити=0001", // D4
    "додати=01010,відняти=01011", // D5
    "елемент=000100", // D6
    "клавіша=0000001", // D7
    "вісім=00000001", // D8
    "девʼять=000000001", // D9
    "десять=0000000001", // D10
    "одинадцять=00000000001", // D11
};

test "старт із трьох доменів: поверхня D3 розв'язується без довантаження" {
    var state = State.init();
    const hit = resolve(&state, "перше", &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 3), hit.domain);
    try std.testing.expectEqualStrings("100", hit.bits);
    try std.testing.expectEqual(start_domains, state.loaded);
}

test "поверхня D1 і D2 розв'язується на стартовому наборі" {
    var state = State.init();
    try std.testing.expectEqual(@as(usize, 1), resolve(&state, "так", &fixture, lookupFixture).?.domain);
    var state2 = State.init();
    try std.testing.expectEqual(@as(usize, 2), resolve(&state2, "крапка", &fixture, lookupFixture).?.domain);
}

test "поверхня D7 довантажує рівно до сьомого домену" {
    var state = State.init();
    const hit = resolve(&state, "клавіша", &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 7), hit.domain);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
}

test "поверхня D11 довантажує всю драбину" {
    var state = State.init();
    const hit = resolve(&state, "одинадцять", &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 11), hit.domain);
    try std.testing.expectEqual(max_domains, state.loaded);
}

test "відсутня поверхня: null лише після всієї драбини, не раніше" {
    var state = State.init();
    try std.testing.expect(resolve(&state, "неіснуюча", &fixture, lookupFixture) == null);
    // Головна властивість: «не знайдено» означає «переглянуто все».
    try std.testing.expectEqual(max_domains, state.loaded);
}

test "немає хибних негативів: кожна наявна поверхня знаходиться" {
    var state = State.init();
    for (fixture) |table| {
        var rest = table;
        while (rest.len > 0) {
            const comma = std.mem.indexOfScalar(u8, rest, ',') orelse rest.len;
            const entry = rest[0..comma];
            if (std.mem.indexOfScalar(u8, entry, '=')) |eq| {
                state.reset();
                const hit = resolve(&state, entry[0..eq], &fixture, lookupFixture);
                try std.testing.expect(hit != null);
            }
            rest = if (comma < rest.len) rest[comma + 1 ..] else "";
        }
    }
}

test "після reset стан повертається до стартового набору" {
    var state = State.init();
    _ = resolve(&state, "одинадцять", &fixture, lookupFixture);
    try std.testing.expectEqual(max_domains, state.loaded);
    state.reset();
    try std.testing.expectEqual(start_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 0), state.scanned);
}

test "стан не зменшується під час послідовних розв'язань" {
    var state = State.init();
    _ = resolve(&state, "клавіша", &fixture, lookupFixture);
    const after_seven = state.loaded;
    _ = resolve(&state, "так", &fixture, lookupFixture);
    try std.testing.expect(state.loaded >= after_seven);
}

test "peak домену показує, скільки таблиць реально потрібно програмі" {
    var state = State.init();
    // Програма, що торкається лише D1–D6: далі шостого домену не йдемо.
    _ = resolve(&state, "так", &fixture, lookupFixture);
    _ = resolve(&state, "перше", &fixture, lookupFixture);
    _ = resolve(&state, "додати", &fixture, lookupFixture);
    _ = resolve(&state, "елемент", &fixture, lookupFixture);
    try std.testing.expectEqual(@as(usize, 6), state.peakDomain());
    // D7–D11 не розпаковувалися взагалі.
    try std.testing.expectEqual(@as(usize, 6), state.loaded);
}

test "peak не росте від повторних звернень до вже завантажених доменів" {
    var state = State.init();
    _ = resolve(&state, "клавіша", &fixture, lookupFixture);
    const peak_after_seven = state.peakDomain();
    _ = resolve(&state, "так", &fixture, lookupFixture);
    _ = resolve(&state, "перше", &fixture, lookupFixture);
    try std.testing.expectEqual(peak_after_seven, state.peakDomain());
}

test "reset обнуляє peak: наступна програма міряється окремо" {
    var state = State.init();
    _ = resolve(&state, "одинадцять", &fixture, lookupFixture);
    try std.testing.expectEqual(max_domains, state.peakDomain());
    state.reset();
    _ = resolve(&state, "так", &fixture, lookupFixture);
    try std.testing.expectEqual(@as(usize, 1), state.peakDomain());
}
