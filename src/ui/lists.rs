use super::*;
use crate::{
    app::{MENU, PAGESIZE},
    player::order,
    search::{KEYS, Keyboard},
};
use qrcodegen::QrCode;

fn window(n: usize, index: usize) -> std::ops::Range<usize> {
    let start = index
        .saturating_sub(PAGESIZE / 2)
        .min(n.saturating_sub(PAGESIZE));
    start..(start + PAGESIZE).min(n)
}
fn bar(p: &Painter, len: usize, row: usize) {
    if len <= PAGESIZE {
        return;
    }
    let y = 100.;
    let h = p.h - 202.;
    let x = p.w - 26.;
    let part = (h * PAGESIZE as f32 / len as f32).max(18.);
    p.rect(x, y, 4., h, 2., alpha(PAPER, 0.22));
    p.rect(
        x,
        y + row as f32 * (h - part) / (len - 1) as f32,
        4.,
        part,
        2.,
        ORANGE,
    );
}
fn line(p: &Painter, x: f32, y: f32, w: f32, h: f32, active: bool) -> Color {
    if active {
        p.rect(x, y - h / 2. + 2., w, h - 4., 4., ORANGE);
        INK
    } else {
        PAPER
    }
}
pub fn episodes(p: &mut Painter, a: &App, art: &mut Art) {
    let Page::Episodes {
        album,
        row,
        reverse,
        queue,
    } = a.active()
    else {
        return;
    };
    let (w, h, zh) = (p.w, p.h, a.zh);
    let show = &album.show;
    let n = album.tracks.len();
    let i = order(n, *row, *reverse);
    let track = &album.tracks[i];
    let head = if *queue {
        labels(zh, "播放队列", "Queue")
    } else {
        labels(zh, "选集", "Episodes")
    };
    let direction = if *reverse {
        labels(zh, "倒序", "Newest")
    } else {
        labels(zh, "正序", "Oldest")
    };
    title(p, head, &format!("{}     {} / {}", direction, i + 1, n));
    let left = (w * 0.32).min(398.);
    let size = (left - 72.).min(268.);
    art.request(a, show);
    art.show(p, show, left / 2. + 4., 101. + size / 2., size, 0.);
    let by = 101. + size;
    let name = p.wrap(&show.name, left - 57., 31., Bold);
    for (j, l) in name.iter().take(2).enumerate() {
        p.text_mid(l, 38., by + 42. + j as f32 * 36., 31., Bold, PAPER);
    }
    let host = take(p, &show.host, left - 63., 24., Regular);
    p.text_mid(&host, 38., by + 113., 24., Regular, MUTED);
    let saved = if a.profile.saved(show.id) {
        labels(zh, "已收藏", "Saved")
    } else {
        labels(zh, "收藏专辑", "Save show")
    };
    p.text_mid(&format!("Y   {saved}"), 38., h - 167., 24., Bold, GOLD);
    p.text_mid(
        &format!("SEL   {}", labels(zh, "手机打开", "Open on phone")),
        38.,
        h - 124.,
        23.,
        Regular,
        MUTED,
    );
    let row_h = (h - 258.) / PAGESIZE as f32;
    let right = w - 42.;
    for (j, slot) in window(n, *row).enumerate() {
        let ix = order(n, slot, *reverse);
        let t = &album.tracks[ix];
        let highlight = slot == *row;
        let y = 92. + (j as f32 + 0.5) * row_h;
        let color = line(p, left, y, right - left, row_h, highlight);
        let dim = if highlight { alpha(INK, 0.84) } else { MUTED };
        let playing =
            a.p.queue
                .as_ref()
                .is_some_and(|q| q.album.show.id == show.id && q.track().key == t.key);
        if playing {
            for k in 0..4 {
                let amp = if a.p.active() {
                    (p.time as f32 * 7. + k as f32 * 2.).sin()
                } else {
                    0.
                };
                let l = 17. + 9. * amp;
                p.rect(
                    left + 22. + k as f32 * 8.,
                    y - l / 2.,
                    5.,
                    l,
                    2.,
                    if highlight { INK } else { ORANGE },
                );
            }
        } else {
            p.text_right(&format!("{:02}", ix + 1), left + 68., y, 23., Bold, dim);
        }
        let mark = a.profile.mark(show.id, &t.key);
        let clock = if mark.is_some_and(|m| m.finished) {
            labels(zh, "听完", "Done").into()
        } else if t.ms > 0 {
            mm(t.ms)
        } else {
            String::new()
        };
        let used = p.text_right(&clock, right - 14., y, 22., Regular, dim);
        let text_width = right - left - 116. - used;
        let name = take(
            p,
            &t.title,
            text_width,
            28.,
            if highlight { Bold } else { Regular },
        );
        p.text_mid(
            &name,
            left + 86.,
            y,
            28.,
            if highlight { Bold } else { Regular },
            color,
        );
        if let Some(m) = mark
            && m.length > 0
            && !m.finished
        {
            let f = (m.ms as f32 / m.length as f32).min(1.);
            p.rect(
                left + 86.,
                y + row_h / 2. - 10.,
                text_width * f,
                3.,
                0.,
                if highlight { INK } else { PALE },
            );
        }
    }
    bar(p, n, *row);
    let sub = if track.date.is_empty() {
        track.title.clone()
    } else {
        format!("{}     {}", track.date, track.title)
    };
    let s = take(p, &sub, right - left - 8., 22., Regular);
    p.text_mid(&s, left + 6., h - 126., 22., Regular, MUTED);
    hint(
        p,
        &[
            ("A", labels(zh, "播放", "Play")),
            ("L/R", labels(zh, "翻页", "Page")),
            ("→", labels(zh, "跳集", "Jump")),
            ("X", labels(zh, "排序", "Sort")),
            ("B", labels(zh, "返回", "Back")),
        ],
    );
}

pub fn library(p: &mut Painter, a: &App, art: &mut Art) {
    let Page::Library {
        title: heading,
        shows,
        row,
    } = a.active()
    else {
        return;
    };
    let (w, h, zh) = (p.w, p.h, a.zh);
    title(
        p,
        heading,
        &format!("{} / {}", (*row + 1).min(shows.len()), shows.len()),
    );
    if shows.is_empty() {
        let txt = if heading == MENU[1].0 || heading == MENU[1].1 {
            labels(
                zh,
                "在唱片架上按 Y 收藏一张专辑",
                "Press Y on the shelf to save a show",
            )
        } else if heading == MENU[0].0 || heading == MENU[0].1 {
            labels(
                zh,
                "听过的节目会留在这里",
                "Your listening history will appear here",
            )
        } else {
            labels(
                zh,
                "没有找到公开播客，换个词试试",
                "No public shows found. Try another term.",
            )
        };
        p.text_center(txt, w / 2., h / 2., 31., Bold, PAPER);
    } else {
        let row_h = (h - 192.) / PAGESIZE as f32;
        for (j, i) in window(shows.len(), *row).enumerate() {
            let show = &shows[i];
            art.request(a, show);
            let y = 90. + row_h * (j as f32 + 0.5);
            let col = line(p, 36., y, w - 82., row_h, i == *row);
            art.show(p, show, 82., y, 56., 0.);
            let mark = a.profile.latest(show.id);
            let right = if let Some(m) = mark {
                if m.finished {
                    labels(zh, "听完", "Done").into()
                } else {
                    mm(m.ms)
                }
            } else {
                String::new()
            };
            let used = p.text_right(&right, w - 67., y, 23., Bold, col);
            let name = take(p, &show.name, w - 240. - used, 29., Bold);
            p.text_mid(&name, 133., y - 14., 29., Bold, col);
            let info = mark.map_or(show.host.as_str(), |m| m.title.as_str());
            let sub = take(p, info, w - 240. - used, 22., Regular);
            p.text_mid(
                &sub,
                133.,
                y + 17.,
                22.,
                Regular,
                if i == *row { INK } else { MUTED },
            );
        }
        bar(p, shows.len(), *row);
    }
    hint(
        p,
        &[
            ("A", labels(zh, "选集", "Open")),
            ("Y", labels(zh, "播放", "Play")),
            ("X", labels(zh, "搜索", "Search")),
            ("B", labels(zh, "返回", "Back")),
        ],
    );
}

pub fn menu(p: &mut Painter, a: &App, art: &mut Art) {
    let (w, h, zh) = (p.w, p.h, a.zh);
    let (heading, row, options): (_, _, Vec<String>) = match a.active() {
        Page::Menu(i) => (
            labels(zh, "我的听单", "Library"),
            *i,
            MENU.iter()
                .map(|&(cn, en)| labels(zh, cn, en).into())
                .collect(),
        ),
        Page::Timer(i) => (
            labels(zh, "睡眠定时", "Sleep timer"),
            *i,
            (0..TIMER_MINUTES.len())
                .map(|j| timer_label(zh, j))
                .collect(),
        ),
        Page::Settings(i) => (
            labels(zh, "播放设置", "Listening"),
            *i,
            vec![
                format!(
                    "{}   {}×",
                    labels(zh, "播放速度", "Speed"),
                    SPEEDS[a.profile.speed]
                ),
                format!(
                    "{}  ·  {}",
                    labels(zh, "定时", "Timer"),
                    timer_label(zh, a.p.timer_choice)
                ),
                labels(zh, "停止播放", "Stop playback").into(),
            ],
        ),
        _ => return,
    };
    title(p, heading, &status(a));
    let show = &a.shelf[a.selected];
    let cx = w * 0.74;
    art.request(a, show);
    art::record(p, cx + 47., h * 0.46, 146., 37.);
    art.show(p, show, cx - 42., h * 0.46, 258., 0.);
    let name = take(p, &show.name, w * 0.42, 28., Bold);
    p.text_center(&name, cx, h * 0.46 + 176., 28., Bold, PAPER);
    for (i, label) in options.iter().enumerate() {
        let y = h * 0.49 + (i as f32 - (options.len() as f32 - 1.) / 2.) * 78.;
        let focus = row == i;
        if focus {
            p.rect(42., y - 25., 7., 50., 3., ORANGE);
        }
        p.text_mid(
            label,
            if focus { 76. } else { 66. },
            y,
            if focus { 41. } else { 34. },
            Bold,
            if focus { GOLD } else { MUTED },
        );
        if matches!(a.active(), Page::Menu(_)) && i < 2 {
            let n = if i == 0 {
                a.profile.recent.len()
            } else {
                a.profile.saved.len()
            };
            p.text_right(&format!("{n:02}"), 0.42 * w, y, 26., Bold, MUTED);
        }
    }
    hint(
        p,
        &[
            ("A", labels(zh, "确认", "Choose")),
            ("B", labels(zh, "返回", "Back")),
        ],
    );
}

pub fn search(p: &mut Painter, a: &App, k: &Keyboard) {
    let (w, h, zh) = (p.w, p.h, a.zh);
    title(
        p,
        labels(zh, "搜索专辑", "Search"),
        labels(zh, "Y   手机输入", "Y   Phone input"),
    );
    let input = if k.text.is_empty() {
        labels(zh, "拼音、首字母或专辑编号", "Pinyin, initials or album ID")
    } else {
        &k.text
    };
    let name = take(p, input, w - 100., 42., Bold);
    p.text_mid(
        &name,
        46.,
        135.,
        42.,
        Bold,
        if k.text.is_empty() { MUTED } else { PAPER },
    );
    p.line(44., 177., w - 44., 177., 2., alpha(PAPER, 0.27));
    let dx = ((w * 0.49 - 48.) / 6.).min(88.);
    let dy = (h - 296.) / 6.;
    for (i, c) in KEYS.iter().enumerate() {
        let x = 46. + dx * (0.5 + (i % 6) as f32);
        let y = 201. + dy * (0.5 + (i / 6) as f32);
        let active = i == k.key && k.choice.is_none();
        if active {
            p.circle(x, y, dx.min(dy) * 0.44, ORANGE);
        }
        p.text_center(
            &char::from(*c).to_string(),
            x,
            y,
            32.,
            Bold,
            if active {
                INK
            } else if i >= 26 {
                GOLD
            } else {
                PAPER
            },
        );
    }
    let left = w * 0.53;
    p.text_mid(
        labels(zh, "R   选择搜索词", "R   Suggestions"),
        left + 14.,
        222.,
        24.,
        Bold,
        GOLD,
    );
    let rh = (h - 345.) / 7.;
    for (i, term) in k.matches.iter().enumerate() {
        let y = 255. + (i as f32 + 0.5) * rh;
        let color = line(p, left, y, w - left - 40., rh, k.choice == Some(i));
        let text = take(p, term, w - left - 79., 27., Regular);
        p.text_mid(&text, left + 15., y, 27., Regular, color);
    }
    hint(
        p,
        &[
            ("A", labels(zh, "输入", "Type")),
            ("B", labels(zh, "退格", "Delete")),
            ("X", labels(zh, "清空", "Clear")),
            ("START", labels(zh, "搜索", "Search")),
        ],
    );
}
pub fn scan(p: &mut Painter, zh: bool, qr: Option<&QrCode>, name: &str, desc: &str) {
    let (w, h) = (p.w, p.h);
    title(p, labels(zh, "手机连接", "Phone"), "");
    let text = take(p, name, w - 92., 38., Bold);
    p.text_center(&text, w / 2., 134., 38., Bold, PAPER);
    if let Some(q) = qr {
        let n = q.size();
        let cell = (344. * p.scale / (n + 8) as f32).floor().max(1.);
        let s = cell / p.scale;
        let x = ((w / 2. - s * n as f32 / 2.) * p.scale).round() / p.scale;
        let y = ((h / 2. - s * n as f32 / 2.) * p.scale).round() / p.scale;
        p.rect(
            x - 4. * s,
            y - 4. * s,
            (n + 8) as f32 * s,
            (n + 8) as f32 * s,
            0.,
            rgb(0xffffff),
        );
        for row in 0..n {
            for col in 0..n {
                if q.get_module(col, row) {
                    p.rect(x + col as f32 * s, y + row as f32 * s, s, s, 0., BASE);
                }
            }
        }
    }
    p.text_center(desc, w / 2., h - 138., 28., Regular, MUTED);
    hint(p, &[("B", labels(zh, "返回", "Close"))]);
}

pub fn jump(p: &mut Painter, zh: bool, a: &crate::catalog::Album, number: usize, place: usize) {
    let max = a.tracks.len();
    let (w, h) = (p.w, p.h);
    title(
        p,
        labels(zh, "跳到第几集？", "Go to episode"),
        &format!("1 — {max}"),
    );
    let count = max.ilog10() as usize + 1;
    let center = h * 0.435;
    let s = (w * 0.78 / count as f32).min(118.);
    for slot in 0..count {
        let pos = count - 1 - slot;
        let d = number / 10usize.pow(pos as u32) % 10;
        let x = w / 2. + (slot as f32 - (count - 1) as f32 / 2.) * s;
        let active = place == pos;
        let col = if active { ORANGE } else { PAPER };
        if active {
            p.rect(x - s * 0.42, center - 65., s * 0.84, 130., 8., col);
        }
        p.text_center(
            &d.to_string(),
            x,
            center,
            94.,
            Bold,
            if active { INK } else { col },
        );
        p.text_center(
            &((d + 1) % 10).to_string(),
            x,
            center - 111.,
            36.,
            Regular,
            alpha(col, 0.5),
        );
        p.text_center(
            &((d + 9) % 10).to_string(),
            x,
            center + 111.,
            36.,
            Regular,
            alpha(col, 0.5),
        );
    }
    let name = a
        .tracks
        .get(number.wrapping_sub(1))
        .map_or(labels(zh, "超出可选范围", "Out of range"), |t| {
            t.title.as_str()
        });
    let sub = take(p, name, w - 112., 31., Bold);
    p.text_center(
        &sub,
        w * 0.5,
        h - 166.,
        31.,
        Bold,
        if (1..=max).contains(&number) {
            PAPER
        } else {
            ORANGE
        },
    );
    hint(
        p,
        &[
            ("←→", labels(zh, "选位", "Digit")),
            ("↑↓", labels(zh, "调整", "Change")),
            ("A", labels(zh, "定位", "Go")),
            ("B", labels(zh, "取消", "Cancel")),
        ],
    );
}
