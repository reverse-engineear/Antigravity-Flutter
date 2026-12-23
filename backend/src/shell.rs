use std::collections::HashMap;
use std::io::Read;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use serde_json::{json, Value};

use crate::error::BackendError;
use crate::workspace::Workspace;

const MAX_OUTPUT_BYTES: usize = 1024 * 1024;

fn build_shell_command(command: &str, shell: Option<&str>) -> Result<Command, BackendError> {
    let lower = shell.unwrap_or("").to_ascii_lowercase();
    #[cfg(windows)]
    {
        if lower == "powershell" || lower == "pwsh" {
            let mut process = Command::new("powershell.exe");
            process.args(["-NoLogo", "-NoProfile", "-Command", command]);
            return Ok(process);
        }
        if lower == "bash" || lower == "sh" || lower == "wsl" {
            let mut process = Command::new("bash.exe");
            process.args(["-lc", command]);
            return Ok(process);
        }
        let mut process = Command::new("cmd.exe");
        process.args(["/D", "/S", "/C", command]);
        Ok(process)
    }
    #[cfg(not(windows))]
    {
        let _ = lower;
        let mut process = Command::new("/bin/sh");
        process.args(["-c", command]);
        Ok(process)
    }
}

fn clip_output(mut bytes: Vec<u8>) -> (String, bool) {
    let truncated = bytes.len() > MAX_OUTPUT_BYTES;
    if truncated {
        bytes.truncate(MAX_OUTPUT_BYTES);
    }
    (String::from_utf8_lossy(&bytes).to_string(), truncated)
}

fn read_pipe<R: Read + Send + 'static>(mut pipe: R) -> thread::JoinHandle<Vec<u8>> {
    thread::spawn(move || {
        let mut buffer = Vec::new();
        let _ = pipe.read_to_end(&mut buffer);
        buffer
    })
}

fn kill_tree(pid: u32) {
    #[cfg(windows)]
    {
        let _ = Command::new("taskkill")
            .args(["/PID", &pid.to_string(), "/T", "/F"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
    #[cfg(not(windows))]
    {
        let _ = Command::new("kill")
            .args(["-KILL", &format!("-{pid}")])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
}

pub fn run(workspace: &Workspace, params: &Value) -> Result<Value, BackendError> {
    let command = params
        .get("command")
        .and_then(Value::as_str)
        .ok_or_else(|| BackendError::invalid_params("command is required"))?
        .to_string();
    let cwd_raw = params
        .get("cwd")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let cwd = workspace.resolve(cwd_raw)?;
    if !cwd.is_dir() {
        return Err(BackendError::invalid_params(format!(
            "Working directory does not exist: {cwd_raw}"
        )));
    }
    let timeout_ms = params
        .get("timeoutMs")
        .and_then(Value::as_u64)
        .unwrap_or(120_000)
        .clamp(1_000, 600_000);
    let shell = params.get("shell").and_then(Value::as_str);

    let mut process = build_shell_command(&command, shell)?;
    process
        .current_dir(&cwd)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    if let Some(envs) = params.get("env").and_then(Value::as_object) {
        for (key, value) in envs {
            if let Some(text) = value.as_str() {
                process.env(key, text);
            }
        }
    }
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt;
        process.process_group(0);
    }

    let started = Instant::now();
    let mut child = process
        .spawn()
        .map_err(|error| BackendError::io(format!("Could not start command: {error}")))?;
    let stdout = child.stdout.take();
    let stderr = child.stderr.take();
    let stdout_handle = stdout.map(|pipe| read_pipe(pipe));
    let stderr_handle = stderr.map(|pipe| read_pipe(pipe));

    let deadline = started + Duration::from_millis(timeout_ms);
    let mut timed_out = false;
    let status = loop {
        match child.try_wait()? {
            Some(status) => break Some(status),
            None => {
                if Instant::now() >= deadline {
                    timed_out = true;
                    kill_tree(child.id());
                    let _ = child.kill();
                    break child.wait().ok();
                }
                thread::sleep(Duration::from_millis(15));
            }
        }
    };

    let stdout_bytes = stdout_handle
        .and_then(|handle| handle.join().ok())
        .unwrap_or_default();
    let stderr_bytes = stderr_handle
        .and_then(|handle| handle.join().ok())
        .unwrap_or_default();
    let (stdout_text, stdout_truncated) = clip_output(stdout_bytes);
    let (stderr_text, stderr_truncated) = clip_output(stderr_bytes);
    let exit_code = status.and_then(|status| status.code());

    Ok(json!({
        "exitCode": exit_code,
        "stdout": stdout_text,
        "stderr": stderr_text,
        "durationMs": started.elapsed().as_millis() as u64,
        "timedOut": timed_out,
        "truncated": stdout_truncated || stderr_truncated,
        "cwd": cwd.to_string_lossy(),
    }))
}

pub fn env_map(params: &Value) -> HashMap<String, String> {
    params
        .get("env")
        .and_then(Value::as_object)
        .map(|map| {
            map.iter()
                .filter_map(|(key, value)| value.as_str().map(|text| (key.clone(), text.to_string())))
                .collect()
        })
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn runs_command_and_captures_output() {
        let dir = tempfile::tempdir().unwrap();
        let workspace = Workspace::open(dir.path().to_str().unwrap()).unwrap();
        let command = if cfg!(windows) { "echo hello-rust" } else { "echo hello-rust" };
        let result = run(&workspace, &json!({ "command": command })).unwrap();
        assert_eq!(result["exitCode"], 0);
        assert!(result["stdout"].as_str().unwrap().contains("hello-rust"));
        assert_eq!(result["timedOut"], false);
    }

    #[test]
    fn reports_non_zero_exit_and_timeout() {
        let dir = tempfile::tempdir().unwrap();
        let workspace = Workspace::open(dir.path().to_str().unwrap()).unwrap();
        let exit_cmd = if cfg!(windows) { "exit /b 7" } else { "exit 7" };
        let result = run(&workspace, &json!({ "command": exit_cmd })).unwrap();
        assert_eq!(result["exitCode"], 7);

        let sleep_cmd = if cfg!(windows) { "ping -n 6 127.0.0.1 >nul" } else { "sleep 5" };
        let timed = run(&workspace, &json!({ "command": sleep_cmd, "timeoutMs": 1000 })).unwrap();
        assert_eq!(timed["timedOut"], true);
    }
}
