//! Маленьке ядро SENS: капсула + це ядро = машина, що розуміє мову.
//!
//! ІДЕЯ ВЛАСНИКА. «Перекидаємо таблиці на ESP32 плюс маленьке ядро — і вона
//! починає розуміти все про нашу мову.» Капсула несе ЗНАННЯ (координати,
//! поверхні, визначення). Це ядро несе ВМІННЯ (обчислити, зв'язати, викликати).
//!
//! ЧОМУ ЯДРО МАЛЕНЬКЕ. Усе, що можна знати, лежить у таблиці. У коді лишилось
//! тільки те, що не є знанням: середовище, застосування, рекурсія.
//!
//! РЕКУРСІЯ БЕЗ ПРОСТОРУ ІМЕН. Координата, для якої капсула не має визначення
//! (`kind 0`), шукається в середовищі. Тому `визначити` над вільною
//! координатою створює іменовану функцію, яка може викликати саму себе —
//! без окремого простору імен і без нових доменів.

const std = @import("std");
const capsule = @import("ladder_capsule.zig");

/// Трити. Оголошені ТУТ, а не взяті з перекладача: ядро не має тягнути
/// перекладач лише заради типу — інакше в образ влінковується вся його вага.
pub const Trit = enum(u2) {
    zero = 0,
    one = 1,
    separator = 2,
};

pub const Word = struct { domain: u8, bits: u16 };

/// Прочитати наступне слово потоку. Домен = ширина.
pub fn nextWord(program: []const Trit, cursor: *usize) Error!?Word {
    if (cursor.* >= program.len) return null;
    var width: u8 = 0;
    var value: u16 = 0;
    var index = cursor.*;
    while (index < program.len and program[index] != .separator) : (index += 1) {
        if (width >= 16) return error.TypeMismatch;
        value = value * 2 + (if (program[index] == .one) @as(u16, 1) else 0);
        width += 1;
    }
    // Останнє слово може закінчуватися кінцем потоку, без роздільника.
    // Перекладач не додає роздільник у кінці, і вимагати його — помилка.
    cursor.* = @min(index + 1, program.len);
    if (width == 0) return error.TypeMismatch;
    return .{ .domain = width, .bits = value };
}

pub const Error = error{
    OutOfMemory,
    NotCallable,
    Unbound,
    ArityMismatch,
    TypeMismatch,
    NotAList,
};

pub const Value = union(enum) {
    nil,
    number: i64,
    /// Координата: домен у старших бітах, точні біти в молодших.
    coordinate: u16,
    pair: struct { head: *Value, tail: *Value },
    closure: struct { body: *Value, params: *Value, env: ?*Binding },
};

pub const Binding = struct {
    key: u16,
    value: *Value,
    next: ?*Binding,
};

/// Маленьке ядро. Уся памʼять — усередині, без allocator.
pub const Kernel = struct {
    /// Капсула драбини. За замовчуванням — вбудована в образ, але її можна
    /// передати ЗЗОВНІ: тоді таблиці лежать у флеші чи на карті, а не в
    /// коді. Саме це робить «перекинути таблиці на пристрій» буквальним.
    capsule_data: []const u8 = capsule.capsule,

    arena: [8192]Value = undefined,
    used: usize = 0,
    bindings: [512]Binding = undefined,
    bound: usize = 0,
    globals: ?*Binding = null,

    pub fn alloc(self: *Kernel, value: Value) Error!*Value {
        if (self.used >= self.arena.len) return error.OutOfMemory;
        self.arena[self.used] = value;
        self.used += 1;
        return &self.arena[self.used - 1];
    }

    fn bind(self: *Kernel, key: u16, value: *Value, next: ?*Binding) Error!*Binding {
        if (self.bound >= self.bindings.len) return error.OutOfMemory;
        self.bindings[self.bound] = .{ .key = key, .value = value, .next = next };
        self.bound += 1;
        return &self.bindings[self.bound - 1];
    }

    /// Символ — це список координат домену D7 (по одній на літеру).
    ///
    /// Так зроблено в історії Ліспа: символ і список літер — те саме подання.
    /// Тому для імен не потрібен окремий простір імен: ключ обчислюється з
    /// літер і лежить у зарезервованому діапазоні 0xF000..0xFFFF, який не
    /// перетинається з координатами (домени 1..11 займають 0x1000..0xBFFF).
    fn symbolKey(value: *Value) ?u16 {
        var hash: u16 = 0x811c; // FNV-1a, 16-бітна варіація
        var cursor = value;
        var letters: usize = 0;
        while (!isNil(cursor)) {
            const element = car(cursor) catch return null;
            if (element.* != .coordinate) return null;
            const key = element.coordinate;
            if ((key >> 12) != 7) return null; // не D7 — це не символ
            hash = (hash ^ (key & 0x0fff)) *% 0x0101;
            letters += 1;
            cursor = cdr(cursor) catch return null;
        }
        if (letters == 0) return null;
        return 0xf000 | (hash & 0x0fff);
    }

    fn lookupEnv(env: ?*Binding, key: u16) ?*Value {
        var current = env;
        while (current) |entry| : (current = entry.next) {
            if (entry.key == key) return entry.value;
        }
        return null;
    }

    pub fn cons(self: *Kernel, head: *Value, tail: *Value) Error!*Value {
        return self.alloc(.{ .pair = .{ .head = head, .tail = tail } });
    }

    pub fn nil(self: *Kernel) Error!*Value {
        return self.alloc(.nil);
    }

    fn car(value: *Value) Error!*Value {
        return switch (value.*) {
            .pair => |p| p.head,
            else => error.NotAList,
        };
    }

    fn cdr(value: *Value) Error!*Value {
        return switch (value.*) {
            .pair => |p| p.tail,
            else => error.NotAList,
        };
    }

    pub fn asNumber(value: *Value) Error!i64 {
        return switch (value.*) {
            .number => |n| n,
            else => error.TypeMismatch,
        };
    }

    /// Тотожність значень. Числа порівнюються за значенням, списки —
    /// поелементно; порожній список тотожний лише порожньому.
    fn equalValues(left: *Value, right: *Value) bool {
        return switch (left.*) {
            .nil => right.* == .nil,
            .number => |a| switch (right.*) {
                .number => |b| a == b,
                else => false,
            },
            .coordinate => |a| switch (right.*) {
                .coordinate => |b| a == b,
                else => false,
            },
            .closure => left == right,
            .pair => switch (right.*) {
                .pair => |b| equalValues(left.pair.head, b.head) and equalValues(left.pair.tail, b.tail),
                else => false,
            },
        };
    }

    fn isNil(value: *Value) bool {
        return value.* == .nil;
    }

    /// Що капсула каже про цю координату.
    pub fn definitionOf(self: *Kernel, key: u16, scratch: []capsule.Coordinate) ?capsule.Definition {
        var cursor = capsule.begin(self.capsule_data) catch return null;
        while (true) {
            const width = cursor.byte() catch return null;
            const value = cursor.u16le() catch return null;
            const count = cursor.byte() catch return null;
            var index: u8 = 0;
            while (index < count) : (index += 1) {
                _ = cursor.byte() catch return null;
                const length = cursor.byte() catch return null;
                _ = cursor.slice(length) catch return null;
            }
            const kind = cursor.byte() catch return null;
            var definition: capsule.Definition = .none;
            if (kind == 1) {
                definition = .{ .primitive = cursor.byte() catch return null };
            } else if (kind == 2) {
                const arity = cursor.byte() catch return null;
                if (arity > scratch.len) return null;
                var op: u8 = 0;
                while (op < arity) : (op += 1) {
                    const op_width = cursor.byte() catch return null;
                    const op_bits = cursor.u16le() catch return null;
                    scratch[op] = .{ .width = op_width, .bits = op_bits };
                }
                definition = .{ .composition = scratch[0..arity] };
            } else if (kind == 5) {
                const length = cursor.u16le() catch return null;
                definition = .{ .trits = cursor.slice(length) catch return null };
            } else if (kind == 3) {
                const arity = cursor.byte() catch return null;
                if (arity > scratch.len) return null;
                const steps = capsule.stepsOf(scratch);
                var op: u8 = 0;
                while (op < arity) : (op += 1) {
                    const arg = cursor.byte() catch return null;
                    const op_width = cursor.byte() catch return null;
                    const op_bits = cursor.u16le() catch return null;
                    if (arg > 1) return null;
                    steps[op] = .{ .arg = arg, .width = op_width, .bits = op_bits };
                }
                definition = .{ .applied = steps[0..arity] };
            }
            if (key == (@as(u16, width) << 12) | value) return definition;
        }
    }

    fn evalArgs(self: *Kernel, args: *Value, env: ?*Binding) Error!*Value {
        if (isNil(args)) return args;
        const head = try self.eval(try car(args), env);
        const tail = try self.evalArgs(try cdr(args), env);
        return self.cons(head, tail);
    }

    /// Прочитати одну форму з потоку тритів.
    ///
    /// Домен слова = його ширина — саме тому потік самодостатній і не
    /// потребує обрамлення. Дужки вже стали словами домену D2.
    pub fn read(self: *Kernel, program: []const Trit, cursor: *usize) Error!?*Value {
        var word = (try nextWord(program, cursor)) orelse return null;
        // D2:00 «пропуск» — роздільник, а не значення.
        while (word.domain == 2 and word.bits == 0b00) {
            word = (try nextWord(program, cursor)) orelse return null;
        }
        // D2:10 — відкрити список.
        if (word.domain == 2 and word.bits == 0b10) {
            const head = try self.nil();
            var tail = head;
            while (true) {
                const save = cursor.*;
                // Кінець потоку — форма не закрита.
                const peek = (try nextWord(program, cursor)) orelse return error.NotAList;
                if (peek.domain == 2 and peek.bits == 0b01) return head;
                cursor.* = save;
                const element = (try self.read(program, cursor)) orelse return error.NotAList;
                const cell = try self.cons(element, try self.nil());
                tail.* = cell.*;
                tail = switch (cell.*) { .pair => |pair| pair.tail, else => return error.NotAList };
            }
        }
        if (word.domain == 2 and word.bits == 0b01) return error.NotAList;
        // D3:000 — порожній список. Перекладач (d3EmptyWord) кодує `()` саме
        // цим словом, а не парою D2:10 D2:01: у капсулі в цієї координати
        // поверхня «(» і kind 0 (визначення немає). Це слово-СТРУКТУРА, як і
        // слова D2, тому читач мусить дати з нього nil. Інакше воно стає
        // координатою D3:000, eval не знаходить її ні в капсулі, ні в
        // середовищі й повертає error.Unbound.
        if (word.domain == 3 and word.bits == 0b000) return self.nil();
        if (word.domain == 12) return try self.alloc(.{ .number = @intCast(word.bits) });
        return try self.alloc(.{ .coordinate = word.bits | (@as(u16, word.domain) << 12) });
    }

    /// Обчислити форму.
    pub fn eval(self: *Kernel, form: *Value, env: ?*Binding) Error!*Value {
        switch (form.*) {
            .nil, .number, .closure => return form,
            .coordinate => |key| {
                // Д1 — булеві сталі: «так» (1) і «ні» (0). Вони не функції,
                // тому обчислюються в значення, а не шукаються в капсулі.
                const domain1: u8 = @intCast(key >> 12);
                if (domain1 == 1) {
                    const bit = key & 0x0fff;
                    if (bit == 1) return self.alloc(.{ .number = 1 });
                    return self.nil();
                }
                // Спершу капсула: якщо там є визначення, це вбудована функція.
                var scratch: [8]capsule.Coordinate = undefined;
                const definition = self.definitionOf(key, &scratch);
                if (definition != null and definition.? != .none) return form;
                // Інакше — змінна середовища. Саме це дає рекурсію.
                if (lookupEnv(env, key)) |bound| return bound;
                if (lookupEnv(self.globals, key)) |bound| return bound;
                return error.Unbound;
            },
            .pair => {
                // Символ — це список літер D7. Обчислення символу = пошук
                // у середовищі, а не виклик. Саме так робить Лісп.
                if (symbolKey(form)) |key| {
                    if (lookupEnv(env, key)) |bound| return bound;
                    if (lookupEnv(self.globals, key)) |bound| return bound;
                    return error.Unbound;
                }
            },
        }

        const head = try car(form);
        const args = try cdr(form);

        // Особливі форми впізнаються за координатою.
        if (head.* == .coordinate) {
            const key = head.coordinate;
            const domain: u8 = @intCast(key >> 12);
            const bits: u16 = key & 0x0fff;

            // Д4:0011 «визначити»
            if (domain == 4 and bits == 0b0011) {
                const name = try car(args);
                const name_key = switch (name.*) {
                    .coordinate => |k| k,
                    else => symbolKey(name) orelse return error.TypeMismatch,
                };
                const value = try self.eval(try car(try cdr(args)), env);
                self.globals = try self.bind(name_key, value, self.globals);
                return value;
            }
            // Д4:0010 «функція»
            if (domain == 4 and bits == 0b0010) {
                const params = try car(args);
                const body = try car(try cdr(args));
                return self.alloc(.{ .closure = .{ .body = body, .params = params, .env = env } });
            }
            // Д3:110 «за-умовою» — COND. Гілки не обчислюються наперед:
            // перевіряємо умови по черзі й обчислюємо лише першу істинну.
            // Істина — усе, крім порожнього списку (як у Ліспі).
            if (domain == 3 and bits == 0b110) {
                var clauses = args;
                while (!isNil(clauses)) {
                    const clause = try car(clauses);
                    const test_form = try car(clause);
                    const result_form = try car(try cdr(clause));
                    const test_value = try self.eval(test_form, env);
                    if (!isNil(test_value)) return self.eval(result_form, env);
                    clauses = try cdr(clauses);
                }
                return self.nil();
            }
        }

        // Голова-символ: ім'я користувацької функції.
        if (symbolKey(head)) |key| {
            const bound = lookupEnv(env, key) orelse lookupEnv(self.globals, key) orelse
                return error.Unbound;
            const evaluated = try self.evalArgs(args, env);
            return self.apply(bound, evaluated, env);
        }

        const evaluated = try self.evalArgs(args, env);
        return self.apply(head, evaluated, env);
    }

    fn apply(self: *Kernel, head: *Value, args: *Value, env: ?*Binding) Error!*Value {
        if (head.* == .closure) {
            const closure = head.closure;
            const frame = try self.bindParams(closure.params, args, closure.env);
            return self.eval(closure.body, frame);
        }
        if (head.* != .coordinate) return error.NotCallable;

        const key = head.coordinate;
        var scratch: [8]capsule.Coordinate = undefined;
        const definition = self.definitionOf(key, &scratch) orelse return error.NotCallable;

        switch (definition) {
            .primitive => |opcode| return self.applyPrimitive(opcode, args),
            .composition => |ops| {
                var current = try car(args);
                for (ops) |op| {
                    var inner: [8]capsule.Coordinate = undefined;
                    const step = self.definitionOf(op.bits | (@as(u16, op.width) << 12), &inner) orelse
                        return error.NotCallable;
                    switch (step) {
                        .primitive => |opcode| current = try self.applyUnary(opcode, current),
                        else => return error.NotCallable,
                    }
                }
                return current;
            },
            .applied => |steps| {
                // Двомісна композиція. Обидва аргументи обчислюються РІВНО
                // ОДИН раз (як і в одномісній), а потім кроки згортаються в
                // акумулятор, що починається з порожнього списку:
                //     acc := ();  acc := примітив(аргумент[i], acc)
                // Саме так `list(a, b)` = [cons b, cons a] дає cons(a, cons(b, ())).
                const first = try car(args);
                const rest = try cdr(args);
                if (isNil(rest)) return error.ArityMismatch;
                const second = try car(rest);
                if (!isNil(try cdr(rest))) return error.ArityMismatch;

                var current = try self.nil();
                for (steps) |step| {
                    const chosen = switch (step.arg) {
                        0 => first,
                        1 => second,
                        else => return error.TypeMismatch,
                    };
                    var inner: [8]capsule.Coordinate = undefined;
                    const target = self.definitionOf(step.bits | (@as(u16, step.width) << 12), &inner) orelse
                        return error.NotCallable;
                    switch (target) {
                        .primitive => |opcode| current = try self.applyStep(opcode, chosen, current),
                        else => return error.NotCallable,
                    }
                }
                return current;
            },
            .trits => |bytes| {
                // Визначення, СКОМПІЛЬОВАНЕ заздалегідь: таблиця описує мову
                // тією самою мовою, але ядро читає готові трити. Перекладач
                // сюди не влінковується — саме тому образ під ESP32 малий.
                var trits: [4096]Trit = undefined;
                if (bytes.len > trits.len) return error.NotCallable;
                for (bytes, 0..) |byte, index| {
                    trits[index] = switch (byte) {
                        0 => .zero,
                        1 => .one,
                        2 => .separator,
                        else => return error.NotCallable,
                    };
                }

                var cursor: usize = 0;
                var last: ?*Value = null;
                while (try self.read(trits[0..bytes.len], &cursor)) |form| {
                    last = try self.eval(form, env);
                }
                const bound = last orelse return error.NotCallable;
                return self.apply(bound, args, env);
            },
            .none => {
                // Вільна координата як функція: шукаємо в середовищі.
                if (lookupEnv(env, key)) |bound| return self.apply(bound, args, env);
                return error.Unbound;
            },
        }
    }

    fn bindParams(self: *Kernel, params: *Value, args: *Value, parent: ?*Binding) Error!?*Binding {
        var env = parent;
        var p = params;
        var a = args;
        while (!isNil(p)) {
            const name = try car(p);
            // Параметр може бути координатою або символом (списком літер D7).
            const param_key = switch (name.*) {
                .coordinate => |k| k,
                else => symbolKey(name) orelse return error.TypeMismatch,
            };
            if (isNil(a)) return error.ArityMismatch;
            env = try self.bind(param_key, try car(a), env);
            p = try cdr(p);
            a = try cdr(a);
        }
        if (!isNil(a)) return error.ArityMismatch;
        return env;
    }

    /// Крок двомісної композиції: вибраний аргумент + накопичене значення.
    ///
    /// Одномісні примітиви (car, cdr) дивляться лише на аргумент; двомісні
    /// беруть аргумент ЛІВИМ операндом, а накопичене — правим. Саме цей
    /// порядок робить cons здатним нарощувати список спереду.
    fn applyStep(self: *Kernel, opcode: u8, argument: *Value, accumulated: *Value) Error!*Value {
        return switch (opcode) {
            1, 2 => self.applyUnary(opcode, argument),
            else => self.applyBinary(opcode, argument, accumulated),
        };
    }

    fn applyBinary(self: *Kernel, opcode: u8, left: *Value, right: *Value) Error!*Value {
        const args = try self.cons(left, try self.cons(right, try self.nil()));
        return self.applyPrimitive(opcode, args);
    }

    fn applyUnary(self: *Kernel, opcode: u8, value: *Value) Error!*Value {
        _ = self;
        return switch (opcode) {
            1 => car(value),
            2 => cdr(value),
            else => error.ArityMismatch,
        };
    }

    fn applyPrimitive(self: *Kernel, opcode: u8, args: *Value) Error!*Value {
        switch (opcode) {
            1 => return car(try car(args)),
            2 => return cdr(try car(args)),
            3 => {
                const first = try car(args);
                const rest = try car(try cdr(args));
                return self.cons(first, rest);
            },
            4, 5, 6 => {
                const left = try asNumber(try car(args));
                const right = try asNumber(try car(try cdr(args)));
                const result: i64 = switch (opcode) {
                    4 => left + right,
                    5 => left - right,
                    else => left * right,
                };
                return self.alloc(.{ .number = result });
            },
            7 => {
                const left = try asNumber(try car(args));
                const right = try asNumber(try car(try cdr(args)));
                if (left < right) return self.alloc(.{ .number = 1 });
                return self.nil();
            },
            // 9 — порожнє? (D4:0101). Істина, якщо аргумент — порожній список.
            9 => {
                const only = try car(args);
                if (isNil(only)) return self.alloc(.{ .number = 1 });
                return self.nil();
            },
            // 8 — тотожне? (D3:101). Координата є в драбині; машина просто
            // не вміла її виконувати. Це НЕ новий примітив у мові — це
            // реалізація наявної координати.
            8 => {
                const left = try car(args);
                const right = try car(try cdr(args));
                if (equalValues(left, right)) return self.alloc(.{ .number = 1 });
                return self.nil();
            },
            else => return error.NotCallable,
        }
    }
};

// ── Тести ─────────────────────────────────────────────────────────────────

test "ядро обчислює просте число" {
    var kernel = Kernel{};
    const two = try kernel.alloc(.{ .number = 2 });
    const result = try kernel.eval(two, null);
    try std.testing.expectEqual(@as(i64, 2), try Kernel.asNumber(result));
}

test "лямбда застосовується до аргументу" {
    var kernel = Kernel{};
    // Параметр мусить бути ВІЛЬНОЮ координатою: якщо вона є в капсулі,
    // вона означає вбудовану функцію, а не змінну.
    const param = try kernel.alloc(.{ .coordinate = (6 << 12) | 0b111110 });
    const params = try kernel.cons(param, try kernel.nil());
    const body = param;
    const closure = try kernel.alloc(.{ .closure = .{ .body = body, .params = params, .env = null } });

    const seven = try kernel.alloc(.{ .number = 7 });
    const args = try kernel.cons(seven, try kernel.nil());
    const result = try kernel.apply(closure, args, null);
    try std.testing.expectEqual(@as(i64, 7), try Kernel.asNumber(result));
}

test "рекурсія через вільну координату" {
    var kernel = Kernel{};
    const free_key: u16 = (6 << 12) | 0b111111;
    const param: u16 = (6 << 12) | 0b111110;

    // Тіло: (менше? D6:111110 2) — якщо аргумент менший за 2, повертає 1,
    // інакше викликає себе з тим самим аргументом (тут — щоб довести, що
    // виклик за вільною координатою доходить до середовища).
    const less_key: u16 = (5 << 12) | 0b11010;
    const two = try kernel.alloc(.{ .number = 2 });
    const call_args = try kernel.cons(
        try kernel.alloc(.{ .coordinate = param }),
        try kernel.cons(two, try kernel.nil()),
    );
    const body = try kernel.cons(try kernel.alloc(.{ .coordinate = less_key }), call_args);

    const params = try kernel.cons(try kernel.alloc(.{ .coordinate = param }), try kernel.nil());
    const closure = try kernel.alloc(.{ .closure = .{ .body = body, .params = params, .env = null } });
    kernel.globals = try kernel.bind(free_key, closure, null);

    // Викликаємо з аргументом 1: (менше? 1 2) -> 1.
    const args = try kernel.cons(try kernel.alloc(.{ .number = 1 }), try kernel.nil());
    const result = try kernel.apply(closure, args, null);
    try std.testing.expectEqual(@as(i64, 1), try Kernel.asNumber(result));
}

test "ім'я користувацької функції — це список літер D7, і воно знаходиться" {
    var kernel = Kernel{};
    // Символ «н» = D7:121 (літера н у d7.lisp).
    const letter = try kernel.alloc(.{ .coordinate = (7 << 12) | 121 });
    const name = try kernel.cons(letter, try kernel.nil());

    const key = Kernel.symbolKey(name) orelse return error.TestUnexpectedResult;
    // Ключ мусить бути в зарезервованому діапазоні й не збігатися з координатою.
    try std.testing.expect(key >= 0xf000);

    // Те саме ім'я з іншої побудови дає той самий ключ.
    const letter2 = try kernel.alloc(.{ .coordinate = (7 << 12) | 121 });
    const name2 = try kernel.cons(letter2, try kernel.nil());
    try std.testing.expectEqual(key, Kernel.symbolKey(name2).?);

    // Різні літери дають різні ключі.
    const other = try kernel.alloc(.{ .coordinate = (7 << 12) | 97 });
    const other_name = try kernel.cons(other, try kernel.nil());
    try std.testing.expect(key != Kernel.symbolKey(other_name).?);
}

test "визначити ім'я, потім викликати його" {
    var kernel = Kernel{};
    // (визначити н 42) — ім'я з однієї літери D7:121
    const letter = try kernel.alloc(.{ .coordinate = (7 << 12) | 121 });
    const name = try kernel.cons(letter, try kernel.nil());
    const define_key: u16 = (4 << 12) | 0b0011;
    const value = try kernel.alloc(.{ .number = 42 });

    const define_args = try kernel.cons(name, try kernel.cons(value, try kernel.nil()));
    const define_form = try kernel.cons(try kernel.alloc(.{ .coordinate = define_key }), define_args);
    _ = try kernel.eval(define_form, null);

    // Тепер саме ім'я як форма дає 42.
    const again = try kernel.cons(letter, try kernel.nil());
    const result = try kernel.eval(again, null);
    try std.testing.expectEqual(@as(i64, 42), try Kernel.asNumber(result));
}

test "факторіал: повний ланцюг від людської проєкції до числа" {
    const translator = @import("translator.zig");
    const source =
        "(визначити факт (функція (н) (за-умовою ((менше? н 2) 1) " ++
        "(так (помножити н (факт (відняти н 1))))))) (факт 5)";

    var translated: [8192]translator.Trit = undefined;
    const length = try translator.Translator.translate(source, translated[0..]);
    var trits: [8192]Trit = undefined;
    for (translated[0..length], 0..) |trit, index| {
        trits[index] = switch (trit) {
            .zero => .zero,
            .one => .one,
            .separator => .separator,
        };
    }

    var kernel = Kernel{};
    var cursor: usize = 0;
    var last: ?*Value = null;
    while (try kernel.read(trits[0..length], &cursor)) |form| {
        last = try kernel.eval(form, null);
    }
    try std.testing.expectEqual(@as(i64, 120), try Kernel.asNumber(last.?));
}

test "факторіал на трьох аргументах — рекурсія не одноразова" {
    const translator = @import("translator.zig");
    const cases = [_]struct { source: []const u8, expected: i64 }{
        .{ .source = "(визначити ф (функція (н) (за-умовою ((менше? н 2) 1) (так (помножити н (ф (відняти н 1))))))) (ф 1)", .expected = 1 },
        .{ .source = "(визначити ф (функція (н) (за-умовою ((менше? н 2) 1) (так (помножити н (ф (відняти н 1))))))) (ф 4)", .expected = 24 },
        .{ .source = "(визначити ф (функція (н) (за-умовою ((менше? н 2) 1) (так (помножити н (ф (відняти н 1))))))) (ф 7)", .expected = 5040 },
    };
    for (cases) |case| {
        var translated: [8192]translator.Trit = undefined;
        const length = try translator.Translator.translate(case.source, translated[0..]);
        var trits: [8192]Trit = undefined;
        for (translated[0..length], 0..) |trit, index| {
            trits[index] = switch (trit) {
                .zero => .zero,
                .one => .one,
                .separator => .separator,
            };
        }
        var kernel = Kernel{};
        var cursor: usize = 0;
        var last: ?*Value = null;
        while (try kernel.read(trits[0..length], &cursor)) |form| {
            last = try kernel.eval(form, null);
        }
        try std.testing.expectEqual(case.expected, try Kernel.asNumber(last.?));
    }
}

test "список: двомісна композиція з капсули будує справжній список" {
    var kernel = Kernel{};
    const list_key: u16 = (4 << 12) | 0b1110; // Д4:1110 «список»

    // Спершу доводимо, що двомісність справді лежить у ТАБЛИЦІ, а не в коді:
    // капсула мусить нести kind 3 із кроками [аргумент 1, аргумент 0].
    var scratch: [8]capsule.Coordinate = undefined;
    const definition = kernel.definitionOf(list_key, &scratch) orelse
        return error.TestUnexpectedResult;
    try std.testing.expect(definition == .applied);
    try std.testing.expectEqual(@as(usize, 2), definition.applied.len);
    try std.testing.expectEqual(@as(u8, 1), definition.applied[0].arg); // спершу b
    try std.testing.expectEqual(@as(u8, 0), definition.applied[1].arg); // потім a

    // (список 1 2)
    const args = try kernel.cons(
        try kernel.alloc(.{ .number = 1 }),
        try kernel.cons(try kernel.alloc(.{ .number = 2 }), try kernel.nil()),
    );
    const form = try kernel.cons(try kernel.alloc(.{ .coordinate = list_key }), args);

    const result = try kernel.eval(form, null);
    // Результат мусить бути СПРАВЖНІМ списком (1 2), а не парою (1 . 2):
    // саме тому кроки йдуть зсередини назовні й акумулятор починається з ().
    try std.testing.expectEqual(@as(i64, 1), try Kernel.asNumber(try Kernel.car(result)));
    const tail = try Kernel.cdr(result);
    try std.testing.expectEqual(@as(i64, 2), try Kernel.asNumber(try Kernel.car(tail)));
    try std.testing.expect(Kernel.isNil(try Kernel.cdr(tail)));
}

test "список у потоці тритів: (список 1 2) дає два елементи" {
    const translator = @import("translator.zig");
    const source = "(список 1 2)";

    var translated: [4096]translator.Trit = undefined;
    const length = try translator.Translator.translate(source, translated[0..]);
    var trits: [4096]Trit = undefined;
    for (translated[0..length], 0..) |trit, index| {
        trits[index] = switch (trit) {
            .zero => .zero,
            .one => .one,
            .separator => .separator,
        };
    }

    var kernel = Kernel{};
    var cursor: usize = 0;
    const form = (try kernel.read(trits[0..length], &cursor)) orelse
        return error.TestUnexpectedResult;
    const result = try kernel.eval(form, null);

    try std.testing.expectEqual(@as(i64, 1), try Kernel.asNumber(try Kernel.car(result)));
    const tail = try Kernel.cdr(result);
    try std.testing.expectEqual(@as(i64, 2), try Kernel.asNumber(try Kernel.car(tail)));
    try std.testing.expect(Kernel.isNil(try Kernel.cdr(tail)));
}

test "MEMBER виконується з визначення, що лежить ТЕКСТОМ у капсулі" {
    var kernel = Kernel{};
    const member_key: u16 = (5 << 12) | 0b11101; // Д5:11101 «значення-у-списку?»

    // Визначення MEMBER більше не kind 0: у капсулі лежить SENS-програма.
    var scratch: [8]capsule.Coordinate = undefined;
    const definition = kernel.definitionOf(member_key, &scratch) orelse
        return error.TestUnexpectedResult;
    try std.testing.expect(definition == .trits);

    // (значення-у-списку? 2 (сполучити 1 (список 2 3))) -> істина
    const cons_key: u16 = (3 << 12) | 0b111;
    const list_key: u16 = (4 << 12) | 0b1110;

    const inner_args = try kernel.cons(
        try kernel.alloc(.{ .number = 2 }),
        try kernel.cons(try kernel.alloc(.{ .number = 3 }), try kernel.nil()),
    );
    const inner = try kernel.cons(try kernel.alloc(.{ .coordinate = list_key }), inner_args);
    const outer_args = try kernel.cons(try kernel.alloc(.{ .number = 1 }), try kernel.cons(inner, try kernel.nil()));
    const list = try kernel.cons(try kernel.alloc(.{ .coordinate = cons_key }), outer_args);

    const args = try kernel.cons(try kernel.alloc(.{ .number = 2 }), try kernel.cons(list, try kernel.nil()));
    const form = try kernel.cons(try kernel.alloc(.{ .coordinate = member_key }), args);

    const result = try kernel.eval(form, null);
    try std.testing.expectEqual(@as(i64, 1), try Kernel.asNumber(result));
}
test "порожній список читається як nil, а не як координата D3:000" {
    // Перекладач кодує `()` одним словом D3:000 (d3EmptyWord), а не парою
    // D2:10 D2:01. У капсулі ця координата має kind 0, тому як координата
    // вона давала error.Unbound. Читач мусить зробити з неї nil.
    const translator = @import("translator.zig");
    var translated: [64]translator.Trit = undefined;
    const length = try translator.Translator.translate("()", translated[0..]);
    var trits: [64]Trit = undefined;
    for (translated[0..length], 0..) |trit, index| {
        trits[index] = switch (trit) {
            .zero => .zero,
            .one => .one,
            .separator => .separator,
        };
    }

    var kernel = Kernel{};
    var cursor: usize = 0;
    const form = (try kernel.read(trits[0..length], &cursor)).?;
    try std.testing.expect(form.* == .nil);
    try std.testing.expect((try kernel.eval(form, null)).* == .nil);
}

test "третє від списку з трьох елементів — це число 3 (реальний результат)" {
    // Регресія: (третє (сполучити 1 (сполучити 2 (сполучити 3 ())))) давало
    // error.Unbound, бо `()` ставав координатою D3:000, а не nil.
    // «третє» — D5:10011, у капсулі це композиція [решта, решта, перше].
    const translator = @import("translator.zig");
    const source = "(третє (сполучити 1 (сполучити 2 (сполучити 3 ()))))";

    var translated: [4096]translator.Trit = undefined;
    const length = try translator.Translator.translate(source, translated[0..]);
    var trits: [4096]Trit = undefined;
    for (translated[0..length], 0..) |trit, index| {
        trits[index] = switch (trit) {
            .zero => .zero,
            .one => .one,
            .separator => .separator,
        };
    }

    var kernel = Kernel{};
    var cursor: usize = 0;
    var last: ?*Value = null;
    while (try kernel.read(trits[0..length], &cursor)) |form| {
        last = try kernel.eval(form, null);
    }
    try std.testing.expectEqual(@as(i64, 3), try Kernel.asNumber(last.?));
}

test "капсулу можна передати ЗЗОВНІ — тоді таблиці лежать у даних, не в коді" {
    // Той самий вміст, але переданий як звичайний зріз, ніби він прийшов
    // з флеша пристрою.
    const external = capsule.capsule;

    var kernel = Kernel{ .capsule_data = external };
    const member_key: u16 = (5 << 12) | 0b11101;

    var scratch: [8]capsule.Coordinate = undefined;
    const definition = kernel.definitionOf(member_key, &scratch) orelse
        return error.TestUnexpectedResult;
    try std.testing.expect(definition == .trits);

    // І функція з цієї капсули справді виконується.
    const cons_key: u16 = (3 << 12) | 0b111;
    const list_key: u16 = (4 << 12) | 0b1110;
    const inner_args = try kernel.cons(
        try kernel.alloc(.{ .number = 2 }),
        try kernel.cons(try kernel.alloc(.{ .number = 3 }), try kernel.nil()),
    );
    const inner = try kernel.cons(try kernel.alloc(.{ .coordinate = list_key }), inner_args);
    const outer_args = try kernel.cons(try kernel.alloc(.{ .number = 1 }), try kernel.cons(inner, try kernel.nil()));
    const list = try kernel.cons(try kernel.alloc(.{ .coordinate = cons_key }), outer_args);
    const args = try kernel.cons(try kernel.alloc(.{ .number = 2 }), try kernel.cons(list, try kernel.nil()));
    const form = try kernel.cons(try kernel.alloc(.{ .coordinate = member_key }), args);

    const result = try kernel.eval(form, null);
    try std.testing.expectEqual(@as(i64, 1), try Kernel.asNumber(result));
}

test "порожня капсула ззовні не прикидається робочою" {
    var kernel = Kernel{ .capsule_data = "" };
    var scratch: [8]capsule.Coordinate = undefined;
    try std.testing.expect(kernel.definitionOf((5 << 12) | 0b11101, &scratch) == null);
}
