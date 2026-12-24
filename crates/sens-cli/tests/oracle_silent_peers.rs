// SPDX-License-Identifier: LicenseRef-VOLNOSTI
//! Мовчазні гості не мають права зачинити сервер для того, хто прийшов із запитом.

use std::io::{BufRead, BufReader, Read, Write};
use std::net::TcpStream;
use std::process::{Child, Command, Stdio};
use std::sync::mpsc;
use std::thread;
use std::time::Duration;

const REQUEST: &[u8] = b"(request (id 1) (op contract-version))\n";

struct Server(Child, u16);
impl Drop for Server {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn start() -> Server {
    let mut child = Command::new(env!("CARGO_BIN_EXE_sens"))
        .args(["--tcp=0", "--protocol=sexpr"])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .expect("сервер запускається");
    let stderr = child.stderr.take().expect("stderr");
    let (send, receive) = mpsc::channel();
    // Журнал читаємо до кінця: закритий stderr сам звалив би сервер.
    thread::spawn(move || {
        for line in BufReader::new(stderr).lines().map_while(Result::ok) {
            if let Some((_, port)) = line.split_once("listening on 127.0.0.1:") {
                let _ = send.send(port.trim().parse::<u16>().expect("порт"));
            }
        }
    });
    let mut server = Server(child, 0);
    server.1 = receive
        .recv_timeout(Duration::from_secs(20))
        .expect("сервер назвав порт");
    server
}

fn connect(server: &Server) -> TcpStream {
    let stream = TcpStream::connect(("127.0.0.1", server.1)).expect("з'єднання");
    stream
        .set_read_timeout(Some(Duration::from_secs(20)))
        .expect("час читання");
    stream
}

fn ask(stream: &mut TcpStream) -> String {
    if stream.write_all(REQUEST).is_err() {
        return String::new();
    }
    let mut line = String::new();
    let _ = BufReader::new(stream).read_line(&mut line);
    line
}

#[test]
fn silent_peers_yield_their_place_to_a_real_request() {
    let server = start();
    let mut silent: Vec<TcpStream> = (0..8)
        .map(|_| {
            let mut stream = connect(&server);
            stream.write_all(b"(").expect("один знак");
            stream
        })
        .collect();
    // Мовчуни мусять завантажитися й перейти межу мовчання.
    thread::sleep(Duration::from_secs(6));

    let answer = ask(&mut connect(&server));
    assert!(
        answer.contains("(status ok)"),
        "справжній гість: {answer:?}"
    );

    // Поступився рівно один; решту не чіпали без потреби.
    let mut closed = 0;
    for stream in &mut silent {
        stream
            .set_read_timeout(Some(Duration::from_millis(100)))
            .expect("час читання");
        match stream.read(&mut [0_u8; 256]) {
            Err(error)
                if matches!(
                    error.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                ) => {}
            _ => closed += 1,
        }
    }
    assert_eq!(closed, 1, "мовчунів закрито");
}
