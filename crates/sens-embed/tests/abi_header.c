#include "sens_embed.h"

int32_t sens_embed_abi_header_probe(
    SensEmbedSession *session,
    const uint8_t *physical_bytes,
    size_t physical_len,
    SensEmbedEvalDiagnostic *out_result
) {
    return sens_embed_eval_t5m(session, physical_bytes, physical_len, out_result);
}
