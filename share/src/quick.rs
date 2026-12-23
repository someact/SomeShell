//! Google's Quick Share protocol on the local network, through rqs_lib
//! (rquickshare's core). This machine is visible under its host name while
//! the helper runs; phones on the same network send here from their share
//! sheet, and the Share page lists phones found nearby to send to.
//!
//! Events use the same names as the Bluetooth ones, with "via":"quick".
//!
//! rqs_lib writes straight into its download folder, under names it does not
//! tell, and leaves a cut-off file there when a transfer stops. So each
//! transfer gets a hidden folder of its own beside the received files
//! (`.someshell-share-<pid>/<n>`), made when it is accepted: complete files
//! move out under a free name, and the rest goes with the folder.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;

use rqs_lib::channel::{ChannelAction, ChannelDirection, ChannelMessage, TransferType};
use rqs_lib::{EndpointInfo, OutboundPayload, SendInfo, State, Visibility, RQS};
use serde_json::json;
use tokio::sync::{broadcast, mpsc, Mutex};

use crate::{emit, free_path, Shared};

pub struct Quick {
    rqs: Mutex<RQS>,
    send: mpsc::Sender<SendInfo>,
    messages: broadcast::Sender<ChannelMessage>,
    // Our offer numbers → rqs transfer ids
    ids: Mutex<HashMap<u32, String>>,
    // The transfers running now by direction (to cancel one)
    current: Mutex<HashMap<&'static str, String>>,
    // Where received files end up, the hidden folder beside them, and the
    // folder in it of each transfer that was offered
    folder: PathBuf,
    parts: PathBuf,
    part: AtomicU32,
    taking: Mutex<HashMap<String, PathBuf>>,
    scanning: Mutex<bool>,
    // The Quick Share broadcast while looking for phones (dropping it stops it)
    advert: Mutex<Option<bluer::adv::AdvertisementHandle>>,
}

// What rqs_lib broadcasts so that phones nearby show up (service data for
// Quick Share's UUID 0xFE2C, copied from its BleAdvertiser)
const ADVERT_DATA: [u8; 24] = [
    252, 18, 142, 1, 66, 0, 0, 0, 0, 0, 0, 0, 0, 0, 191, 45, 91, 160, 225, 216, 117, 36, 202, 0,
];

/// Broadcasts only: no scan, and never powers the adapter on (Bluetooth off
/// stays off; the network search still runs)
async fn advertise() -> Option<bluer::adv::AdvertisementHandle> {
    let session = bluer::Session::new().await.ok()?;
    let adapter = session.default_adapter().await.ok()?;
    if !adapter.is_powered().await.unwrap_or(false) {
        return None;
    }
    let uuid = bluer::Uuid::from_u128(0x0000fe2c_0000_1000_8000_00805f9b34fb);
    let adv = bluer::adv::Advertisement {
        advertisement_type: bluer::adv::Type::Broadcast,
        service_data: [(uuid, ADVERT_DATA.to_vec())].into(),
        ..Default::default()
    };
    adapter.advertise(adv).await.ok()
}

fn names(m: &rqs_lib::channel::ChannelMessage) -> (String, String, u64, u64) {
    let meta = m.meta.clone().unwrap_or_default();
    let files = meta.files.clone().unwrap_or_default();
    let name = match files.len() {
        0 => meta.text_description.clone().unwrap_or_default(),
        1 => files[0].clone(),
        n => format!("{} + {} more", files[0], n - 1),
    };
    let peer = meta.source.as_ref().map(|s| s.name.clone()).unwrap_or_default();
    (name, peer, meta.total_bytes, meta.ack_bytes)
}

/// rqs_lib joins the sender's file name to the folder as it is: only a plain
/// name stays inside it
fn plain(name: &str) -> bool {
    !name.is_empty() && name != "." && name != ".." && !name.contains(['/', '\0'])
}

const PARTS: &str = ".someshell-share-";

/// Hidden folders of helpers that are gone (a crash while receiving)
fn clear_old(folder: &Path) {
    let Ok(list) = std::fs::read_dir(folder) else { return };
    for e in list.flatten() {
        let name = e.file_name();
        let Some(pid) = name.to_str().and_then(|n| n.strip_prefix(PARTS)).and_then(|p| p.parse::<u32>().ok()) else { continue };
        if e.file_type().is_ok_and(|t| t.is_dir()) && !Path::new(&format!("/proc/{pid}")).exists() {
            let _ = std::fs::remove_dir_all(e.path());
        }
    }
}

impl Quick {
    pub async fn start(folder: PathBuf) -> Result<Arc<Quick>, String> {
        clear_old(&folder);
        let parts = folder.join(format!("{PARTS}{}", std::process::id()));
        let mut rqs = RQS::new(Visibility::Visible, None, Some(parts.join("0")));
        let (send, _) = rqs.run().await.map_err(|e| e.to_string())?;
        let messages = rqs.message_sender.clone();
        Ok(Arc::new(Quick {
            rqs: Mutex::new(rqs),
            send,
            messages,
            ids: Mutex::new(HashMap::new()),
            current: Mutex::new(HashMap::new()),
            folder,
            parts,
            part: AtomicU32::new(0),
            taking: Mutex::new(HashMap::new()),
            scanning: Mutex::new(false),
            advert: Mutex::new(None),
        }))
    }

    /// Follows every transfer and turns rqs's messages into events
    pub async fn listen(self: Arc<Self>, shared: Arc<Shared>) {
        let mut rx = self.messages.subscribe();
        // One event per state, not one per message (progress comes often)
        let mut seen: HashMap<String, String> = HashMap::new();
        loop {
            let m = match rx.recv().await {
                Ok(m) => m,
                Err(broadcast::error::RecvError::Lagged(_)) => continue,
                Err(_) => break,
            };
            if m.direction != ChannelDirection::LibToFront {
                continue;
            }
            let Some(state) = m.state.clone() else { continue };
            let inbound = m.rtype != Some(TransferType::Outbound);
            let dir = if inbound { "receive" } else { "send" };
            let (name, peer, size, done) = names(&m);
            let key = format!("{state:?}");
            let repeat = seen.get(&m.id) == Some(&key);
            seen.insert(m.id.clone(), key);
            match state {
                State::WaitingForUserConsent if inbound && !repeat => {
                    let meta = m.meta.clone().unwrap_or_default();
                    // The next transfer gets a folder of its own
                    let next = self.part.fetch_add(1, Ordering::SeqCst) + 1;
                    self.rqs.lock().await.set_download_path(Some(self.parts.join(next.to_string())));
                    if let Some(files) = meta.files.as_ref() {
                        let part = PathBuf::from(meta.destination.clone().unwrap_or_default());
                        let mut taking = self.taking.lock().await;
                        // (two offers at the same moment could share one: the second is refused)
                        if !files.iter().all(|f| plain(f)) || !part.starts_with(&self.parts) || taking.values().any(|p| *p == part) {
                            drop(taking);
                            self.reply(m.id.clone(), ChannelAction::RejectTransfer);
                            continue;
                        }
                        taking.insert(m.id.clone(), part);
                    }
                    let id = shared.next.fetch_add(1, Ordering::SeqCst);
                    self.ids.lock().await.insert(id, m.id.clone());
                    let count = meta.files.as_ref().map(|f| f.len()).unwrap_or(0);
                    emit(json!({
                        "ev": "offer", "via": "quick", "id": id, "name": name, "size": size,
                        "count": count, "peer": peer, "pin": meta.pin_code.unwrap_or_default(),
                        "text": meta.text_description.unwrap_or_default(),
                    }));
                }
                // Waiting for the phone to accept: its PIN shows on both
                State::SentIntroduction if !inbound && !repeat => {
                    let pin = m.meta.as_ref().and_then(|x| x.pin_code.clone()).unwrap_or_default();
                    emit(json!({"ev": "waiting", "via": "quick", "dir": "send", "name": name, "pin": pin}));
                }
                State::ReceivingFiles | State::SendingFiles => {
                    if inbound && !repeat {
                        self.current.lock().await.insert("receive", m.id.clone());
                    }
                    emit(json!({"ev": "progress", "via": "quick", "dir": dir, "name": name, "size": size, "done": done, "index": 0, "count": 1, "peer": peer}));
                }
                State::Finished if !repeat => {
                    seen.remove(&m.id);
                    let meta = m.meta.clone().unwrap_or_default();
                    if inbound {
                        if let Some(text) = meta.text_payload.clone() {
                            // (the type is not exported by rqs_lib: read its name)
                            let kind = match meta.text_type.as_ref().map(|t| format!("{t:?}")).as_deref() {
                                Some("Url") => "url",
                                Some("Wifi") => "wifi",
                                _ => "text",
                            };
                            emit(json!({"ev": "text", "via": "quick", "kind": kind, "text": text, "peer": peer}));
                        } else {
                            let files = meta.files.clone().unwrap_or_default();
                            match self.store(&m.id, &files).await {
                                Ok(saved) => {
                                    let path = saved.first().unwrap_or(&self.folder);
                                    let name = if saved.len() == 1 { path.file_name().unwrap_or_default().to_string_lossy().into_owned() } else { name };
                                    emit(json!({"ev": "done", "via": "quick", "dir": "receive", "name": name, "path": path, "folder": self.folder, "count": saved.len(), "peer": peer}));
                                }
                                Err(e) => emit(json!({"ev": "error", "via": "quick", "dir": "receive", "message": e, "peer": peer})),
                            }
                        }
                    } else {
                        let count = meta.files.as_ref().map(|f| f.len()).unwrap_or(1);
                        emit(json!({"ev": "finished", "via": "quick", "dir": "send", "sent": count, "count": count, "peer": peer}));
                    }
                    // (last: it throws away what was not stored)
                    self.over(&m.id).await;
                }
                State::Rejected if !repeat => {
                    seen.remove(&m.id);
                    self.over(&m.id).await;
                    if inbound {
                        emit(json!({"ev": "declined", "via": "quick", "name": name}));
                    } else {
                        emit(json!({"ev": "error", "via": "quick", "dir": "send", "message": "The phone declined it", "peer": peer}));
                    }
                }
                State::Cancelled if !repeat => {
                    seen.remove(&m.id);
                    // (called off before an answer: only the offer goes)
                    if self.over(&m.id).await {
                        continue;
                    }
                    emit(json!({"ev": "cancelled", "via": "quick", "dir": dir, "sent": 0, "count": 1, "peer": peer}));
                }
                State::Disconnected if !repeat => {
                    seen.remove(&m.id);
                    let running = self.current.lock().await.values().any(|v| *v == m.id);
                    let unanswered = self.over(&m.id).await;
                    // A dropped request before anything was asked is noise
                    // (this message has no byte count, so `done` can be 0)
                    if !unanswered && (running || done > 0 || !inbound) {
                        emit(json!({"ev": "error", "via": "quick", "dir": dir, "message": "The connection was lost", "peer": peer}));
                    }
                }
                _ => {}
            }
        }
    }

    /// A transfer is over: nothing to cancel, and an offer that went away
    /// unanswered (the phone called it off) is taken back. True when it was one
    async fn over(&self, rid: &str) -> bool {
        self.discard(rid).await;
        self.current.lock().await.retain(|_, v| v != rid);
        let mut ids = self.ids.lock().await;
        let gone: Vec<u32> = ids.iter().filter(|(_, v)| *v == rid).map(|(k, _)| *k).collect();
        for id in &gone {
            ids.remove(id);
            emit(json!({"ev": "declined", "id": id}));
        }
        !gone.is_empty()
    }

    /// The files of a complete transfer, moved to where they belong
    async fn store(&self, rid: &str, files: &[String]) -> Result<Vec<PathBuf>, String> {
        let Some(part) = self.taking.lock().await.remove(rid) else { return Err("The files were not found".into()) };
        let mut saved: Vec<PathBuf> = Vec::new();
        for f in files {
            let from = part.join(f);
            // (two of one name in a transfer: rqs_lib writes them into one)
            if !from.exists() {
                continue;
            }
            let to = free_path(&self.folder, f);
            // What cannot be moved stays where it is, and is told
            std::fs::rename(&from, &to).map_err(|e| format!("{} is still in {}: {e}", f, part.display()))?;
            saved.push(to);
        }
        let _ = std::fs::remove_dir(&part);
        let _ = std::fs::remove_dir(&self.parts);
        if saved.is_empty() { Err("The files were not found".into()) } else { Ok(saved) }
    }

    /// A transfer that did not complete: what came of it goes
    async fn discard(&self, rid: &str) {
        if let Some(part) = self.taking.lock().await.remove(rid) {
            let _ = std::fs::remove_dir_all(&part);
            let _ = std::fs::remove_dir(&self.parts);
        }
    }

    fn reply(&self, rid: String, action: ChannelAction) {
        let _ = self.messages.send(ChannelMessage {
            id: rid,
            direction: ChannelDirection::FrontToLib,
            action: Some(action),
            ..Default::default()
        });
    }

    /// Receiving: visible on the network (on) or not (off). Looking for
    /// phones to send to goes on either way.
    pub async fn set_receive(&self, on: bool) {
        self.rqs.lock().await.change_visibility(if on { Visibility::Visible } else { Visibility::Invisible });
    }

    /// Answers an offer; false when the number is not one of ours
    pub async fn answer(&self, id: u32, yes: bool) -> bool {
        let Some(rid) = self.ids.lock().await.remove(&id) else { return false };
        if yes {
            // Running from here on: it can be cancelled, and a lost connection is told
            self.current.lock().await.insert("receive", rid.clone());
            if let Some(part) = self.taking.lock().await.get(&rid) {
                let _ = std::fs::create_dir_all(part);
            }
        }
        self.reply(rid, if yes { ChannelAction::AcceptTransfer } else { ChannelAction::RejectTransfer });
        true
    }

    /// Looks for phones on the network while the Share page is open
    pub async fn scan(self: &Arc<Self>, on: bool) {
        let mut scanning = self.scanning.lock().await;
        if *scanning == on {
            return;
        }
        *scanning = on;
        let mut rqs = self.rqs.lock().await;
        if !on {
            rqs.stop_discovery();
            self.advert.lock().await.take();
            return;
        }
        *self.advert.lock().await = advertise().await;
        let (tx, mut rx) = broadcast::channel::<EndpointInfo>(20);
        if let Err(e) = rqs.discovery(tx) {
            emit(json!({"ev": "error", "dir": "start", "message": format!("Quick Share discovery: {e}")}));
            return;
        }
        tokio::spawn(async move {
            while let Ok(e) = rx.recv().await {
                emit(json!({
                    "ev": "nearby", "id": e.id, "name": e.name.unwrap_or_default(),
                    "addr": format!("{}:{}", e.ip.unwrap_or_default(), e.port.unwrap_or_default()),
                    "type": format!("{:?}", e.rtype.unwrap_or(rqs_lib::DeviceType::Unknown)),
                    "present": e.present.unwrap_or(true),
                }));
            }
        });
    }

    pub async fn send(&self, id: String, name: String, addr: String, files: Vec<String>) {
        self.current.lock().await.insert("send", id.clone());
        let count = files.len();
        emit(json!({"ev": "progress", "via": "quick", "dir": "send", "name": files.first().and_then(|f| f.rsplit('/').next()).unwrap_or(""), "size": 0, "done": 0, "index": 0, "count": count, "peer": name}));
        if let Err(e) = self.send.send(SendInfo { id, name: name.clone(), addr, ob: OutboundPayload::Files(files) }).await {
            self.current.lock().await.remove("send");
            emit(json!({"ev": "error", "via": "quick", "dir": "send", "message": e.to_string(), "peer": name}));
        }
    }

    /// Stops the transfer running now; false when there is none
    pub async fn cancel(&self, dir: &str) -> bool {
        let Some(id) = self.current.lock().await.remove(dir) else { return false };
        let _ = self.messages.send(ChannelMessage {
            id,
            direction: ChannelDirection::FrontToLib,
            action: Some(ChannelAction::CancelTransfer),
            ..Default::default()
        });
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_plain_names() {
        for ok in ["a.jpg", "..a", "a b #1.png", "ภาพ.png", "a\\b"] {
            assert!(plain(ok), "{ok}");
        }
        for bad in ["", ".", "..", "/etc/x", "../x", "a/b", "a/../../x"] {
            assert!(!plain(bad), "{bad}");
        }
    }

    #[test]
    fn clears_only_dead_helpers() {
        let d = std::env::temp_dir().join(format!("someshell-share-test-{}", std::process::id()));
        for n in [format!("{PARTS}{}", std::process::id()), format!("{PARTS}4194999"), format!("{PARTS}abc"), "photos".into()] {
            std::fs::create_dir_all(d.join(n).join("1")).unwrap();
        }
        clear_old(&d);
        let mut left: Vec<String> = std::fs::read_dir(&d).unwrap().flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect();
        left.sort();
        let mut want = vec![format!("{PARTS}{}", std::process::id()), format!("{PARTS}abc"), "photos".to_string()];
        want.sort();
        std::fs::remove_dir_all(&d).unwrap();
        assert_eq!(left, want);
    }
}
