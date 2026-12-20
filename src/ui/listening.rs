use super::*;
use std::f32::consts::TAU;

pub fn shelf(p: &mut Painter, a: &App, art: &mut Art) {
    let (w, h, zh) = (p.w, p.h, a.zh);
    let cx = w / 2.;
    let cy = h * 0.386;
    let n = a.shelf.len();
    let show = &a.shelf[a.selected];
    let mark = a.profile.latest(show.id);
    let now = a.p.queue.as_ref().filter(|q| q.album.show.id == show.id);
    let count = format!("{:02}   /   {:02}", a.selected + 1, n);
    p.gradient_v(0., 0., w, h * 0.58, rgb(0x203735), BASE);
    title(p, labels(zh, "喜马拉雅  FM", "Ximalaya FM"), &count);
    if a.profile.saved(show.id) {
        let x = w - 215.;
        p.circle(x - 6., 46., 8., ORANGE);
        p.circle(x + 6., 46., 8., ORANGE);
        p.triangle((x - 13., 49.), (x, 63.), (x + 13., 49.), ORANGE);
    }
    // Wrap the record rack continuously. Paint outer covers first, so the
    // nearest jacket occludes the others during a fast directional repeat.
    let size = (h * 0.49).min(w * 0.375);
    let spacing = (w * 0.402).min(size * 1.16);
    let mut slots: Vec<_> = (-4i32..=4)
        .map(|i| {
            let at = (a.selected as i32 + i).rem_euclid(n as i32) as usize;
            (i as f32 + a.slide, at)
        })
        .filter(|(d, _)| d.abs() * spacing < cx + size / 2.)
        .collect();
    slots.sort_by(|a, b| b.0.abs().total_cmp(&a.0.abs()));
    for &(_, i) in slots.iter().rev() {
        art.request(a, &a.shelf[i]);
    }
    for (offset, i) in slots {
        let t = offset.abs().min(1.);
        let x = cx + offset * spacing;
        let y = cy + t * 9.;
        let width = size * (1. - t * 0.30);
        let turn = offset.clamp(-1., 1.) * 32.;
        let side = width * 0.5;
        let bring = (1. - t * 2.).max(0.);
        if bring > 0. {
            let r = side * 0.958;
            art::record(
                p,
                x + side * 0.51 * bring,
                y,
                r,
                if now.is_some() && a.p.active() {
                    a.p.motor_ms(SPEEDS[a.profile.speed]) * 0.012
                } else {
                    0.
                },
            );
            p.rect(
                x - side - 3.,
                y - side + 10.,
                width + 6.,
                width,
                2.,
                rgba(0x000000, 110),
            );
            p.rect(
                x - side - 3.,
                y - side - 3.,
                width + 6.,
                width + 6.,
                2.,
                alpha(PAPER, bring),
            );
        }
        art.show(p, &a.shelf[i], x, y, width, turn);
        if t < 0.05 {
            p.rect(x - side + 6., y - side, 2., width, 0., rgba(0x000000, 55));
            p.rect(x - side + 9., y - side, 1., width, 0., rgba(0xffffff, 60));
        }
    }
    let dial = cy + size * 0.5 + 35.;
    for i in -24i32..=24 {
        let l = if i == 0 {
            24.
        } else if i % 5 == 0 {
            13.
        } else {
            6.
        };
        let c = if i == 0 {
            ORANGE
        } else {
            alpha(MUTED, 0.55 - i.abs() as f32 * 0.017)
        };
        p.rect(cx + i as f32 * 11. - 1.5, dial - l / 2., 3., l, 1., c);
    }
    let top = h - 178.;
    let name = take(p, &show.name, w - 96., 46., Bold);
    p.text_center(&name, cx, top, 46., Bold, PAPER);
    let line = if let Some(q) = now {
        format!("{}   ·   {}", mm(a.p.ms), q.track().title)
    } else if let Some(m) = mark {
        format!(
            "{}   ·   {}",
            if m.finished {
                labels(zh, "已听完", "Finished").to_string()
            } else {
                mm(m.ms)
            },
            m.title
        )
    } else if let Some(book) = a.album(show.id) {
        format!(
            "{}   ·   {} {}",
            if show.host.is_empty() {
                &book.show.host
            } else {
                &show.host
            },
            book.tracks.len(),
            labels(zh, "集", "episodes")
        )
    } else {
        show.host.clone()
    };
    let sub = take(p, &line, w - 120., 28., Regular);
    p.text_center(
        &sub,
        cx,
        top + 56.,
        28.,
        Regular,
        if now.is_some() || mark.is_some() {
            GOLD
        } else {
            MUTED
        },
    );
    let action = if now.is_some() && a.p.active() {
        labels(zh, "正在听", "Playing")
    } else if mark.is_some() {
        labels(zh, "续听", "Resume")
    } else {
        labels(zh, "播放", "Play")
    };
    hint(
        p,
        &[
            ("A", action),
            ("↓", labels(zh, "选集", "Episodes")),
            ("X", labels(zh, "搜索", "Search")),
            ("Y", labels(zh, "收藏", "Save")),
            ("B", labels(zh, "听单", "Library")),
        ],
    );
}

fn screw(p: &Painter, x: f32, y: f32, angle: f32) {
    p.circle(x, y, 8., rgb(0x182728));
    p.circle(x, y - 1., 5.2, rgb(0x9aab9d));
    p.rect_rot(x, y - 1., 8., 2., angle, INK);
    p.rect_rot(x, y - 1., 8., 2., angle + 90., INK);
}
// A constant tape thickness makes squared spool radius proportional to the
// remaining length. Each reel advances at the corresponding angular speed.
fn reel(p: &Painter, x: f32, y: f32, fill: f32, angle: f32) {
    let tape = (39. * 39. + fill * (77. * 77. - 39. * 39.)).sqrt();
    p.circle(x, y, tape, rgb(0x171819));
    p.circle(x, y, tape - 3., rgb(0x3e302b));
    p.circle(x, y, 38., PAPER);
    p.circle(x, y, 26., rgb(0x162125));
    for i in 0..6 {
        let a = angle + TAU * i as f32 / 6.;
        let (s, c) = a.sin_cos();
        p.rect_rot(x + 23. * c, y + 23. * s, 12., 7., a.to_degrees(), PAPER);
        p.circle(x + 32. * c, y + 32. * s, 2.8, rgb(0xaf9b76));
    }
}
fn tape(p: &mut Painter, a: &App, art: &mut Art, fill: f32) {
    let q = a.p.queue.as_ref().unwrap();
    let x = p.w / 2. - 320.;
    let y = p.h * 0.36 - 164.;
    let ink = rgb(0x182b2d);
    let frame = rgb(0x44635b);
    p.rect(x - 4., y + 9., 648., 338., 22., rgba(0x010304, 180));
    p.rect(x, y, 640., 338., 20., frame);
    p.outline(x, y, 640., 338., 20., 2., rgb(0x739282));
    p.rect(x + 12., y + 12., 616., 314., 12., rgb(0x304840));
    for i in 0..30 {
        p.rect(
            x + 20.,
            y + 20. + i as f32 * 10.,
            600.,
            2.,
            0.,
            alpha(INK, 0.3),
        );
    }
    p.rect(x + 32., y + 25., 576., 243., 10., PAPER);
    p.rect(x + 32., y + 121., 576., 100., 0., rgb(0xf7783c));
    for (i, c) in [0xf8b750, 0xd95432, 0x204342].into_iter().enumerate() {
        p.rect(x + 32., y + 220. + i as f32 * 10., 576., 10., 0., rgb(c));
    }
    let show = &q.album.show;
    art.request(a, show);
    art.show(p, show, x + 92., y + 74., 76., 0.);
    let name = take(p, &show.name, 355., 30., Bold);
    p.text_mid(&name, x + 146., y + 59., 30., Bold, ink);
    let author = take(p, &show.host, 335., 21., Regular);
    p.text_mid(&author, x + 147., y + 92., 21., Regular, rgb(0x496059));
    p.line(x + 513., y + 42., x + 513., y + 104., 2., alpha(ink, 0.45));
    p.text_center(
        &format!("{:02}", q.index + 1),
        x + 558.,
        y + 65.,
        32.,
        Bold,
        ink,
    );
    p.text_center(
        &format!("/ {}", q.album.tracks.len()),
        x + 558.,
        y + 94.,
        18.,
        Bold,
        ink,
    );
    // The little viewing window reveals the tape and two cogged spindles.
    let cy = y + 183.;
    p.rect(x + 112., cy - 52., 416., 104., 52., ink);
    p.rect(x + 117., cy - 47., 406., 94., 47., rgb(0x64716a));
    p.push_clip(rayui::geom::Rect::new(x + 122., cy - 44., 396., 88.));
    let seconds = a.p.motor_ms(SPEEDS[a.profile.speed]) / 1000.;
    let total = a.p.length.max(1) as f32 / 1000.;
    let phase = |fraction: f32| 4. * total * ((1. + 3. * fraction).sqrt() - 1.) / 3.;
    let l = if a.p.length == 0 {
        seconds
    } else {
        phase(1.) - phase(1. - fill)
    };
    let r = if a.p.length == 0 {
        seconds
    } else {
        phase(fill)
    };
    reel(p, x + 204., cy, 1. - fill, l);
    reel(p, x + 436., cy, fill, r);
    for i in 0..9 {
        let h = if i % 4 == 0 { 24. } else { 12. };
        p.rect(x + 288. + 8. * i as f32, cy - h / 2., 2., h, 0., PAPER);
    }
    p.pop_clip();
    p.text_mid("A", x + 56., cy, 44., Bold, ink);
    for (i, f) in [0.36, 0.7, 1., 0.5, 0.78, 0.42].iter().enumerate() {
        p.rect(
            x + 543. + i as f32 * 7.,
            cy - 16. * f,
            4.5,
            32. * f,
            2.,
            ink,
        );
    }
    for (dx, dy, angle) in [
        (20., 20., 40.),
        (620., 20., 75.),
        (20., 318., 15.),
        (620., 318., 58.),
        (320., 283., 6.),
    ] {
        screw(p, x + dx, y + dy, angle);
    }
    for i in 0..=1 {
        let x = x + 158. + i as f32 * 324.;
        p.circle(x, y + 313., 11., ink);
        p.circle(x, y + 313., 6., BASE);
    }
    for i in 0..=1 {
        let x = x + 205. + i as f32 * 230.;
        p.rect(x, y + 301., 15., 21., 4., ink);
    }
    p.rect(x + 254., y + 308., 132., 7., 3., ink);
}
pub fn player(p: &mut Painter, a: &App, art: &mut Art) {
    let (w, h, zh) = (p.w, p.h, a.zh);
    let cx = w / 2.;
    let player = &a.p;
    let Some(q) = &player.queue else { return };
    p.gradient_v(0., 0., w, h * 0.8, rgb(0x1a3131), BASE);
    let state = match player.status {
        Status::Loading(n) => format!("{}  {n}%", labels(zh, "缓冲中", "Buffering")),
        Status::Playing => labels(zh, "正在播放", "Now playing").into(),
        Status::Paused => labels(zh, "已暂停", "Paused").into(),
        Status::Finished => labels(zh, "本集已听完", "Finished").into(),
        Status::Failed => labels(zh, "播放中断", "Stopped").into(),
    };
    title(p, &state, &status(a));
    let frac = if player.length == 0 {
        0.
    } else {
        (player.motor_ms(SPEEDS[a.profile.speed]) / player.length as f32).clamp(0., 1.)
    };
    tape(p, a, art, frac);
    let text = if player.status == Status::Failed {
        if zh {
            &player.error
        } else {
            "Can't play this episode. Press A to retry."
        }
    } else {
        &q.track().title
    };
    let width = (w - 108.).min(1150.);
    let lines = p.wrap(text, width, 37., Bold);
    let y = h - 218.;
    let lines = if lines.len() > 2 {
        vec![
            lines[0].clone(),
            take(p, &lines[1..].join(""), width, 37., Bold),
        ]
    } else {
        lines
    };
    for (i, l) in lines.iter().enumerate() {
        p.text_center(
            l,
            cx,
            y + 37. * i as f32 + if lines.len() == 1 { 18. } else { 0. },
            37.,
            Bold,
            if player.status == Status::Failed {
                GOLD
            } else {
                PAPER
            },
        );
    }
    position(
        p,
        cx - width / 2.,
        h - 144.,
        width,
        if player.length == 0 { 0. } else { frac },
    );
    p.text_mid(&mm(player.ms), cx - width / 2., h - 108., 26., Bold, PAPER);
    let rem = if player.length > 0 {
        format!("−{}", mm(player.length.saturating_sub(player.ms)))
    } else {
        String::from("--:--")
    };
    p.text_right(&rem, cx + width / 2., h - 108., 26., Bold, MUTED);
    p.text_center("← 15s           30s →", cx, h - 108., 22., Regular, MUTED);
    let action = match player.status {
        Status::Failed => labels(zh, "重试", "Retry"),
        _ if player.active() => labels(zh, "暂停", "Pause"),
        _ => labels(zh, "播放", "Play"),
    };
    hint(
        p,
        &[
            ("A", action),
            ("L/R", labels(zh, "切集", "Skip")),
            ("X", labels(zh, "倍速", "Speed")),
            ("Y", labels(zh, "队列", "Queue")),
            ("SEL", labels(zh, "定时", "Sleep")),
        ],
    );
}
