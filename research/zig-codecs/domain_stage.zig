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
//! `tables` тут уже є готовими зрізами `[]const u8`: модуль не виконує gzip-
//! декомпресію. Реальне відкладене розпакування та економія RAM — окрема,
//! ще не перевірена інтеграція викликача.
//!
//! Пам'ять належить викликачеві: жодного allocator.

const std = @import("std");

/// Скільки доменів завантажено на старті: D1, D2, D3.
pub const start_domains: usize = 3;

/// Стеля драбини — D1…D11.
pub const max_domains: usize = 11;

/// Шукає поверхню в одній готовій таблиці. Повертає біти або `null`.
pub const Lookup = *const fn (table: []const u8, needle: []const u8) ?[]const u8;

/// Матеріалізує таблицю домену за нульовим індексом.
///
/// Callback може розпакувати, декодувати або повернути вже готовий зріз.
/// Помилки loader-а поширюються назовні й ніколи не трактуються як промах пошуку.
pub const LoadTable = *const fn (context: *anyopaque, domain_index: usize) anyerror![]const u8;

pub const State = struct {
    /// Скільки доменів уже доступно для пошуку.
    loaded: usize = start_domains,
    /// Найвищий домен успішного розв'язання в поточній програмі.
    peak: usize = 0,
    /// Кеш готових зрізів. Пам'ять належить loader-у, не цьому модулю.
    /// Кеш спільний для послідовних програм, доки явно не викликати clearCache().
    cached_tables: [max_domains]?[]const u8 = [_]?[]const u8{null} ** max_domains,

    pub fn init() State {
        return .{};
    }

    /// Найвищий домен успішного розв'язання (0 — ще немає успішних збігів).
    pub fn peakDomain(self: State) usize {
        return self.peak;
    }

    /// Почати профіль наступної програми, зберігши вже матеріалізовані таблиці.
    pub fn reset(self: *State) void {
        self.loaded = start_domains;
        self.peak = 0;
    }

    /// Забути всі зрізи. Викликайте лише після того, як caller звільнив або
    /// інакше припинив використовувати їхню backing-пам'ять.
    pub fn clearCache(self: *State) void {
        self.cached_tables = [_]?[]const u8{null} ** max_domains;
        self.loaded = start_domains;
        self.peak = 0;
    }
};

pub const Resolution = struct {
    /// Номер домену, починаючи з одиниці.
    domain: usize,
    bits: []const u8,
};

/// Розв'язати поверхню через loader, матеріалізуючи таблиці за потреби.
///
/// На першому виклику D1–D3 матеріалізуються повністю. На кожному наступному
/// промаху додається рівно один домен, після чого той самий needle шукається
/// далі. Кеш зберігає зрізи між викликами; один State має використовувати
/// незмінне джерело таблиць і той самий loader context до clearCache().
///
/// Помилка loader-а повертається викликачеві. `null` означає лише те, що
/// всі `table_count` таблиць успішно матеріалізовані й перевірені.
///
/// Caller володіє backing-пам'яттю для повернутих зрізів і має тримати її
/// живою, доки зрізи залишаються в кеші.
pub fn resolveWithLoader(
    state: *State,
    needle: []const u8,
    table_count: usize,
    context: *anyopaque,
    load_table: LoadTable,
    lookup: Lookup,
) anyerror!?Resolution {
    std.debug.assert(table_count >= start_domains and table_count <= max_domains);
    std.debug.assert(state.loaded >= start_domains and state.loaded <= table_count);

    // Стартовий bootstrap — саме D1+D2+D3, а не лише перша таблиця, де був hit.
    for (0..start_domains) |domain| {
        if (state.cached_tables[domain] == null) {
            state.cached_tables[domain] = try load_table(context, domain);
        }
    }

    // Курсор локальний для одного needle: новий токен завжди починає з D1.
    var scanned: usize = 0;
    while (true) {
        while (scanned < state.loaded) : (scanned += 1) {
            const table = state.cached_tables[scanned] orelse
                return error.MissingCachedDomainTable;
            if (lookup(table, needle)) |bits| {
                if (scanned + 1 > state.peak) state.peak = scanned + 1;
                return .{ .domain = scanned + 1, .bits = bits };
            }
        }

        if (state.loaded >= table_count) return null;

        // Спочатку матеріалізуємо, лише потім рухаємо frontier. Якщо loader
        // впаде, стан не оголосить домен завантаженим і не поверне false miss.
        const next_domain = state.loaded;
        if (state.cached_tables[next_domain] == null) {
            state.cached_tables[next_domain] = try load_table(context, next_domain);
        }
        state.loaded += 1;
    }
}

const SliceSource = struct {
    tables: []const []const u8,

    fn load(context: *anyopaque, domain_index: usize) anyerror![]const u8 {
        const self: *SliceSource = @ptrCast(@alignCast(context));
        return self.tables[domain_index];
    }
};

/// Сумісний resolver для вже матеріалізованих таблиць.
///
/// `tables[i]` — готова таблиця домену `i+1`. Production loader може
/// користуватися resolveWithLoader(), не змінюючи Lookup або семантику.
pub fn resolve(
    state: *State,
    needle: []const u8,
    tables: []const []const u8,
    lookup: Lookup,
) ?Resolution {
    std.debug.assert(tables.len >= start_domains and tables.len <= max_domains);
    var source = SliceSource{ .tables = tables };
    const context: *anyopaque = @ptrCast(&source);
    return resolveWithLoader(state, needle, tables.len, context, SliceSource.load, lookup) catch unreachable;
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

const d11_surface = "решта-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше-від-перше";

const fixture = [_][]const u8{
    "ні=0,так=1", // D1 · lib/domains/d1.lisp
    "пропуск=00,крапка=11", // D2 · lib/domains/d2.lisp
    "як-є=001,атом?=010,решта=011,перше=100", // D3 · lib/domains/d3.lisp
    "застосувати=0000,обчислити=0001", // D4 · lib/domains/d4.lisp
    "додати=01010,відняти=01011", // D5 · lib/domains/d5.lisp
    "елемент-списку-за-індексом=000100", // D6 · lib/domains/d6.lisp
    "б=0101100", // D7 · lib/domains/d7.lisp
    "для-кожного-елемента=00000001", // D8 · lib/domains/d8.lisp
    "пояснити-відповідь=000000001", // D9 · lib/domains/d9.lisp
    "кількість-результатів-спостереження=0000000001", // D10 · lib/domains/d10.lisp
    d11_surface ++ "=01100000000", // D11 · lib/domains/d11.lisp
};

const FixtureLoader = struct {
    materialized: [max_domains]bool = [_]bool{false} ** max_domains,
    materialized_count: usize = 0,
    fail_at: ?usize = null,

    fn load(context: *anyopaque, domain_index: usize) anyerror![]const u8 {
        const self: *FixtureLoader = @ptrCast(@alignCast(context));
        if (self.fail_at != null and self.fail_at.? == domain_index) return error.CorruptTable;
        if (!self.materialized[domain_index]) {
            self.materialized[domain_index] = true;
            self.materialized_count += 1;
        }
        return fixture[domain_index];
    }
};

test "loader materializes D1-D3 first, then only the needed domains and reuses cache" {
    var state = State.init();
    var loader = FixtureLoader{};
    const context: *anyopaque = @ptrCast(&loader);

    const late = (try resolveWithLoader(&state, "б", fixture.len, context, FixtureLoader.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 7), late.domain);
    try std.testing.expectEqual(@as(usize, 7), loader.materialized_count);
    try std.testing.expect(loader.materialized[0]);
    try std.testing.expect(loader.materialized[1]);
    try std.testing.expect(loader.materialized[2]);
    try std.testing.expect(loader.materialized[6]);
    try std.testing.expect(!loader.materialized[7]);
    try std.testing.expect(!loader.materialized[10]);

    // Новий токен починає з D1, а після reset кеш має ті самі живі зрізи.
    const early = (try resolveWithLoader(&state, "так", fixture.len, context, FixtureLoader.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqual(@as(usize, 7), loader.materialized_count);
    state.reset();
    const d5 = (try resolveWithLoader(&state, "додати", fixture.len, context, FixtureLoader.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 5), d5.domain);
    try std.testing.expectEqual(@as(usize, 7), loader.materialized_count);
    try std.testing.expectEqual(@as(usize, 5), state.peakDomain());
    state.clearCache();
    try std.testing.expectEqual(@as(usize, start_domains), state.loaded);
    try std.testing.expect(state.cached_tables[0] == null);
};

test "loader returns null only after all eleven tables were materialized and searched" {
    var state = State.init();
    var loader = FixtureLoader{};
    const context: *anyopaque = @ptrCast(&loader);

    const miss = try resolveWithLoader(&state, "точно-неіснуюча-поверхня", fixture.len, context, FixtureLoader.load, lookupFixture);
    try std.testing.expect(miss == null);
    try std.testing.expectEqual(max_domains, state.loaded);
    try std.testing.expectEqual(max_domains, loader.materialized_count);
};

test "loader errors propagate and do not advance the loaded frontier" {
    var state = State.init();
    var loader = FixtureLoader{ .fail_at = 3 };
    const context: *anyopaque = @ptrCast(&loader);

    try std.testing.expectError(
        error.CorruptTable,
        resolveWithLoader(&state, "б", fixture.len, context, FixtureLoader.load, lookupFixture),
    );
    try std.testing.expectEqual(start_domains, state.loaded);
    try std.testing.expectEqual(start_domains, loader.materialized_count);
    try std.testing.expect(state.cached_tables[3] == null);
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
    const hit = resolve(&state, "б", &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 7), hit.domain);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
}

test "поверхня D11 довантажує всю драбину" {
    var state = State.init();
    const hit = resolve(&state, d11_surface, &fixture, lookupFixture).?;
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
    _ = resolve(&state, d11_surface, &fixture, lookupFixture);
    try std.testing.expectEqual(max_domains, state.loaded);
    state.reset();
    try std.testing.expectEqual(start_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 0), state.peakDomain());
}

test "новий токен після D7 повторно перевіряє D1" {
    var state = State.init();
    const late = resolve(&state, "б", &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 7), late.domain);
    try std.testing.expectEqualStrings("0101100", late.bits);

    const early = resolve(&state, "так", &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqualStrings("1", early.bits);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    try std.testing.expectEqual(@as(usize, 7), state.peakDomain());
}

test "новий токен після D11 повторно перевіряє D1" {
    var state = State.init();
    const late = resolve(&state, d11_surface, &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 11), late.domain);
    try std.testing.expectEqualStrings("01100000000", late.bits);

    const early = resolve(&state, "так", &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqualStrings("1", early.bits);
    try std.testing.expectEqual(max_domains, state.loaded);
    try std.testing.expectEqual(max_domains, state.peakDomain());
}

test "peak домену показує, скільки таблиць реально потрібно програмі" {
    var state = State.init();
    // Програма, що торкається лише D1–D6: далі шостого домену не йдемо.
    _ = resolve(&state, "так", &fixture, lookupFixture);
    _ = resolve(&state, "перше", &fixture, lookupFixture);
    _ = resolve(&state, "додати", &fixture, lookupFixture);
    _ = resolve(&state, "елемент-списку-за-індексом", &fixture, lookupFixture);
    try std.testing.expectEqual(@as(usize, 6), state.peakDomain());
    // D7–D11 не розпаковувалися взагалі.
    try std.testing.expectEqual(@as(usize, 6), state.loaded);
}

test "peak не росте від повторних звернень до вже завантажених доменів" {
    var state = State.init();
    _ = resolve(&state, "б", &fixture, lookupFixture);
    const peak_after_seven = state.peakDomain();
    _ = resolve(&state, "так", &fixture, lookupFixture);
    _ = resolve(&state, "перше", &fixture, lookupFixture);
    try std.testing.expectEqual(peak_after_seven, state.peakDomain());
}

test "reset обнуляє peak: наступна програма міряється окремо" {
    var state = State.init();
    _ = resolve(&state, d11_surface, &fixture, lookupFixture);
    try std.testing.expectEqual(max_domains, state.peakDomain());
    state.reset();
    _ = resolve(&state, "так", &fixture, lookupFixture);
    try std.testing.expectEqual(@as(usize, 1), state.peakDomain());
}
