//! Component-level witness for the existing D4 APPLY → per-session host callback route.
//!
//! This intentionally exercises the UTF-8 compatibility entry point. It is
//! NOT a physical T5M ingress witness and does not close Godot G1. The
//! physical carrier path is tracked separately in issue #6675.

use sens_embed::{
    sens_embed_abi_version, sens_embed_bind_host_handle, sens_embed_eval,
    sens_embed_free_string, sens_embed_register_unary, sens_embed_session_free,
    sens_embed_session_new, SensEmbedSession, SENS_EMBED_ABI_VERSION, SENS_EMBED_TRUE,
};
use std::{
    ffi::{CStr, CString},
    os::raw::c_void,
    ptr,
};

#[derive(Default)]
struct CallbackState {
    calls: u32,
    last_token: u64,
}

unsafe extern "C" fn node_action(
    context: *mut c_void,
    token: u64,
    out_result: *mut u32,
) -> i32 {
    if context.is_null() || out_result.is_null() {
        return -1;
    }

    // SAFETY: the test keeps the boxed CallbackState alive until after the
    // session is dropped; the callback is invoked synchronously on this thread.
    let state = unsafe { &mut *context.cast::<CallbackState>() };
    state.calls = state.calls.saturating_add(1);
    state.last_token = token;

    // SAFETY: out_result was checked for null and is owned by sens-embed for
    // the duration of this callback.
    unsafe { *out_result = SENS_EMBED_TRUE };
    0
}

struct Session(*mut SensEmbedSession);

impl Session {
    fn new() -> Self {
        assert_eq!(sens_embed_abi_version(), SENS_EMBED_ABI_VERSION);
        let raw = sens_embed_session_new();
        assert!(!raw.is_null(), "sens-embed session bootstrap failed");
        Self(raw)
    }

    fn bind_handle(&self, surface: &str, kind: &str, token: u64) {
        let surface = CString::new(surface).expect("surface has no NUL");
        let kind = CString::new(kind).expect("kind has no NUL");

        // SAFETY: self.0 is a live session; both C strings stay valid for this
        // call and are NUL terminated.
        let status = unsafe {
            sens_embed_bind_host_handle(
                self.0,
                surface.as_ptr(),
                kind.as_ptr(),
                token,
            )
        };
        assert_eq!(status, 0, "failed to bind host handle");
    }

    fn register_unary(
        &self,
        surface: &str,
        kind: &str,
        callback: sens_embed::SensEmbedUnaryFn,
        context: *mut c_void,
    ) {
        let surface = CString::new(surface).expect("surface has no NUL");
        let kind = CString::new(kind).expect("kind has no NUL");

        // SAFETY: self.0 is a live session; the callback is a valid function
        // pointer and its boxed context outlives the session.
        let status = unsafe {
            sens_embed_register_unary(
                self.0,
                surface.as_ptr(),
                kind.as_ptr(),
                Some(callback),
                context,
            )
        };
        assert_eq!(status, 0, "failed to register unary host capability");
    }

    fn eval(&self, source: &str) -> String {
        let source = CString::new(source).expect("source has no NUL");

        // SAFETY: self.0 is a live session and source is NUL-terminated.
        let raw = unsafe { sens_embed_eval(self.0, source.as_ptr()) };
        assert!(!raw.is_null(), "sens_embed_eval returned a null pointer");

        // SAFETY: raw is a live NUL-terminated string allocated by sens-embed.
        let response = unsafe { CStr::from_ptr(raw) }
            .to_string_lossy()
            .into_owned();

        // SAFETY: raw came from sens_embed_eval and has not been freed yet.
        unsafe { sens_embed_free_string(raw) };
        response
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // SAFETY: this wrapper uniquely owns the session returned by
            // sens_embed_session_new and drops it exactly once.
            unsafe { sens_embed_session_free(self.0) };
            self.0 = ptr::null_mut();
        }
    }
}

#[test]
fn d4_apply_invokes_a_registered_host_function_passed_as_a_value() {
    // Declare the callback state first so Session is dropped before the state.
    let mut state = Box::<CallbackState>::default();
    let context = (&mut *state as *mut CallbackState).cast::<c_void>();
    let session = Session::new();

    session.bind_handle("вузол", "godot-node", 0x2a);
    session.register_unary("вузол-дія", "godot-node", node_action, context);

    let response = session.eval("(застосувати вузол-дія (список вузол))");

    assert!(
        !response.starts_with("error:"),
        "D4 APPLY rejected a registered host function value: {response}"
    );
    assert_eq!(state.calls, 1, "the capability must run exactly once");
    assert_eq!(state.last_token, 0x2a, "only the opaque handle token reaches the host");
}

#[test]
fn d4_apply_preserves_host_kind_and_unknown_value_rejections() {
    let mut state = Box::<CallbackState>::default();
    let context = (&mut *state as *mut CallbackState).cast::<c_void>();
    let session = Session::new();

    session.bind_handle("вузол", "godot-node", 0x2a);
    session.bind_handle("камера", "godot-camera", 0x2b);
    session.register_unary("вузол-дія", "godot-node", node_action, context);

    let wrong_kind = session.eval("(застосувати вузол-дія (список камера))");
    assert!(
        wrong_kind.starts_with("error:"),
        "wrong-kind handle must remain a SENS error: {wrong_kind}"
    );
    assert!(
        wrong_kind.contains("godot-node") && wrong_kind.contains("godot-camera"),
        "diagnostic must preserve expected and actual handle kinds: {wrong_kind}"
    );
    assert_eq!(state.calls, 0, "wrong-kind handle must not reach the callback");

    let unknown = session.eval("(застосувати невідома-дія (список вузол))");
    assert!(
        unknown.starts_with("error:"),
        "an unbound capability value must be rejected by SENS: {unknown}"
    );
    assert_eq!(state.calls, 0, "unknown capability must not reach the callback");
}
