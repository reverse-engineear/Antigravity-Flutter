use std::fs;

use globset::{Glob, GlobSetBuilder};
use serde_json::{json, Value};
use walkdir::WalkDir;

use crate::error::BackendError;
use crate::workspace::Workspace;

const MAX_READ_BYTES: usize = 2 * 1024 * 1024;
const MAX_SEARCH_FILE_BYTES: u64 = 2 * 1024 * 1024;
const SKIPPED_DIRS: &[&str] = &[
    ".git",
    ".antigravity",
    "node_modules",
    "build",
    ".dart_tool",
    "target",
    ".gradle",
    ".idea",
    ".vscode",
    "__pycache__",
    "dist",
    "coverage",
];

fn require_string(params: &Value, name: &str) -> Result<String, BackendError> {
    params
        .get(name)
        .and_then(Value::as_str)
        .map(str::to_string)
        .ok_or_else(|| BackendError::invalid_params(format!("{name} is required")))
}

fn optional_string(params: &Value, name: &str) -> Option<String> {
    params
        .get(name)
        .and_then(Value::as_str)
        .map(str::to_string)
}

fn optional_bool(params: &Value, name: &str, default: bool) -> bool {
    params.get(name).and_then(Value::as_bool).unwrap_or(default)
}

fn optional_usize(params: &Value, name: &str, default: usize) -> usize {
    params
        .get(name)
        .and_then(Value::as_u64)
        .map(|value| value as usize)
        .unwrap_or(default)
}

pub fn read(workspace: &Workspace, params: &Value) -> Result<Value, BackendError> {
    let raw = require_string(params, "path")?;
    let path = workspace.resolve(&raw)?;
    if !path.exists() {
        return Err(BackendError::not_found(format!("File not found: {raw}")));
    }
    if path.is_dir() {
        return Err(BackendError::invalid_params(format!("{raw} is a directory")));
    }
    let max_bytes = optional_usize(params, "maxBytes", MAX_READ_BYTES);
    let offset = optional_usize(params, "offset", 0);
    let bytes = fs::read(&path)?;
    let total = bytes.len();
    let slice = if offset >= total { &[][..] } else { &bytes[offset..total.min(offset + max_bytes + 1)] };
    let truncated = slice.len() > max_bytes || offset > 0 && offset + max_bytes < total;
    let text = String::from_utf8_lossy(&slice[..slice.len().min(max_bytes)]).to_string();
    let binary = text.contains('\0');
    Ok(json!({
        "path": path.to_string_lossy(),
        "relativePath": workspace.relative(&path),
        "content": if binary { "" } else { text.as_str() },
        "bytes": total,
        "isBinary": binary,
        "truncated": truncated,
    }))
}

pub fn write(workspace: &Workspace, params: &Value) -> Result<Value, BackendError> {
    let raw = require_string(params, "path")?;
    let content = require_string(params, "content")?;
    let path = workspace.resolve(&raw)?;
    if path.is_dir() {
        return Err(BackendError::invalid_params(format!("{raw} is a directory")));
    }
    let created = !path.exists();
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    fs::write(&path, content.as_bytes())?;
    Ok(json!({
        "path": path.to_string_lossy(),
        "relativePath": workspace.relative(&path),
        "created": created,
        "bytes": content.len(),
    }))
}

pub fn edit(workspace: &Workspace, params: &Value) -> Result<Value, BackendError> {
    let raw = require_string(params, "path")?;
    let old_text = require_string(params, "oldText")?;
    let new_text = require_string(params, "newText")?;
    let replace_all = optional_bool(params, "replaceAll", false);
    if old_text.is_empty() {
        return Err(BackendError::invalid_params("oldText must not be empty"));
    }
    let path = workspace.resolve(&raw)?;
    if !path.exists() {
        return Err(BackendError::not_found(format!("File not found: {raw}")));
    }
    let before = fs::read_to_string(&path)?;
    if !before.contains(&old_text) {
        return Err(BackendError::not_found(format!(
            "oldText was not found in {raw}"
        )));
    }
    let (after, count) = if replace_all {
        let count = before.matches(&old_text).count();
        (before.replace(&old_text, &new_text), count)
    } else {
        (before.replacen(&old_text, &new_text, 1), 1)
    };
    fs::write(&path, after.as_bytes())?;
    Ok(json!({
        "path": path.to_string_lossy(),
        "relativePath": workspace.relative(&path),
        "changed": true,
        "replacements": count,
        "diff": unified_diff(&before, &after, raw.trim()),
    }))
}

pub fn list(workspace: &Workspace, params: &Value) -> Result<Value, BackendError> {
    let raw = optional_string(params, "path").unwrap_or_default();
    let path = workspace.resolve(&raw)?;
    if !path.exists() {
        return Err(BackendError::not_found(format!("Directory not found: {raw}")));
    }
    if !path.is_dir() {
        return Err(BackendError::invalid_params(format!("{raw} is not a directory")));
    }
    let limit = optional_usize(params, "limit", 500);
    let mut entries = Vec::new();
    for entry in fs::read_dir(&path)? {
        let entry = entry?;
        let metadata = entry.metadata()?;
        entries.push((
            metadata.is_dir(),
            entry.file_name().to_string_lossy().to_string(),
            entry.path(),
            metadata.len(),
        ));
    }
    entries.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.to_lowercase().cmp(&b.1.to_lowercase())));
    let total = entries.len();
    let truncated = total > limit;
    let items: Vec<Value> = entries
        .into_iter()
        .take(limit)
        .map(|(is_dir, name, path, size)| {
            json!({
                "name": name,
                "path": workspace.relative(&path),
                "isDir": is_dir,
                "size": if is_dir { 0 } else { size },
            })
        })
        .collect();
    Ok(json!({
        "path": workspace.relative(&path),
        "entries": items,
        "total": total,
        "truncated": truncated,
    }))
}

pub fn search(workspace: &Workspace, params: &Value) -> Result<Value, BackendError> {
    let query = require_string(params, "query")?;
    if query.is_empty() {
        return Err(BackendError::invalid_params("query is required"));
    }
    let use_regex = optional_bool(params, "regex", false);
    let case_sensitive = optional_bool(params, "caseSensitive", false);
    let max_results = optional_usize(params, "maxResults", 200).max(1);
    let mut pattern = if use_regex {
        query.clone()
    } else {
        regex::escape(&query)
    };
    if !case_sensitive {
        pattern = format!("(?i){pattern}");
    }
    let matcher = regex::Regex::new(&pattern)
        .map_err(|error| BackendError::invalid_params(format!("Invalid search query: {error}")))?;

    let mut include_builder = GlobSetBuilder::new();
    let mut has_include = false;
    if let Some(includes) = params.get("include").and_then(Value::as_array) {
        for value in includes {
            if let Some(glob) = value.as_str() {
                include_builder.add(
                    Glob::new(glob)
                        .map_err(|error| BackendError::invalid_params(error.to_string()))?,
                );
                has_include = true;
            }
        }
    }
    let include_set = if has_include {
        Some(include_builder.build().map_err(|error| BackendError::internal(error.to_string()))?)
    } else {
        None
    };

    let sub_path = optional_string(params, "path").unwrap_or_default();
    let search_root = workspace.resolve(&sub_path)?;
    if !search_root.exists() {
        return Err(BackendError::not_found(format!(
            "Search path not found: {sub_path}"
        )));
    }

    let mut matches = Vec::new();
    let mut truncated = false;
    'walk: for entry in WalkDir::new(&search_root)
        .follow_links(false)
        .into_iter()
        .filter_entry(|entry| {
            if !entry.file_type().is_dir() {
                return true;
            }
            let name = entry.file_name().to_string_lossy().to_ascii_lowercase();
            if SKIPPED_DIRS.iter().any(|skip| *skip == name) {
                return false;
            }
            let _ = (workspace, name);
            true
        })
    {
        let entry = match entry {
            Ok(entry) => entry,
            Err(_) => continue,
        };
        if !entry.file_type().is_file() {
            continue;
        }
        let path = entry.path();
        let relative = workspace.relative(path);
        if let Some(set) = &include_set {
            if !set.is_match(&relative) && !set.is_match(path.file_name().unwrap_or_default()) {
                continue;
            }
        }
        let metadata = match entry.metadata() {
            Ok(metadata) => metadata,
            Err(_) => continue,
        };
        if metadata.len() > MAX_SEARCH_FILE_BYTES {
            continue;
        }
        let bytes = match fs::read(path) {
            Ok(bytes) => bytes,
            Err(_) => continue,
        };
        if bytes.iter().take(8192).any(|byte| *byte == 0) {
            continue;
        }
        let text = String::from_utf8_lossy(&bytes);
        for (line_index, line) in text.lines().enumerate() {
            if let Some(found) = matcher.find(line) {
                let column = line[..found.start()].chars().count() + 1;
                let preview: String = line.trim().chars().take(240).collect();
                matches.push(json!({
                    "path": relative,
                    "line": line_index + 1,
                    "column": column,
                    "preview": preview,
                }));
                if matches.len() >= max_results {
                    truncated = true;
                    break 'walk;
                }
            }
        }
    }
    Ok(json!({
        "matches": matches,
        "truncated": truncated,
        "count": matches.len(),
    }))
}

/// Minimal line diff matching the Flutter clone's tool-card style.
pub fn unified_diff(before: &str, after: &str, label: &str) -> String {
    if before == after {
        return String::new();
    }
    let old_lines: Vec<&str> = before.split('\n').collect();
    let new_lines: Vec<&str> = after.split('\n').collect();
    let mut prefix = 0;
    while prefix < old_lines.len() && prefix < new_lines.len() && old_lines[prefix] == new_lines[prefix] {
        prefix += 1;
    }
    let mut suffix = 0;
    while suffix < old_lines.len() - prefix
        && suffix < new_lines.len() - prefix
        && old_lines[old_lines.len() - 1 - suffix] == new_lines[new_lines.len() - 1 - suffix]
    {
        suffix += 1;
    }
    let context = 3usize;
    let old_changed = old_lines.len() - prefix - suffix;
    let new_changed = new_lines.len() - prefix - suffix;
    let lead = prefix.min(context);
    let trail = suffix.min(context);
    let old_start = prefix - lead;
    let new_start = prefix - lead;
    let old_count = lead + old_changed + trail;
    let new_count = lead + new_changed + trail;
    let mut out = String::new();
    out.push_str(&format!("--- a/{label}\n+++ b/{label}\n"));
    out.push_str(&format!(
        "@@ -{},{} +{},{} @@\n",
        old_start + 1,
        old_count,
        new_start + 1,
        new_count
    ));
    for index in 0..lead {
        out.push_str(&format!("  {}\n", old_lines[prefix - lead + index]));
    }
    for index in 0..old_changed {
        out.push_str(&format!("- {}\n", old_lines[prefix + index]));
    }
    for index in 0..new_changed {
        out.push_str(&format!("+ {}\n", new_lines[prefix + index]));
    }
    for index in 0..trail {
        out.push_str(&format!("  {}\n", old_lines[old_lines.len() - suffix + index]));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn writes_reads_and_edits_inside_workspace() {
        let dir = tempfile::tempdir().unwrap();
        let workspace = Workspace::open(dir.path().to_str().unwrap()).unwrap();
        let written = write(
            &workspace,
            &json!({ "path": "src/hello.txt", "content": "hello\nworld\n" }),
        )
        .unwrap();
        assert_eq!(written["created"], true);
        let read_back = read(&workspace, &json!({ "path": "src/hello.txt" })).unwrap();
        assert_eq!(read_back["content"], "hello\nworld\n");
        let edited = edit(
            &workspace,
            &json!({
                "path": "src/hello.txt",
                "oldText": "world",
                "newText": "rust"
            }),
        )
        .unwrap();
        assert_eq!(edited["replacements"], 1);
        assert!(edited["diff"].as_str().unwrap().contains("+ rust"));
    }

    #[test]
    fn search_finds_regex_and_skips_ignored_dirs() {
        let dir = tempfile::tempdir().unwrap();
        fs::create_dir_all(dir.path().join("src")).unwrap();
        fs::create_dir_all(dir.path().join(".git")).unwrap();
        fs::write(dir.path().join("src/a.dart"), "void main() {}\n// TODO fix\n").unwrap();
        fs::write(dir.path().join(".git/ignored.txt"), "TODO hidden\n").unwrap();
        let workspace = Workspace::open(dir.path().to_str().unwrap()).unwrap();
        let result = search(&workspace, &json!({ "query": "TODO" })).unwrap();
        let matches = result["matches"].as_array().unwrap();
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0]["path"], "src/a.dart");
        assert_eq!(matches[0]["line"], 2);
    }

    #[test]
    fn rejects_paths_outside_workspace() {
        let dir = tempfile::tempdir().unwrap();
        let workspace = Workspace::open(dir.path().to_str().unwrap()).unwrap();
        let error = read(&workspace, &json!({ "path": "../../secret.txt" })).unwrap_err();
        assert!(matches!(error.kind, "outside_workspace" | "not_found"));
    }

    #[test]
    fn diff_reports_added_and_removed_lines() {
        let diff = unified_diff("old line\n", "new line\nextra\n", "a.txt");
        assert!(diff.contains("- old line"));
        assert!(diff.contains("+ new line"));
        assert!(diff.contains("+ extra"));
    }
}
