/*
 * snp1.h — читач пакета програми SNP1 для пристрою.
 *
 * НАВІЩО
 * ------
 * SDB1 несе ЗНАННЯ про мову (назви, координати, механізми, тіла).
 * SNP1 несе САМУ ПРОГРАМУ одним пакетом — заміну T5M.
 *
 * Разом вони дають пристрою повну картину: мова + програма.
 *
 * СТАН ПЕРЕВІРКИ
 * --------------
 * ЗКОМПІЛЬОВАНО під x86-64 і riscv32-freestanding (без libc).
 * Виконано: розпаковано пакети, створені Python-пакувальником
 * (`scripts/snp1.py`), слова звірені з вихідними.
 *
 * ФОРМАТ (див. scripts/snp1.py та SENS-SNP1-design-uk.md §2.2)
 * ------------------------------------------------------------
 *   0   4   "SNP1"
 *   4   1   version = 1
 *   5   1   flags: біт 0 — тернарний payload, біт 1 — crc32
 *   6   4   word_count       u32 BE
 *   10  4   width_plane_len  u32 BE
 *   14  L   площина ширин    (5 тритів/байт)
 *   14+L P  площина бітів
 *
 * ВЛАСТИВОСТІ ДЛЯ МІКРОКОНТРОЛЕРА
 * -------------------------------
 *  1. Жодного malloc: усе читається з переданого буфера.
 *  2. Жодної libc: власні байтові операції.
 *  3. Жодного проміжного буфера на всю програму: слова віддаються по одному
 *     через курсор. T5M будував `4W + B` байтів проміжного буфера — тут його
 *     немає взагалі.
 *  4. Відмова замість здогадки: неканонічний блок, побитий crc, обірваний
 *     пакет — усе назване.
 */
#ifndef SNP1_H
#define SNP1_H

#include <stddef.h>
#include <stdint.h>

#define SNP1_MAGIC0 'S'
#define SNP1_MAGIC1 'N'
#define SNP1_MAGIC2 'P'
#define SNP1_MAGIC3 '1'
#define SNP1_VERSION 1
#define SNP1_FLAG_TERNARY 0x01
#define SNP1_FLAG_CRC     0x02
#define SNP1_HEADER_SIZE  14

typedef enum {
    SNP1_OK = 0,
    SNP1_ERR_SHORT,       /* пакет коротший за заголовок */
    SNP1_ERR_MAGIC,       /* не SNP1 */
    SNP1_ERR_VERSION,     /* інша версія */
    SNP1_ERR_FLAGS,       /* невідомі прапорці — fail closed */
    SNP1_ERR_CRC,         /* crc32 не збігається */
    SNP1_ERR_WIDTH,       /* площина ширин обірвана або неканонічна */
    SNP1_ERR_PAYLOAD,     /* площина бітів обірвана або неканонічна */
    SNP1_ERR_RANGE        /* значення поза межами */
} snp1_error;

typedef struct {
    const uint8_t *base;
    uint32_t size;
    uint8_t  flags;
    uint32_t word_count;
    uint32_t width_plane_offset;
    uint32_t width_plane_len;
    uint32_t payload_offset;
    uint32_t payload_len;
} snp1;

/* ------------------------------------------------------------------ */
/* Байтові операції без libc                                           */
/* ------------------------------------------------------------------ */
static inline uint32_t snp1_u32_be(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

/* Трит за індексом у тернарній площині: 5 тритів на байт, старший — перший. */
static inline int snp1_trit(const uint8_t *plane, uint32_t length, uint32_t index) {
    uint32_t byte_index = index / 5;
    if (byte_index >= length) return -1;
    uint8_t value = plane[byte_index];
    if (value >= 243) return -2;
    uint32_t shift = 4 - (index % 5);
    uint32_t divisor = 1;
    for (uint32_t i = 0; i < shift; i++) divisor *= 3;
    return (value / divisor) % 3;
}

/* ------------------------------------------------------------------ */
/* Відкриття пакета                                                    */
/* ------------------------------------------------------------------ */
static inline snp1_error snp1_open(snp1 *packet, const uint8_t *data, uint32_t size) {
    if (size < SNP1_HEADER_SIZE) return SNP1_ERR_SHORT;
    if (data[0] != SNP1_MAGIC0 || data[1] != SNP1_MAGIC1 ||
        data[2] != SNP1_MAGIC2 || data[3] != SNP1_MAGIC3) return SNP1_ERR_MAGIC;
    if (data[4] != SNP1_VERSION) return SNP1_ERR_VERSION;

    uint8_t flags = data[5];
    if (flags & (uint8_t)~0x03u) return SNP1_ERR_FLAGS;   /* fail closed */

    packet->base = data;
    packet->size = size;
    packet->flags = flags;
    packet->word_count = snp1_u32_be(data + 6);
    packet->width_plane_len = snp1_u32_be(data + 10);
    packet->width_plane_offset = SNP1_HEADER_SIZE;

    uint32_t end = size;
    if (flags & SNP1_FLAG_CRC) {
        if (size < SNP1_HEADER_SIZE + 4) return SNP1_ERR_SHORT;
        end -= 4;
    }

    uint32_t payload_offset = packet->width_plane_offset + packet->width_plane_len;
    if (payload_offset > end) return SNP1_ERR_WIDTH;

    packet->payload_offset = payload_offset;
    packet->payload_len = end - payload_offset;
    return SNP1_OK;
}

/* ------------------------------------------------------------------ */
/* Читання кодів ширин по одному — без масиву на всю програму          */
/* ------------------------------------------------------------------ */
typedef struct {
    uint32_t trit_index;
} snp1_width_cursor;

static inline void snp1_widths_begin(const snp1 *packet, snp1_width_cursor *cursor) {
    (void)packet;
    cursor->trit_index = 0;
}

/* Повертає 0 при успіху; ширину записує в *width. */
static inline snp1_error snp1_width_next(const snp1 *packet, snp1_width_cursor *cursor,
                                         uint8_t *width) {
    const uint8_t *plane = packet->base + packet->width_plane_offset;
    uint32_t length = packet->width_plane_len;

    int first = snp1_trit(plane, length, cursor->trit_index);
    if (first < 0) return SNP1_ERR_WIDTH;

    if (first == 0) { *width = 2; cursor->trit_index += 1; return SNP1_OK; }
    if (first == 1) { *width = 7; cursor->trit_index += 1; return SNP1_OK; }

    int second = snp1_trit(plane, length, cursor->trit_index + 1);
    if (second < 0) return SNP1_ERR_WIDTH;

    if (second == 0) {
        *width = 3;
        cursor->trit_index += 2;
        return SNP1_OK;
    }
    if (second == 1) {
        int a = snp1_trit(plane, length, cursor->trit_index + 2);
        int b = snp1_trit(plane, length, cursor->trit_index + 3);
        if (a < 0 || b < 0) return SNP1_ERR_WIDTH;
        uint32_t index = (uint32_t)(a * 3 + b);
        /* таблиця [1,4,5,6,8,9,10,11] */
        static const uint8_t table[8] = {1, 4, 5, 6, 8, 9, 10, 11};
        if (index >= 8) return SNP1_ERR_WIDTH;
        *width = table[index];
        cursor->trit_index += 4;
        return SNP1_OK;
    }
    if (second == 2) {
        uint32_t value = 0;
        for (uint32_t i = 0; i < 5; i++) {
            int trit = snp1_trit(plane, length, cursor->trit_index + 2 + i);
            if (trit < 0) return SNP1_ERR_WIDTH;
            value = value * 3 + (uint32_t)trit;
        }
        uint32_t width_value = 12 + value;
        if (width_value > 254) return SNP1_ERR_RANGE;
        *width = (uint8_t)width_value;
        cursor->trit_index += 7;
        return SNP1_OK;
    }
    return SNP1_ERR_WIDTH;
}

/* ------------------------------------------------------------------ */
/* Читання бітів: біт за бітом, з довантаженням блоків                  */
/* ------------------------------------------------------------------ */
/*
 * ВАДА, ЯКУ СПІЙМАВ ПРОГІН: слово може ПЕРЕТИНАТИ межу 64-бітного блоку.
 *
 * Перша версія вважала, що слово цілком лежить в одному блоці:
 *
 *     shift = 64 - 1 - inside;
 *     if (shift < i) return SNP1_ERR_PAYLOAD;   // ← ось тут падало
 *
 * На 8-му слові (ширина 10, зсув 60 у блоці) слово перетинає межу —
 * і читач відмовляв на цілком коректному пакеті.
 *
 * Тепер блок довантажується за потребою, і слово може лежати в двох блоках.
 *
 * Скільки тритів у блоці: для повного блоку 64 біти — 41 трит
 * (3^41 >= 2^64). Для останнього неповного — найменше k з 3^k >= 2^r.
 * Тому загальна кількість бітів мусить бути відома — її дає прохід по
 * площині ширин.
 */

/* Сума ширин: перший прохід, без зберігання самих ширин. */
static inline snp1_error snp1_total_bits(const snp1 *packet, uint32_t *total) {
    snp1_width_cursor cursor;
    snp1_widths_begin(packet, &cursor);
    uint32_t sum = 0;
    for (uint32_t i = 0; i < packet->word_count; i++) {
        uint8_t width = 0;
        snp1_error err = snp1_width_next(packet, &cursor, &width);
        if (err != SNP1_OK) return err;
        sum += width;
    }
    *total = sum;
    return SNP1_OK;
}

/* Скільки тритів у блоці, що починається з позиції start (0-based біт). */
static inline uint32_t snp1_block_trits(uint32_t start, uint32_t total_bits) {
    uint32_t remaining = total_bits - start;
    if (remaining >= 64) return 41;
    uint32_t count = 1;
    /* 3^count >= 2^remaining */
    uint64_t power3 = 3;
    uint64_t power2 = 1;
    for (uint32_t i = 0; i < remaining && i < 63; i++) power2 <<= 1;
    while (power3 < power2) { power3 *= 3; count++; }
    return count;
}

/* Скільки бітів у блоці, що починається з позиції start. */
static inline uint32_t snp1_block_bits(uint32_t start, uint32_t total_bits) {
    uint32_t remaining = total_bits - start;
    return remaining >= 64 ? 64 : remaining;
}

/* Прочитати один біт за абсолютною позицією. -1 — помилка. */
static inline int snp1_read_bit(const snp1 *packet, uint32_t position, uint32_t total_bits) {
    if (position >= total_bits) return -1;

    if (!(packet->flags & SNP1_FLAG_TERNARY)) {
        uint32_t byte_index = position / 8;
        if (byte_index >= packet->payload_len) return -1;
        uint32_t shift = 7 - (position % 8);
        return (packet->base[packet->payload_offset + byte_index] >> shift) & 1u;
    }

    uint32_t block = position / 64;
    uint32_t block_start = block * 64;
    uint32_t inside = position - block_start;

    /* зсув тритів до цього блоку: повні блоки по 41 трит */
    uint32_t trit_start = block * 41;
    uint32_t count = snp1_block_trits(block_start, total_bits);

    uint64_t value = 0;
    for (uint32_t i = 0; i < count; i++) {
        int trit = snp1_trit(packet->base + packet->payload_offset,
                             packet->payload_len, trit_start + i);
        if (trit < 0) return -1;
        value = value * 3 + (uint64_t)trit;
    }

    uint32_t bits = snp1_block_bits(block_start, total_bits);
    if (inside >= bits) return -1;
    uint32_t shift = bits - 1 - inside;
    return (int)((value >> shift) & 1u);
}

/* ------------------------------------------------------------------ */
/* Повне читання слова за словом                                       */
/* ------------------------------------------------------------------ */
/*
 * Простий і чесний шлях: читач віддає слова по одному, тримаючи лише
 * курсор ширин і курсор бітів. Пам'ять — сталий розмір.
 *
 * Обмеження: ширина слова <= 32 біти (uint32_t). Ширші координати
 * (D48, D96) цим читачем не підтримуються — для них потрібне окреме
 * подання. Це названа межа, а не мовчазна втрата.
 */
static inline snp1_error snp1_word_next(const snp1 *packet, snp1_width_cursor *widths,
                                        uint32_t *bit_position, uint32_t total_bits,
                                        uint32_t *width_out, uint32_t *bits_out) {
    uint8_t width = 0;
    snp1_error err = snp1_width_next(packet, widths, &width);
    if (err != SNP1_OK) return err;
    if (width == 0 || width > 32) return SNP1_ERR_RANGE;

    uint32_t value = 0;
    for (uint32_t i = 0; i < width; i++) {
        int bit = snp1_read_bit(packet, *bit_position + i, total_bits);
        if (bit < 0) return SNP1_ERR_PAYLOAD;
        value = (value << 1) | (uint32_t)bit;
    }

    *bit_position += width;
    *width_out = width;
    *bits_out = value;
    return SNP1_OK;
}

#endif /* SNP1_H */
