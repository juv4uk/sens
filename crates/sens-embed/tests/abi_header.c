#include "sens_embed.h"

#include <stddef.h>

/* Compile-time conformance witness for the public C embedding header. */
_Static_assert(SENS_EMBED_ABI_VERSION == 9u, "unexpected SENS embedding ABI");
_Static_assert(sizeof(((SensEmbedEvalDiagnostic *)0)->status) == sizeof(uint32_t),
               "diagnostic status must remain u32");
_Static_assert(sizeof(((SensEmbedEvalDiagnostic *)0)->physical_word_start) == sizeof(uint64_t),
               "physical word coordinates must remain u64");

typedef int32_t (*SensEmbedRegisterNullaryAsciiSurfaceSignature)(
    SensEmbedSession *, const char *, SensEmbedNullaryFn, void *);
typedef int32_t (*SensEmbedRegisterUnaryAsciiSurfaceSignature)(
    SensEmbedSession *, const char *, const char *, SensEmbedUnaryFn, void *);
typedef int32_t (*SensEmbedBindHandleAsciiSurfaceSignature)(
    SensEmbedSession *, const char *, const char *, uint64_t);

static SensEmbedRegisterNullaryAsciiSurfaceSignature const
    sens_embed_register_nullary_ascii_surface_signature =
        &sens_embed_register_nullary_ascii_surface;
static SensEmbedRegisterUnaryAsciiSurfaceSignature const
    sens_embed_register_unary_ascii_surface_signature =
        &sens_embed_register_unary_ascii_surface;
static SensEmbedBindHandleAsciiSurfaceSignature const
    sens_embed_bind_host_handle_ascii_surface_signature =
        &sens_embed_bind_host_handle_ascii_surface;

typedef int32_t (*SensEmbedEvalT5mSignature)(
    SensEmbedSession *,
    const uint8_t *,
    size_t,
    SensEmbedEvalDiagnostic *);

static SensEmbedEvalT5mSignature const sens_embed_eval_t5m_signature =
    &sens_embed_eval_t5m;

/* Keep the declared functions type-checked without linking a runtime library. */
void sens_embed_abi_header_compile_witness(void) {
    SensEmbedEvalDiagnostic diagnostic = {0};
    SensEmbedSession *session = NULL;
    const uint8_t physical_bytes[] = {0};

    (void)sens_embed_abi_version();
    (void)sens_embed_register_nullary_ascii_surface_signature;
    (void)sens_embed_register_unary_ascii_surface_signature;
    (void)sens_embed_bind_host_handle_ascii_surface_signature;
    (void)sens_embed_eval_t5m(
        session,
        physical_bytes,
        sizeof(physical_bytes),
        &diagnostic);
    sens_embed_eval_diagnostic_free(&diagnostic);
    (void)sens_embed_eval_t5m_signature;
}
