/*
 * sdb1.h — читач переносних таблиць SENS (формат SDB1).
 *
 * НАВІЩО
 * ------
 * Мета власника: «перекидаєм таблиці на ESP32 — і вона починає розуміти все
 * про нашу мову». Цей файл — та половина, якої бракувало: пристрій мусить
 * уміти прочитати блоб.
 *
 * СТАН ПЕРЕВІРКИ: НЕ СКОМПІЛЬОВАНО Й НЕ ВИКОНАНО.
 * У середовищі, де це писалося, немає жодного C-компілятора (cc/gcc/clang/tcc
 * — усі відсутні). Код написаний за специфікацією формату й перевірений
 * читанням; твердження «працює» тут НЕМАЄ.
 *
 * ЩО ПЕРЕВІРЕНО ІНШИМ ШЛЯХОМ
 * --------------------------
 * Сам формат перевірений round-trip на всіх 11 доменах: генератор
 * `scripts/build_device_tables.py` пише блоб, читає його назад і звіряє з
 * вихідними таблицями. Це доводить, що формат коректний. Чи коректний ЦЕЙ
 * читач — доведе лише компіляція.
 *
 * ВЛАСТИВОСТІ, ЯКІ РОБЛЯТЬ ЙОГО ПРИДАТНИМ ДЛЯ ESP32
 * -------------------------------------------------
 *  1. Жодного malloc: усе читається з переданого буфера (flash).
 *  2. Жодного стану: кожен виклик незалежний, отже читач безпечний для
 *     кількох завдань одночасно.
 *  3. Жодного рядка: назви повертаються як (вказівник, довжина) у пул, а не
 *     копією. Нуль алокацій на пошук.
 *  4. Порядок байтів — little-endian, як у ESP32; окремого перекодування не
 *     потрібно.
 *
 * ФОРМАТ (див. scripts/build_device_tables.py)
 * --------------------------------------------
 *   [0]  "SDB1"                      4 Б
 *   [4]  version                     1 Б
 *   [5]  flags                       1 Б  біт 0 — є тіла
 *   [6]  domain-count                1 Б
 *   [7]  name-count                  2 Б
 *   [9]  pool-size                   4 Б
 *   [13] mechanism-count             1 Б
 *   [14] route-count                 1 Б
 *   [15] bodies-data-offset          4 Б  0, якщо тіл немає
 *   [19] domain headers              count × 7 Б (width u8, cells u16, offset u32)
 *        pool                        pool-size Б
 *        pool index                  name-count × 4 Б (offset u32)
 *        mechanisms                  mech-count × 5 Б (coord u16, domain u8, name u16)
 *        routes                      route-count × 5 Б
 *        bodies (якщо flags & 1)     D × 7 Б (coord u16, domain u8, offset u32) + текст
 *        arrays                      по cells × 2 Б на домен (індекс назви; 0xFFFF — порожньо)
 */
#ifndef SDB1_H
#define SDB1_H

#include <stddef.h>
#include <stdint.h>

#define SDB1_MAGIC0 'S'
#define SDB1_MAGIC1 'D'
#define SDB1_MAGIC2 'B'
#define SDB1_MAGIC3 '1'
#define SDB1_VERSION 1
#define SDB1_EMPTY 0xFFFFu
#define SDB1_MAX_DOMAINS 16
#define SDB1_MAX_NAME 255

typedef struct {
    uint8_t  width;      /* номер домену = ширина ключа */
    uint16_t cells;      /* 2^width */
    uint32_t offset;     /* зсув масиву в блобі */
} sdb1_domain;

typedef struct {
    const uint8_t *base;         /* весь блоб — лежить у flash */
    uint8_t  flags;
    uint8_t  domain_count;
    uint16_t name_count;
    uint32_t pool_offset;
    uint32_t pool_size;
    uint8_t  mechanism_count;
    uint8_t  route_count;
    uint32_t index_offset;       /* таблиця зсувів назв */
    uint32_t mechanism_offset;
    uint32_t route_offset;
    uint32_t bodies_table_offset; /* 0, якщо тіл немає */
    uint32_t bodies_data_offset;
    sdb1_domain domains[SDB1_MAX_DOMAINS];
} sdb1;

/* ------------------------------------------------------------------ */
/* Допоміжне читання little-endian — без припущень про вирівнювання.   */
/* На ESP32 uint16_t за адресою, не кратною 2, читати напряму не можна. */
/* ------------------------------------------------------------------ */
static inline uint16_t sdb1_u16(const uint8_t *p) {
    return (uint16_t)(p[0] | ((uint16_t)p[1] << 8));
}

static inline uint32_t sdb1_u32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

/* ------------------------------------------------------------------ */
/* Відкриття блоба. Повертає 0 при успіху, від'ємне — при відмові.     */
/* Відмова завжди названа: краще не відкрити, ніж читати сміття.       */
/* ------------------------------------------------------------------ */
static inline int sdb1_open(sdb1 *db, const uint8_t *blob, size_t size) {
    if (size < 19) return -1;
    if (blob[0] != SDB1_MAGIC0 || blob[1] != SDB1_MAGIC1 ||
        blob[2] != SDB1_MAGIC2 || blob[3] != SDB1_MAGIC3) return -2;
    if (blob[4] != SDB1_VERSION) return -3;

    db->base = blob;
    db->flags = blob[5];
    db->domain_count = blob[6];
    db->name_count = sdb1_u16(blob + 7);
    db->pool_size = sdb1_u32(blob + 9);
    db->mechanism_count = blob[13];
    db->route_count = blob[14];
    db->bodies_data_offset = sdb1_u32(blob + 15);

    if (db->domain_count > SDB1_MAX_DOMAINS) return -4;

    uint32_t cursor = 19;
    for (uint8_t i = 0; i < db->domain_count; i++) {
        if (cursor + 7 > size) return -5;
        db->domains[i].width = blob[cursor];
        db->domains[i].cells = sdb1_u16(blob + cursor + 1);
        db->domains[i].offset = sdb1_u32(blob + cursor + 3);
        cursor += 7;
    }

    db->pool_offset = cursor;
    cursor += db->pool_size;
    db->index_offset = cursor;
    cursor += (uint32_t)db->name_count * 4;
    db->mechanism_offset = cursor;
    cursor += (uint32_t)db->mechanism_count * 5;
    db->route_offset = cursor;
    cursor += (uint32_t)db->route_count * 5;

    if (db->flags & 1) {
        db->bodies_table_offset = cursor;
    } else {
        db->bodies_table_offset = 0;
        db->bodies_data_offset = 0;
    }

    if (cursor > size) return -6;
    return 0;
}

/* ------------------------------------------------------------------ */
/* Назва за індексом: (вказівник у пул, довжина). Без копіювання.      */
/* ------------------------------------------------------------------ */
static inline int sdb1_name(const sdb1 *db, uint16_t index,
                            const uint8_t **out, uint16_t *len) {
    if (index >= db->name_count) return -1;
    uint32_t offset = sdb1_u32(db->base + db->index_offset + (uint32_t)index * 4);
    const uint8_t *start = db->base + db->pool_offset + offset;
    const uint8_t *limit = db->base + db->pool_offset + db->pool_size;
    const uint8_t *p = start;
    while (p < limit && *p) p++;
    if (p >= limit) return -2;
    *out = start;
    *len = (uint16_t)(p - start);
    return 0;
}

/* ------------------------------------------------------------------ */
/* Назва за координатою: O(1), жодного розбору.                       */
/* ------------------------------------------------------------------ */
static inline int sdb1_lookup(const sdb1 *db, uint8_t domain, uint16_t coordinate,
                              const uint8_t **out, uint16_t *len) {
    for (uint8_t i = 0; i < db->domain_count; i++) {
        if (db->domains[i].width != domain) continue;
        if (coordinate >= db->domains[i].cells) return -1;
        uint16_t value = sdb1_u16(db->base + db->domains[i].offset +
                                  (uint32_t)coordinate * 2);
        if (value == SDB1_EMPTY) return -2;
        return sdb1_name(db, value, out, len);
    }
    return -3;
}

/* ------------------------------------------------------------------ */
/* Механізм координати: 1 — знайдено й записано індекс назви, 0 — ні. */
/* ------------------------------------------------------------------ */
static inline int sdb1_mechanism(const sdb1 *db, uint8_t domain, uint16_t coordinate,
                                 uint16_t *name_index) {
    for (uint8_t i = 0; i < db->mechanism_count; i++) {
        const uint8_t *entry = db->base + db->mechanism_offset + (uint32_t)i * 5;
        if (sdb1_u16(entry) == coordinate && entry[2] == domain) {
            *name_index = sdb1_u16(entry + 3);
            return 1;
        }
    }
    return 0;
}

#endif /* SDB1_H */
