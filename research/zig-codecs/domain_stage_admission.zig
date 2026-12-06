//! Domain-aware lazy resolution boundary for SENS (#6383).
//!
//! Unlike the legacy Lookup(table, needle) callback, this API passes the exact
//! zero-based domain number to admission and lookup. A caller can therefore
//! skip non-callable domains before materializing them, and a lookup hit keeps
//! its exact domain coordinate.
//!
//! This is a Zig BOOTSTRAP / RESEARCH mechanism. It defines no SENS law.
//! Semantic authority remains Contract 12.0 and the ratified domain tables.
//!
//! Memory remains caller-owned. Every successful loader result must point to a
//! stable, immutable backing region until reset(). A failed load does not mark
//! that domain loaded and can be retried.

const std = @import("std");
const stage = @import("domain_stage.zig");

pub const max_domains = stage.max_domains;
pub const TableLoader = stage.TableLoader;

/// Domain indices are zero-based here, matching TableLoader; resolution
/// results returned by this module use the existing one-based stage contract.
pub const DomainAdmission = *const fn (domain_index: usize) bool;

/// The exact domain index is part of lookup, not inferred from slice addresses.
pub const DomainLookup = *const fn (
    domain_index: usize,
    table: []const u8,
    needle: []const u8,
) ?[]const u8;

/// Per-translation cache for a single, fixed admission/lookup policy.
///
/// Unlike stage.LazyState's contiguous loaded prefix, this state records only
/// domains admitted by the policy. Excluded domains are never passed to the
/// TableLoader and therefore need no decompression or backing storage.
pub const State = struct {
    tables: [max_domains][]const u8 = [_][]const u8{""} ** max_domains,
    loaded: [max_domains]bool = [_]bool{false} ** max_domains,
    peak: usize = 0,

    loader_identity: ?TableLoader = null,
    context_identity: ?*anyopaque = null,
    admission_identity: ?DomainAdmission = null,
    lookup_identity: ?DomainLookup = null,
    identity_pinned: bool = false,

    pub fn init() State {
        return .{};
    }

    pub fn isLoaded(self: State, domain_index: usize) bool {
        if (domain_index >= max_domains) return false;
        return self.loaded[domain_index];
    }

    /// Highest one-based domain that produced a successful resolution.
    /// This is not the count of loaded buffers: excluded domains are skipped.
    pub fn peakDomain(self: State) usize {
        return self.peak;
    }

    /// Drops borrowed views and callback identities. The caller still owns and
    /// releases the backing buffers; this state never frees memory.
    pub fn reset(self: *State) void {
        self.tables = [_][]const u8{""} ** max_domains;
        self.loaded = [_]bool{false} ** max_domains;
        self.peak = 0;
        self.loader_identity = null;
        self.context_identity = null;
        self.admission_identity = null;
        self.lookup_identity = null;
        self.identity_pinned = false;
    }
};

/// Search domains in canonical ladder order, materializing only those allowed
/// by admit. The callback receives the exact domain index at both the
/// admission and lookup boundaries.
///
/// Invariants:
/// - excluded domains are not sent to loadTable and are not cached;
/// - a successful load is cached exactly once for the lifetime of State;
/// - a failed load leaves that domain unloaded and retryable;
/// - loader/context/admission/lookup identities are pinned after the first
///   successful load, and may change only after reset();
/// - a miss is returned only after every admitted domain was searched;
/// - a hit preserves the exact one-based domain identity.
///
/// Use separate State values for distinct semantic roles (for example,
/// call-head admission versus quoted-data identity resolution). This prevents
/// a cached policy from being reused under a different role.
pub fn resolveLazyAdmitted(
    state: *State,
    needle: []const u8,
    context: *anyopaque,
    loadTable: TableLoader,
    admit: DomainAdmission,
    lookup: DomainLookup,
) anyerror!?stage.Resolution {
    if (state.identity_pinned) {
        const bound_loader = state.loader_identity orelse return error.LoaderChanged;
        const bound_context = state.context_identity orelse return error.LoaderChanged;
        const bound_admit = state.admission_identity orelse return error.AdmissionChanged;
        const bound_lookup = state.lookup_identity orelse return error.LookupChanged;
        if (bound_loader != loadTable or bound_context != context) return error.LoaderChanged;
        if (bound_admit != admit) return error.AdmissionChanged;
        if (bound_lookup != lookup) return error.LookupChanged;
    }

    for (0..max_domains) |domain_index| {
        // Admission is evaluated before the loader. A rejected domain does
        // not allocate, inflate, read, or become part of the cached state.
        if (!admit(domain_index)) continue;

        if (!state.loaded[domain_index]) {
            const table = try loadTable(context, domain_index);

            // Publish the borrow and pin identities only after a successful
            // materialization. Loader errors leave the state untouched.
            state.tables[domain_index] = table;
            state.loaded[domain_index] = true;
            if (!state.identity_pinned) {
                state.loader_identity = loadTable;
                state.context_identity = context;
                state.admission_identity = admit;
                state.lookup_identity = lookup;
                state.identity_pinned = true;
            }
        }

        if (lookup(domain_index, state.tables[domain_index], needle)) |bits| {
            if (bits.len == 0) return error.EmptyResolution;
            if (domain_index + 1 > state.peak) state.peak = domain_index + 1;
            return .{ .domain = domain_index + 1, .bits = bits };
        }
    }

    return null;
}

// ── Test fixtures ────────────────────────────────────────────────────────────

const fixture = [_][]const u8{
    "ні=0,так=1", // D1
    "пропуск=00,крапка=11", // D2 (structural; not callable)
    "як-є=001,перше=100", // D3
    "додати=00101", // D4
    "відняти=00110", // D5
    "помножити=00111", // D6
    "а=0101100,б=0101101", // D7 (text; not callable)
    "корінь=00001110", // D8
    "guard-evidence-status?=000000000", // D9
    "missing-capability=0000000000", // D10 (resident; not callable by default)
    "resident-only=00000000000", // D11 (resident; not callable by default)
};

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

fn fixtureLookup(_: usize, table: []const u8, needle: []const u8) ?[]const u8 {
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

fn alternateLookup(domain_index: usize, table: []const u8, needle: []const u8) ?[]const u8 {
    return fixtureLookup(domain_index, table, needle);
}

/// D1, D3–D6, D8 and D9 are the only default callable-surface domains in the
/// current partial root translator. This is a test policy, not a language law.
fn callableDomain(domain_index: usize) bool {
    return domain_index == 0 or
        (domain_index >= 2 and domain_index <= 5) or
        domain_index == 7 or domain_index == 8;
}

fn onlyD1(domain_index: usize) bool {
    return domain_index == 0;
}

fn allowNoDomains(_: usize) bool {
    return false;
}

test "early D1 hit loads only the admitted D1 table" {
    var state = State.init();
    var loader = FixtureLoader{};

    const result = (try resolveLazyAdmitted(
        &state,
        "так",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    )).?;

    try std.testing.expectEqual(@as(usize, 1), result.domain);
    try std.testing.expectEqualStrings("1", result.bits);
    try std.testing.expect(state.isLoaded(0));
    try std.testing.expect(!state.isLoaded(1));
    try std.testing.expect(!state.isLoaded(6));
    try std.testing.expect(!state.isLoaded(9));
    try std.testing.expect(!state.isLoaded(10));
    try std.testing.expectEqual(@as(usize, 1), loader.calls[0]);
    try std.testing.expectEqual(@as(usize, 0), loader.calls[1]);
}

test "structural D2 surface cannot resolve as a callable head or be loaded" {
    var state = State.init();
    var loader = FixtureLoader{};

    const result = try resolveLazyAdmitted(
        &state,
        "пропуск",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    );

    try std.testing.expect(result == null);
    try std.testing.expect(!state.isLoaded(1));
    try std.testing.expectEqual(@as(usize, 0), loader.calls[1]);
    try std.testing.expect(!state.isLoaded(6));
    try std.testing.expectEqual(@as(usize, 0), loader.calls[6]);
    try std.testing.expect(!state.isLoaded(9));
    try std.testing.expectEqual(@as(usize, 0), loader.calls[9]);
    try std.testing.expect(!state.isLoaded(10));
    try std.testing.expectEqual(@as(usize, 0), loader.calls[10]);
}

test "D7 text and D10/D11 residency are skipped by callable admission" {
    var state = State.init();
    var loader = FixtureLoader{};

    const d7 = try resolveLazyAdmitted(
        &state,
        "а",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    );
    const d10 = try resolveLazyAdmitted(
        &state,
        "missing-capability",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    );
    const d11 = try resolveLazyAdmitted(
        &state,
        "resident-only",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    );

    try std.testing.expect(d7 == null);
    try std.testing.expect(d10 == null);
    try std.testing.expect(d11 == null);
    try std.testing.expect(!state.isLoaded(6));
    try std.testing.expect(!state.isLoaded(9));
    try std.testing.expect(!state.isLoaded(10));
    try std.testing.expectEqual(@as(usize, 0), loader.calls[6]);
    try std.testing.expectEqual(@as(usize, 0), loader.calls[9]);
    try std.testing.expectEqual(@as(usize, 0), loader.calls[10]);
}

test "D9 hit preserves exact one-based domain identity while skipping excluded tables" {
    var state = State.init();
    var loader = FixtureLoader{};

    const result = (try resolveLazyAdmitted(
        &state,
        "guard-evidence-status?",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    )).?;

    try std.testing.expectEqual(@as(usize, 9), result.domain);
    try std.testing.expectEqualStrings("000000000", result.bits);
    try std.testing.expectEqual(@as(usize, 9), state.peakDomain());
    try std.testing.expectEqual(@as(usize, 1), loader.calls[0]);
    try std.testing.expectEqual(@as(usize, 0), loader.calls[1]);
    try std.testing.expectEqual(@as(usize, 0), loader.calls[6]);
    try std.testing.expectEqual(@as(usize, 0), loader.calls[9]);
    try std.testing.expectEqual(@as(usize, 0), loader.calls[10]);
}

test "new token rechecks early domains without reloading cached tables" {
    var state = State.init();
    var loader = FixtureLoader{};

    const late = (try resolveLazyAdmitted(
        &state,
        "guard-evidence-status?",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    )).?;
    try std.testing.expectEqual(@as(usize, 9), late.domain);

    const early = (try resolveLazyAdmitted(
        &state,
        "так",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    )).?;
    try std.testing.expectEqual(@as(usize, 1), early.domain);
    try std.testing.expectEqual(@as(usize, 1), loader.calls[0]);
    try std.testing.expectEqual(@as(usize, 1), loader.calls[8]);
}

test "failed admitted load is not cached and can be retried" {
    var state = State.init();
    var loader = FixtureLoader{ .fail_domain_once = 2 };

    try std.testing.expectError(
        error.InjectedLoadFailure,
        resolveLazyAdmitted(
            &state,
            "додати",
            @ptrCast(&loader),
            FixtureLoader.load,
            callableDomain,
            fixtureLookup,
        ),
    );
    try std.testing.expect(state.isLoaded(0));
    try std.testing.expect(!state.isLoaded(2));
    try std.testing.expectEqual(@as(usize, 1), loader.calls[2]);

    const result = (try resolveLazyAdmitted(
        &state,
        "додати",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    )).?;
    // D2 is skipped, D3 misses, and the matching callable fixture is in D4.
    try std.testing.expectEqual(@as(usize, 4), result.domain);
    try std.testing.expect(state.isLoaded(2));
    try std.testing.expectEqual(@as(usize, 2), loader.calls[2]);
}

test "admission policy is pinned until reset" {
    var state = State.init();
    var loader = FixtureLoader{};

    _ = try resolveLazyAdmitted(
        &state,
        "так",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    );

    try std.testing.expectError(
        error.AdmissionChanged,
        resolveLazyAdmitted(
            &state,
            "так",
            @ptrCast(&loader),
            FixtureLoader.load,
            onlyD1,
            fixtureLookup,
        ),
    );

    state.reset();
    const result = (try resolveLazyAdmitted(
        &state,
        "так",
        @ptrCast(&loader),
        FixtureLoader.load,
        onlyD1,
        fixtureLookup,
    )).?;
    try std.testing.expectEqual(@as(usize, 1), result.domain);
}

test "lookup and loader identities are pinned until reset" {
    var state = State.init();
    var loader = FixtureLoader{};
    var other_loader = FixtureLoader{};

    _ = try resolveLazyAdmitted(
        &state,
        "так",
        @ptrCast(&loader),
        FixtureLoader.load,
        callableDomain,
        fixtureLookup,
    );

    try std.testing.expectError(
        error.LookupChanged,
        resolveLazyAdmitted(
            &state,
            "так",
            @ptrCast(&loader),
            FixtureLoader.load,
            callableDomain,
            alternateLookup,
        ),
    );
    try std.testing.expectError(
        error.LoaderChanged,
        resolveLazyAdmitted(
            &state,
            "так",
            @ptrCast(&other_loader),
            FixtureLoader.load,
            callableDomain,
            fixtureLookup,
        ),
    );
}

test "a policy admitting no domains returns null without materialization" {
    var state = State.init();
    var loader = FixtureLoader{};

    const result = try resolveLazyAdmitted(
        &state,
        "так",
        @ptrCast(&loader),
        FixtureLoader.load,
        allowNoDomains,
        fixtureLookup,
    );

    try std.testing.expect(result == null);
    try std.testing.expect(!state.identity_pinned);
    for (loader.calls) |calls| try std.testing.expectEqual(@as(usize, 0), calls);
}
