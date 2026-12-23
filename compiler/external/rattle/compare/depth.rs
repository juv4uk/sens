// Порівняння Rattle і Rust на одному джерелі. Алгоритм перенесено з
// `check_ast_depth` нашого компілятора (compiler/src/depth.rs): перевірка
// глибини дерева явним стеком, без рекурсії.

const MAX_NESTING_DEPTH: usize = 256;

enum Expr {
    Atom(u64),
    List(Vec<Expr>),
}

/// `Ok` з найбільшою глибиною або `Err` з першою забороненою.
fn check_depth(roots: &[Expr]) -> Result<usize, usize> {
    let mut pending: Vec<(&Expr, usize)> = Vec::new();
    for expr in roots {
        pending.push((expr, 0));
    }
    let mut deepest: usize = 0;
    while let Some((expr, depth)) = pending.pop() {
        if depth > MAX_NESTING_DEPTH {
            return Err(depth);
        }
        if depth > deepest {
            deepest = depth;
        }
        if let Expr::List(items) = expr {
            for item in items {
                pending.push((item, depth + 1));
            }
        }
    }
    Ok(deepest)
}

fn tree(depth: usize, width: usize) -> Expr {
    if depth == 0 {
        return Expr::Atom(1);
    }
    let mut items: Vec<Expr> = Vec::new();
    for _ in 0..width {
        items.push(tree(depth - 1, width));
    }
    Expr::List(items)
}

fn chain(length: usize) -> Expr {
    let mut expr = Expr::Atom(1);
    for _ in 0..length {
        let mut items: Vec<Expr> = Vec::new();
        items.push(expr);
        expr = Expr::List(items);
    }
    expr
}

fn report(name: &str, result: Result<usize, usize>) {
    match result {
        Ok(depth) => println!("{name}: ok, depth {depth}"),
        Err(depth) => println!("{name}: rejected at {depth}"),
    }
}

fn main() {
    let mut wide: Vec<Expr> = Vec::new();
    wide.push(tree(9, 4));
    let mut limit: Vec<Expr> = Vec::new();
    limit.push(chain(256));
    let mut over: Vec<Expr> = Vec::new();
    over.push(chain(300));

    report("limit", check_depth(&limit));
    report("over", check_depth(&over));

    // Кількість прогонів залежить від аргументів, щоб її не обчислили під час компіляції.
    let rounds = 100 * std::env::args().count();
    let mut total: usize = 0;
    for _ in 0..rounds {
        match check_depth(&wide) {
            Ok(depth) => total += depth,
            Err(depth) => total += depth,
        }
    }
    println!("rounds {rounds}, total {total}");
}
