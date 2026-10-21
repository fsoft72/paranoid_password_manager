use crate::migrate::tie_break_hash;
use crate::model::{Tombstone, TombstoneType, VaultEntry};
use std::collections::HashMap;

/// Union of tombstones, deduplicated by `(type, id)` keeping the latest `deletedAt`.
pub fn merge_tombstones(local: &[Tombstone], remote: &[Tombstone]) -> Vec<Tombstone> {
    let mut order: Vec<(String, String)> = Vec::new();
    let mut map: HashMap<(String, String), Tombstone> = HashMap::new();
    for t in local.iter().chain(remote) {
        let key = (t.kind.clone(), t.id.clone());
        match map.get(&key) {
            Some(existing) if existing.deleted_at >= t.deleted_at => {}
            Some(_) => {
                map.insert(key, t.clone());
            }
            None => {
                order.push(key.clone());
                map.insert(key, t.clone());
            }
        }
    }
    order.into_iter().map(|k| map.remove(&k).unwrap()).collect()
}

/// Merges two lists by id: the newest `lastModified` wins (ties -> local);
/// an item survives a tombstone only if it was modified after the deletion.
pub fn merge_by_timestamp<T: Clone>(
    local: &[T],
    remote: &[T],
    id_of: impl Fn(&T) -> &str,
    ts_of: impl Fn(&T) -> i64,
    kind: TombstoneType,
    tombstones: &[Tombstone],
) -> Vec<T> {
    merge_with(local, remote, id_of, ts_of, |_, _| true, kind, tombstones)
}

/// Merges entries like [`merge_by_timestamp`] on `__updated`, but on equal
/// timestamps the version with the greater [`tie_break_hash`] wins, so every
/// device (Rust or Flutter) picks the same one.
pub fn merge_entries(
    local: &[VaultEntry],
    remote: &[VaultEntry],
    tombstones: &[Tombstone],
) -> Vec<VaultEntry> {
    merge_with(
        local,
        remote,
        |e| &e.id,
        |e| e.updated,
        |l, r| tie_break_hash(l) >= tie_break_hash(r),
        TombstoneType::Entry,
        tombstones,
    )
}

/// Merge core: `local_wins_tie(l, r)` decides between equal timestamps.
fn merge_with<T: Clone>(
    local: &[T],
    remote: &[T],
    id_of: impl Fn(&T) -> &str,
    ts_of: impl Fn(&T) -> i64,
    local_wins_tie: impl Fn(&T, &T) -> bool,
    kind: TombstoneType,
    tombstones: &[Tombstone],
) -> Vec<T> {
    let dead: HashMap<&str, &Tombstone> = tombstones
        .iter()
        .filter(|t| t.is(kind))
        .map(|t| (t.id.as_str(), t))
        .collect();

    let mut ids: Vec<&str> = Vec::new();
    for x in local.iter().chain(remote) {
        let id = id_of(x);
        if !ids.contains(&id) {
            ids.push(id);
        }
    }

    let mut out = Vec::new();
    for id in ids {
        let l = local.iter().find(|x| id_of(x) == id);
        let r = remote.iter().find(|x| id_of(x) == id);
        let best = match (l, r) {
            (Some(l), Some(r)) if ts_of(l) == ts_of(r) => {
                Some(if local_wins_tie(l, r) { l } else { r })
            }
            (Some(l), Some(r)) => Some(if ts_of(l) > ts_of(r) { l } else { r }),
            (l, r) => l.or(r),
        };
        let Some(best) = best else { continue };
        if let Some(t) = dead.get(id) {
            if ts_of(best) > t.deleted_at {
                out.push(best.clone());
            }
            continue;
        }
        out.push(best.clone());
    }
    out
}
