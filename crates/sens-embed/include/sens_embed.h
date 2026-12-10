#ifndef SENS_EMBED_H
#define SENS_EMBED_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SENS_EMBED_ABI_VERSION 9u
#define SENS_EMBED_MAX_T5M_BYTES 262144u

typedef struct SensEmbedSession SensEmbedSession;

/*
 * Session/callback lifetime contract:
 * - A SensEmbedSession is thread-affine. Create it, bind/register capabilities,
 *   evaluate programs, and free it on the same host thread. Do not call one
 *   session concurrently or move it to a worker thread.
 * - Every registered callback function and its context pointer must remain
 *   valid until the session is freed; the embedding API has no unregister call.
 * - Callbacks execute synchronously on the thread that evaluates the SENS
 *   program; do not block it or forward Session/Environment to another thread.
 * - Initialize SensEmbedEvalDiagnostic to {0} before first use. Before reusing
 *   a populated diagnostic, call sens_embed_eval_diagnostic_free exactly once.
 * - The structured evaluation functions return 0 when the out_result pointer
 *   was accepted; inspect out_result->status for OK/error/panic. They return -1
 *   only when out_result itself is NULL.
 */

enum {
    SENS_EMBED_RESULT_OK = 0u,
    SENS_EMBED_RESULT_INVALID_INPUT = 1u,
    SENS_EMBED_RESULT_LANGUAGE_ERROR = 2u,
    SENS_EMBED_RESULT_PANIC = 3u,
    SENS_EMBED_RESULT_INVALID_ARGUMENT = 4u,
};
enum {
    SENS_EMBED_ERROR_NONE = 0u,
    SENS_EMBED_ERROR_PARSE = 1u,
    SENS_EMBED_ERROR_UNKNOWN_SYMBOL = 2u,
    SENS_EMBED_ERROR_ARITY = 3u,
    SENS_EMBED_ERROR_TYPE = 4u,
    SENS_EMBED_ERROR_INVALID_FORM = 5u,
    SENS_EMBED_ERROR_UNSATISFIED_CONDITIONAL = 6u,
    SENS_EMBED_ERROR_MECHANISM_UNAVAILABLE = 7u,
    SENS_EMBED_ERROR_OUT_OF_MEMORY = 8u,
    SENS_EMBED_ERROR_NUMERIC_OVERFLOW = 9u,
    SENS_EMBED_ERROR_DIVISION_BY_ZERO = 10u,
};

/* span_start/end are local to the failing D2 form in decoded exact-word units.
 * physical_form_index is zero-based. physical_word_start/end are zero-based,
 * end-exclusive indices in the decoded exact-word stream, not raw T5M offsets.
 * value_or_message is owned and freed with the function below.
 */
typedef struct SensEmbedEvalDiagnostic {
    uint32_t status;
    uint32_t error_kind;
    uint64_t span_start;
    uint64_t span_end;
    uint64_t physical_form_index;
    uint64_t physical_word_start;
    uint64_t physical_word_end;
    char *value_or_message;
} SensEmbedEvalDiagnostic;
typedef int32_t (*SensEmbedNullaryFn)(void *context, uint32_t *out_result);
typedef int32_t (*SensEmbedUnaryFn)(void *context, uint64_t token, uint32_t *out_result);

enum {
    SENS_EMBED_NIL = 0u,
    SENS_EMBED_TRUE = 1u,
};

uint32_t sens_embed_abi_version(void);
SensEmbedSession *sens_embed_session_new(void);
int32_t sens_embed_bind_host_handle(
    SensEmbedSession *session,
    const char *utf8_surface,
    const char *utf8_kind,
    uint64_t token);
/* ASCII source-projection helpers: SENS validates/canonicalizes through Text7.
 * Return -1 for null session/required pointer, -2 for invalid UTF-8 or a
 * projection that Text7 cannot admit. The host must not encode Text7 itself. */
int32_t sens_embed_bind_host_handle_ascii_surface(
    SensEmbedSession *session,
    const char *ascii_surface,
    const char *utf8_kind,
    uint64_t token);
int32_t sens_embed_register_nullary(
    SensEmbedSession *session,
    const char *utf8_surface,
    SensEmbedNullaryFn callback,
    void *context);
int32_t sens_embed_register_nullary_ascii_surface(
    SensEmbedSession *session,
    const char *ascii_surface,
    SensEmbedNullaryFn callback,
    void *context);
/* SENS performs the ratified D7 v2 ASCII Text7 admission and canonical
   wire serialization. Rejects non-ASCII/multibyte input; no host codec. */
int32_t sens_embed_register_nullary_ascii_surface(
    SensEmbedSession *session,
    const char *ascii_surface,
    SensEmbedNullaryFn callback,
    void *context);
int32_t sens_embed_register_unary(
    SensEmbedSession *session,
    const char *utf8_surface,
    const char *utf8_kind,
    SensEmbedUnaryFn callback,
    void *context);
int32_t sens_embed_register_unary_ascii_surface(
    SensEmbedSession *session,
    const char *ascii_surface,
    const char *utf8_kind,
    SensEmbedUnaryFn callback,
    void *context);
char *sens_embed_eval(SensEmbedSession *session, const char *utf8_source);
/* Exact-word handoff, not raw T5M: records are [width:u32 BE][width bytes of 0/1].
   The canonical Zig transport owns raw .sens T5M decoding. */
char *sens_embed_eval_exact_words(
    SensEmbedSession *session, const uint8_t *records, size_t records_len);
int32_t sens_embed_eval_exact_words_diagnostic(
    SensEmbedSession *session, const uint8_t *records, size_t records_len,
    SensEmbedEvalDiagnostic *out_result);
/* Raw T5M bytes, not UTF-8 source and not decoded records. The shared canonical
   Zig decoder runs before SENS exact-domain admission/runtime. */
int32_t sens_embed_eval_t5m(
    SensEmbedSession *session, const uint8_t *physical_bytes, size_t physical_len,
    SensEmbedEvalDiagnostic *out_result);
void sens_embed_eval_diagnostic_free(SensEmbedEvalDiagnostic *result);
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
