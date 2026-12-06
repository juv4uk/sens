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

/// Тип eager API: resolver не може отримати лише частину D1–D11.
pub const DomainTables = [max_domains][]const u8;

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
    tables: *const DomainTables,
    lookup: Lookup,
) ?Resolution {
    std.debug.assert(state.loaded >= start_domains and state.loaded <= max_domains);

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
        if (state.loaded >= max_domains) return null;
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

const fixture: DomainTables = .{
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


/// Повертає повністю декодовану й перевірену таблицю домену з індексом від нуля.
///
/// Контракт caller-owned backing storage:
/// - повернені байти мають залишатися валідними й незмінними до LazyState.reset();
/// - кожний домен мусить мати окрему стабільну ділянку сховища;
/// - один повторно використовуваний scratch buffer заборонений: він перезапише
///   таблиці, які LazyState уже кешував для попередніх доменів;
/// - callback повертає slice лише після повного успіху декодування/перевірки;
///   на помилці він не змінює раніше повернені ділянки;
/// - володіння, lifetime, резервування та звільнення backing storage лишаються
///   відповідальністю caller; LazyState не копіює й не звільняє байти.
///
/// Для декомпресії без allocator caller може використовувати monotonic arena або
/// окремі буфери на домен. Межа loaded просувається лише після успіху callback.
pub const TableLoader = *const fn (context: *anyopaque, domain_index: usize) anyerror![]const u8;

/// Стан розв'язувача з фізично відкладеним отриманням таблиць.
///
/// На першому resolveLazy завантажуються D1–D3. Після miss завантажується
/// рівно наступний домен. Таблиці кешуються як borrowed slices: LazyState
/// не алокує і не звільняє пам'ять.
pub const LazyState = struct {
    /// Кількість послідовно матеріалізованих таблиць D1..Dn.
    loaded: usize = 0,
    /// Найвищий домен успішного lookup; не є бюджетом для невдалого токена.
    peak: usize = 0,
    /// Borrowed views. Їхнє backing-сховище належить loader-у.
    tables: [max_domains][]const u8 = [_][]const u8{""} ** max_domains,
    /// Пара loader/context фіксується після першого успішного матеріалізування.
    loader_identity: ?TableLoader = null,
    context_identity: ?*anyopaque = null,
    lookup_identity: ?Lookup = null,

    pub fn init() LazyState {
        return .{};
    }

    /// Відпускає borrowed views та loader identity; backing-пам'ять звільняє caller.
    /// Після reset дозволено використовувати іншу пару loader/context.
    pub fn reset(self: *LazyState) void {
        self.tables = [_][]const u8{""} ** max_domains;
        self.loader_identity = null;
        self.context_identity = null;
        self.lookup_identity = null;
        self.loaded = 0;
        self.peak = 0;
    }

    pub fn peakDomain(self: LazyState) usize {
        return self.peak;
    }
};

/// Розв'язує поверхню через loader, який матеріалізує таблиці лише за потреби.
///
/// Перша спроба завжди готує D1–D3. Після miss у завантаженому префіксі
/// функція запитує лише наступну таблицю та повторює пошук того самого needle.
/// Кожний новий needle починає з D1, але вже завантажені зрізи повторно не
/// запитуються. null можливий лише після завантаження й перегляду D1–D11.
///
/// Якщо loader повертає помилку, loaded не просувається повз невдалий домен:
/// наступний виклик може безпечно повторити саме його. Помилки loader-а
/// поширюються до викликача без перетворення на «поверхню не знайдено».
/// Пара loader/context і lookup callback фіксуються після першого успішного
/// load та не можуть змінитися до reset(): loader/context mismatch повертає
/// error.LoaderChanged, а lookup mismatch — error.LookupChanged.
/// loaded — матеріалізований префікс, peakDomain() — лише max успішного lookup.
pub fn resolveLazy(
    state: *LazyState,
    needle: []const u8,
    context: *anyopaque,
    loadTable: TableLoader,
    lookup: Lookup,
) anyerror!?Resolution {
    std.debug.assert(state.loaded <= max_domains);
    if (state.loaded != 0) {
        const bound_loader = state.loader_identity orelse return error.LoaderChanged;
        const bound_context = state.context_identity orelse return error.LoaderChanged;
        const bound_lookup = state.lookup_identity orelse return error.LoaderChanged;
        if (bound_loader != loadTable or bound_context != context) return error.LoaderChanged;
        if (bound_lookup != lookup) return error.LookupChanged;
    }

    // Початковий робочий набір D1+D2+D3 матеріалізується повністю.
    while (state.loaded < start_domains) {
        const domain = state.loaded;
        const table = try loadTable(context, domain);
        if (state.loaded == 0) {
            state.loader_identity = loadTable;
            state.context_identity = context;
            state.lookup_identity = lookup;
        }
        state.tables[domain] = table;
        state.loaded += 1;
    }

    // Курсор сканування локальний для одного needle: наступний токен
    // завжди повторно перевіряє ранні домени без повторного завантаження.
    var scanned: usize = 0;
    while (true) {
        var domain = scanned;
        while (domain < state.loaded) : (domain += 1) {
            if (lookup(state.tables[domain], needle)) |bits| {
                if (domain + 1 > state.peak) state.peak = domain + 1;
                return .{ .domain = domain + 1, .bits = bits };
            }
        }

        if (state.loaded >= max_domains) return null;

        const next_domain = state.loaded;
        const table = try loadTable(context, next_domain);
        state.tables[next_domain] = table;
        state.loaded += 1;
        scanned = next_domain;
    }
}

// ── Тести lazy loader boundary ────────────────────────────────────────────────

fn alternateLookup(table: []const u8, needle: []const u8) ?[]const u8 {
    return lookupFixture(table, needle);
}

const FixtureLoader = struct {
    calls: [max_domains]usize = [_]usize{0} ** max_domains,
    fail_domain_once: ?usize = null,

    fn load(context: *anyopaque, domain_index: usize) anyerror![]const u8 {
        const self: *FixtureLoader = @ptrCast(@alignCast(context));
        if (domain_index >= fixture.len) return error.DomainOutOfRange;

        self.calls[domain_index] += 1;
        if (self.fail_domain_once) |failed| {
            if (failed == domain_index) {
                self.fail_domain_once = null;
                return error.InjectedLoadFailure;
            }
        }
        return fixture[domain_index];
    }

    fn alternateLoad(context: *anyopaque, domain_index: usize) anyerror![]const u8 {
        return load(context, domain_index);
    }
};

test "lazy loader warms only D1-D3 before returning an early D1 hit" {
    var state = LazyState.init();
    var loader = FixtureLoader{};

    const maybe_hit = try resolveLazy(&state, "так", @ptrCast(&loader), FixtureLoader.load, lookupFixture);
    try std.testing.expect(maybe_hit != null);
    const hit = maybe_hit.?;

    try std.testing.expectEqual(@as(usize, 1), hit.domain);
    try std.testing.expectEqualStrings("1", hit.bits);
    try std.testing.expectEqual(start_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 3), loader.calls[0] + loader.calls[1] + loader.calls[2]);
    for (start_domains..max_domains) |domain| {
        try std.testing.expectEqual(@as(usize, 0), loader.calls[domain]);
    }
}

test "lazy loader finds D11 then a new D1 token without reloading tables" {
    var state = LazyState.init();
    var loader = FixtureLoader{};

    const late_maybe = try resolveLazy(&state, d11_surface, @ptrCast(&loader), FixtureLoader.load, lookupFixture);
    try std.testing.expect(late_maybe != null);
    const late = late_maybe.?;
    try std.testing.expectEqual(@as(usize, 11), late.domain);
    try std.testing.expectEqualStrings("01100000000", late.bits);
    try std.testing.expectEqual(max_domains, state.loaded);

    const early_maybe = try resolveLazy(&state, "так", @ptrCast(&loader), FixtureLoader.load, lookupFixture);
    try std.testing.expect(early_maybe != null);
    const early = early_maybe.?;
    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqualStrings("1", early.bits);

    for (0..max_domains) |domain| {
        try std.testing.expectEqual(@as(usize, 1), loader.calls[domain]);
    }
    try std.testing.expectEqual(max_domains, state.peakDomain());
}

test "lazy loader returns null only after loading and checking all eleven domains" {
    var state = LazyState.init();
    var loader = FixtureLoader{};

    const missing = try resolveLazy(&state, "неіснуюча", @ptrCast(&loader), FixtureLoader.load, lookupFixture);
    try std.testing.expect(missing == null);
    try std.testing.expectEqual(max_domains, state.loaded);
    // Весь префікс матеріалізований, але жодного успішного lookup не було.
    try std.testing.expectEqual(@as(usize, 0), state.peakDomain());
    for (0..max_domains) |domain| {
        try std.testing.expectEqual(@as(usize, 1), loader.calls[domain]);
    }
}

test "lazy loader failure does not advance past an unavailable domain and retries it" {
    var state = LazyState.init();
    var loader = FixtureLoader{ .fail_domain_once = 1 };

    try std.testing.expectError(
        error.InjectedLoadFailure,
        resolveLazy(&state, "так", @ptrCast(&loader), FixtureLoader.load, lookupFixture),
    );
    try std.testing.expectEqual(@as(usize, 1), state.loaded);
    try std.testing.expectEqual(@as(usize, 1), loader.calls[0]);
    try std.testing.expectEqual(@as(usize, 1), loader.calls[1]);

    const hit_maybe = try resolveLazy(&state, "так", @ptrCast(&loader), FixtureLoader.load, lookupFixture);
    try std.testing.expect(hit_maybe != null);
    const hit = hit_maybe.?;
    try std.testing.expectEqual(@as(usize, 1), hit.domain);
    try std.testing.expectEqualStrings("1", hit.bits);
    try std.testing.expectEqual(@as(usize, 1), loader.calls[0]);
    try std.testing.expectEqual(@as(usize, 2), loader.calls[1]);
    try std.testing.expectEqual(@as(usize, 1), loader.calls[2]);
    for (3..max_domains) |domain| {
        try std.testing.expectEqual(@as(usize, 0), loader.calls[domain]);
    }
}


test "eager resolver requires the complete D1-D11 ladder at compile time" {
    var state = State.init();
    const hit = resolve(&state, "б", &fixture, lookupFixture).?;
    try std.testing.expectEqual(@as(usize, 7), hit.domain);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
}

test "lazy loader identity is pinned until reset and reset clears borrowed views" {
    var state = LazyState.init();
    var first = FixtureLoader{};
    var second = FixtureLoader{};

    const late = (try resolveLazy(&state, "б", @ptrCast(&first), FixtureLoader.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 7), late.domain);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);

    // A different callback or context cannot be mixed into the cached ladder.
    try std.testing.expectError(
        error.LoaderChanged,
        resolveLazy(&state, "так", @ptrCast(&first), FixtureLoader.alternateLoad, lookupFixture),
    );
    try std.testing.expectError(
        error.LoaderChanged,
        resolveLazy(&state, "так", @ptrCast(&second), FixtureLoader.load, lookupFixture),
    );
    try std.testing.expectEqual(@as(usize, 0), second.calls[0] + second.calls[1] + second.calls[2]);
    try std.testing.expectError(
        error.LookupChanged,
        resolveLazy(&state, "так", @ptrCast(&first), FixtureLoader.load, alternateLookup),
    );

    // Rejected identity changes are atomic: no table is loaded twice or advanced.
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    for (0..max_domains) |domain| {
        const expected_calls: usize = if (domain < 7) 1 else 0;
        try std.testing.expectEqual(expected_calls, first.calls[domain]);
        try std.testing.expectEqual(@as(usize, 0), second.calls[domain]);
    }

    state.reset();
    try std.testing.expectEqual(@as(usize, 0), state.loaded);
    try std.testing.expect(state.loader_identity == null);
    try std.testing.expect(state.context_identity == null);
    try std.testing.expect(state.lookup_identity == null);
    for (state.tables) |table| try std.testing.expectEqualStrings("", table);

    // reset() permits a new parser over a new loader/context pair.
    const early = (try resolveLazy(&state, "так", @ptrCast(&second), FixtureLoader.load, alternateLookup)).?;
    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqual(start_domains, state.loaded);
    try std.testing.expectEqual(@as(usize, 1), second.calls[0]);
    try std.testing.expectEqual(@as(usize, 1), second.calls[1]);
    try std.testing.expectEqual(@as(usize, 1), second.calls[2]);
    for (start_domains..max_domains) |domain| {
        try std.testing.expectEqual(@as(usize, 0), second.calls[domain]);
    }
}



/// Фізичний caller-owned arena для тесту borrowed-slice lifetime.
/// Кожний успішний домен копіюється у нову неперетинну ділянку; помилка
/// інжектується до резервування, тому cursor і раніше повернені байти сталі.
const ArenaFixtureLoader = struct {
    storage: [4096]u8 = [_]u8{0xcc} ** 4096,
    cursor: usize = 0,
    calls: [max_domains]usize = [_]usize{0} ** max_domains,
    fail_domain_once: ?usize = null,

    fn load(context: *anyopaque, domain_index: usize) anyerror![]const u8 {
        const self: *ArenaFixtureLoader = @ptrCast(@alignCast(context));
        if (domain_index >= fixture.len) return error.DomainOutOfRange;

        self.calls[domain_index] += 1;
        if (self.fail_domain_once) |failed| {
            if (failed == domain_index) {
                self.fail_domain_once = null;
                return error.InjectedLoadFailure;
            }
        }

        const payload = fixture[domain_index];
        if (payload.len > self.storage.len - self.cursor) return error.StorageFull;
        const start = self.cursor;
        const end = start + payload.len;
        @memcpy(self.storage[start..end], payload);
        self.cursor = end;
        return self.storage[start..end];
    }
};

test "caller arena keeps D1 stable across D8 load and failed D8 retry" {
    var state = LazyState.init();
    var loader = ArenaFixtureLoader{ .fail_domain_once = 7 };

    // D7 hit матеріалізує рівно сім окремих таблиць.
    const d7 = (try resolveLazy(&state, "б", @ptrCast(&loader), ArenaFixtureLoader.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 7), d7.domain);
    try std.testing.expectEqualStrings("0101100", d7.bits);
    try std.testing.expectEqual(@as(usize, 7), state.loaded);

    const d1_before = state.tables[0];
    const d1_address = @intFromPtr(d1_before.ptr);
    const d1_length = d1_before.len;
    const cursor_after_d7 = loader.cursor;
    try std.testing.expectEqualStrings("ні=0,так=1", d1_before);

    // Перша спроба D8 падає до резервування: ні loaded, ні cursor не рухаються.
    try std.testing.expectError(
        error.InjectedLoadFailure,
        resolveLazy(&state, "для-кожного-елемента", @ptrCast(&loader), ArenaFixtureLoader.load, lookupFixture),
    );
    try std.testing.expectEqual(@as(usize, 7), state.loaded);
    try std.testing.expectEqual(cursor_after_d7, loader.cursor);
    try std.testing.expectEqual(d1_address, @intFromPtr(state.tables[0].ptr));
    try std.testing.expectEqualStrings("ні=0,так=1", state.tables[0]);

    // Retry отримує D8 у новому слоті, не перезаписуючи жодну попередню таблицю.
    const d8 = (try resolveLazy(&state, "для-кожного-елемента", @ptrCast(&loader), ArenaFixtureLoader.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 8), d8.domain);
    try std.testing.expectEqualStrings("00000001", d8.bits);
    try std.testing.expectEqual(@as(usize, 8), state.loaded);
    try std.testing.expectEqual(cursor_after_d7 + fixture[7].len, loader.cursor);
    try std.testing.expectEqual(@as(usize, 2), loader.calls[7]);

    const d8_address = @intFromPtr(state.tables[7].ptr);
    try std.testing.expect(d8_address >= d1_address + d1_length);
    try std.testing.expectEqualStrings("для-кожного-елемента=00000001", state.tables[7]);
    try std.testing.expectEqualStrings("ні=0,так=1", state.tables[0]);

    // Наступний lookup D1 повторно використовує ту саму незмінну ділянку.
    const d1 = (try resolveLazy(&state, "так", @ptrCast(&loader), ArenaFixtureLoader.load, lookupFixture)).?;
    try std.testing.expectEqual(@as(usize, 1), d1.domain);
    try std.testing.expectEqualStrings("1", d1.bits);
    try std.testing.expectEqual(d1_address, @intFromPtr(state.tables[0].ptr));
    try std.testing.expectEqualStrings("ні=0,так=1", state.tables[0]);

    for (0..7) |domain| try std.testing.expectEqual(@as(usize, 1), loader.calls[domain]);
    for (8..max_domains) |domain| try std.testing.expectEqual(@as(usize, 0), loader.calls[domain]);
}
