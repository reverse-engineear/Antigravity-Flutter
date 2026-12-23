use serde_json::{json, Value};

#[derive(Debug, Clone, thiserror::Error)]
#[error("{message}")]
pub struct BackendError {
    pub code: i32,
    pub kind: &'static str,
    pub message: String,
    pub data: Option<Value>,
}

impl BackendError {
    pub fn new(code: i32, kind: &'static str, message: impl Into<String>) -> Self {
        Self {
            code,
            kind,
            message: message.into(),
            data: None,
        }
    }

    pub fn invalid_params(message: impl Into<String>) -> Self {
        Self::new(-32602, "invalid_params", message)
    }

    pub fn method_not_found(method: &str) -> Self {
        Self::new(-32601, "method_not_found", format!("Method not found: {method}"))
    }

    pub fn outside_workspace(message: impl Into<String>) -> Self {
        Self::new(-32001, "outside_workspace", message)
    }

    pub fn not_found(message: impl Into<String>) -> Self {
        Self::new(-32002, "not_found", message)
    }

    pub fn io(message: impl Into<String>) -> Self {
        Self::new(-32003, "io_error", message)
    }

    pub fn internal(message: impl Into<String>) -> Self {
        Self::new(-32603, "internal_error", message)
    }

    pub fn to_json(&self) -> Value {
        json!({
            "code": self.code,
            "message": self.message,
            "data": self.data.clone().unwrap_or_else(|| json!({ "kind": self.kind })),
        })
    }
}

impl From<std::io::Error> for BackendError {
    fn from(error: std::io::Error) -> Self {
        Self::io(error.to_string())
    }
}
