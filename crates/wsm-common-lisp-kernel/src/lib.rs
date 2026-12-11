//! Independent Common Lisp execution kernel.
//! Historical C ABI byte tags are not exact D5/D6/D8 SENS identities.
//!
//! sens owns semantic identities and laws. This crate owns only process
//! execution against a real Common Lisp implementation and preserves the
//! caller-provided 8-bit semantic identity as opaque provenance.
//!
//! The first witness uses SBCL, but SBCL names/functions are execution
//! witnesses, never semantic authority.

use std::ffi::c_void;
use std::fmt;
use std::path::{Path, PathBuf};
use std::process::Command;

use wsm_kernel_c_abi::{
    WsmKernelKind, WsmKernelRequest, WsmKernelVTable, WsmMutableByteSpan, WsmStatus,
    WSM_KERNEL_ABI_VERSION,
};

/// Opaque sens experimental semantic identity.
///
/// This crate deliberately does not attach meaning to the byte.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct LegacyAbiSemanticId(pub u8);

const LEGACY_ABI_ADD: u8 = 0b0000_1100;

fn legacy_abi_form_for_request(semantic_id: u8, payload: &str) -> Result<String, ()> {
    if semantic_id != LEGACY_ABI_ADD {
        return Ok(payload.to_string());
    }

    let mut parts = payload.split_whitespace();
    let left = parts
        .next()
        .and_then(|value| value.parse::<i64>().ok())
        .ok_or(())?;
    let right = parts
        .next()
        .and_then(|value| value.parse::<i64>().ok())
        .ok_or(())?;
    if parts.next().is_some() {
        return Err(());
    }

    Ok(format!("(+ {left} {right})"))
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CommonLispRequest {
    pub semantic_id: LegacyAbiSemanticId,
    pub form: String,
}

impl CommonLispRequest {
    pub fn new(semantic_id: LegacyAbiSemanticId, form: impl Into<String>) -> Self {
        Self {
            semantic_id,
            form: form.into(),
        }
    }

    fn printable_eval_form(&self) -> String {
        format!(
            "(let ((*print-readably* t)) (write (progn {}) :escape t) (terpri))",
            self.form
        )
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CommonLispResult {
    pub semantic_id: LegacyAbiSemanticId,
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ProcessResult {
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
}

#[derive(Debug)]
pub enum CommonLispKernelError {
    Spawn(std::io::Error),
    ProcessFailed {
        semantic_id: Option<LegacyAbiSemanticId>,
        status: Option<i32>,
        stdout: Vec<u8>,
        stderr: Vec<u8>,
    },
}

impl fmt::Display for CommonLispKernelError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Spawn(error) => write!(formatter, "failed to start Common Lisp runtime: {error}"),
            Self::ProcessFailed {
                semantic_id,
                status,
                stderr,
                ..
            } => write!(
                formatter,
                "Common Lisp process failed for semantic id {semantic_id:?} ({status:?}): {}",
                String::from_utf8_lossy(stderr)
            ),
        }
    }
}

impl std::error::Error for CommonLispKernelError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Spawn(error) => Some(error),
            Self::ProcessFailed { .. } => None,
        }
    }
}

#[derive(Clone, Debug)]
pub struct CommonLispKernel {
    executable: PathBuf,
}

impl Default for CommonLispKernel {
    fn default() -> Self {
        Self::new("sbcl")
    }
}

impl CommonLispKernel {
    pub fn new(executable: impl Into<PathBuf>) -> Self {
        Self {
            executable: executable.into(),
        }
    }

    pub fn executable(&self) -> &Path {
        &self.executable
    }

    pub fn version(&self) -> Result<ProcessResult, CommonLispKernelError> {
        let output = Command::new(&self.executable)
            .arg("--version")
            .output()
            .map_err(CommonLispKernelError::Spawn)?;

        if !output.status.success() {
            return Err(CommonLispKernelError::ProcessFailed {
                semantic_id: None,
                status: output.status.code(),
                stdout: output.stdout,
                stderr: output.stderr,
            });
        }

        Ok(ProcessResult {
            stdout: output.stdout,
            stderr: output.stderr,
        })
    }

    pub fn evaluate(
        &self,
        request: &CommonLispRequest,
    ) -> Result<CommonLispResult, CommonLispKernelError> {
        let output = Command::new(&self.executable)
            .arg("--noinform")
            .arg("--disable-debugger")
            .arg("--non-interactive")
            .arg("--eval")
            .arg(request.printable_eval_form())
            .arg("--quit")
            .output()
            .map_err(CommonLispKernelError::Spawn)?;

        if !output.status.success() {
            return Err(CommonLispKernelError::ProcessFailed {
                semantic_id: Some(request.semantic_id),
                status: output.status.code(),
                stdout: output.stdout,
                stderr: output.stderr,
            });
        }

        Ok(CommonLispResult {
            semantic_id: request.semantic_id,
            stdout: output.stdout,
            stderr: output.stderr,
        })
    }
}

#[derive(Debug)]
struct CommonLispAbiContext {
    kernel: CommonLispKernel,
    running: bool,
    last_legacy_abi_id: Option<LegacyAbiSemanticId>,
}

/// Owns the stable context behind the semantic-neutral C ABI vtable.
///
/// The vtable transports a semantic ID byte plus mechanism arguments.
/// Raw Common Lisp forms remain available through CommonLispKernel::evaluate,
/// but the semantic ABI may bind an admitted SID directly to a native mechanism.
/// The payload never redefines semantic identity.
pub struct CommonLispAbiAdapter {
    context: Box<CommonLispAbiContext>,
    vtable: WsmKernelVTable,
}

impl Default for CommonLispAbiAdapter {
    fn default() -> Self {
        Self::new(CommonLispKernel::default())
    }
}

impl CommonLispAbiAdapter {
    pub fn new(kernel: CommonLispKernel) -> Self {
        let mut context = Box::new(CommonLispAbiContext {
            kernel,
            running: false,
            last_legacy_abi_id: None,
        });
        let context_ptr = (&mut *context) as *mut CommonLispAbiContext as *mut c_void;

        let vtable = WsmKernelVTable {
            abi_version: WSM_KERNEL_ABI_VERSION,
            kernel: WsmKernelKind::CommonLisp,
            context: context_ptr,
            start: Some(common_lisp_start),
            exchange: Some(common_lisp_exchange),
            snapshot: Some(common_lisp_snapshot),
            stop: Some(common_lisp_stop),
        };

        Self { context, vtable }
    }

    pub fn vtable(&self) -> WsmKernelVTable {
        self.vtable
    }

    pub fn last_legacy_abi_id(&self) -> Option<LegacyAbiSemanticId> {
        self.context.last_legacy_abi_id
    }
}

unsafe fn abi_context_mut<'a>(context: *mut c_void) -> Option<&'a mut CommonLispAbiContext> {
    // SAFETY: the ABI contract passes a `*mut` context that the host keeps alive for the whole call; a null pointer yields `None` before any use.
    unsafe { (context as *mut CommonLispAbiContext).as_mut() }
}

unsafe extern "C" fn common_lisp_start(context: *mut c_void) -> WsmStatus {
    // SAFETY: the ABI contract passes a `*mut` context that the host keeps alive for the whole call; a null pointer yields `None` before any use.
    let Some(context) = (unsafe { abi_context_mut(context) }) else {
        return WsmStatus::InvalidArgument;
    };
    context.running = true;
    WsmStatus::Ok
}

unsafe extern "C" fn common_lisp_stop(context: *mut c_void) -> WsmStatus {
    // SAFETY: the ABI contract passes a `*mut` context that the host keeps alive for the whole call; a null pointer yields `None` before any use.
    let Some(context) = (unsafe { abi_context_mut(context) }) else {
        return WsmStatus::InvalidArgument;
    };
    context.running = false;
    WsmStatus::Ok
}

unsafe extern "C" fn common_lisp_snapshot(
    context: *mut c_void,
    _: WsmMutableByteSpan,
    written: *mut usize,
) -> WsmStatus {
    if context.is_null() || written.is_null() {
        return WsmStatus::InvalidArgument;
    }
    // SAFETY: `written` is a caller-provided out-pointer that the FFI contract requires to be writable for one `usize`.
    unsafe {
        *written = 0;
    }
    WsmStatus::Ok
}

unsafe extern "C" fn common_lisp_exchange(
    context: *mut c_void,
    request: WsmKernelRequest,
    response: WsmMutableByteSpan,
    written: *mut usize,
) -> WsmStatus {
    if written.is_null() {
        return WsmStatus::InvalidArgument;
    }
    // SAFETY: `written` is a caller-provided out-pointer that the FFI contract requires to be writable for one `usize`.
    unsafe {
        *written = 0;
    }

    // SAFETY: the ABI contract passes a `*mut` context that the host keeps alive for the whole call; a null pointer yields `None` before any use.
    let Some(context) = (unsafe { abi_context_mut(context) }) else {
        return WsmStatus::InvalidArgument;
    };
    if !context.running {
        return WsmStatus::NotRunning;
    }
    if request.payload.len != 0 && request.payload.ptr.is_null() {
        return WsmStatus::InvalidArgument;
    }

    let payload = if request.payload.len == 0 {
        &[]
    } else {
        // SAFETY: the guard immediately above rejects a null pointer with a non-zero length, so the slice covers only bytes the caller declared.
        unsafe { std::slice::from_raw_parts(request.payload.ptr, request.payload.len) }
    };
    let Ok(payload_text) = std::str::from_utf8(payload) else {
        return WsmStatus::InvalidArgument;
    };
    let Ok(form) = legacy_abi_form_for_request(request.semantic_id, payload_text) else {
        return WsmStatus::InvalidArgument;
    };

    let kernel_request = CommonLispRequest::new(LegacyAbiSemanticId(request.semantic_id), form);
    let result = match context.kernel.evaluate(&kernel_request) {
        Ok(result) => result,
        Err(_) => return WsmStatus::KernelFailure,
    };

    if result.semantic_id != LegacyAbiSemanticId(request.semantic_id) {
        return WsmStatus::KernelFailure;
    }
    context.last_legacy_abi_id = Some(result.semantic_id);

    if response.len < result.stdout.len() {
        // SAFETY: `written` is a caller-provided out-pointer that the FFI contract requires to be writable for one `usize`.
        unsafe {
            *written = result.stdout.len();
        }
        return WsmStatus::BufferTooSmall;
    }
    if !result.stdout.is_empty() && response.ptr.is_null() {
        return WsmStatus::InvalidArgument;
    }

    if !result.stdout.is_empty() {
        // SAFETY: `response.ptr` is a caller-supplied buffer of at least `len` bytes and the regions cannot overlap.
        unsafe {
            std::ptr::copy_nonoverlapping(
                result.stdout.as_ptr(),
                response.ptr,
                result.stdout.len(),
            );
        }
    }
    // SAFETY: `written` is a caller-provided out-pointer that the FFI contract requires to be writable for one `usize`.
    unsafe {
        *written = result.stdout.len();
    }
    WsmStatus::Ok
}
