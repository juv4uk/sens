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

/// Шукає поверхню в одній таблиці. Повертає біти або `null`.
pub const Lookup = *const fn (table: []const u8, needle: []const u8) ?[]const u8;

pub const State = struct {
    /// Скільки доменів уже доступно для пошуку.
    loaded: usize = start_domains,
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

    // Цей курсор належить тільки поточному needle. Завантажені домени
    // зберігаються між токенами, але кожен новий токен починає пошук із D1.
    var scanned: usize = 0;
    while (true) {
        var domain = scanned;
        while (domain < state.loaded) : (domain += 1) {
            if (lookup(tables[domain], needle)) |bits| {
                if (domain + 1 > state.peak) state.peak = domain + 1;
                return .{ .domain = domain + 1, .bits = bits };
            }
        }
        // Поточний токен не знайдено в усіх завантажених доменах. Курсор
        // рухається лише всередині цього resolve(); наступний токен почне з D1.
        scanned = state.loaded;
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


// ── Lazy materialization boundary ────────────────────────────────────────────
//
// Unlike resolve(), this API does not receive all table byte slices up front.
// The caller supplies a loader which may decompress/materialize one domain into
// caller-owned storage. Returned slices must remain valid until LazyState.reset()
// or until the translation is otherwise discarded. The loader error is
// propagated; it is never mistaken for an absent surface.
//
// Domain indices passed to Loader are zero-based: 0 means D1, 10 means D11.
pub const Loader = *const fn (context: *anyopaque, domain_index: usize) anyerror![]const u8;

pub const LazyState = struct {
    /// Stable table views returned by the caller's loader.
    tables: [max_domains][]const u8 = [_][]const u8{""} ** max_domains,
    /// Number of domains successfully materialized, forming the prefix D1..Dn.
    loaded: usize = 0,
    /// Highest domain that actually resolved a surface.
    peak: usize = 0,

    pub fn init() LazyState {
        return .{};
    }

    pub fn peakDomain(self: LazyState) usize {
        return self.peak;
    }

    /// Drops cached views. The caller still owns and manages the backing memory.
    pub fn reset(self: *LazyState) void {
        self.tables = [_][]const u8{""} ** max_domains;
        self.loaded = 0;
        self.peak = 0;
    }
};

/// Resolve through a caller-owned lazy loader.
///
/// The first call materializes D1-D3. A miss materializes exactly the next
/// domain and retries the same needle there. Later calls search the existing
/// prefix from D1 before requesting more domains, so an earlier exact match
/// cannot be skipped after a previous token reached D7 or D11.
///
/// No storage format is selected here: Loader may expose a raw slice, decode
/// a compressed table, or read a caller-managed representation. This function
/// retains the returned slice descriptors but never allocates or frees bytes.
pub fn resolveLazy(
    state: *LazyState,
    needle: []const u8,
    context: *anyopaque,
    loader: Loader,
    lookup: Lookup,
) anyerror!?Resolution {
    std.debug.assert(state.loaded <= max_domains);

    // Establish the required starting prefix before looking up any token.
    while (state.loaded < start_domains) {
        const domain_index = state.loaded;
        const table = try loader(context, domain_index);
        state.tables[domain_index] = table;
        state.loaded += 1;
    }

    // Recheck every already materialized domain in canonical D1..Dn order.
    for (state.tables[0..state.loaded], 0..) |table, domain_index| {
        if (lookup(table, needle)) |bits| {
            if (domain_index + 1 > state.peak) state.peak = domain_index + 1;
            return .{ .domain = domain_index + 1, .bits = bits };
        }
    }

    // The current token missed the loaded prefix. Materialize one domain at a
    // time and retry the same token; null is possible only after D11.
    while (state.loaded < max_domains) {
        const domain_index = state.loaded;
        const table = try loader(context, domain_index);
        state.tables[domain_index] = table;
        state.loaded += 1;

        if (lookup(table, needle)) |bits| {
            if (domain_index + 1 > state.peak) state.peak = domain_index + 1;
            return .{ .domain = domain_index + 1, .bits = bits };
        }
    }

    return null;
}

const LoaderFixture = struct {
    calls: [max_domains]usize = [_]usize{0} ** max_domains,
    fail_at: ?usize = null,

    fn load(context: *anyopaque, domain_index: usize) anyerror![]const u8 {
        const self: *LoaderFixture = @ptrCast(@alignCast(context));
        self.calls[domain_index] += 1;
        if (self.fail_at == domain_index) return error.FixtureLoadFailed;
        return fixture[domain_index];
    }

    fn totalCalls(self: *const LoaderFixture) usize {
        var total: usize = 0;
        for (self.calls) |count| total += count;
        return total;
    }
};

test "lazy loader materializes exactly D1-D3 for a starting-domain hit" {
    var loader = LoaderFixture{};
    var state = LazyState.init();

    const hit = (try resolveLazy(&state, "так", &loader, LoaderFixture.load, lookupFixture)).?;

    try std.testing.expectEqual(@as(usize, 1), hit.domain);
    try std.testing.expectEqualStrings("1", hit.bits);
    try std.testing.expectEqual(start_domains, state.loaded);
    try std.testing.expectEqual(start_domains, loader.totalCalls());
    for (loader.calls[start_domains..]) |count| try std.testing.expectEqual(@as(usize, 0), count);
}

test "lazy loader materializes D7 once and reuses the prefix for a later D1 token" {
    var loader = LoaderFixture{};
    var state = LazyState.init();

    const late = (try resolveLazy(&state, "б", &loader, LoaderFixture.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 7), late.domain);
    try std.testing.expectEqualStrings("0101100", late.bits);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    try std.testing.expectEqual(@as(usize, 7), loader.totalCalls());

    const early = (try resolveLazy(&state, "так", &loader, LoaderFixture.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqualStrings("1", early.bits);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    try std.testing.expectEqual(@as(usize, 7), loader.totalCalls());
    for (loader.calls[0..7]) |count| try std.testing.expectEqual(@as(usize, 1), count);
    for (loader.calls[7..]) |count| try std.testing.expectEqual(@as(usize, 0), count);
}

test "lazy loader returns null only after materializing all eleven domains" {
    var loader = LoaderFixture{};
    var state = LazyState.init();

    try std.testing.expect((try resolveLazy(&state, "неіснуюча", &loader, LoaderFixture.load, lookupFixture)) == null);
    try std.testing.expectEqual(max_domains, state.loaded);
    try std.testing.expectEqual(max_domains, loader.totalCalls());
    for (loader.calls) |count| try std.testing.expectEqual(@as(usize, 1), count);
}

test "lazy loader failures propagate and do not become false absence" {
    var loader = LoaderFixture{ .fail_at = start_domains };
    var state = LazyState.init();

    try std.testing.expectError(
        error.FixtureLoadFailed,
        resolveLazy(&state, "неіснуюча", &loader, LoaderFixture.load, lookupFixture),
    );
    try std.testing.expectEqual(start_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 1), loader.calls[start_domains]);
    try std.testing.expectEqual(@as(usize, 0), state.peakDomain());
}

test "lazy reset clears retained views and restarts from D1-D3" {
    var loader = LoaderFixture{};
    var state = LazyState.init();

    _ = try resolveLazy(&state, "б", &loader, LoaderFixture.load, lookupFixture);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    state.reset();

    try std.testing.expectEqual(@as(usize, 0), state.loaded);
    try std.testing.expectEqual(@as(usize, 0), state.peakDomain());
    _ = try resolveLazy(&state, "так", &loader, LoaderFixture.load, lookupFixture);
    try std.testing.expectEqual(start_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 10), loader.totalCalls());
}


test "lazy loader reaches D11 and returns its exact domain word" {
    var loader = LoaderFixture{};
    var state = LazyState.init();

    const hit = (try resolveLazy(&state, d11_surface, &loader, LoaderFixture.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 11), hit.domain);
    try std.testing.expectEqualStrings("01100000000", hit.bits);
    try std.testing.expectEqual(max_domains, state.loaded);
    try std.testing.expectEqual(max_domains, loader.totalCalls());
    try std.testing.expectEqual(max_domains, state.peakDomain());
}
