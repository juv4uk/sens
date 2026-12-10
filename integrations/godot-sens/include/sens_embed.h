/*
 * sens_embed.h — C ABI контракт крейта `sens-embed`.
 *
 * Згенеровано вручну з crates/sens-embed/src/lib.rs на знімку
 * main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75.
 * Кожне оголошення нижче має рядок-джерело в коментарі.
 *
 * СТАТУС: NOT_VERIFIED — заголовок не перевірено компіляцією проти
 * зібраної бібліотеки (Rust-тулчейну в середовищі аудиту немає).
 *
 * ПОТОКИ: усі виклики з однією сесією мусять відбуватися в тому самому
 * потоці, який створив сесію. `sens::Environment` тримає `Rc`/`RefCell`
 * (crates/sens/src/environment.rs:108), тому сесія не є Send/Sync.
 */

#ifndef SENS_EMBED_H
#define SENS_EMBED_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* lib.rs:22 */
#define SENS_EMBED_ABI_VERSION 6u

/* Теги результату хоста (lib.rs:27-29). Інший тег — помилка InvalidForm. */
#define SENS_EMBED_NIL  0u
#define SENS_EMBED_TRUE 1u

/* Непрозорий власник однієї сесії (lib.rs:56). */
typedef struct SensEmbedSession SensEmbedSession;

/*
 * Нульарний механізм (lib.rs:34).
 * Повертає 0 успіх; ненульове значення стає помилкою SENS для цієї оцінки.
 * `out_result` приймає SENS_EMBED_NIL або SENS_EMBED_TRUE.
 */
typedef int32_t (*SensEmbedNullaryFn)(void *context, uint32_t *out_result);

/*
 * Унарний механізм (lib.rs:47).
 * `token` — значення handle, прив'язаного через sens_embed_bind_host_handle.
 * Сирий вказівник сюди не потрапляє: kind перевіряється до виклику.
 */
typedef int32_t (*SensEmbedUnaryFn)(void *context, uint64_t token, uint32_t *out_result);

/* lib.rs:173 */
uint32_t sens_embed_abi_version(void);

/* lib.rs:313. NULL — помилка створення. */
SensEmbedSession *sens_embed_session_new(void);

/* lib.rs:371. NULL — no-op. */
void sens_embed_session_free(SensEmbedSession *session);

/*
 * lib.rs:332. Повертає caller-owned UTF-8 рядок або NULL.
 * Звільняти лише через sens_embed_free_string.
 *
 * УВАГА: успіх і помилка розрізняються ЛИШЕ префіксом "error: " у рядку
 * (lib.rs:58-77). Структурованого статусу ABI v6 не має.
 */
char *sens_embed_eval(SensEmbedSession *session, const char *source);

/* lib.rs:357 */
void sens_embed_free_string(char *value);

/*
 * lib.rs:186. Прив'язує назву `surface` до непрозорого handle
 * (kind, token). Повертає 0 успіх, <0 помилка.
 */
int32_t sens_embed_bind_host_handle(SensEmbedSession *session,
                                    const char *surface,
                                    const char *kind,
                                    uint64_t token);

/* lib.rs:225. 0 — успіх; <0 — невірна сесія/назва/колбек. */
int32_t sens_embed_register_nullary(SensEmbedSession *session,
                                    const char *surface,
                                    SensEmbedNullaryFn callback,
                                    void *context);

/* lib.rs:269. 0 — успіх; <0 — невірна сесія/назва/kind/колбек. */
int32_t sens_embed_register_unary(SensEmbedSession *session,
                                  const char *surface,
                                  const char *kind,
                                  SensEmbedUnaryFn callback,
                                  void *context);

/*
 * lib.rs:424. Двійковий канал значень (ABI v5).
 *
 * Виконує `source` і, якщо результат має канонічний двійковий кадр домену,
 * пише його щільно упакованими бітами (8 біт на байт, MSB-first, без
 * доповнення) у `*out_bytes`, довжину в байтах у `*out_len`, значущу
 * довжину в бітах у `*out_bit_len`.
 *
 * Повертає: 0 — успіх; 1 — у значення немає канонічного двійкового кадру
 * (fail-closed, нічого не записано); 2 — помилка розбору/виконання, текст
 * у `*out_error` (звільняти `sens_embed_free_string`).
 *
 * Ширина домену їде всередині кадру: хост НЕ має виводити домен із
 * кількості байтів.
 */
int32_t sens_embed_eval_binary(SensEmbedSession *session,
                               const char *source,
                               uint8_t **out_bytes,
                               uintptr_t *out_len,
                               uintptr_t *out_bit_len,
                               char **out_error);

/* lib.rs:505 */
void sens_embed_free_bits(uint8_t *bytes, uintptr_t len);

#ifdef __cplusplus
}
#endif

#endif /* SENS_EMBED_H */
