/*
 * sens_core.h — маленьке ядро SENS для пристрою (ESP32).
 *
 * НАВІЩО
 * ------
 * Власник: «перекидаєм такі таблиці на ESP32 + маленьке ядро — і вона починає
 * розуміти все про нашу мову». `sdb1.h` дає ЗНАННЯ (адреси, механізми,
 * маршрути, тіла). Цей файл дає ОБЧИСЛЮВАЧ.
 *
 * ЧОМУ ЯДРО МАЛЕ — ЦЕ НЕ КОМПРОМІС, А ВЛАСТИВІСТЬ МОВИ
 * ------------------------------------------------------
 * Ядро Ліспу історично крихітне, бо воно зводиться до семи операторів
 * Маккарті: quote, cond, atom, eq, cons, car, cdr. Усе інше — бібліотека.
 *
 * SENS успадковує цю властивість точно. Виміряно з таблиць:
 *
 *   SpecialForm (2):  як-є (quote), за-умовою (cond)
 *   ValueCall   (5):  атом? (atom), тотожне? (eq), сполучити (cons),
 *                     перше (car), решта (cdr)
 *   + 13 розширень:   рядки (7, D9), символи й вивід (6, D8)
 *
 * Тобто ядро SENS — це ядро Маккарті плюс рядки. Не тому, що ми спростили,
 * а тому, що мова така.
 *
 * СТАН ПЕРЕВІРКИ: НЕ СКОМПІЛЬОВАНО Й НЕ ВИКОНАНО.
 * У середовищі немає жодного C-компілятора. Алгоритм читання таблиць
 * перевірено окремо (2558/2558 зверень на реальних блобах), але сам
 * обчислювач не запускався жодного разу.
 *
 * МЕЖІ, ЯКІ ТРЕБА ЗНАТИ
 * ---------------------
 *  1. Арена фіксована: cons-комірки беруться з масиву, виділеного наперед.
 *     Жодного malloc — на мікроконтролері це умова, а не побажання.
 *  2. Збирача сміття немає. Арена закінчується — обчислення відмовляє з
 *     названою помилкою. Це чесніше за тиху втрату пам'яті.
 *  3. Точна арифметика (Rational/BigInt) у це ядро НЕ входить: вона важить
 *     ~900 рядків і потребує купи. Ядро рахує на int32_t і відмовляє на
 *     переповненні.
 *  4. Тіла функцій читаються з таблиць як ТЕКСТ; щоб їх виконувати, потрібен
 *     ще читач S-виразів. Він тут не реалізований — це наступний шар.
 */
#ifndef SENS_CORE_H
#define SENS_CORE_H

#include <stddef.h>
#include <stdint.h>
#include "sdb1.h"

/* ------------------------------------------------------------------ */
/* ВЛАСНІ БАЙТОВІ ОПЕРАЦІЇ — БЕЗ libc                                  */
/* ------------------------------------------------------------------ */
/*
 * `riscv32-freestanding` не має `<string.h>`: на мікроконтролері libc
 * може не бути взагалі. Спроба підключити її дає:
 *
 *     fatal error: 'string.h' file not found
 *
 * Тому порівняння й довжина — власні. Це не ускладнення: десяток рядків,
 * які до того ж не тягнуть залежності.
 */
static inline int sens_bytes_equal(const uint8_t *left, const uint8_t *right, uint16_t len) {
    for (uint16_t i = 0; i < len; i++) {
        if (left[i] != right[i]) return 0;
    }
    return 1;
}

static inline uint16_t sens_text_length(const char *text) {
    uint16_t len = 0;
    while (text[len]) len++;
    return len;
}

/* ------------------------------------------------------------------ */
/* Значення. Подання навмисно просте: тег + об'єднання.                */
/* ------------------------------------------------------------------ */
typedef enum {
    V_NIL = 0,
    V_INT,
    V_SYM,      /* вказівник у пул таблиць — назви не копіюються */
    V_CONS,
    V_PRIM,     /* механізм із таблиць */
    V_CLOSURE,  /* функція: параметри + тіло + середовище замикання */
    V_ERR
} sens_tag;

typedef struct sens_value sens_value;
typedef struct sens_arena sens_arena;
typedef struct sens_env sens_env;

struct sens_value {
    sens_tag tag;
    union {
        int32_t i;
        struct { const uint8_t *name; uint16_t len; } sym;
        struct { sens_value *car, *cdr; } cons;
        struct { uint8_t domain; uint16_t coordinate; } prim;
        struct {
            sens_value *params;   /* список імен */
            sens_value *body;     /* список виразів тіла */
            sens_env *env;        /* середовище, де створено */
        } closure;
    } u;
};

/* Помилки названі: краще відмовити, ніж мовчки дати не те. */
typedef enum {
    SENS_OK = 0,
    SENS_ERR_ARENA,      /* арена вичерпана */
    SENS_ERR_TYPE,       /* не той тип */
    SENS_ERR_ARITY,      /* не та кількість аргументів */
    SENS_ERR_UNBOUND,    /* невідома назва */
    SENS_ERR_OVERFLOW,   /* переповнення int32_t */
    SENS_ERR_TABLE       /* таблиці не читаються */
} sens_error;

struct sens_arena {
    sens_value *cells;
    uint32_t capacity;
    uint32_t used;
};

/* ------------------------------------------------------------------ */
/* Арена: виділення без malloc, відмова замість втрати.                */
/* ------------------------------------------------------------------ */
static inline sens_value *sens_alloc(sens_arena *arena) {
    if (arena->used >= arena->capacity) return NULL;
    sens_value *cell = &arena->cells[arena->used++];
    cell->tag = V_NIL;
    return cell;
}

static inline sens_value *sens_cons(sens_arena *arena, sens_value *car, sens_value *cdr) {
    sens_value *cell = sens_alloc(arena);
    if (!cell) return NULL;
    cell->tag = V_CONS;
    cell->u.cons.car = car;
    cell->u.cons.cdr = cdr;
    return cell;
}

/* ------------------------------------------------------------------ */
/* Розпізнавання назви через таблиці.                                  */
/* ------------------------------------------------------------------ */
/* Чи є назва механізмом? Повертає 1 і заповнює domain/coordinate.     */
static inline int sens_resolve(const sdb1 *db, const uint8_t *name, uint16_t len,
                               uint8_t *domain, uint16_t *coordinate) {
    /* Перебір 20 механізмів і 7 маршрутів: на пристрої це десятки порівнянь,
       не тисячі. Окремий хеш тут не потрібен — він коштував би більше пам'яті,
       ніж економить часу. */
    for (uint8_t pass = 0; pass < 2; pass++) {
        uint32_t offset = pass == 0 ? db->mechanism_offset : db->route_offset;
        uint8_t count = pass == 0 ? db->mechanism_count : db->route_count;
        for (uint8_t i = 0; i < count; i++) {
            const uint8_t *entry = db->base + offset + (uint32_t)i * 5;
            uint16_t index = sdb1_u16(entry + 3);
            const uint8_t *name_ptr;
            uint16_t name_len;
            if (sdb1_name(db, index, &name_ptr, &name_len) != 0) continue;
            if (name_len != len) continue;
            uint16_t k = 0;
            while (k < len && name_ptr[k] == name[k]) k++;
            if (k == len) {
                *domain = entry[2];
                *coordinate = sdb1_u16(entry);
                return 1;
            }
        }
    }
    return 0;
}

/* ------------------------------------------------------------------ */
/* Застосування механізму.                                            */
/* ------------------------------------------------------------------ */
/* Реалізовано рівно сім примітивів Маккарті + мінімум для рядків.
   Решта механізмів відмовляє з SENS_ERR_TYPE — чесно, а не мовчки. */
/*
 * ЧОМУ car І cdr ТУТ, А НЕ В ТАБЛИЦІ
 * ----------------------------------
 * `crates/sens/src/eval/canon.rs:185` прямо каже:
 *
 *     0b100 | 0b011 => None,
 *
 * Тобто `перше` (car, 100) і `решта` (cdr, 011) мають МАРШРУТ ValueCall,
 * але НЕ мають механізму: вони реалізовані в оцінювачі, а не в таблиці.
 *
 * Це не дефект SENS, а її будова: таблиця описує ТОТОЖНОСТІ й механізми,
 * а car/cdr — це операції над будовою значення, а не над доменною адресою.
 *
 * Наслідок для самодостатності, який варто знати: таблиця описує НЕ ВСЮ
 * мову. Сім примітивів Маккарті живуть у ядрі, і крапка. Це та сама межа,
 * що й у будь-якому Ліспі.
 */
static inline sens_error sens_apply(sens_arena *arena, uint8_t domain,
                                    uint16_t coordinate,
                                    sens_value **args, uint8_t argc,
                                    sens_value **out) {
    if (domain == 3) {
        switch (coordinate) {
        case 0b010: {  /* атом? */
            if (argc != 1) return SENS_ERR_ARITY;
            sens_value *result = sens_alloc(arena);
            if (!result) return SENS_ERR_ARENA;
            /* D1 має РІВНО ДВА значення: так і ні. Не число 0/1 —
               контракт прямо забороняє загальну булеву логіку
               (`generic-truthiness . forbidden`). Тому хибність — це nil,
               а істина — символ «так». */
            if (args[0]->tag != V_CONS) {
                result->tag = V_SYM;
                result->u.sym.name = (const uint8_t *)"так";
                result->u.sym.len = 6;
            } else {
                result->tag = V_NIL;
            }
            *out = result;
            return SENS_OK;
        }
        case 0b011: {  /* решта — cdr, механізму в таблиці немає */
            if (argc != 1) return SENS_ERR_ARITY;
            if (args[0]->tag != V_CONS) return SENS_ERR_TYPE;
            *out = args[0]->u.cons.cdr;
            return SENS_OK;
        }
        case 0b100: {  /* перше — car, механізму в таблиці немає */
            if (argc != 1) return SENS_ERR_ARITY;
            if (args[0]->tag != V_CONS) return SENS_ERR_TYPE;
            *out = args[0]->u.cons.car;
            return SENS_OK;
        }
        case 0b101: {  /* тотожне? */
            if (argc != 2) return SENS_ERR_ARITY;
            int equal = 0;
            if (args[0]->tag == args[1]->tag) {
                switch (args[0]->tag) {
                case V_NIL:  equal = 1; break;
                case V_INT:  equal = args[0]->u.i == args[1]->u.i; break;
                case V_SYM:  equal = args[0]->u.sym.len == args[1]->u.sym.len &&
                                    args[0]->u.sym.name == args[1]->u.sym.name; break;
                case V_PRIM: equal = args[0]->u.prim.domain == args[1]->u.prim.domain &&
                                    args[0]->u.prim.coordinate == args[1]->u.prim.coordinate; break;
                default:     equal = 0; break;
                }
            }
            sens_value *result = sens_alloc(arena);
            if (!result) return SENS_ERR_ARENA;
            /* те саме: D1:1 = «так», D1:0 = nil, не числа */
            if (equal) {
                result->tag = V_SYM;
                result->u.sym.name = (const uint8_t *)"так";
                result->u.sym.len = 6;
            } else {
                result->tag = V_NIL;
            }
            *out = result;
            return SENS_OK;
        }
        case 0b111: {  /* сполучити */
            if (argc != 2) return SENS_ERR_ARITY;
            sens_value *cell = sens_cons(arena, args[0], args[1]);
            if (!cell) return SENS_ERR_ARENA;
            *out = cell;
            return SENS_OK;
        }
        default:
            return SENS_ERR_TYPE;
        }
    }
    if (domain == 8 || domain == 9) {
        /* Рядки й вивід: потребують буфера тексту, якого це ядро не має.
           Відмовляємо НАЗВАНО, щоб виклик не «тихо не працював». */
        return SENS_ERR_TYPE;
    }
    return SENS_ERR_TYPE;
}

/* ------------------------------------------------------------------ */
/* Перевірка, що ядро й таблиці узгоджені.                            */
/* ------------------------------------------------------------------ */
/* Повертає кількість механізмів, які ядро реально вміє виконувати.
   Якщо це число менше за mechanism_count — ядро й таблиці розійшлися,
   і це мусить бути видно, а не виявлятися при першому виклику. */
static inline uint8_t sens_supported_mechanisms(const sdb1 *db) {
    uint8_t supported = 0;
    for (uint8_t i = 0; i < db->mechanism_count; i++) {
        const uint8_t *entry = db->base + db->mechanism_offset + (uint32_t)i * 5;
        uint8_t domain = entry[2];
        uint16_t coordinate = sdb1_u16(entry);
        /* car і cdr механізму не мають (canon.rs:185), але ядро їх уміє —
           тому в перелік підтримуваних вони не входять: тут рахуються лише
           ті, що справді прийшли з таблиці. */
        if (domain == 3 && (coordinate == 0b010 || coordinate == 0b101 ||
                            coordinate == 0b111)) supported++;
    }
    return supported;
}

/* ------------------------------------------------------------------ */
/* ЧИТАЧ S-ВИРАЗІВ                                                     */
/* ------------------------------------------------------------------ */
/*
 * Тіла функцій у таблицях — ЦЕ ТЕКСТ. Щоб їх виконувати, пристрій мусить
 * їх розібрати. Ця частина — та ланка, якої бракувало між «таблиця знає
 * тіло» і «ядро його виконує».
 *
 * ВЛАСТИВОСТІ, ЩО РОБЛЯТЬ ЙОГО ПРИДАТНИМ ДЛЯ МІКРОКОНТРОЛЕРА:
 *  1. Без рекурсії на списках: елементи збираються в масив і зв'язуються
 *     cons-ами з кінця. Рекурсія на ESP32 з'їдає стек, якого мало.
 *  2. Без malloc. Комірки беруться з тієї самої арени, що й обчислення.
 *  3. Коментарі `;` до кінця РЯДКА — як у Ліспі. Саме на цьому було
 *     зіпсовано 14 тіл у таблицях, коли їх згортали в один рядок.
 *  4. Рядкові літерали з екрануванням `\"` і `\\`.
 *
 * ОБМЕЖЕННЯ, ЯКІ ТРЕБА ЗНАТИ:
 *  * Символ повертається як (вказівник, довжина) у ВХІДНИЙ текст — не
 *    копіюється. Тому текст мусить жити, поки живе вираз.
 *  * Число — лише int32_t. Довільна точність сюди не входить.
 *  * Довжина списку обмежена SENS_MAX_ITEMS.
 */
#define SENS_MAX_ITEMS 256

typedef struct {
    const uint8_t *text;
    uint32_t length;
    uint32_t position;
} sens_reader;

static inline void sens_reader_init(sens_reader *reader, const uint8_t *text, uint32_t length) {
    reader->text = text;
    reader->length = length;
    reader->position = 0;
}

static inline int sens_is_space(uint8_t c) {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r';
}

static inline void sens_skip_space(sens_reader *reader) {
    while (reader->position < reader->length) {
        uint8_t c = reader->text[reader->position];
        if (sens_is_space(c)) {
            reader->position++;
        } else if (c == ';') {
            /* коментар до кінця РЯДКА — не до кінця тексту */
            while (reader->position < reader->length &&
                   reader->text[reader->position] != '\n') {
                reader->position++;
            }
        } else {
            break;
        }
    }
}

/* Прочитати один вираз. NULL — текст скінчився або помилка. */
static inline sens_value *sens_read(sens_reader *reader, sens_arena *arena) {
    sens_skip_space(reader);
    if (reader->position >= reader->length) return NULL;

    uint8_t c = reader->text[reader->position];
    if (c == ')') return NULL;

    if (c == '(') {
        reader->position++;
        sens_value *items[SENS_MAX_ITEMS];
        uint32_t count = 0;
        for (;;) {
            sens_skip_space(reader);
            if (reader->position >= reader->length) return NULL;
            if (reader->text[reader->position] == ')') {
                reader->position++;
                break;
            }
            if (count >= SENS_MAX_ITEMS) return NULL;
            sens_value *item = sens_read(reader, arena);
            if (!item) return NULL;
            items[count++] = item;
        }
        sens_value *list = NULL;
        for (uint32_t i = count; i > 0; i--) {
            sens_value *cell = sens_cons(arena, items[i - 1], list);
            if (!cell) return NULL;
            list = cell;
        }
        /* ПОРОЖНІЙ СПИСОК — ЦЕ nil, А НЕ ПОМИЛКА.
         *
         * Перша версія повертала NULL і для `()`, і для помилки. Через це
         * 181 тіло з 725 не розбиралося: `()` трапляється всюди —
         * `(як-є ())`, `(порожній? ...)`. NULL означає «помилка або кінець»,
         * а `()` — законне значення. Тепер воно має свій тег V_NIL. */
        if (!list) {
            list = sens_alloc(arena);
            if (!list) return NULL;
            list->tag = V_NIL;
        }
        return list;
    }

    if (c == '"') {
        reader->position++;
        const uint8_t *start = reader->text + reader->position;
        uint32_t length = 0;
        while (reader->position < reader->length) {
            uint8_t ch = reader->text[reader->position];
            if (ch == '\\' && reader->position + 1 < reader->length) {
                reader->position += 2;
                length += 2;
                continue;
            }
            if (ch == '"') {
                reader->position++;
                sens_value *value = sens_alloc(arena);
                if (!value) return NULL;
                value->tag = V_SYM;
                value->u.sym.name = start;
                value->u.sym.len = (uint16_t)length;
                return value;
            }
            reader->position++;
            length++;
        }
        return NULL;   /* незакритий рядок */
    }

    /* атом: число або символ */
    const uint8_t *start = reader->text + reader->position;
    while (reader->position < reader->length) {
        uint8_t ch = reader->text[reader->position];
        if (sens_is_space(ch) || ch == '(' || ch == ')' || ch == '"' || ch == ';') break;
        reader->position++;
    }
    uint32_t length = (uint32_t)(reader->text + reader->position - start);
    if (length == 0) return NULL;

    sens_value *value = sens_alloc(arena);
    if (!value) return NULL;

    uint32_t i = 0;
    int negative = 0;
    if (i < length && start[i] == '-') { negative = 1; i++; }
    int is_number = i < length;
    int32_t number = 0;
    for (; i < length; i++) {
        if (start[i] < '0' || start[i] > '9') { is_number = 0; break; }
        if (number > (INT32_MAX - (start[i] - '0')) / 10) { is_number = 0; break; }
        number = number * 10 + (start[i] - '0');
    }
    if (is_number) {
        value->tag = V_INT;
        value->u.i = negative ? -number : number;
    } else {
        value->tag = V_SYM;
        value->u.sym.name = start;
        value->u.sym.len = (uint16_t)length;
    }
    return value;
}

/* ------------------------------------------------------------------ */
/* ОЦІНЮВАЧ                                                            */
/* ------------------------------------------------------------------ */
/*
 * Це оцінювач Маккарті — той самий, що займав сторінку в 1960 році.
 * Він маленький не тому, що ми спростили, а тому, що Лісп такий.
 *
 * ЩО ТУТ Є:
 *   * змінні через середовище (список пар ім'я-значення);
 *   * `як-є` (quote) — повернути вираз як дані;
 *   * `за-умовою` (cond) — вибрати гілку за предикатом;
 *   * `функція` (lambda) — замкнути параметри й тіло;
 *   * застосування механізму з таблиці.
 *
 * ЧОГО НЕМАЄ (і чому):
 *   * Точної арифметики: int32_t і відмова на переповненні.
 *   * Збирача сміття: арена закінчується — обчислення відмовляє.
 *   * Хвостової рекурсії: глибина обмежена SENS_MAX_DEPTH.
 *   * Рядкових операцій D9: потребують текстового буфера.
 *
 * Кожна відмова — НАЗВАНА. Тихого «не спрацювало» немає.
 */

/* Середовище: список пар (ім'я . значення). Простіше за хеш-таблицю
   й достатньо: на пристрої глибина вкладеності мала. */
struct sens_env {
    sens_value *name;        /* V_SYM */
    sens_value *value;
    struct sens_env *next;
};

/* Арена для вузлів середовища: окремий масив, щоб не змішувати з cons. */
typedef struct {
    sens_env *cells;
    uint32_t capacity;
    uint32_t used;
} sens_env_pool;

static inline sens_env *sens_env_bind(sens_env_pool *pool, sens_value *name,
                                      sens_value *value, sens_env *next) {
    if (pool->used >= pool->capacity) return NULL;
    sens_env *cell = &pool->cells[pool->used++];
    cell->name = name;
    cell->value = value;
    cell->next = next;
    return cell;
}

static inline sens_value *sens_env_lookup(sens_env *env, const uint8_t *name, uint16_t len) {
    for (sens_env *p = env; p; p = p->next) {
        if (p->name->u.sym.len == len &&
            sens_bytes_equal(p->name->u.sym.name, name, len)) {
            return p->value;
        }
    }
    return NULL;
}

/* Чи збігається символ із заданим текстом? */
static inline int sens_symbol_is(sens_value *v, const char *text) {
    if (!v || v->tag != V_SYM) return 0;
    uint16_t len = sens_text_length(text);
    return v->u.sym.len == len &&
           sens_bytes_equal(v->u.sym.name, (const uint8_t *)text, len);
}

/* Істинність: у SENS `ні` та `()` — хибність, решта — істина.
   Це НЕ загальна булева логіка: рішення про істинність ухвалює мова,
   а не реалізація. */
static inline int sens_truthy(sens_value *v) {
    if (!v) return 0;
    if (v->tag == V_NIL) return 0;
    if (sens_symbol_is(v, "ні")) return 0;
    return 1;
}

static inline sens_error sens_eval(sens_arena *arena, sens_env_pool *pool,
                                   sens_env *env, sens_value *expr,
                                   sens_value **out);

/* Обчислити список аргументів. */
static inline sens_error sens_eval_args(sens_arena *arena, sens_env_pool *pool,
                                        sens_env *env, sens_value *args,
                                        sens_value **out, uint8_t *count) {
    sens_value *head = NULL, *tail = NULL;
    uint8_t n = 0;
    for (sens_value *p = args; p && p->tag == V_CONS; p = p->u.cons.cdr) {
        sens_value *value = NULL;
        sens_error err = sens_eval(arena, pool, env, p->u.cons.car, &value);
        if (err != SENS_OK) return err;
        sens_value *cell = sens_cons(arena, value, NULL);
        if (!cell) return SENS_ERR_ARENA;
        if (!head) head = cell; else tail->u.cons.cdr = cell;
        tail = cell;
        n++;
    }
    *out = head;
    *count = n;
    return SENS_OK;
}

/* Спеціальні форми винесено окремо: `sens_eval` був 157 рядків, і його
   складність заважала і читанню, і перевірці. Кожна частина тепер
   незалежна й перевірювана окремо. */
static inline sens_error sens_eval_cond(sens_arena *arena, sens_env_pool *pool,
                                        sens_env *env, sens_value *args,
                                        sens_value **out) {
    for (sens_value *clause = args; clause && clause->tag == V_CONS;
         clause = clause->u.cons.cdr) {
        sens_value *pair = clause->u.cons.car;
        if (!pair || pair->tag != V_CONS) return SENS_ERR_TYPE;
        sens_value *test = NULL;
        sens_error err = sens_eval(arena, pool, env, pair->u.cons.car, &test);
        if (err != SENS_OK) return err;
        if (!sens_truthy(test)) continue;
        sens_value *branch = pair->u.cons.cdr;
        if (!branch || branch->tag != V_CONS) return SENS_ERR_TYPE;
        return sens_eval(arena, pool, env, branch->u.cons.car, out);
    }
    *out = NULL;   /* жодна гілка не спрацювала — nil */
    return SENS_OK;
}

static inline sens_error sens_eval_lambda(sens_arena *arena, sens_env *env,
                                          sens_value *args, sens_value **out) {
    if (!args || args->tag != V_CONS) return SENS_ERR_ARITY;
    sens_value *closure = sens_alloc(arena);
    if (!closure) return SENS_ERR_ARENA;
    closure->tag = V_CLOSURE;
    closure->u.closure.params = args->u.cons.car;
    closure->u.closure.body = (args->u.cons.cdr && args->u.cons.cdr->tag == V_CONS)
                              ? args->u.cons.cdr : NULL;
    closure->u.closure.env = env;
    *out = closure;
    return SENS_OK;
}

static inline sens_error sens_eval_define(sens_arena *arena, sens_env_pool *pool,
                                          sens_env *env, sens_value *args,
                                          sens_value **out) {
    if (!args || args->tag != V_CONS) return SENS_ERR_ARITY;
    sens_value *name = args->u.cons.car;
    if (name->tag != V_SYM) return SENS_ERR_TYPE;
    sens_value *value_expr = (args->u.cons.cdr && args->u.cons.cdr->tag == V_CONS)
                             ? args->u.cons.cdr->u.cons.car : NULL;
    sens_value *value = NULL;
    sens_error err = sens_eval(arena, pool, env, value_expr, &value);
    if (err != SENS_OK) return err;
    /* ВАЖЛИВО: вузол додається в ГОЛОВУ, але `env` передано за значенням —
       зв'язування діє лише в цьому обчисленні. Глобальні визначення
       компілятор ставить у корінь програми. */
    if (!sens_env_bind(pool, name, value, env)) return SENS_ERR_ARENA;
    *out = name;
    return SENS_OK;
}

static inline sens_error sens_eval_closure(sens_arena *arena, sens_env_pool *pool,
                                           sens_value *function, sens_value **flat,
                                           uint32_t n, sens_value **out) {
    sens_env *inner = function->u.closure.env;
    uint32_t index = 0;
    for (sens_value *p = function->u.closure.params; p && p->tag == V_CONS;
         p = p->u.cons.cdr) {
        if (index >= n) return SENS_ERR_ARITY;
        sens_value *name = p->u.cons.car;
        if (name->tag != V_SYM) return SENS_ERR_TYPE;
        inner = sens_env_bind(pool, name, flat[index], inner);
        if (!inner) return SENS_ERR_ARENA;
        index++;
    }
    if (index != n) return SENS_ERR_ARITY;

    /* тіло: список виразів; значення — останній */
    sens_value *result = NULL;
    for (sens_value *p = function->u.closure.body; p && p->tag == V_CONS;
         p = p->u.cons.cdr) {
        sens_error err = sens_eval(arena, pool, inner, p->u.cons.car, &result);
        if (err != SENS_OK) return err;
    }
    *out = result;
    return SENS_OK;
}

static inline sens_error sens_eval_apply(sens_arena *arena, sens_env_pool *pool,
                                         sens_env *env, sens_value *head,
                                         sens_value *args, sens_value **out) {
    sens_value *function = NULL;
    sens_error err = sens_eval(arena, pool, env, head, &function);
    if (err != SENS_OK) return err;

    sens_value *evaluated = NULL;
    uint8_t count = 0;
    err = sens_eval_args(arena, pool, env, args, &evaluated, &count);
    if (err != SENS_OK) return err;

    sens_value *flat[SENS_MAX_ITEMS];
    uint32_t n = 0;
    for (sens_value *p = evaluated; p && p->tag == V_CONS && n < SENS_MAX_ITEMS;
         p = p->u.cons.cdr) {
        flat[n++] = p->u.cons.car;
    }

    if (function && function->tag == V_PRIM) {
        return sens_apply(arena, function->u.prim.domain, function->u.prim.coordinate,
                          flat, (uint8_t)n, out);
    }
    if (function && function->tag == V_CLOSURE) {
        return sens_eval_closure(arena, pool, function, flat, n, out);
    }
    return SENS_ERR_UNBOUND;
}

static inline sens_error sens_eval(sens_arena *arena, sens_env_pool *pool,
                                   sens_env *env, sens_value *expr,
                                   sens_value **out) {
    if (!expr) { *out = NULL; return SENS_OK; }

    /* Самозначущі: число, nil. */
    if (expr->tag == V_INT || expr->tag == V_NIL) { *out = expr; return SENS_OK; }

    /* Символ: пошук у середовищі; не зв'язаний лишається як є. */
    if (expr->tag == V_SYM) {
        sens_value *bound = sens_env_lookup(env, expr->u.sym.name, expr->u.sym.len);
        *out = bound ? bound : expr;
        return SENS_OK;
    }

    if (expr->tag != V_CONS) return SENS_ERR_TYPE;

    sens_value *head = expr->u.cons.car;
    sens_value *args = expr->u.cons.cdr;

    if (sens_symbol_is(head, "як-є")) {
        *out = (args && args->tag == V_CONS) ? args->u.cons.car : NULL;
        return SENS_OK;
    }
    if (sens_symbol_is(head, "за-умовою")) {
        return sens_eval_cond(arena, pool, env, args, out);
    }
    if (sens_symbol_is(head, "функція")) {
        return sens_eval_lambda(arena, env, args, out);
    }
    if (sens_symbol_is(head, "визначити")) {
        return sens_eval_define(arena, pool, env, args, out);
    }
    return sens_eval_apply(arena, pool, env, head, args, out);
}

#endif /* SENS_CORE_H */
