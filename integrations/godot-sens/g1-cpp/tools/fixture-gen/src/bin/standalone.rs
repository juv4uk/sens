use sens_embed::{
    sens_embed_bind_host_handle_ascii_surface, sens_embed_eval_diagnostic_free, sens_embed_eval_t5m,
    sens_embed_register_unary_ascii_surface, sens_embed_session_free, sens_embed_session_new,
    SensEmbedEvalDiagnostic, SensEmbedUnaryFn, SENS_EMBED_RESULT_OK, SENS_EMBED_TRUE,
};
use std::{
    ffi::{CStr, CString},
    os::raw::c_void,
    path::PathBuf,
};

const TOKEN: u64 = 77;

#[derive(Default)]
struct HostState {
    expected_token: u64,
    owner_generation: u64,
    callback_generation: u64,
    node_x: f64,
    invoked: bool,
}

unsafe extern "C" fn increment_node_x(
    context: *mut c_void,
    token: u64,
    out_result: *mut u32,
) -> i32 {
    if context.is_null() || out_result.is_null() {
        return -1;
    }
    let state = unsafe { &mut *context.cast::<HostState>() };
    if token != state.expected_token {
        return -2;
    }
    if state.owner_generation != state.callback_generation {
        return -3;
    }
    if !state.node_x.is_finite() {
        return -4;
    }
    state.node_x += 1.0;
    state.invoked = true;
    unsafe { *out_result = SENS_EMBED_TRUE };
    0
}

fn main() {
    let path = std::env::args_os()
        .nth(1)
        .map(PathBuf::from)
        .unwrap_or_else(|| {
            PathBuf::from("integrations/godot-sens/g1-cpp/project/programs/positive.sens")
        });
    let bytes = std::fs::read(&path).expect("read the exact same physical .sens file as Godot");

    let handle_surface = CString::new(sens_godot_g1_fixtures::HANDLE_SURFACE).unwrap();
    let capability_surface = CString::new(sens_godot_g1_fixtures::CAPABILITY_SURFACE).unwrap();
    let kind = CString::new("Node").unwrap();
    let mut state = HostState {
        expected_token: TOKEN,
        owner_generation: 9,
        callback_generation: 9,
        node_x: 41.0,
        invoked: false,
    };

    let session = unsafe { sens_embed_session_new() };
    assert!(!session.is_null(), "SENS session must initialize");
    let bind = unsafe {
        sens_embed_bind_host_handle_ascii_surface(
            session,
            handle_surface.as_ptr(),
            kind.as_ptr(),
            TOKEN,
        )
    };
    assert_eq!(bind, 0, "bind the exact Node handle in this SENS session");

    let callback: SensEmbedUnaryFn = increment_node_x;
    let register = unsafe {
        sens_embed_register_unary_ascii_surface(
            session,
            capability_surface.as_ptr(),
            kind.as_ptr(),
            Some(callback),
            (&mut state as *mut HostState).cast::<c_void>(),
        )
    };
    assert_eq!(register, 0, "register one explicit per-session Godot capability");

    let mut diagnostic = SensEmbedEvalDiagnostic::default();
    let status = unsafe {
        sens_embed_eval_t5m(
            session,
            bytes.as_ptr(),
            bytes.len(),
            &mut diagnostic,
        )
    };
    let message = if diagnostic.value_or_message.is_null() {
        String::new()
    } else {
        unsafe { CStr::from_ptr(diagnostic.value_or_message) }
            .to_string_lossy()
            .into_owned()
    };
    assert_eq!(
        status, 0,
        "structured ABI call itself must return normally: {message}"
    );
    assert_eq!(
        diagnostic.status, SENS_EMBED_RESULT_OK,
        "physical T5M must be evaluated by canonical SENS runtime: {message}"
    );
    assert!(state.invoked, "D4 APPLY must invoke the session-local Node capability");
    let value = message.parse::<f64>().expect("SENS returns exact arithmetic value 42");
    assert_eq!(value, 42.0);

    // This is the standalone host's corresponding property commit. The exact
    // physical file and exact SENS runtime are the same as in the Godot run.
    let node_x = state.node_x;
    assert_eq!(node_x, 42.0, "the explicit SENS capability itself mutates the host Node");
    println!("G1_STANDALONE=PASS value={value} node_x={node_x}");

    unsafe {
        sens_embed_eval_diagnostic_free(&mut diagnostic);
        sens_embed_session_free(session);
    }
}
