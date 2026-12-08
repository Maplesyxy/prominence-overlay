//! Client for the bot's overlay endpoint (bot.py OverlayHandler). Normally the bot runs on this computer: it listens
//! on 127.0.0.1 and writes {"port", "token"} (mode 0600) to the per-user config dir, re-read on every request so a
//! bot restart never needs an overlay restart. Optionally (remote mode, opt-in on the bot) a bot on another computer
//! over Tailscale: plain HTTP to its Tailscale address (WireGuard-encrypted) with a per-device token from pairing.

use base64::{engine::general_purpose::STANDARD as B64, Engine};
use serde::{Deserialize, Serialize};
use std::io::Read;
use std::time::Duration;

#[derive(Clone, Debug)]
pub struct Endpoint {
    pub host: String,
    pub port: u16,
    pub token: String,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct BotFile {
    pub name: String,
    pub url: String,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct BotMessage {
    pub id: String,
    pub text: String,
    #[serde(default)]
    pub images: Vec<String>,
    #[serde(default)]
    pub files: Vec<BotFile>,
}

#[derive(Deserialize)]
struct SendResp {
    id: Option<String>,
    after: Option<String>,
    immediate: Option<String>,
}

#[derive(Deserialize)]
struct StatusResp {
    done: bool,
    working: Option<String>,
    #[serde(default)]
    messages: Vec<BotMessage>,
    unknown: Option<bool>,
}

/// Where the bot writes its endpoint file: %APPDATA%\\prominence, $XDG_CONFIG_HOME/prominence (~/.config), or
/// ~/Library/Application Support/prominence. Overridden by PROMINENCE_OVERLAY_ENDPOINT or the config's endpoint_file.
pub fn endpoint_file(custom: Option<&str>) -> std::path::PathBuf {
    if let Some(p) = std::env::var_os("PROMINENCE_OVERLAY_ENDPOINT") {
        return p.into();
    }
    if let Some(c) = custom.filter(|c| !c.is_empty()) {
        return c.into();
    }
    let home = || std::path::PathBuf::from(std::env::var_os("HOME").or_else(|| std::env::var_os("USERPROFILE")).unwrap_or_default());
    let base = if cfg!(windows) {
        std::env::var_os("APPDATA").map(Into::into).unwrap_or_else(|| home().join("AppData").join("Roaming"))
    } else if cfg!(target_os = "macos") {
        home().join("Library").join("Application Support")
    } else {
        std::env::var_os("XDG_CONFIG_HOME").map(Into::into).unwrap_or_else(|| home().join(".config"))
    };
    base.join("prominence").join("overlay_endpoint.json")
}

pub fn local_endpoint(custom: Option<&str>) -> Result<Endpoint, String> {
    #[derive(Deserialize)]
    struct F {
        port: u16,
        token: String,
    }
    let path = endpoint_file(custom);
    let data = std::fs::read(&path)
        .map_err(|_| "can't find the bot's endpoint file. is prominence-chan running on this computer?".to_string())?;
    let f: F = serde_json::from_slice(&data).map_err(|e| format!("odd endpoint file {}: {e}", path.display()))?;
    Ok(Endpoint { host: "127.0.0.1".into(), port: f.port, token: f.token })
}

fn agent(timeout: u64) -> ureq::Agent {
    ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(6))
        .timeout(Duration::from_secs(timeout))
        .build()
}

fn err_text(e: ureq::Error) -> String {
    match e {
        ureq::Error::Status(code, resp) => {
            let msg = resp
                .into_json::<serde_json::Value>()
                .ok()
                .and_then(|v| v.get("error").and_then(|x| x.as_str()).map(String::from));
            match code {
                401 => "the bot didn't accept this overlay's token (restart the overlay, or pair again in Setup)".into(),
                403 => format!("refused: {}", msg.unwrap_or_default()),
                _ => format!("bot said {}{}", code, msg.map(|m| format!(": {m}")).unwrap_or_default()),
            }
        }
        ureq::Error::Transport(t) => {
            format!("can't reach the bot ({}). is it running?", t.kind())
        }
    }
}

/// Parse a pairing link. Accepts `prom://100.x.y.z:47823/ABCD-EFGH-JKLM`, `host:port/CODE`, `host CODE` or a bare
/// code (then `address` supplies the host).
pub fn parse_pair(link: &str, address: &str) -> Result<(String, u16, String), String> {
    let s = link.trim().trim_start_matches("prom://").trim_start_matches("http://");
    let (hostport, code) = match s.split_once('/') {
        Some((h, c)) => (h.to_string(), c.to_string()),
        None => match s.split_once(char::is_whitespace) {
            Some((h, c)) if h.contains('.') || h.contains(':') => (h.to_string(), c.trim().to_string()),
            _ => (address.trim().to_string(), s.to_string()),
        },
    };
    let code: String = code.chars().filter(|c| c.is_ascii_alphanumeric()).collect::<String>().to_uppercase();
    if code.len() != 12 {
        return Err("that doesn't look like a pairing code (run overlay_pair.py new on the bot's computer)".into());
    }
    if hostport.is_empty() {
        return Err("add the bot computer's tailscale address, or paste the whole prom:// link".into());
    }
    let (host, port) = match hostport.rsplit_once(':') {
        Some((h, p)) if !h.contains(':') => (h.to_string(), p.parse().map_err(|_| "bad port".to_string())?),
        _ => (hostport.clone(), 47823),
    };
    Ok((host, port, code))
}

/// Trade the one-time code for this device's token. Returns (device id, token).
pub fn pair(host: &str, port: u16, code: &str, name: &str, os: &str) -> Result<(String, String), String> {
    let url = format!("http://{host}:{port}/pair");
    let v: serde_json::Value = agent(20)
        .post(&url)
        .send_json(serde_json::json!({"code": code, "name": name, "os": os}))
        .map_err(err_text)?
        .into_json()
        .map_err(|e| e.to_string())?;
    match (v["device"].as_str(), v["token"].as_str()) {
        (Some(d), Some(t)) => Ok((d.to_string(), t.to_string())),
        _ => Err("bad reply from the bot".into()),
    }
}

impl Endpoint {
    fn url(&self, path: &str) -> String {
        format!("http://{}:{}{}", self.host, self.port, path)
    }

    fn get(&self, path: &str, timeout: u64) -> Result<ureq::Response, String> {
        agent(timeout)
            .get(&self.url(path))
            .set("Authorization", &format!("Bearer {}", self.token))
            .call()
            .map_err(err_text)
    }

    pub fn ping(&self) -> Result<serde_json::Value, String> {
        self.get("/ping", 6)?.into_json().map_err(|e| e.to_string())
    }

    pub fn avatar(&self) -> Result<Vec<u8>, String> {
        let mut buf = Vec::new();
        self.get("/avatar", 20)?.into_reader().take(4 << 20).read_to_end(&mut buf).map_err(|e| e.to_string())?;
        Ok(buf)
    }

    /// Send a question and follow it until the bot's turn is over, like the macOS app's BotClient.ask. `on_message`
    /// gets each bot message once, in order; `on_working` the current activity ("" = thinking), None when done.
    pub fn ask(
        &self,
        text: &str,
        pngs: &[Vec<u8>],
        on_working: &dyn Fn(Option<String>),
        on_message: &dyn Fn(BotMessage),
    ) -> Result<(), String> {
        let images: Vec<String> = pngs.iter().map(|p| B64.encode(p)).collect();
        let sent: SendResp = agent(90)
            .post(&self.url("/send"))
            .set("Authorization", &format!("Bearer {}", self.token))
            .send_json(serde_json::json!({"text": text, "images": images}))
            .map_err(err_text)?
            .into_json()
            .map_err(|e| e.to_string())?;
        if let Some(imm) = sent.immediate {
            on_message(BotMessage { id: String::new(), text: imm, images: vec![], files: vec![] });
            return Ok(());
        }
        let (Some(id), Some(mut after)) = (sent.id, sent.after) else {
            return Err("bad reply from the bot".into());
        };
        on_working(Some(String::new()));
        let mut seen = std::collections::HashSet::new();
        let (mut failures, mut final_pass) = (0, false);
        loop {
            std::thread::sleep(Duration::from_millis(1500));
            let st: StatusResp = match self
                .get(&format!("/status?id={id}&after={after}"), 30)
                .and_then(|r| r.into_json().map_err(|e| e.to_string()))
            {
                Ok(s) => {
                    failures = 0;
                    s
                }
                Err(e) => {
                    failures += 1; // the bot may be restarting: keep trying for a while
                    if failures > 60 {
                        on_working(None);
                        return Err(e);
                    }
                    continue;
                }
            };
            for m in st.messages {
                if !seen.insert(m.id.clone()) {
                    continue;
                }
                if let (Ok(a), Ok(b)) = (after.parse::<u64>(), m.id.parse::<u64>()) {
                    if b > a {
                        after = m.id.clone();
                    }
                }
                on_message(m);
            }
            if st.unknown == Some(true) {
                on_working(None);
                return Err("the bot restarted and lost track of that one, check the dm".into());
            }
            if st.done {
                if final_pass {
                    break;
                }
                final_pass = true; // one more look for anything posted right as it finished
                continue;
            }
            on_working(Some(st.working.unwrap_or_default()));
        }
        on_working(None);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::parse_pair;
    #[test]
    fn pair_links() {
        assert_eq!(
            parse_pair("prom://100.1.2.3:47823/K7QX-M2PA-9DLW", "").unwrap(),
            ("100.1.2.3".into(), 47823, "K7QXM2PA9DLW".into())
        );
        assert_eq!(parse_pair("k7qx m2pa 9dlw", "mac.ts.net").unwrap().0, "mac.ts.net");
        assert_eq!(parse_pair("mac.ts.net K7QX-M2PA-9DLW", "").unwrap().1, 47823);
        assert!(parse_pair("K7QX", "x").is_err());
        assert!(parse_pair("K7QX-M2PA-9DLW", "").is_err());
    }
}
