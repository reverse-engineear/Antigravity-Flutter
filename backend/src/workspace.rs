use std::fs;
use std::path::{Component, Path, PathBuf};

use crate::error::BackendError;

/// A workspace root plus safe path resolution that cannot escape through `..`
/// or symlinks. All filesystem operations take raw user/model paths through
/// this type.
#[derive(Debug, Clone)]
pub struct Workspace {
    root: PathBuf,
    canonical_root: PathBuf,
}

impl Workspace {
    pub fn open(root: &str) -> Result<Self, BackendError> {
        let raw = root.trim();
        if raw.is_empty() {
            return Err(BackendError::invalid_params("root is required"));
        }
        let root_path = PathBuf::from(raw);
        let canonical = fs::canonicalize(&root_path)
            .map_err(|error| BackendError::not_found(format!("Workspace not found: {raw}: {error}")))?;
        if !canonical.is_dir() {
            return Err(BackendError::invalid_params(format!(
                "Workspace is not a directory: {raw}"
            )));
        }
        Ok(Self {
            root: root_path,
            canonical_root: canonical,
        })
    }

    pub fn root(&self) -> &Path {
        &self.canonical_root
    }

    pub fn display_root(&self) -> &Path {
        &self.root
    }

    pub fn resolve(&self, raw: &str) -> Result<PathBuf, BackendError> {
        if raw.contains('\0') {
            return Err(BackendError::invalid_params("Path contains a NUL byte"));
        }
        let raw_path = Path::new(raw);
        if raw.trim().is_empty() {
            return Ok(self.canonical_root.clone());
        }
        let candidate = if raw_path.is_absolute() {
            normalize_lexical(raw_path)
        } else {
            normalize_lexical(&self.canonical_root.join(raw_path))
        };

        // Canonicalize the nearest existing ancestor so a symlink inside the
        // workspace cannot point outside of it.
        let mut existing = candidate.as_path();
        let mut suffix: Vec<std::ffi::OsString> = Vec::new();
        while !existing.exists() {
            match existing.file_name() {
                Some(name) => {
                    suffix.push(name.to_os_string());
                    match existing.parent() {
                        Some(parent) => existing = parent,
                        None => break,
                    }
                }
                None => break,
            }
        }
        let canon_existing = fs::canonicalize(existing).unwrap_or_else(|_| existing.to_path_buf());
        let mut resolved = canon_existing;
        for part in suffix.iter().rev() {
            resolved.push(part);
        }
        if !self.is_inside(&resolved) {
            return Err(BackendError::outside_workspace(format!(
                "Path escapes the workspace: {raw}"
            )));
        }
        Ok(resolved)
    }

    pub fn relative(&self, path: &Path) -> String {
        let rel = path.strip_prefix(&self.canonical_root).unwrap_or(path);
        rel.to_string_lossy().replace('\\', "/")
    }

    pub fn is_inside(&self, path: &Path) -> bool {
        let root = path_key(&self.canonical_root);
        let candidate = path_key(path);
        candidate == root || candidate.starts_with(&format!("{root}/"))
    }
}

fn normalize_lexical(path: &Path) -> PathBuf {
    let mut prefix = None;
    let mut has_root = false;
    let mut parts: Vec<std::ffi::OsString> = Vec::new();
    for component in path.components() {
        match component {
            Component::Prefix(p) => prefix = Some(p.as_os_str().to_os_string()),
            Component::RootDir => has_root = true,
            Component::CurDir => {}
            Component::ParentDir => {
                parts.pop();
            }
            Component::Normal(part) => parts.push(part.to_os_string()),
        }
    }
    let mut out = PathBuf::new();
    if let Some(p) = prefix {
        out.push(p);
    }
    if has_root {
        out.push(std::path::MAIN_SEPARATOR.to_string());
    }
    for part in parts {
        out.push(part);
    }
    out
}

fn path_key(path: &Path) -> String {
    let mut key = path.to_string_lossy().replace('\\', "/");
    if let Some(stripped) = key.strip_prefix("//?/") {
        key = stripped.to_string();
    }
    while key.len() > 1 && key.ends_with('/') {
        key.pop();
    }
    if cfg!(windows) {
        key.to_lowercase()
    } else {
        key
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_parent_escape() {
        let dir = tempfile::tempdir().unwrap();
        let workspace = Workspace::open(dir.path().to_str().unwrap()).unwrap();
        let error = workspace.resolve("../outside.txt").unwrap_err();
        assert_eq!(error.kind, "outside_workspace");
        assert!(workspace.resolve("src/main.rs").is_ok());
    }

    #[test]
    fn normalizes_paths_inside_root() {
        let dir = tempfile::tempdir().unwrap();
        let workspace = Workspace::open(dir.path().to_str().unwrap()).unwrap();
        let resolved = workspace.resolve("a/../b/c.txt").unwrap();
        assert!(resolved.ends_with(Path::new("b").join("c.txt")));
    }
}
