pub mod error;
pub mod fs_ops;
pub mod protocol;
pub mod shell;
pub mod workspace;

use serde_json::{json, Value};

use error::BackendError;
use protocol::parse_and_dispatch;
use workspace::Workspace;

pub const PROTOCOL_VERSION: u32 = 1;
pub const METHODS: &[&str] = &[
    "backend.info",
    "workspace.resolve",
    "fs.read",
    "fs.write",
    "fs.edit",
    "fs.list",
    "fs.search",
    "shell.run",
];

pub fn dispatch(method: &str, params: Value) -> Result<Value, BackendError> {
    match method {
        "backend.info" => Ok(backend_info()),
        "workspace.resolve" => {
            let root = required_root(&params)?;
            let workspace = Workspace::open(&root)?;
            let raw = params
                .get("path")
                .and_then(Value::as_str)
                .unwrap_or_default();
            let path = workspace.resolve(raw)?;
            Ok(json!({
                "path": path.to_string_lossy(),
                "relativePath": workspace.relative(&path),
                "exists": path.exists(),
            }))
        }
        "fs.read" => {
            let workspace = required_workspace(&params)?;
            fs_ops::read(&workspace, &params)
        }
        "fs.write" => {
            let workspace = required_workspace(&params)?;
            fs_ops::write(&workspace, &params)
        }
        "fs.edit" => {
            let workspace = required_workspace(&params)?;
            fs_ops::edit(&workspace, &params)
        }
        "fs.list" => {
            let workspace = required_workspace(&params)?;
            fs_ops::list(&workspace, &params)
        }
        "fs.search" => {
            let workspace = required_workspace(&params)?;
            fs_ops::search(&workspace, &params)
        }
        "shell.run" => {
            let workspace = required_workspace(&params)?;
            shell::run(&workspace, &params)
        }
        other => Err(BackendError::method_not_found(other)),
    }
}

fn required_root(params: &Value) -> Result<String, BackendError> {
    params
        .get("root")
        .and_then(Value::as_str)
        .map(str::to_string)
        .filter(|root| !root.trim().is_empty())
        .ok_or_else(|| BackendError::invalid_params("root is required"))
}

fn required_workspace(params: &Value) -> Result<Workspace, BackendError> {
    let root = required_root(params)?;
    Workspace::open(&root)
}

pub fn backend_info() -> Value {
    json!({
        "name": "antigravity-backend",
        "version": env!("CARGO_PKG_VERSION"),
        "protocol": PROTOCOL_VERSION,
        "platform": std::env::consts::OS,
        "arch": std::env::consts::ARCH,
        "methods": METHODS,
    })
}

pub fn handle_line(line: &str) -> Option<Value> {
    parse_and_dispatch(line, dispatch)
}

/// Runs the newline-delimited JSON-RPC server on stdin/stdout.
pub fn run_stdio_server() -> std::io::Result<()> {
    use std::io::{self, BufRead, Write};
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut writer = stdout.lock();
    for line in stdin.lock().lines() {
        let line = line?;
        if let Some(response) = handle_line(&line) {
            serde_json::to_writer(&mut writer, &response)?;
            writer.write_all(b"\n")?;
            writer.flush()?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn info_reports_protocol_and_methods() {
        let response = handle_line(r#"{"jsonrpc":"2.0","id":1,"method":"backend.info"}"#).unwrap();
        assert_eq!(response["result"]["protocol"], 1);
        assert!(response["result"]["methods"]
            .as_array()
            .unwrap()
            .contains(&json!("fs.search")));
    }

    #[test]
    fn unknown_method_is_json_rpc_error() {
        let response =
            handle_line(r#"{"jsonrpc":"2.0","id":2,"method":"nope"}"#).unwrap();
        assert_eq!(response["error"]["code"], -32601);
    }

    #[test]
    fn malformed_json_returns_parse_error() {
        let response = handle_line("{broken").unwrap();
        assert_eq!(response["error"]["code"], -32700);
    }

    #[test]
    fn fs_round_trip_through_dispatch() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().to_string_lossy().to_string();
        let write = handle_line(
            &json!({
                "jsonrpc":"2.0","id":3,"method":"fs.write",
                "params":{"root":root,"path":"a/b.txt","content":"hello\n"}
            })
            .to_string(),
        )
        .unwrap();
        assert_eq!(write["result"]["created"], true);
        let read = handle_line(
            &json!({
                "jsonrpc":"2.0","id":4,"method":"fs.read",
                "params":{"root":root,"path":"a/b.txt"}
            })
            .to_string(),
        )
        .unwrap();
        assert_eq!(read["result"]["content"], "hello\n");
    }
}
