#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

use antigravity_backend::run_stdio_server;

fn main() {
    if std::env::args().any(|arg| arg == "--version" || arg == "-V") {
        println!("antigravity-backend {}", env!("CARGO_PKG_VERSION"));
        return;
    }
    if std::env::args().any(|arg| arg == "--info") {
        println!(
            "{}",
            serde_json::to_string_pretty(&antigravity_backend::backend_info())
                .unwrap_or_else(|_| "{}".to_string())
        );
        return;
    }
    if let Err(error) = run_stdio_server() {
        eprintln!("antigravity-backend: {error}");
        std::process::exit(1);
    }
}
