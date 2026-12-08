#ifndef SENS_EMBED_H
#define SENS_EMBED_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SENS_EMBED_ABI_VERSION 6u

typedef struct SensEmbedSession SensEmbedSession;
typedef int32_t (*SensEmbedNullaryFn)(void *context, uint32_t *out_result);
typedef int32_t (*SensEmbedUnaryFn)(void *context, uint64_t token, uint32_t *out_result);

enum {
    SENS_EMBED_NIL = 0u,
    SENS_EMBED_TRUE = 1u,
};

uint32_t sens_embed_abi_version(void);

/*
 * Ownership and thread-affinity contract:
 * - Every non-NULL session returned by sens_embed_session_new has one owner
 *   and must be passed to sens_embed_session_free exactly once.
 * - Calls using one session must stay on the thread that owns that session;
 *   a session is not safe for concurrent calls.
 * - A callback must not re-enter sens_embed_* for the same session; the
 *   evaluator owns that session mutably while the callback is running.
 * - Every non-NULL string returned by sens_embed_eval or through out_error
 *   must be released exactly once with sens_embed_free_string.
 * - A successful sens_embed_eval_binary call transfers ownership of
 *   (*out_bytes, *out_len) to the caller; release that exact pair once with
 *   sens_embed_free_bits. Do not free these pointers with another allocator.
 * - Callback function and context pointers registered on a session must
 *   remain valid until the session is freed.
 *
 * Passing a pointer from a different allocator, freeing the same allocation
 * twice, using a session after free, or concurrent access to one session is
 * outside this ABI contract and is undefined behavior.
 */
SensEmbedSession *sens_embed_session_new(void);
int32_t sens_embed_bind_host_handle(
    SensEmbedSession *session,
    const char *utf8_surface,
    const char *utf8_kind,
    uint64_t token);
int32_t sens_embed_register_nullary(
    SensEmbedSession *session,
    const char *utf8_surface,
    SensEmbedNullaryFn callback,
    void *context);
int32_t sens_embed_register_unary(
    SensEmbedSession *session,
    const char *utf8_surface,
    const char *utf8_kind,
    SensEmbedUnaryFn callback,
    void *context);
char *sens_embed_eval(SensEmbedSession *session, const char *utf8_source);
/* Densely packed result bits: 8 bits per byte, MSB-first, no padding.
   *out_bit_len is the meaningful bit count; never infer a domain from *out_len. */
int32_t sens_embed_eval_binary(
    SensEmbedSession *session,
    const char *utf8_source,
    uint8_t **out_bytes,
    size_t *out_len,
    size_t *out_bit_len,
    char **out_error);
void sens_embed_free_bits(uint8_t *bytes, size_t len);
void sens_embed_free_string(char *value);
void sens_embed_session_free(SensEmbedSession *session);

#ifdef __cplusplus
}
#endif

#endif
