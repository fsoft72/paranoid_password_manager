//! Single-instance guard.
//!
//! The first process binds a loopback TCP port and keeps listening on it. A
//! second launch finds the port taken, asks the running instance to show its
//! window and exits. The port only carries a "show window" request: no data
//! and no secrets travel over it.

use std::io::{BufRead, BufReader, Write};
use std::net::{Ipv4Addr, SocketAddr, TcpListener, TcpStream};
use std::sync::Arc;
use std::time::Duration;

const PORT: u16 = 47_615;
const REQUEST: &str = "PARANOID-SHOW";
const REPLY: &str = "PARANOID-OK";
const IO_TIMEOUT: Duration = Duration::from_secs(2);

/// Outcome of the single-instance check at startup.
pub enum Instance {
    /// This process is the only one: keep the listener and serve show requests.
    Primary(TcpListener),
    /// Another instance answered and was asked to show its window: exit now.
    Existing,
    /// The port is unusable (taken by something else): run without the guard.
    Unguarded,
}

/// Binds the instance port, or asks the running instance to show its window.
pub fn acquire() -> Instance {
    let addr = SocketAddr::from((Ipv4Addr::LOCALHOST, PORT));
    match TcpListener::bind(addr) {
        Ok(listener) => Instance::Primary(listener),
        Err(_) if request_show(addr) => Instance::Existing,
        Err(e) => {
            eprintln!("single-instance guard disabled, port {PORT} unavailable: {e}");
            Instance::Unguarded
        }
    }
}

/// Sends the show request; true only when a Paranoid instance acknowledged it.
fn request_show(addr: SocketAddr) -> bool {
    let Ok(mut stream) = TcpStream::connect_timeout(&addr, IO_TIMEOUT) else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(IO_TIMEOUT));
    let _ = stream.set_write_timeout(Some(IO_TIMEOUT));
    if writeln!(stream, "{REQUEST}").is_err() {
        return false;
    }
    let mut reply = String::new();
    BufReader::new(stream).read_line(&mut reply).is_ok() && reply.trim() == REPLY
}

/// Serves show requests on a background thread, calling `show` for each one.
pub fn serve(listener: TcpListener, show: Arc<dyn Fn() + Send + Sync>) {
    std::thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            handle(stream, &show);
        }
    });
}

/// Reads one request and, if valid, acknowledges it and shows the window.
fn handle(mut stream: TcpStream, show: &Arc<dyn Fn() + Send + Sync>) {
    let _ = stream.set_read_timeout(Some(IO_TIMEOUT));
    let _ = stream.set_write_timeout(Some(IO_TIMEOUT));
    let Ok(clone) = stream.try_clone() else {
        return;
    };
    let mut line = String::new();
    if BufReader::new(clone).read_line(&mut line).is_err() || line.trim() != REQUEST {
        return;
    }
    let _ = writeln!(stream, "{REPLY}");
    show();
}
