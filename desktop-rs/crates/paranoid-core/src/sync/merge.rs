use crate::model::{Tombstone, TombstoneType};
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

/// Merges two lists by id: the newest `lastModified` wins (ties → local);
/// an item survives a tombstone only if it was modified after the deletion.
pub fn merge_by_timestamp<T: Clone>(
    local: &[T],
    remote: &[T],
    id_of: impl Fn(&T) -> &str,
    ts_of: impl Fn(&T) -> i64,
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
            (Some(l), Some(r)) => Some(if ts_of(l) >= ts_of(r) { l } else { r }),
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
