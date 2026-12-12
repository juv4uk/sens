//! Межа глибини нехвостової рекурсії оцінювача: типова 1024 лишається
//! названою помилкою, а `with_max_eval_depth` дозволяє глибше, коли
//! викликач дав оцінювачу потік із достатнім стеком.

use sens::Session;

/// Нехвостове копіювання списку з `n` елементів: `(сполучити (перше л) (г (решта л)))`.
/// Глибина рекурсії дорівнює `n`; результат — чи перший елемент копії збігається з `а`.
fn nontail_program(n: usize) -> String {
    let items = vec!["а"; n].join(" ");
    format!(
        "(визначити г (функція (л) (за-умовою ((порожній? л) (як-є ())) \
         (так (сполучити (перше л) (г (решта л))))))) \
         (однакові? (перше (г (як-є ({items})))) (як-є а))"
    )
}

fn run_on_big_stack<T: Send + 'static>(f: impl FnOnce() -> T + Send + 'static) -> T {
    std::thread::Builder::new()
        .stack_size(256 * 1024 * 1024)
        .spawn(f)
        .expect("потік з великим стеком")
        .join()
        .expect("потік не мав панікувати")
}

#[test]
fn default_limit_still_reports_a_named_error_instead_of_crashing() {
    let result = run_on_big_stack(|| {
        let mut session = Session::default();
        
        sens::eval_program(&nontail_program(10_000), &mut session).map(|r| r.value.to_string())
    });
    assert!(
        result.is_err(),
        "типова межа 1024 мусить відхилити глибину 10 000, а не пройти: {result:?}"
    );
}

#[test]
fn shallow_recursion_still_passes_under_the_default_limit() {
    let result = run_on_big_stack(|| {
        let mut session = Session::default();
        
        sens::eval_program(&nontail_program(500), &mut session).map(|r| r.value.to_string())
    });
    assert_eq!(result.expect("глибина 500 у межах 1024"), "так");
}

#[test]
fn raised_limit_allows_deep_recursion_on_a_big_stack() {
    let result = run_on_big_stack(|| {
        let mut session = Session::default();
        
        session.environment = session.environment.with_max_eval_depth(30_000);
        sens::eval_program(&nontail_program(10_000), &mut session).map(|r| r.value.to_string())
    });
    assert_eq!(result.expect("глибина 10 000 за піднятої межі"), "так");
}

#[test]
fn raised_limit_is_still_a_limit() {
    let result = run_on_big_stack(|| {
        let mut session = Session::default();
        
        session.environment = session.environment.with_max_eval_depth(2_000);
        sens::eval_program(&nontail_program(5_000), &mut session).map(|r| r.value.to_string())
    });
    assert!(result.is_err(), "межа 2000 мусить відхилити глибину 5000: {result:?}");
}
