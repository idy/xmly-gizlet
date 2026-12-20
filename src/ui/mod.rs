//! One continuous surface per screen. All coordinates are physical-layout
//! independent. The 4:3 handheld at 640×480 has 960×720 design units.
mod art;
mod listening;
mod lists;
use crate::{
    app::{App, Page, labels},
    player::{Sleep, Status, TIMER_MINUTES},
    profile::SPEEDS,
};
pub use art::Art;
use raylib_sys::Color;
use rayui::{
    paint::Painter,
    platform::fonts::Weight::{self, Bold, Regular},
    theme::{alpha, rgb, rgba},
};
use std::time::Instant;

const INK: Color = rgb(0x102326);
const BASE: Color = rgb(0x0c191b);
const MUTED: Color = rgb(0xa1b6b0);
const PAPER: Color = rgb(0xfff1d6);
const ORANGE: Color = rgb(0xff8148);
const GOLD: Color = rgb(0xffcb81);
const PALE: Color = rgb(0xb5e5cb);
fn mm(ms: u64) -> String {
    let t = ms / 1000;
    if t >= 3600 {
        format!("{}:{:02}:{:02}", t / 3600, (t / 60) % 60, t % 60)
    } else {
        format!("{:02}:{:02}", t / 60, t % 60)
    }
}
fn hint(p: &mut Painter, items: &[(&str, &str)]) {
    let w = p.w;
    let y = p.h - 38.;
    p.line(42., p.h - 76., w - 42., p.h - 76., 1.5, alpha(PAPER, 0.17));
    let sizes: Vec<_> = items
        .iter()
        .map(|(k, l)| {
            let kw = if k.len() == 1 {
                34.
            } else {
                (p.measure(k, 21., Bold) + 18.).max(36.)
            };
            (kw, p.measure(l, 24., Regular))
        })
        .collect();
    let used = sizes.iter().map(|(a, b)| a + b + 10.).sum::<f32>();
    let gap = ((w - 66. - used) / (items.len() - 1).max(1) as f32).clamp(6., 46.);
    let mut x = (w - used - (items.len() - 1) as f32 * gap) * 0.5;
    for ((k, label), (kw, _)) in items.iter().zip(sizes) {
        p.rect(
            x,
            y - 17.,
            kw,
            34.,
            if k.len() == 1 { 17. } else { 7. },
            alpha(PAPER, 0.92),
        );
        p.text_center(k, x + kw / 2., y, 20., Bold, BASE);
        x += kw + 10.;
        x += p.text_mid(label, x, y, 24., Regular, MUTED) + gap;
    }
}
fn take(p: &mut Painter, text: &str, max: f32, size: f32, weight: Weight) -> String {
    p.fit(text, max.max(12.), size, weight)
}
fn title(p: &mut Painter, text: &str, right: &str) {
    let w = p.w;
    art::mountain(p, 43., 50., 31.);
    let space = if right.is_empty() {
        0.
    } else {
        p.text_right(right, w - 43., 50., 25., Bold, MUTED) + 30.
    };
    let label = take(p, text, w - 143. - space, 33., Bold);
    p.text_mid(&label, 98., 49., 33., Bold, PAPER);
}
fn status(app: &App) -> String {
    let zh = app.zh;
    match app.p.sleep {
        Sleep::End => format!(
            "{}×    {}",
            SPEEDS[app.profile.speed],
            labels(zh, "本集结束后暂停", "Sleep after episode")
        ),
        Sleep::At(t) => format!(
            "{}×    {}  {}",
            SPEEDS[app.profile.speed],
            labels(zh, "定时", "Sleep"),
            mm(t.saturating_duration_since(Instant::now()).as_millis() as u64)
        ),
        Sleep::Off => format!("{}×", SPEEDS[app.profile.speed]),
    }
}
fn timer_label(zh: bool, i: usize) -> String {
    match i {
        0 => labels(zh, "关闭定时", "Off").into(),
        1 => labels(zh, "听完这集", "After this episode").into(),
        _ => format!("{} {}", TIMER_MINUTES[i], labels(zh, "分钟", "min")),
    }
}
fn position(p: &Painter, x: f32, y: f32, width: f32, frac: f32) {
    let f = frac.clamp(0., 1.);
    p.rect(x, y, width, 6., 3., alpha(PAPER, 0.20));
    p.rect(x, y, width * f, 6., 3., ORANGE);
    p.circle(x + width * f, y + 3., 7., PAPER);
}
pub fn render(p: &mut Painter, a: &App, art: &mut Art) {
    let zh = a.zh;
    let w = p.w;
    let h = p.h;
    p.clear(BASE);
    match a.active() {
        Page::Shelf => listening::shelf(p, a, art),
        Page::Playing => listening::player(p, a, art),
        Page::Jump {
            album,
            number,
            place,
        } => lists::jump(p, zh, album, *number, *place),
        Page::Episodes { .. } => lists::episodes(p, a, art),
        Page::Library { .. } => lists::library(p, a, art),
        Page::Menu(_) | Page::Settings(_) | Page::Timer(_) => lists::menu(p, a, art),
        Page::Search(k) => lists::search(p, a, k),
        Page::Link(show, code) => lists::scan(
            p,
            zh,
            Some(code),
            &show.name,
            labels(
                zh,
                "用手机打开喜马拉雅专辑页",
                "Open the album on your phone",
            ),
        ),
        Page::Phone(pair) => {
            let tip = pair.as_ref().map_or_else(
                || labels(zh, "请连接 Wi-Fi 后重试", "Connect to Wi-Fi and try again").to_string(),
                |p| {
                    format!(
                        "{}   {}s",
                        labels(zh, "使用同一 Wi-Fi 扫码输入", "Scan on the same Wi-Fi"),
                        p.until.saturating_duration_since(Instant::now()).as_secs()
                    )
                },
            );
            lists::scan(
                p,
                zh,
                pair.as_ref().map(|p| &p.code),
                labels(zh, "手机输入", "Phone input"),
                &tip,
            )
        }
        Page::Fetch { .. } | Page::Lookup { .. } => {
            let (name, failed) = match a.active() {
                Page::Fetch { show, failed, .. } => (&show.name, *failed),
                Page::Lookup { term, failed } => (term, *failed),
                _ => unreachable!(),
            };
            let text = take(p, name, w - 120., 46., Bold);
            p.text_center(&text, w / 2., h / 2. - 12., 46., Bold, PAPER);
            let msg = if failed {
                labels(
                    zh,
                    "公开节目暂不可用，检查网络后重试",
                    "Public feed unavailable. Check your network.",
                )
            } else {
                labels(zh, "正在读取公开节目…", "Loading public shows…")
            };
            p.text_center(msg, w / 2., h / 2. + 54., 26., Regular, MUTED);
            for i in 0..12 {
                let amp = if failed {
                    0.
                } else {
                    (p.time as f32 * 6. + i as f32 * 0.6).sin()
                };
                let l = 18. + (amp + 1.) * 24.;
                p.rect(
                    w / 2. - 85. + i as f32 * 15.,
                    h / 2. - 120. - l / 2.,
                    8.,
                    l,
                    4.,
                    ORANGE,
                );
            }
            let mut hints = vec![("B", labels(zh, "返回", "Back"))];
            if failed {
                hints.push(("A", labels(zh, "重试", "Retry")));
            }
            if failed && matches!(a.active(), Page::Fetch { .. }) {
                hints.push(("SEL", labels(zh, "手机打开", "Phone")));
            }
            hint(p, &hints);
        }
    }
    if let Some((toast, _)) = &a.toast {
        let msg = take(p, toast, w - 100., 27., Bold);
        let len = p.measure(&msg, 27., Bold) + 52.;
        p.rect((w - len) / 2., h - 155., len, 60., 8., PAPER);
        p.text_center(&msg, w / 2., h - 125., 27., Bold, INK);
    }
}
