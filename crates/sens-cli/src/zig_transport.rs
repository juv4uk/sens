//! Стерильний ABI v2 між SENS та будь-яким хостом для фізичних T5M/T5/F3C/E1.
//! Owner law: Zig is the turnstile, not the registry; SENS decides meaning;
//! Rust holds opaque bytes. No local T5/E1 algorithm lives in this module.

// Root-Zig opaque asset copies are a separate adapter, NOT codec ABI v2.
#[path = "zig_transport_assets.rs"]
mod asset_ffi;

// Native Zig archive is named explicitly because Cargo's build-script link-lib
// directive attaches to the library target once src/lib.rs exists. Other binary
// targets still include this host-neutral transport module independently.
// This is linking only; no Rust implementation or fallback is introduced.
#[link(name = "sens_zig_transport", kind = "static")]
unsafe extern "C" {
    fn sens_zig_codec_abi_version() -> u32;
    fn sens_zig_bitpack_fields(
        input: *const u8,
        byte_len: usize,
        output: *mut u8,
        capacity: usize,
    ) -> isize;
    fn sens_zig_t5m_validate(input: *const u8, len: usize) -> i32;
    fn sens_zig_t5m_encode_words(
        input: *const u8,
        byte_len: usize,
        output: *mut u8,
        capacity: usize,
    ) -> isize;
    fn sens_zig_t5m_decode_words(
        input: *const u8,
        byte_len: usize,
        output: *mut u8,
        capacity: usize,
    ) -> isize;
    fn sens_zig_t5_validate(input: *const u8, len: usize) -> i32;
    // Coordinate-only D1..D10 physical validation; no runnable D10 admission.
    fn sens_zig_t5_validate_coordinates(input: *const u8, len: usize) -> i32;
    fn sens_zig_t5_encode_be3(
        input: *const u8,
        byte_len: usize,
        output: *mut u8,
        capacity: usize,
    ) -> isize;
    fn sens_zig_t5_decode_be3(
        input: *const u8,
        byte_len: usize,
        output: *mut u8,
        capacity: usize,
    ) -> isize;
    fn sens_zig_e1_encode_be3(
        input: *const u8,
        byte_len: usize,
        output: *mut u8,
        capacity: usize,
    ) -> isize;
    fn sens_zig_e1_decode_be3(
        input: *const u8,
        byte_len: usize,
        output: *mut u8,
        capacity: usize,
    ) -> isize;
    fn sens_zig_f3c_pack(input: *const u8, len: usize, output: *mut u8, capacity: usize) -> isize;
    fn sens_zig_f3c_unpack(input: *const u8, len: usize, output: *mut u8, capacity: usize)
        -> isize;
}

/// Pack caller-owned exact-width raw fields through Zig's canonical raw
/// MSB-first bitpacker. Each nine-byte record is [width:u8][value:u64 BE].
/// This is a mechanical payload helper, not SENS semantic admission.
pub fn pack_raw_bit_fields(records: &[u8]) -> Result<Vec<u8>, String> {
    if records.is_empty() {
        return Err("Zig raw bitpack rejects an empty field schema".into());
    }
    // SAFETY: every pointer comes from a live slice or `Vec` and its length is passed alongside, so the codec stays inside both buffers.
    let queried = unsafe {
        sens_zig_bitpack_fields(
            records.as_ptr(),
            records.len(),
            std::ptr::NonNull::<u8>::dangling().as_ptr(),
            0,
        )
    };
    let required = usize::try_from(queried)
        .ok()
        .filter(|&size| size > 0)
        .ok_or_else(|| format!("Zig raw bitpack size query rejected: {queried}"))?;
    let mut output = vec![0u8; required];
    // SAFETY: every pointer comes from a live slice or `Vec` and its length is passed alongside, so the codec stays inside both buffers.
    let written = unsafe {
        sens_zig_bitpack_fields(
            records.as_ptr(),
            records.len(),
            output.as_mut_ptr(),
            output.len(),
        )
    };
    if written != queried {
        return Err(format!(
            "Zig raw bitpack length mismatch: expected={queried} actual={written}"
        ));
    }
    Ok(output)
}

fn version() -> Result<(), String> {
    // SAFETY: reads only the live slice's pointer and length, and takes no writable buffer.
    if unsafe { sens_zig_codec_abi_version() } != 2 {
        return Err("Zig codec C ABI version mismatch".into());
    }
    Ok(())
}

/// Exact-width physical word for the Zig T5M bridge. Each bit is one byte
/// whose value is 0 or 1; it carries no domain identity.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ExactT5MWord {
    pub width: usize,
    pub bits: Vec<u8>,
}

impl ExactT5MWord {
    pub fn new(width: usize, bits: Vec<u8>) -> Result<Self, String> {
        if width == 0 || bits.len() != width || bits.iter().any(|&bit| bit > 1) {
            return Err(
                "точне слово T5M потребує додатну ширину й рівно стільки байтів-бітів 0/1".into(),
            );
        }
        Ok(Self { width, bits })
    }

    pub fn width(&self) -> usize {
        self.width
    }
    pub fn bits(&self) -> &[u8] {
        &self.bits
    }
}

/// Кодує точні слова через фізичний кодек Zig T5M без стелі BE3 W1–W9.
pub fn encode_t5m_exact_words(words: &[ExactT5MWord]) -> Result<Vec<u8>, String> {
    encode_t5m_exact_words_and_restore(words).map(|(physical, _)| physical)
}

/// Кодує, один раз декодує через Zig для перевірки й повертає відновлені слова.
/// REPL може використати той самий результат зворотного шляху без повторного декодування.
pub fn encode_t5m_exact_words_and_restore(
    words: &[ExactT5MWord],
) -> Result<(Vec<u8>, Vec<ExactT5MWord>), String> {
    version()?;
    if words.is_empty() {
        return Err("Zig T5M cannot encode an empty word sequence".into());
    }
    if words.iter().any(|word| {
        word.width == 0 || word.bits.len() != word.width || word.bits.iter().any(|&bit| bit > 1)
    }) {
        return Err("точне слово T5M має містити рівно width байтів зі значенням 0/1".into());
    }
    let trits = words
        .iter()
        .try_fold(words.len() - 1, |n, word| n.checked_add(word.width))
        .ok_or("exact T5M trit count overflow")?;
    let physical_capacity = trits
        .checked_add(4)
        .ok_or("exact T5M byte count overflow")?
        / 5;
    let record_capacity = words
        .iter()
        .try_fold(0usize, |n, word| n.checked_add(4)?.checked_add(word.width))
        .ok_or("exact T5M ABI record length overflow")?;
    let mut records = Vec::new();
    records
        .try_reserve_exact(record_capacity)
        .map_err(|_| "не вдалося виділити буфер записів T5M")?;
    for word in words {
        let width = u32::try_from(word.width).map_err(|_| "exact T5M word exceeds u32 width")?;
        records.extend_from_slice(&width.to_be_bytes());
        records.extend_from_slice(&word.bits);
    }
    let mut physical = vec![0u8; physical_capacity];
    // SAFETY: every pointer comes from a live slice or `Vec` and its length is passed alongside, so the codec stays inside both buffers.
    let written = unsafe {
        sens_zig_t5m_encode_words(
            records.as_ptr(),
            records.len(),
            physical.as_mut_ptr(),
            physical.len(),
        )
    };
    if written <= 0
        || usize::try_from(written)
            .ok()
            .filter(|&n| n <= physical.len())
            .is_none()
    {
        return Err(format!("Zig exact T5M encode rejected: code={written}"));
    }
    physical.truncate(written as usize);
    let restored = decode_t5m_exact_words(&physical)?;
    if restored != words {
        return Err("Zig T5M змінив ширину слова або його біти".into());
    }
    Ok((physical, restored))
}

/// Декодує T5M через Zig зі збереженням довільних точних додатних ширин.
pub fn decode_t5m_exact_words(physical: &[u8]) -> Result<Vec<ExactT5MWord>, String> {
    version()?;
    validate_t5m(physical)?;
    let trits = physical
        .len()
        .checked_mul(5)
        .ok_or("exact T5M trit count overflow")?;
    let capacity =
        max_t5_decode_record_bytes(trits).ok_or("exact T5M decoded capacity overflow")?;
    // Zig writes exactly the returned number of initialized record bytes.
    // Keep the reserved tail uninitialized: zero-filling a 5x-trit buffer
    // touched pages the decoder never used and inflated peak RSS.
    let mut records = Vec::<u8>::with_capacity(capacity);
    // SAFETY: every pointer comes from a live slice or `Vec` and its length is passed alongside, so the codec stays inside both buffers.
    let written = unsafe {
        sens_zig_t5m_decode_words(
            physical.as_ptr(),
            physical.len(),
            records.as_mut_ptr(),
            records.capacity(),
        )
    };
    let len = usize::try_from(written)
        .ok()
        .filter(|&n| n > 0 && n <= records.capacity())
        .ok_or_else(|| format!("Zig exact T5M decode rejected: code={written}"))?;
    // SAFETY: Zig's ABI returns `need` only after writing every byte in
    // `dst[0..need]`; the checked capacity above bounds that initialized range.
    unsafe { records.set_len(len) };
    let mut words = Vec::new();
    let mut offset = 0usize;
    while offset < records.len() {
        if records.len() - offset < 4 {
            return Err("Zig exact T5M returned truncated width".into());
        }
        let width = u32::from_be_bytes(
            records[offset..offset + 4]
                .try_into()
                .expect("four-byte width"),
        ) as usize;
        offset += 4;
        let end = offset
            .checked_add(width)
            .ok_or("Zig exact T5M width overflow")?;
        let bits = records
            .get(offset..end)
            .ok_or("Zig exact T5M returned truncated word")?
            .to_vec();
        words.push(ExactT5MWord::new(width, bits)?);
        offset = end;
    }
    if words.is_empty() {
        return Err("Zig exact T5M returned no words".into());
    }
    Ok(words)
}

/// Upper bound for Zig's `[u32 width][one byte per bit]` records. Each word
/// consumes at least one data trit and each adjacent pair needs a separator,
/// so at most ceil(trits / 2) records can occur. Padding is included in the
/// supplied physical trit count and therefore only makes this conservative.
fn max_t5_decode_record_bytes(trits: usize) -> Option<usize> {
    let max_words = trits / 2 + trits % 2;
    trits.checked_add(max_words.checked_mul(3)?)?.checked_add(1)
}

// SENS defines REPL/read/identity; these functions carry ONLY untouched bytes.
// The two-call ABI checks size before writing and fails closed on short copies.
fn opaque_zig_asset(
    copy: unsafe extern "C" fn(*mut u8, usize) -> isize,
    label: &str,
) -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe { copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0) };
    if required <= 0 {
        return Err(format!("{label}: no Zig-owned source bytes ({required})"));
    }
    let len =
        usize::try_from(required).map_err(|_| format!("{label}: Zig source length overflow"))?;
    if len > 8 * 1024 * 1024 {
        return Err(format!("{label}: exceeds host byte bound"));
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { copy(bytes.as_mut_ptr(), len) };
    if copied != required {
        return Err(format!(
            "{label}: incomplete Zig byte copy expected={required} actual={copied}"
        ));
    }
    Ok(bytes)
}

/// Physical T5M bytes for the SENS-owned REPL core; no source text crosses to Rust.
pub fn repl_core_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_repl_core_t5m_bytes_copy,
        "ZIG_SENS_REPL_T5M",
    )
}

/// Physical T5M bytes for the SENS-owned metacircular evaluator.
pub fn meta_eval_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_meta_eval_t5m_bytes_copy,
        "ZIG_META_EVAL_T5M",
    )
}

/// Physical T5M bytes for the REPL persistent-vector library.
pub fn repl_persistent_vector_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_repl_persistent_vector_t5m_bytes_copy,
        "ZIG_REPL_PERSISTENT_VECTOR_T5M",
    )
}

/// Physical T5M bytes for the REPL epistemic library.
pub fn repl_epistemic_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_repl_epistemic_t5m_bytes_copy,
        "ZIG_REPL_EPISTEMIC_T5M",
    )
}

/// Physical T5M bytes for the REPL persistent-map library.
pub fn persistent_map_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_repl_persistent_map_t5m_bytes_copy,
        "ZIG_REPL_PERSISTENT_MAP_T5M",
    )
}

/// F6 world library as an opaque physical T5M asset owned by Zig.
pub fn f6_world_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_f6_world_t5m_bytes_copy,
        "ZIG_F6_WORLD_T5M",
    )
}

/// F6 content-store library as an opaque physical T5M asset owned by Zig.
pub fn f6_content_store_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_f6_content_store_t5m_bytes_copy,
        "ZIG_F6_CONTENT_STORE_T5M",
    )
}

/// F6 filesystem library as an opaque physical T5M asset owned by Zig.
pub fn f6_lisp_fs_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_f6_lisp_fs_t5m_bytes_copy,
        "ZIG_F6_LISP_FS_T5M",
    )
}

/// F6 producer witness as an opaque physical T5M asset owned by Zig.
pub fn f6_producer_witness_t5m_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_f6_producer_witness_t5m_bytes_copy,
        "ZIG_F6_PRODUCER_WITNESS_T5M",
    )
}

/// Ordered physical T5M assets for the REPL's reasoning prerequisites.
/// Rust receives exact bytes; the SENS binary reader/evaluator owns meaning.
pub fn repl_reasoning_t5m_assets() -> Result<Vec<(&'static str, Vec<u8>)>, String> {
    Ok(vec![
        (
            "unify",
            opaque_zig_asset(
                asset_ffi::sens_zig_repl_unify_t5m_bytes_copy,
                "ZIG_REPL_UNIFY_T5M",
            )?,
        ),
        (
            "reason",
            opaque_zig_asset(
                asset_ffi::sens_zig_repl_reason_t5m_bytes_copy,
                "ZIG_REPL_REASON_T5M",
            )?,
        ),
        (
            "forward",
            opaque_zig_asset(
                asset_ffi::sens_zig_repl_forward_t5m_bytes_copy,
                "ZIG_REPL_FORWARD_T5M",
            )?,
        ),
        (
            "knowledge",
            opaque_zig_asset(
                asset_ffi::sens_zig_repl_knowledge_t5m_bytes_copy,
                "ZIG_REPL_KNOWLEDGE_T5M",
            )?,
        ),
    ])
}

/// Opaque D9 string-append source bytes carried through the Zig root ABI.
pub fn d9_string_append_source_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_d9_string_append_bytes_copy,
        "ZIG_D9_STRING_APPEND",
    )
}

/// Перечитує актуальний Guard-довідник через Zig; шлях зафіксований у Zig,
/// Rust не відкриває файл сам і не кешує його між викликами.
pub fn guard_reference_source_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_guard_reference_bytes_copy,
        "ZIG_GUARD_REFERENCE",
    )
}

/// Механічний інваріант SENS ↔ Zig: кількість, ширина, біти.
/// Не визначає значення функцій і не замінює SENS-семантичний оракул.
/// Retrieves opaque physical linter T5M through the sterile Zig C ABI.
/// Rust never opens the Lisp source and Zig performs no semantic work.
pub fn linter_t5m_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_linter_t5m_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_LINTER_T5M_CARRIER invalid physical length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_LINTER_T5M_CARRIER length overflow")?;
    // Host memory bound. This is not a SENS domain/semantic admission threshold.
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_LINTER_T5M_CARRIER exceeds host byte limit".into());
    }
    let mut bytes = vec![0u8; len];
    let copied =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { asset_ffi::sens_zig_linter_t5m_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_LINTER_T5M_CARRIER byte copy rejected: code={copied}"
        ));
    }
    Ok(bytes)
}

/// Exact opaque project contract via Zig ABI. Zig does not interpret it.
pub fn contract_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_contract_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_CONTRACT_CARRIER invalid length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_CONTRACT_CARRIER overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_CONTRACT_CARRIER host byte cap".into());
    }
    let mut bytes = vec![0u8; len];
    let copied =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { asset_ffi::sens_zig_contract_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!("ZIG_CONTRACT_CARRIER mismatch: {copied}"));
    }
    Ok(bytes)
}

/// Opaque Sanskrit REPL source from the root Zig module, without Rust file access.
pub fn sanskrit_surface_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_sanskrit_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_SANSKRIT_CARRIER invalid length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_SANSKRIT_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_SANSKRIT_CARRIER host byte limit".into());
    }
    let mut bytes = vec![0u8; len];
    let copied =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { asset_ffi::sens_zig_sanskrit_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!("ZIG_SANSKRIT_CARRIER copy mismatch: {copied}"));
    }
    Ok(bytes)
}

/// Opaque full-Ukrainian REPL source; Zig is only a byte corridor.
#[cfg(test)]
pub fn ukr_surface_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_ukr_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_UKR_CARRIER invalid length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_UKR_CARRIER overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_UKR_CARRIER host limit".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { asset_ffi::sens_zig_ukr_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!("ZIG_UKR_CARRIER copy mismatch: {copied}"));
    }
    Ok(bytes)
}

/// Compact Ukrainian source goes through sterile Zig byte transport only.
#[cfg(test)]
pub fn uk_surface_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_uk_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_UK_CARRIER invalid length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_UK_CARRIER size overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_UK_CARRIER host bound".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { asset_ffi::sens_zig_uk_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!("ZIG_UK_CARRIER mismatch: {copied}"));
    }
    Ok(bytes)
}

/// Release distribution JSON is copied as opaque bytes from root Zig 0.16.
/// Rust may validate the manifest protocol but cannot embed project sources.
pub fn islands_manifest_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_islands_manifest_bytes_copy(
            std::ptr::NonNull::<u8>::dangling().as_ptr(),
            0,
        )
    };
    if required <= 0 {
        return Err("ZIG_ISLANDS_MANIFEST_CARRIER invalid exact byte length".into());
    }
    let len = usize::try_from(required)
        .map_err(|_| "ZIG_ISLANDS_MANIFEST_CARRIER byte length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_ISLANDS_MANIFEST_CARRIER host byte cap exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    let copied =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { asset_ffi::sens_zig_islands_manifest_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_ISLANDS_MANIFEST_CARRIER exact copy failed: {copied}"
        ));
    }
    Ok(bytes)
}

/// SENS-owned Ukrainian API docs cross only root Zig's opaque exact-byte ABI.
/// No Rust include_str! or native source-file read may bypass the corridor.
pub fn uk_docs_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_uk_docs_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_UK_DOCS_CARRIER invalid source length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_UK_DOCS_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_UK_DOCS_CARRIER source exceeds host byte limit".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { asset_ffi::sens_zig_uk_docs_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_UK_DOCS_CARRIER byte copy rejected: code={copied}"
        ));
    }
    Ok(bytes)
}

/// Точні байти lib/surface/meaning.lisp: значення слів для довідки REPL.
pub fn word_meanings_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_word_meanings_bytes_copy(
            std::ptr::NonNull::<u8>::dangling().as_ptr(),
            0,
        )
    };
    if required <= 0 {
        return Err("ZIG_WORD_MEANINGS_CARRIER invalid source length".into());
    }
    let len =
        usize::try_from(required).map_err(|_| "ZIG_WORD_MEANINGS_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_WORD_MEANINGS_CARRIER source exceeds host byte limit".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied =
        unsafe { asset_ffi::sens_zig_word_meanings_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_WORD_MEANINGS_CARRIER byte copy rejected: code={copied}"
        ));
    }
    Ok(bytes)
}

/// Точні байти lib/unify.lisp через Zig, без Rust include_str! чи семантичної таблиці.
pub fn unify_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_unify_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_UNIFY_CARRIER invalid byte length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_UNIFY_CARRIER length overflow")?;
    // Межа пам'яті хоста, а не закон домену чи допуск виконання SENS.
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_UNIFY_CARRIER host byte limit exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { asset_ffi::sens_zig_unify_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_UNIFY_CARRIER exact byte copy failed: {copied}"
        ));
    }
    Ok(bytes)
}

/// lib/reason.lisp source over the sterile Zig byte corridor; no Rust source
/// embedding and no authority to change SENS identities or execution law.
pub fn reason_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_reason_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_REASON_CARRIER invalid source byte length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_REASON_CARRIER source length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_REASON_CARRIER host byte limit exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { asset_ffi::sens_zig_reason_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_REASON_CARRIER exact byte copy failed: {copied}"
        ));
    }
    Ok(bytes)
}

/// Opaque lib/forward.lisp carried by Zig's exact two-call C ABI.
/// SENS alone determines execution, and historical source debt stays unchanged.
pub fn forward_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_forward_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_FORWARD_CARRIER invalid source byte length".into());
    }
    let len =
        usize::try_from(required).map_err(|_| "ZIG_FORWARD_CARRIER source length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_FORWARD_CARRIER host byte limit exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { asset_ffi::sens_zig_forward_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_FORWARD_CARRIER exact byte copy failed: {copied}"
        ));
    }
    Ok(bytes)
}

/// lib/knowledge.lisp original bytes across the sterile Zig asset ABI.
/// Host policy is limited to byte capacity and UTF-8 transport, not semantics.
pub fn knowledge_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_knowledge_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_KNOWLEDGE_CARRIER invalid source length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_KNOWLEDGE_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_KNOWLEDGE_CARRIER host byte cap exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    let copied =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { asset_ffi::sens_zig_knowledge_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_KNOWLEDGE_CARRIER byte copy rejected: {copied}"
        ));
    }
    Ok(bytes)
}

/// Project-authored lib/persistent-map.lisp is only opaque bytes at this edge.
/// Root Zig adapter carries them; the host does not interpret source identity.
pub fn persistent_map_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_persistent_map_bytes_copy(
            std::ptr::NonNull::<u8>::dangling().as_ptr(),
            0,
        )
    };
    if required <= 0 {
        return Err("ZIG_PERSISTENT_MAP_CARRIER invalid length".into());
    }
    let len =
        usize::try_from(required).map_err(|_| "ZIG_PERSISTENT_MAP_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_PERSISTENT_MAP_CARRIER host byte cap exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    let copied =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { asset_ffi::sens_zig_persistent_map_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_PERSISTENT_MAP_CARRIER byte-copy mismatch: {copied}"
        ));
    }
    Ok(bytes)
}

/// Root Zig copies the World source byte-for-byte; SENS alone evaluates it.
pub fn world_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_world_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_WORLD_CARRIER invalid length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_WORLD_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_WORLD_CARRIER host byte cap exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { asset_ffi::sens_zig_world_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!("ZIG_WORLD_CARRIER byte-copy mismatch: {copied}"));
    }
    Ok(bytes)
}

/// Original F6 filesystem source is byte-exact through Zig, never Rust include.
pub fn lisp_fs_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_lisp_fs_bytes_copy(std::ptr::NonNull::<u8>::dangling().as_ptr(), 0)
    };
    if required <= 0 {
        return Err("ZIG_F6_LISP_FS_CARRIER invalid source length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_F6_LISP_FS_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_F6_LISP_FS_CARRIER host byte cap exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe { asset_ffi::sens_zig_lisp_fs_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_F6_LISP_FS_CARRIER byte copy rejected: {copied}"
        ));
    }
    Ok(bytes)
}

fn require_same_exact_words(
    expected: &[sens::BinarySourceWord],
    actual: &[sens::BinarySourceWord],
) -> Result<(), String> {
    if expected.len() != actual.len() {
        return Err(format!(
            "ZIG_EGRESS_ROUNDTRIP_MISMATCH word_count expected={} actual={}",
            expected.len(),
            actual.len()
        ));
    }
    for (index, (left, right)) in expected.iter().zip(actual).enumerate() {
        if left.width() != right.width() || left.packed_bits() != right.packed_bits() {
            return Err(format!(
                "ZIG_EGRESS_ROUNDTRIP_MISMATCH index={index} expected_width={} expected_bits={:b} actual_width={} actual_bits={:b}",
                left.width(), left.packed_bits(), right.width(), right.packed_bits()
            ));
        }
    }
    Ok(())
}

pub fn validate_t5m(bytes: &[u8]) -> Result<(), String> {
    version()?;
    // SAFETY: reads only the live slice's pointer and length, and takes no writable buffer.
    if unsafe { sens_zig_t5m_validate(bytes.as_ptr(), bytes.len()) } != 0 {
        return Err("Zig physical T5M rejected; no SENS execution".into());
    }
    Ok(())
}

fn validate_legacy_t5(bytes: &[u8]) -> Result<(), String> {
    version()?;
    // SAFETY: reads only the live slice's pointer and length, and takes no writable buffer.
    if unsafe { sens_zig_t5_validate(bytes.as_ptr(), bytes.len()) } != 0 {
        return Err("legacy T5 physical carrier rejected".into());
    }
    Ok(())
}

/// Physical-only D1..D10 coordinate check through the same sterile Zig ABI.
/// A valid D10 word is data, never an executable SENS function or numeric value.
/// The ordinary T5 ingest and D1..D9 executable profile are unaffected.
pub fn validate_t5_coordinates(bytes: &[u8]) -> Result<(), String> {
    version()?;
    // SAFETY: reads only the live slice's pointer and length, and takes no writable buffer.
    if unsafe { sens_zig_t5_validate_coordinates(bytes.as_ptr(), bytes.len()) } != 0 {
        return Err("Zig D1..D10 coordinate-only physical validation rejected".into());
    }
    Ok(())
}

/// Єдина механічна проєкція SENS exact-width слів у caller-owned BE3.
/// [width, payload-MSB, payload-LSB] — байти ABI, НЕ фізичний T5/E1
/// і НЕ визначення значення або викличності домену.
fn exact_words_to_be3(words: &[sens::BinarySourceWord]) -> Result<Vec<u8>, String> {
    let capacity = words
        .len()
        .checked_mul(3)
        .ok_or("Zig BE3 input length overflow")?;
    let mut be3 = Vec::with_capacity(capacity);
    for word in words {
        let width =
            u8::try_from(word.width()).map_err(|_| "Zig BE3 width exceeds one-byte ABI range")?;
        if width == 0 || width > 9 {
            return Err(format!("Zig BE3 unsupported exact word width={width}"));
        }
        let bits = word.packed_bits();
        if (bits as u32) >= (1u32 << width) {
            return Err(format!("Zig BE3 payload exceeds declared width={width}"));
        }
        be3.extend_from_slice(&[width, (bits >> 8) as u8, bits as u8]);
    }
    Ok(be3)
}

fn source_words_to_t5m_words(
    words: &[sens::BinarySourceWord],
) -> Result<Vec<ExactT5MWord>, String> {
    words
        .iter()
        .copied()
        .map(|word| {
            let width = word.width();
            let packed = word.packed_bits();
            let bits = (0..width)
                .map(|index| ((packed >> (width - index - 1)) & 1) as u8)
                .collect();
            ExactT5MWord::new(width, bits)
        })
        .collect()
}

fn t5m_words_to_source_words(
    words: Vec<ExactT5MWord>,
) -> Result<Vec<sens::BinarySourceWord>, String> {
    words
        .into_iter()
        .map(|word| {
            let width = word.width;
            if !(1..=9).contains(&width) {
                return Err(if width == 10 {
                    "Zig T5M D10 coordinate is data, not W1-W9 program ingress".into()
                } else {
                    format!("Zig T5M exact word is outside W1-W9: width={width}")
                });
            }
            let packed = word
                .bits
                .iter()
                .fold(0u16, |value, bit| (value << 1) | u16::from(*bit));
            let low = packed as u8;
            let source = match width {
                1 => sens::Bit1::new(low).map(sens::BinarySourceWord::W1),
                2 => sens::Bit2::new(low).map(sens::BinarySourceWord::W2),
                3 => sens::Bit3::new(low).map(sens::BinarySourceWord::W3),
                4 => sens::Bit4::new(low).map(sens::BinarySourceWord::W4),
                5 => sens::Bit5::new(low).map(sens::BinarySourceWord::W5),
                6 => sens::Bit6::new(low).map(sens::BinarySourceWord::W6),
                7 => sens::Bit7::new(low).map(sens::BinarySourceWord::W7),
                8 => sens::Bit8::new(low).map(sens::BinarySourceWord::W8),
                9 => sens::Bit9::new(packed).map(sens::BinarySourceWord::W9),
                _ => None,
            }
            .ok_or_else(|| format!("Zig T5M exact word is outside W1-W9: width={width}"))?;
            Ok(source)
        })
        .collect()
}

pub fn encode_t5m_direct(words: &[sens::BinarySourceWord]) -> Result<Vec<u8>, String> {
    let exact_words = source_words_to_t5m_words(words)?;
    let (physical, restored) = encode_t5m_exact_words_and_restore(&exact_words)?;
    let restored = t5m_words_to_source_words(restored)?;
    require_same_exact_words(words, &restored)?;
    Ok(physical)
}

fn encode_legacy_t5(words: &[sens::BinarySourceWord]) -> Result<Vec<u8>, String> {
    version()?;
    if words.is_empty() {
        return Err("legacy T5 cannot encode empty record".into());
    }
    let trits = words
        .iter()
        .try_fold(words.len() - 1, |n, word| n.checked_add(word.width()))
        .ok_or("legacy T5 trit count overflow")?;
    let capacity = trits.checked_add(4).ok_or("legacy T5 capacity overflow")? / 5;
    let be3 = exact_words_to_be3(words)?;
    let mut bytes = vec![0u8; capacity];
    let written =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { sens_zig_t5_encode_be3(be3.as_ptr(), be3.len(), bytes.as_mut_ptr(), bytes.len()) };
    if written < 0 || usize::try_from(written).ok() != Some(bytes.len()) {
        return Err(format!("legacy T5 Zig encode rejected: code={written}"));
    }
    Ok(bytes)
}

pub fn verify_t5m_encoding(
    words: &[sens::BinarySourceWord],
    expected_bytes: &[u8],
) -> Result<Vec<u8>, String> {
    let bytes = encode_t5m_direct(words)?;
    if bytes != expected_bytes {
        return Err("Zig T5M and admitted SENS reference differ at a physical byte".into());
    }
    Ok(bytes)
}

pub fn decode_t5m_words(bytes: &[u8]) -> Result<Vec<sens::BinarySourceWord>, String> {
    // Стерильний коридор: T5M перевіряється ДО декодування Zig.
    validate_t5m(bytes)?;
    let exact_words = decode_t5m_exact_words(bytes)?;
    let mut unsupported_widths = exact_words
        .iter()
        .map(|word| word.width)
        .filter(|&width| width > 9)
        .collect::<Vec<_>>();
    unsupported_widths.sort_unstable();
    unsupported_widths.dedup();
    if !unsupported_widths.is_empty() {
        return Err(format!(
            "Фізичне T5M-декодування зберегло точні ширини слів {unsupported_widths:?}; адаптер BinarySourceWord приймає лише W1-W9. Ширина не є доменною тотожністю чи дозволом на виклик"
        ));
    }
    t5m_words_to_source_words(exact_words)
}

pub fn decode_legacy_t5_words(bytes: &[u8]) -> Result<Vec<sens::BinarySourceWord>, String> {
    validate_legacy_t5(bytes)?;
    let capacity = bytes
        .len()
        .checked_mul(5)
        .and_then(|n| n.checked_add(1))
        .and_then(|n| n.checked_div(2))
        .and_then(|n| n.checked_mul(3))
        .ok_or("legacy T5M BE3 capacity overflow")?;
    let mut be3 = vec![0u8; capacity];
    let written =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { sens_zig_t5_decode_be3(bytes.as_ptr(), bytes.len(), be3.as_mut_ptr(), be3.len()) };
    if written <= 0
        || usize::try_from(written)
            .ok()
            .filter(|&n| n <= be3.len() && n % 3 == 0)
            .is_none()
    {
        return Err(format!("legacy T5 Zig decode rejected: code={written}"));
    }
    be3.truncate(written as usize);
    let mut words = Vec::with_capacity(be3.len() / 3);
    let (triples, remainder) = be3.as_slice().as_chunks::<3>();
    if !remainder.is_empty() {
        return Err("Zig BE3 output contains a partial triple".into());
    }
    for triple in triples {
        let width = triple[0];
        let payload = (u16::from(triple[1]) << 8) | u16::from(triple[2]);
        if width < 9 && payload > u16::from(u8::MAX) {
            return Err("legacy T5 BE3 payload exceeds declared narrow width".into());
        }
        let low = payload as u8;
        let word = match width {
            1 => sens::Bit1::new(low).map(sens::BinarySourceWord::W1),
            2 => sens::Bit2::new(low).map(sens::BinarySourceWord::W2),
            3 => sens::Bit3::new(low).map(sens::BinarySourceWord::W3),
            4 => sens::Bit4::new(low).map(sens::BinarySourceWord::W4),
            5 => sens::Bit5::new(low).map(sens::BinarySourceWord::W5),
            6 => sens::Bit6::new(low).map(sens::BinarySourceWord::W6),
            7 => sens::Bit7::new(low).map(sens::BinarySourceWord::W7),
            8 => sens::Bit8::new(low).map(sens::BinarySourceWord::W8),
            9 => sens::Bit9::new(payload).map(sens::BinarySourceWord::W9),
            _ => None,
        }
        .ok_or_else(|| format!("legacy T5 BE3 invalid exact word width={width}"))?;
        words.push(word);
    }
    Ok(words)
}

pub fn encode_e1_direct(words: &[sens::BinarySourceWord]) -> Result<Vec<u8>, String> {
    version()?;
    if words.is_empty() {
        return Err("Zig E1 cannot encode an empty record".into());
    }
    let be3 = exact_words_to_be3(words)?;
    let capacity = words
        .len()
        .checked_mul(16)
        .and_then(|n| n.checked_add(16))
        .ok_or("Zig E1 output capacity overflow")?;
    let mut output = vec![0u8; capacity];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let written = unsafe {
        sens_zig_e1_encode_be3(be3.as_ptr(), be3.len(), output.as_mut_ptr(), output.len())
    };
    if written <= 0
        || usize::try_from(written)
            .ok()
            .filter(|&n| n <= output.len())
            .is_none()
    {
        return Err(format!("Zig E1 physical encode rejected: code={written}"));
    }
    output.truncate(written as usize);
    // Transport egress must not publish bytes before Zig independently
    // restores the same exact SENS coordinates via the existing ABI v2.
    // No Rust E1 physical encoder/decoder or SENS semantic re-evaluation.
    let restored = decode_e1_words(&output)?;
    require_same_exact_words(words, &restored)?;
    Ok(output)
}

/// Zig is the only physical E1 decoder on the feature-gated CLI ingress.
pub fn decode_e1_words(bytes: &[u8]) -> Result<Vec<sens::BinarySourceWord>, String> {
    version()?;
    // The current Zig E1 ABI has a bounded 64 KiB canonical replay window.
    // E1 REPEAT can encode up to 4096 exact words in a very short frame;
    // allocating from input byte length loses valid repeated-word programs.
    if bytes.is_empty() || bytes.len() > 64 * 1024 {
        return Err("Zig E1 physical frame outside bounded decode window".into());
    }
    const MAX_E1_WORDS: usize = 4096;
    let mut be3 = vec![0u8; MAX_E1_WORDS * 3];
    let written =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { sens_zig_e1_decode_be3(bytes.as_ptr(), bytes.len(), be3.as_mut_ptr(), be3.len()) };
    if written <= 0
        || usize::try_from(written)
            .ok()
            .filter(|&n| n <= be3.len() && n % 3 == 0)
            .is_none()
    {
        return Err(format!("Zig E1 physical decode rejected: code={written}"));
    }
    be3.truncate(written as usize);
    let mut words = Vec::with_capacity(be3.len() / 3);
    let (triples, remainder) = be3.as_slice().as_chunks::<3>();
    if !remainder.is_empty() {
        return Err("Zig BE3 output contains a partial triple".into());
    }
    for triple in triples {
        let width = triple[0];
        let payload = (u16::from(triple[1]) << 8) | u16::from(triple[2]);
        if width < 9 && payload > u16::from(u8::MAX) {
            return Err("Zig E1 BE3 payload exceeds declared narrow width".into());
        }
        let low = payload as u8;
        let word = match width {
            1 => sens::Bit1::new(low).map(sens::BinarySourceWord::W1),
            2 => sens::Bit2::new(low).map(sens::BinarySourceWord::W2),
            3 => sens::Bit3::new(low).map(sens::BinarySourceWord::W3),
            4 => sens::Bit4::new(low).map(sens::BinarySourceWord::W4),
            5 => sens::Bit5::new(low).map(sens::BinarySourceWord::W5),
            6 => sens::Bit6::new(low).map(sens::BinarySourceWord::W6),
            7 => sens::Bit7::new(low).map(sens::BinarySourceWord::W7),
            8 => sens::Bit8::new(low).map(sens::BinarySourceWord::W8),
            9 => sens::Bit9::new(payload).map(sens::BinarySourceWord::W9),
            _ => None,
        }
        .ok_or_else(|| format!("Zig E1 BE3 invalid exact word width={width}"))?;
        words.push(word);
    }
    Ok(words)
}

pub fn encode_f3(t5: &[u8]) -> Result<Option<Vec<u8>>, String> {
    version()?;
    // F3C is the explicit legacy-T5 compact container. Convert the current
    // T5M words through Zig before asking its legacy physical optimizer.
    let logical_words = decode_t5m_words(t5)?;
    let legacy = encode_legacy_t5(&logical_words)?;
    if legacy.len() > 16 {
        return Ok(None);
    }
    let mut bytes = vec![0u8; 16];
    // SAFETY: every pointer comes from a live slice or `Vec` and its length is passed alongside, so the codec stays inside both buffers.
    let len = unsafe {
        sens_zig_f3c_pack(
            legacy.as_ptr(),
            legacy.len(),
            bytes.as_mut_ptr(),
            bytes.len(),
        )
    };
    if len == -3 {
        return Ok(None);
    }
    // Fail closed on non-positive, capacity overreport, or non-smaller framing.
    // Zig may never claim more bytes than the caller-owned buffer.
    if len <= 0
        || usize::try_from(len)
            .ok()
            .filter(|&n| n < legacy.len() && n <= bytes.len())
            .is_none()
    {
        return Err(format!("Zig F3C pack rejected: code={len}"));
    }
    bytes.truncate(len as usize);
    Ok(Some(bytes))
}

pub fn decode_f3(carrier: &[u8]) -> Result<Vec<u8>, String> {
    version()?;
    let mut output = vec![0u8; 16];
    // SAFETY: every pointer comes from a live slice or `Vec` and its length is passed alongside, so the codec stays inside both buffers.
    let len = unsafe {
        sens_zig_f3c_unpack(
            carrier.as_ptr(),
            carrier.len(),
            output.as_mut_ptr(),
            output.len(),
        )
    };
    // Fail closed on non-positive or capacity overreport before any truncate.
    if len <= 0
        || usize::try_from(len)
            .ok()
            .filter(|&n| n <= output.len())
            .is_none()
    {
        return Err(format!("explicit Zig F3C rejected: code={len}"));
    }
    output.truncate(len as usize);
    let words = decode_legacy_t5_words(&output)?;
    encode_t5m_direct(&words)
}

/// SENS Content Store source crosses the sterile Zig corridor as exact bytes.
pub fn content_store_source_bytes() -> Result<Vec<u8>, String> {
    version()?;
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_content_store_bytes_copy(
            std::ptr::NonNull::<u8>::dangling().as_ptr(),
            0,
        )
    };
    if required <= 0 {
        return Err("ZIG_CONTENT_STORE_CARRIER invalid length".into());
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_CONTENT_STORE_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_CONTENT_STORE_CARRIER host byte cap exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    let copied =
        // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
        unsafe { asset_ffi::sens_zig_content_store_bytes_copy(bytes.as_mut_ptr(), bytes.len()) };
    if copied != required {
        return Err(format!(
            "ZIG_CONTENT_STORE_CARRIER byte-copy mismatch: {copied}"
        ));
    }
    Ok(bytes)
}

/// Returns one SENS-owned domain projection table as opaque Zig-carried bytes.
pub fn domain_table_source_bytes(domain: u8) -> Result<Vec<u8>, String> {
    version()?;
    if !(1..=11).contains(&domain) {
        return Err(format!(
            "ZIG_DOMAIN_TABLE_CARRIER unknown asset index {domain}"
        ));
    }
    // SAFETY: passes a non-null dangling pointer with length 0, which the codec documents as a size query; no memory is read or written.
    let required = unsafe {
        asset_ffi::sens_zig_domain_table_bytes_copy(
            domain,
            std::ptr::NonNull::<u8>::dangling().as_ptr(),
            0,
        )
    };
    if required <= 0 {
        return Err(format!(
            "ZIG_DOMAIN_TABLE_CARRIER invalid length for asset {domain}: {required}"
        ));
    }
    let len = usize::try_from(required).map_err(|_| "ZIG_DOMAIN_TABLE_CARRIER length overflow")?;
    if len > 8 * 1024 * 1024 {
        return Err("ZIG_DOMAIN_TABLE_CARRIER host byte cap exceeded".into());
    }
    let mut bytes = vec![0u8; len];
    // SAFETY: the destination is a live `Vec` whose capacity was established by the required-length query immediately above, so the codec writes only inside it.
    let copied = unsafe {
        asset_ffi::sens_zig_domain_table_bytes_copy(domain, bytes.as_mut_ptr(), bytes.len())
    };
    if copied != required {
        return Err(format!(
            "ZIG_DOMAIN_TABLE_CARRIER byte-copy mismatch for asset {domain}: {copied}"
        ));
    }
    Ok(bytes)
}

/// Opaque SENS compiler nucleus bytes carried through the Zig root ABI.
pub fn compiler_nucleus_source_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_compiler_nucleus_bytes_copy,
        "ZIG_COMPILER_NUCLEUS_CARRIER",
    )
}

/// Opaque compiler identity corpus bytes carried through the Zig root ABI.
pub fn compiler_identity_corpus_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_compiler_identity_corpus_bytes_copy,
        "ZIG_COMPILER_IDENTITY_CORPUS_CARRIER",
    )
}

/// Opaque compiler authority and structural projection bytes carried by Zig.
pub fn compiler_language_contract_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_compiler_contract_bytes_copy,
        "ZIG_COMPILER_CONTRACT_CARRIER",
    )
}

pub fn compiler_d3_projection_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_compiler_d3_projection_bytes_copy,
        "ZIG_COMPILER_D3_PROJECTION_CARRIER",
    )
}

pub fn compiler_d3_authority_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_compiler_d3_authority_bytes_copy,
        "ZIG_COMPILER_D3_AUTHORITY_CARRIER",
    )
}

pub fn compiler_d4_projection_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_compiler_d4_projection_bytes_copy,
        "ZIG_COMPILER_D4_PROJECTION_CARRIER",
    )
}

pub fn compiler_d4_authority_bytes() -> Result<Vec<u8>, String> {
    opaque_zig_asset(
        asset_ffi::sens_zig_compiler_d4_authority_bytes_copy,
        "ZIG_COMPILER_D4_AUTHORITY_CARRIER",
    )
}

#[cfg(test)]
mod zig_exact_egress_tests {
    use super::{
        decode_e1_words, decode_t5m_words, encode_e1_direct, encode_t5m_direct,
        require_same_exact_words,
    };

    fn words(source: &str) -> Vec<sens::BinarySourceWord> {
        sens::parse_binary_source_words(source)
            .expect("точні двійкові слова")
            .into_iter()
            .map(|token| token.word)
            .collect()
    }

    #[test]
    fn t5_egress_uses_zig_for_exact_roundtrip() {
        let expected = words("1 01 001 010101000");
        let physical = encode_t5m_direct(&expected).expect("Zig T5M encode");
        let recovered = decode_t5m_words(&physical).expect("Zig T5M decode");
        require_same_exact_words(&expected, &recovered).unwrap();
        assert_eq!(physical.len(), 4);
    }

    #[test]
    fn e1_egress_reenters_only_zig_and_preserves_exact_domain_words() {
        // W1:1 and W2:01 have the same low payload but different identities.
        // D9 retains nine physical bits including its leading zero.
        let source = words("1 01 001 010101000");
        let frame =
            encode_e1_direct(&source).expect("SENS exact words -> Zig E1 encode -> Zig E1 decode");
        let restored = decode_e1_words(&frame).expect("canonical Zig E1 ingress");
        require_same_exact_words(&source, &restored)
            .expect("byte-for-byte exact width and payload preservation");
        assert_eq!(source.len(), restored.len());
        assert_eq!(
            restored
                .iter()
                .copied()
                .map(sens::BinarySourceWord::width)
                .collect::<Vec<_>>(),
            [1, 2, 3, 9]
        );

        // CRC mutation must fail before any Rust host can admit SENS meaning.
        let mut damaged = frame.clone();
        let last = damaged.len() - 1;
        damaged[last] ^= 1;
        assert!(decode_e1_words(&damaged).is_err());

        // A carrier can be canonical yet represent the WRONG exact words.
        // Fail closed on each domain-width, payload and word-count mismatch.
        assert!(
            require_same_exact_words(&source, &words("01 01 001 010101000"))
                .unwrap_err()
                .contains("expected_width=1")
        );
        assert!(
            require_same_exact_words(&source, &words("0 01 001 010101000"))
                .unwrap_err()
                .contains("index=0")
        );
        assert!(require_same_exact_words(&source, &words("1 01 001"))
            .unwrap_err()
            .contains("word_count"));

        // Scope proof: this production egress has neither Rust E1 codec
        // nor a silent reference fallback after Zig produces bytes.
        let code = include_str!("zig_transport.rs");
        let route = code
            .split("pub fn encode_e1_direct(")
            .nth(1)
            .expect("E1 Zig egress")
            .split("pub fn decode_e1_words(")
            .next()
            .expect("next route");
        assert!(route.contains("sens_zig_e1_encode_be3("));
        assert!(route.contains("decode_e1_words(&output)?"));
        assert!(route.contains("require_same_exact_words(words, &restored)?"));
        assert!(!route.contains("sens::envelope_e1::encode"));
    }

    #[test]
    fn t5_egress_blocks_width_bit_and_count_drift() {
        let expected = words("1 01");
        let changed_width = require_same_exact_words(&expected, &words("01 01"))
            .expect_err("D1:1 і D2:01 — різні слова");
        assert!(changed_width.contains("index=0"));
        assert!(changed_width.contains("expected_width=1"));
        assert!(changed_width.contains("actual_width=2"));
        assert!(require_same_exact_words(&expected, &words("0 01"))
            .unwrap_err()
            .contains("index=0"));
        assert!(require_same_exact_words(&expected, &words("1"))
            .unwrap_err()
            .contains("word_count expected=2 actual=1"));
        assert!(require_same_exact_words(&expected, &words("1 01 0"))
            .unwrap_err()
            .contains("word_count expected=2 actual=3"));
    }
}

#[cfg(test)]
mod core1_t5m_d7_inventory_tests {
    use super::decode_t5m_exact_words;
    use std::{
        collections::{BTreeMap, HashMap},
        fs,
        path::PathBuf,
    };

    fn d7_text_frame(expression: &sens::Expr) -> Option<String> {
        let sens::ExprKind::List(items) = &expression.kind else {
            return None;
        };
        if items.is_empty() {
            return None;
        }
        let cells = items
            .iter()
            .map(|item| match item.kind {
                sens::ExprKind::DomainIdentity(sens::DomainIdentity::D7(word)) => {
                    Some(word.word().packed_bits())
                }
                _ => None,
            })
            .collect::<Option<Vec<_>>>()?;
        let text = sens::Text7::from_cells(cells).ok()?;
        sens::render_text7(&text, sens::Text7Layout::Uk).ok()
    }

    fn collect_d7_names(expression: &sens::Expr, names: &mut BTreeMap<String, usize>) {
        match &expression.kind {
            sens::ExprKind::List(items) => {
                if !items.is_empty() {
                    let cells = items
                        .iter()
                        .map(|item| match item.kind {
                            sens::ExprKind::DomainIdentity(sens::DomainIdentity::D7(word)) => {
                                Some(word.word().packed_bits())
                            }
                            _ => None,
                        })
                        .collect::<Option<Vec<_>>>();
                    if let Some(cells) = cells {
                        if let Ok(text) = sens::Text7::from_cells(cells) {
                            if let Ok(name) = sens::render_text7(&text, sens::Text7Layout::Uk) {
                                *names.entry(name).or_default() += 1;
                            }
                        }
                    }
                }
                for item in items.iter() {
                    collect_d7_names(item, names);
                }
            }
            sens::ExprKind::Call(_, arguments) | sens::ExprKind::DomainCall(_, arguments) => {
                for argument in arguments.iter() {
                    collect_d7_names(argument, names);
                }
            }
            sens::ExprKind::Pair(head, tail) => {
                collect_d7_names(head, names);
                collect_d7_names(tail, names);
            }
            _ => {}
        }
    }

    fn collect_call_heads(
        expression: &sens::Expr,
        quoted_identity: sens::CoreDomainIdentity,
        text_heads: &mut BTreeMap<String, usize>,
        exact_heads: &mut HashMap<sens::DomainIdentity, usize>,
    ) {
        match &expression.kind {
            sens::ExprKind::DomainCall(identity, arguments) => {
                if *identity == quoted_identity {
                    return;
                }
                for argument in arguments.iter() {
                    collect_call_heads(argument, quoted_identity, text_heads, exact_heads);
                }
            }
            sens::ExprKind::List(items) if !items.is_empty() => {
                if let sens::ExprKind::DomainIdentity(identity) = &items[0].kind {
                    *exact_heads.entry(*identity).or_default() += 1;
                    for argument in &items[1..] {
                        collect_call_heads(argument, quoted_identity, text_heads, exact_heads);
                    }
                } else if let Some(name) = d7_text_frame(&items[0]) {
                    *text_heads.entry(name).or_default() += 1;
                    for argument in &items[1..] {
                        collect_call_heads(argument, quoted_identity, text_heads, exact_heads);
                    }
                } else {
                    for item in items.iter() {
                        collect_call_heads(item, quoted_identity, text_heads, exact_heads);
                    }
                }
            }
            sens::ExprKind::Call(_, arguments) => {
                for argument in arguments.iter() {
                    collect_call_heads(argument, quoted_identity, text_heads, exact_heads);
                }
            }
            sens::ExprKind::Pair(head, tail) => {
                collect_call_heads(head, quoted_identity, text_heads, exact_heads);
                collect_call_heads(tail, quoted_identity, text_heads, exact_heads);
            }
            _ => {}
        }
    }

    #[test]
    fn report_exact_d7_words_in_committed_core1_t5m() {
        let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../lib/core1.sens");
        let physical = fs::read(&path).expect("read committed Core1 T5M");
        let words = decode_t5m_exact_words(&physical).expect("decode Core1 T5M through Zig");
        let physical_word_count = words.len();
        let exact_words = words
            .iter()
            .map(|word| {
                sens::ExactDomainWord::from_physical_width_bits(word.width, &word.bits)
                    .expect("Core1 T5M word has a ratified exact domain")
            })
            .collect::<Vec<_>>();
        let program = sens::PhysicalT5Program::from_exact_domain_words_owned(exact_words.clone())
            .expect("Core1 physical forms parse as SENS");
        let mut d7_cells = BTreeMap::<u8, usize>::new();

        for exact in &exact_words {
            if let sens::ExactDomainWord::Identity(identity @ sens::DomainIdentity::D7(_)) = exact {
                *d7_cells.entry(identity.packed_bits() as u8).or_default() += 1;
            }
        }

        assert!(
            !d7_cells.is_empty(),
            "Core1 T5M should contain D7 data words"
        );
        let d7_word_count: usize = d7_cells.values().sum();
        println!(
            "CORE1_T5M_D7_INVENTORY physical_words={physical_word_count} d7_words={d7_word_count} distinct_d7_cells={}",
            d7_cells.len()
        );
        for (cell, occurrences) in d7_cells {
            let source_word = sens::BinarySourceWord::W7(
                sens::Bit7::new(cell).expect("D7 cell remains exact W7"),
            );
            let projection = sens::decode_d7_uk_words(&[source_word])
                .map(|glyph| format!("{glyph:?}"))
                .unwrap_or_else(|_| "<немає однозначної укр-гліфеми>".to_string());
            println!("D7:{cell:07b} occurrences={occurrences} укр={projection}");
        }

        // Names are D7 text frames in structural/value positions; actual
        // callable domain heads remain separate exact identities. Show a
        // concrete Core1-defined helper beside its D4 selector dependency.
        let exact_selector =
            sens::semantic_registry_export::exact_uk_callable_for_source_head("друге")
                .expect("друге is an admitted exact domain call head");
        let define_identity =
            sens::semantic_registry_export::exact_uk_callable_for_source_head("визначити")
                .and_then(sens::DomainIdentity::core_operation)
                .expect("визначити has an exact domain call identity");
        let quote_identity =
            sens::semantic_registry_export::exact_uk_callable_for_source_head("як-є")
                .and_then(sens::DomainIdentity::core_operation)
                .expect("як-є has an exact domain call identity");
        let if_identity = sens::DomainIdentity::D10(
            sens::DomainD10::new(0b0000000110).expect("якщо is the ratified D10 identity"),
        );
        let mut defined_names = Vec::new();
        let mut exact_definition_identities = Vec::new();
        let mut definition_count = 0usize;
        let mut text_names = BTreeMap::new();
        let mut text_call_heads = BTreeMap::new();
        let mut exact_call_heads = HashMap::new();
        for form in program.forms() {
            collect_d7_names(form, &mut text_names);
            collect_call_heads(
                form,
                quote_identity,
                &mut text_call_heads,
                &mut exact_call_heads,
            );
            if let sens::ExprKind::DomainCall(identity, arguments) = &form.kind {
                if *identity == define_identity {
                    definition_count += 1;
                    if let Some(name) = arguments.first().and_then(d7_text_frame) {
                        defined_names.push(name);
                    } else if let Some(sens::ExprKind::DomainIdentity(identity)) =
                        arguments.first().map(|target| &target.kind)
                    {
                        exact_definition_identities.push(*identity);
                    }
                }
            }
        }
        defined_names.sort();
        assert_eq!(definition_count, program.form_count());
        assert_eq!(
            defined_names.len() + exact_definition_identities.len(),
            definition_count
        );
        // Heads not defined at the top level can be valid callable values in
        // local slots (for example a function-valued parameter), so report
        // them separately instead of treating every such name as a typo.
        let non_global_text_heads = text_call_heads
            .keys()
            .filter(|name| !defined_names.contains(name))
            .cloned()
            .collect::<Vec<_>>();
        assert!(
            exact_definition_identities.contains(&if_identity),
            "Core1 should define if at exact D10:0000000110"
        );
        let core4_path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../lib/core4.sens");
        let core4_physical = fs::read(&core4_path).expect("read committed Core4 T5M");
        let core4_words =
            decode_t5m_exact_words(&core4_physical).expect("decode Core4 through Zig");
        let core4_exact_words = core4_words
            .iter()
            .map(|word| {
                sens::ExactDomainWord::from_physical_width_bits(word.width, &word.bits)
                    .expect("Core4 T5M word has a ratified exact domain")
            })
            .collect::<Vec<_>>();
        let core4_program =
            sens::PhysicalT5Program::from_exact_domain_words_owned(core4_exact_words)
                .expect("Core4 physical forms parse as SENS");
        let core4_if_definitions = core4_program
            .forms()
            .iter()
            .filter(|form| match &form.kind {
                sens::ExprKind::DomainCall(identity, arguments) if *identity == define_identity => {
                    matches!(arguments.first().map(|target| &target.kind), Some(sens::ExprKind::DomainIdentity(target)) if *target == if_identity)
                }
                _ => false,
            })
            .count();
        assert_eq!(
            core4_if_definitions, 1,
            "Core4 physical T5M should define exact D10:0000000110 once"
        );
        // The physical source carrier stores readable identifiers as D7 text
        // frames. Exact callable binding is established when SENS reads and
        // executes the source, and is covered by check-core1-native.sh; this
        // raw T5M inventory must not mislabel those source frames as D4 words.
        let exact_selector_calls = exact_call_heads.get(&exact_selector).copied().unwrap_or(0);
        let defined_text_call_names = text_call_heads
            .keys()
            .filter(|name| defined_names.contains(name))
            .count();
        println!(
            "CORE1_T5M_FUNCTION_AUDIT definitions={} exact_domain_definitions={} d7_text_call_sites={} distinct_d7_call_heads={} heads_matching_definitions={} heads_without_top_level_definition={} raw_d4_druhe_heads={} d10_yakshcho_calls={}",
            defined_names.len(),
            exact_definition_identities.len(),
            text_call_heads.values().sum::<usize>(),
            text_call_heads.len(),
            defined_text_call_names,
            non_global_text_heads.len(),
            exact_selector_calls,
            exact_call_heads.get(&if_identity).copied().unwrap_or(0)
        );
        for name in &defined_names {
            println!("CORE1_D7_BINDING_NAME {name}");
        }
        println!(
            "CORE1_CALL_HEAD_PROBE domain_resident=друге identity=D{}:{:04b} text_binding=другий-елемент occurrences={}",
            exact_selector.width(),
            exact_selector.packed_bits(),
            text_names.get("другий-елемент").copied().unwrap_or(0)
        );
    }
}
