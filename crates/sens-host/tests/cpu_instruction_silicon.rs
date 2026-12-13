//! Інструкції процесора на справжньому кремнії.
//!
//! Це перевірка ПРОЦЕСОРА і межі хоста, а не семантики SENS. Очікувані
//! значення рахує окремий Rust-оракул (u64, перенос, множення без переносу,
//! раунд AES за FIPS-197) без небезпечного коду; байти інструкцій взято з еталонного корпусу
//! GAS/NASM (`crates/sens/tests/fixtures/machine-asm-corpus.json`), а не з
//! Lisp-кодувальника. Результат повертається двома половинами по 32 біти,
//! бо `native-call-u64-raw` повертає лише точні цілі до 2^53.
#![cfg(all(
    any(target_os = "linux", target_os = "windows"),
    target_arch = "x86_64"
))]

use sens::{eval_program, load_core_library, Session};
use sens_host::install;
use std::sync::{Mutex, MutexGuard};

static TEST_LOCK: Mutex<()> = Mutex::new(());

fn test_lock() -> MutexGuard<'static, ()> {
    TEST_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn session() -> Session {
    install();
    let mut session = Session::default();
    load_core_library(&mut session).expect("ядро має завантажитися");
    session
}

fn imm64(value: u64) -> [u8; 8] {
    value.to_le_bytes()
}

/// Виконує код без `ret`, що лишає 64-бітний результат у RAX; повертає його цілим.
fn run_rax(session: &mut Session, code: &[u8], arena: Option<usize>) -> u64 {
    let mut half = |epilogue: &[u8]| -> u64 {
        let mut bytes = code.to_vec();
        bytes.extend_from_slice(epilogue);
        bytes.push(0xC3); // ret
        let list = bytes
            .iter()
            .map(u8::to_string)
            .collect::<Vec<_>>()
            .join(" ");
        let call = match arena {
            Some(length) => format!("(native-call-u64-raw (як-є ({list})) {length})"),
            None => format!("(native-call-u64-raw (як-є ({list})))"),
        };
        eval_program(&call, session)
            .unwrap_or_else(|error| panic!("процесор мав виконати код: {error:?}"))
            .value
            .to_string()
            .parse::<u64>()
            .expect("результат — точне ціле")
    };
    let low = half(&[0x89, 0xC0]); // mov eax, eax  (нулі у старших 32 бітах)
    let high = half(&[0x48, 0xC1, 0xE8, 0x20]); // shr rax, 32
    (high << 32) | low
}

fn mov_r64_imm(prefix: u8, opcode: u8, value: u64) -> Vec<u8> {
    let mut bytes = vec![prefix, opcode];
    bytes.extend_from_slice(&imm64(value));
    bytes
}

const SAMPLES: [(u64, u64); 6] = [
    (0, 0),
    (1, 2),
    (u64::MAX, 1),
    (u64::MAX, u64::MAX),
    (0x8000_0000_0000_0000, 0x8000_0000_0000_0000),
    (0x0123_4567_89AB_CDEF, 0xFEDC_BA98_7654_3210),
];

#[test]
fn add_rax_rcx_matches_wrapping_u64_addition() {
    let _serial = test_lock();
    let mut session = session();
    for (a, b) in SAMPLES {
        let mut code = mov_r64_imm(0x48, 0xB8, a); // mov rax, a
        code.extend(mov_r64_imm(0x48, 0xB9, b)); // mov rcx, b
        code.extend_from_slice(&[0x48, 0x01, 0xC8]); // add rax, rcx  (GAS 4801c8)
        assert_eq!(
            run_rax(&mut session, &code, None),
            a.wrapping_add(b),
            "add rax,rcx для {a:#x} + {b:#x}"
        );
    }
    // Мутант: sub замість add дає інший результат — перевірка розрізняє інструкції.
    let mut code = mov_r64_imm(0x48, 0xB8, 5);
    code.extend(mov_r64_imm(0x48, 0xB9, 3));
    code.extend_from_slice(&[0x48, 0x29, 0xC8]); // sub rax, rcx
    assert_eq!(run_rax(&mut session, &code, None), 2);
    assert_ne!(run_rax(&mut session, &code, None), 5u64.wrapping_add(3));
}

#[test]
fn add_r8_r9_uses_the_extended_registers() {
    let _serial = test_lock();
    let mut session = session();
    for (a, b) in SAMPLES {
        let mut code = mov_r64_imm(0x49, 0xB8, a); // mov r8, a
        code.extend(mov_r64_imm(0x49, 0xB9, b)); // mov r9, b
        code.extend_from_slice(&[0x4D, 0x01, 0xC8]); // add r8, r9   (GAS 4d01c8)
        code.extend_from_slice(&[0x4C, 0x89, 0xC0]); // mov rax, r8
        assert_eq!(run_rax(&mut session, &code, None), a.wrapping_add(b));
    }
}

#[test]
fn store_then_load_through_the_arena_round_trips_every_sample() {
    let _serial = test_lock();
    let mut session = session();
    for (value, _) in SAMPLES {
        let mut code = mov_r64_imm(0x48, 0xB8, value); // mov rax, value
        code.extend_from_slice(&[0x48, 0x89, 0x47, 0x08]); // mov [rdi+8], rax  (GAS 48894708)
        code.extend_from_slice(&[0x31, 0xC0]); // xor eax, eax
        code.extend_from_slice(&[0x48, 0x8B, 0x47, 0x08]); // mov rax, [rdi+8]  (GAS 488b4708)
        assert_eq!(run_rax(&mut session, &code, Some(64)), value);
    }
    // Негатив: інше зміщення арени не бачить записаного — пам'ять свіжа, нулі.
    let mut code = mov_r64_imm(0x48, 0xB8, 0xDEAD_BEEF);
    code.extend_from_slice(&[0x48, 0x89, 0x47, 0x08]);
    code.extend_from_slice(&[0x48, 0x8B, 0x47, 0x10]); // mov rax, [rdi+16]
    assert_eq!(run_rax(&mut session, &code, Some(64)), 0);
}

fn clmul_low64(a: u64, b: u64) -> u64 {
    (0..64)
        .filter(|bit| (b >> bit) & 1 == 1)
        .fold(0u64, |acc, bit| acc ^ (a << bit))
}

#[test]
fn pclmulqdq_matches_carryless_multiplication() {
    assert!(
        is_x86_feature_detected!("pclmulqdq"),
        "цей процесор має підтримувати PCLMULQDQ"
    );
    let _serial = test_lock();
    let mut session = session();
    for (a, b) in SAMPLES {
        let mut code = mov_r64_imm(0x48, 0xB8, a);
        code.extend(mov_r64_imm(0x48, 0xB9, b));
        code.extend_from_slice(&[0x66, 0x48, 0x0F, 0x6E, 0xC0]); // movq xmm0, rax
        code.extend_from_slice(&[0x66, 0x48, 0x0F, 0x6E, 0xC9]); // movq xmm1, rcx
        code.extend_from_slice(&[0x66, 0x0F, 0x3A, 0x44, 0xC1, 0x00]); // pclmulqdq xmm0, xmm1, 0
        code.extend_from_slice(&[0x66, 0x48, 0x0F, 0x7E, 0xC0]); // movq rax, xmm0
        assert_eq!(
            run_rax(&mut session, &code, None),
            clmul_low64(a, b),
            "pclmulqdq для {a:#x} · {b:#x}"
        );
    }
}

/// Множення в полі GF(2^8) з поліномом AES (x^8+x^4+x^3+x+1).
fn gf_mul(mut a: u8, mut b: u8) -> u8 {
    let mut product = 0u8;
    while b != 0 {
        if b & 1 == 1 {
            product ^= a;
        }
        let carry = a & 0x80;
        a <<= 1;
        if carry != 0 {
            a ^= 0x1B;
        }
        b >>= 1;
    }
    product
}

/// S-блок AES: обернений елемент у GF(2^8) і афінне перетворення.
fn sbox(value: u8) -> u8 {
    let inverse = if value == 0 {
        0
    } else {
        (1..=255u8).find(|candidate| gf_mul(value, *candidate) == 1).unwrap()
    };
    inverse
        ^ inverse.rotate_left(1)
        ^ inverse.rotate_left(2)
        ^ inverse.rotate_left(3)
        ^ inverse.rotate_left(4)
        ^ 0x63
}

/// Один раунд AES (AESENC): ShiftRows, SubBytes, MixColumns, AddRoundKey.
/// Стан — 16 байтів, колонка за колонкою; незалежний оракул без небезпечного коду.
fn aes_round(state: [u8; 16], key: [u8; 16]) -> [u8; 16] {
    let mut shifted = [0u8; 16];
    for column in 0..4 {
        for row in 0..4 {
            shifted[column * 4 + row] = sbox(state[((column + row) % 4) * 4 + row]);
        }
    }
    let mut mixed = [0u8; 16];
    for column in 0..4 {
        let c = &shifted[column * 4..column * 4 + 4];
        mixed[column * 4] = gf_mul(c[0], 2) ^ gf_mul(c[1], 3) ^ c[2] ^ c[3];
        mixed[column * 4 + 1] = c[0] ^ gf_mul(c[1], 2) ^ gf_mul(c[2], 3) ^ c[3];
        mixed[column * 4 + 2] = c[0] ^ c[1] ^ gf_mul(c[2], 2) ^ gf_mul(c[3], 3);
        mixed[column * 4 + 3] = gf_mul(c[0], 3) ^ c[1] ^ c[2] ^ gf_mul(c[3], 2);
    }
    for (byte, key_byte) in mixed.iter_mut().zip(key) {
        *byte ^= key_byte;
    }
    mixed
}

fn aesenc_low64(state: u64, key: u64) -> u64 {
    let mut state_bytes = [0u8; 16];
    state_bytes[..8].copy_from_slice(&state.to_le_bytes());
    let mut key_bytes = [0u8; 16];
    key_bytes[..8].copy_from_slice(&key.to_le_bytes());
    let result = aes_round(state_bytes, key_bytes);
    u64::from_le_bytes(result[..8].try_into().unwrap())
}

#[test]
fn aesenc_bytes_agree_with_the_independent_aes_round() {
    assert!(is_x86_feature_detected!("aes"), "цей процесор має підтримувати AES-NI");
    let _serial = test_lock();
    let mut session = session();
    for (state, key) in SAMPLES {
        let mut code = mov_r64_imm(0x48, 0xB8, state);
        code.extend(mov_r64_imm(0x48, 0xB9, key));
        code.extend_from_slice(&[0x66, 0x48, 0x0F, 0x6E, 0xC0]); // movq xmm0, rax
        code.extend_from_slice(&[0x66, 0x48, 0x0F, 0x6E, 0xC9]); // movq xmm1, rcx
        code.extend_from_slice(&[0x66, 0x0F, 0x38, 0xDC, 0xC1]); // aesenc xmm0, xmm1 (GAS 660f38dcc1)
        code.extend_from_slice(&[0x66, 0x48, 0x0F, 0x7E, 0xC0]); // movq rax, xmm0
        assert_eq!(run_rax(&mut session, &code, None), aesenc_low64(state, key));
    }
}
