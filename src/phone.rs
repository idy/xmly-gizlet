//! Single-use input for a search term. No library access or playback commands.
use qrcodegen::{QrCode, QrCodeEcc};
use std::{
    net::IpAddr,
    sync::mpsc,
    time::{Duration, Instant},
};
use tiny_http::{Header, Method, Response, Server};

pub struct Pairing {
    pub code: QrCode,
    pub until: Instant,
    server: Server,
    path: String,
    query: mpsc::Receiver<String>,
    output: mpsc::Sender<String>,
    busy: bool,
}
fn text(body: &[u8]) -> Option<String> {
    let query = url::form_urlencoded::parse(body).find(|(k, _)| k == "q")?.1;
    let s = query.trim();
    (!s.is_empty() && s.chars().count() <= 64 && !s.chars().any(char::is_control))
        .then(|| s.to_owned())
}
fn reply(status: u16, html: &str) -> Response<std::io::Cursor<Vec<u8>>> {
    let mut r = Response::from_string(html).with_status_code(status);
    for (name, value) in [
        ("Content-Type", "text/html; charset=utf-8"),
        ("Cache-Control", "no-store"),
        ("Referrer-Policy", "no-referrer"),
        (
            "Content-Security-Policy",
            "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'",
        ),
    ] {
        r.add_header(Header::from_bytes(name, value).unwrap());
    }
    r
}
impl Pairing {
    pub fn open() -> Option<Self> {
        let mut choices = if_addrs::get_if_addrs().ok()?;
        choices.sort_by_key(|it| !(it.name.starts_with("wl") || it.name == "en0"));
        let ip = choices.iter().find_map(|it| match it.ip() {
            IpAddr::V4(ip) if ip.is_private() => Some(ip),
            _ => None,
        })?;
        let server = Server::http((ip, 0)).ok()?;
        let addr = server.server_addr().to_ip()?;
        let mut token = [0; 16];
        getrandom::fill(&mut token).ok()?;
        let path = format!("/{:032x}", u128::from_le_bytes(token));
        let code = QrCode::encode_text(&format!("http://{addr}{path}"), QrCodeEcc::Medium).ok()?;
        let (output, query) = mpsc::channel();
        Some(Self {
            server,
            path,
            code,
            until: Instant::now() + Duration::from_secs(120),
            query,
            output,
            busy: false,
        })
    }
    // The receiver and listening socket live exactly as long as this screen.
    pub fn poll(&mut self) -> Option<String> {
        if let Ok(query) = self.query.try_recv() {
            if !query.is_empty() {
                return Some(query);
            }
            self.busy = false;
        }
        let mut req = self.server.try_recv().ok()??;
        let valid = req.url() == self.path && !self.busy && Instant::now() < self.until;
        let out = self.output.clone();
        let post =
            valid && req.method() == &Method::Post && matches!(req.body_length(), Some(1..=1024));
        if post {
            self.busy = true;
        }
        std::thread::spawn(move || {
            if post {
                let mut data = vec![0u8; req.body_length().unwrap_or(0)];
                let q = req
                    .as_reader()
                    .read_exact(&mut data)
                    .ok()
                    .and_then(|_| text(&data));
                let response = if q.is_some() {
                    reply(
                        200,
                        "<meta name=viewport content='width=device-width'><p>已收到，请回掌机选节目。</p>",
                    )
                } else {
                    reply(400, "请输入 1 至 64 个字。")
                };
                let _ = req.respond(response);
                let _ = out.send(q.unwrap_or_default());
            } else if valid && req.method() == &Method::Get {
                let _ = req.respond(reply(200, FORM));
            } else {
                let _ = req.respond(reply(403, "请在掌机上重新扫码。"));
            }
        });
        None
    }
}
const FORM: &str = r#"<!DOCTYPE html><html lang="zh-CN"><meta name="viewport" content="width=device-width,initial-scale=1"><title>掌机搜书</title>
<style>body{background:#132421;color:#fff2d8;font:18px system-ui;margin:12vh auto;max-width:26em;padding:0 7%}i{color:#ff9150}input,button{display:block;box-sizing:border-box;border:0;border-radius:0;font:inherit;width:100%;padding:1em;margin:1em 0}button{background:#ff9660;font-weight:bold}</style>
<i>XM · FM</i><h1>想听什么？</h1><form method="post" autocomplete="off"><input name="q" maxlength="64" required placeholder="节目名、主播或专辑编号"><button>在掌机上搜索</button></form>本次只发送一个搜索词。请在 2 分钟内提交。</html>"#;
#[test]
fn input_is_bounded() {
    assert_eq!(text(b"q=%E8%AF%97").as_deref(), Some("诗"));
    assert_eq!(text(b"q=%0dA%00"), None);
    assert_eq!(text(b"q="), None);
    assert!(text(format!("q={}", "a".repeat(65)).as_bytes()).is_none());
}
