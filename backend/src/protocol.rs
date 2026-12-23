use serde::Deserialize;
use serde_json::{json, Value};

use crate::error::BackendError;

#[derive(Debug, Deserialize)]
pub struct RpcRequest {
    pub jsonrpc: Option<String>,
    pub id: Option<Value>,
    pub method: String,
    #[serde(default)]
    pub params: Value,
}

pub fn success_response(id: Option<Value>, result: Value) -> Value {
    json!({
        "jsonrpc": "2.0",
        "id": id.unwrap_or(Value::Null),
        "result": result,
    })
}

pub fn error_response(id: Option<Value>, error: &BackendError) -> Value {
    json!({
        "jsonrpc": "2.0",
        "id": id.unwrap_or(Value::Null),
        "error": error.to_json(),
    })
}

/// Parses one JSON-RPC line. Returns a response value to write back.
pub fn parse_and_dispatch<F>(line: &str, dispatch: F) -> Option<Value>
where
    F: FnOnce(&str, Value) -> Result<Value, BackendError>,
{
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return None;
    }
    let request: RpcRequest = match serde_json::from_str(trimmed) {
        Ok(request) => request,
        Err(error) => {
            return Some(error_response(
                None,
                &BackendError::new(-32700, "parse_error", error.to_string()),
            ));
        }
    };
    if let Some(version) = request.jsonrpc.as_deref() {
        if version != "2.0" {
            return Some(error_response(
                request.id,
                &BackendError::new(-32600, "invalid_request", "jsonrpc must be 2.0"),
            ));
        }
    }
    Some(match dispatch(&request.method, request.params) {
        Ok(result) => success_response(request.id, result),
        Err(error) => error_response(request.id, &error),
    })
}
