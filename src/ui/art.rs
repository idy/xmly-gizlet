use super::{INK, ORANGE, PAPER};
use crate::{app::App, catalog::Show};
use image::RgbaImage;
use raylib_sys as rl;
use rayui::{
    paint::Painter,
    platform::fonts::Weight::Bold,
    theme::{rgb, rgba},
};
use std::collections::{HashSet, VecDeque};

// Store vertically flipped pixels once. rayui's perspective painter expects
// render-target orientation. All GPU work stays on the thread that owns GL.
struct Sleeve(rl::Texture2D);
impl Sleeve {
    fn upload(mut image: RgbaImage) -> Option<Self> {
        image::imageops::flip_vertical_in_place(&mut image);
        let buffer = rl::Image {
            width: image.width() as i32,
            height: image.height() as i32,
            data: image.as_mut_ptr().cast(),
            mipmaps: 1,
            format: rl::PixelFormat::PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 as i32,
        };
        // SAFETY: the packed RGBA buffer is alive throughout this synchronous upload.
        let tex = unsafe { rl::LoadTextureFromImage(buffer) };
        if tex.id == 0 {
            return None;
        }
        unsafe { rl::SetTextureFilter(tex, rl::TextureFilter::TEXTURE_FILTER_BILINEAR as i32) }
        Some(Self(tex))
    }
}
impl Drop for Sleeve {
    fn drop(&mut self) {
        unsafe { rl::UnloadTexture(self.0) }
    }
}
#[derive(Default)]
pub struct Art {
    loaded: VecDeque<(u64, Sleeve)>,
    requests: HashSet<u64>,
    failed: HashSet<(u64, bool)>,
}
impl Art {
    pub fn ready(&self, id: u64) -> bool {
        self.loaded.iter().any(|(k, _)| *k == id)
    }
    pub fn receive(&mut self, id: u64, image: Option<RgbaImage>, has_url: bool) {
        self.requests.remove(&id);
        if let Some(tex) = image.and_then(Sleeve::upload) {
            self.loaded.retain(|(i, _)| *i != id);
            self.loaded.push_front((id, tex));
            self.loaded.truncate(14);
        } else {
            self.failed.insert((id, has_url));
        }
    }
    pub fn request(&mut self, a: &App, show: &Show) {
        if let Some(idx) = self.loaded.iter().position(|(id, _)| *id == show.id) {
            if idx != 0 {
                let pair = self.loaded.remove(idx).unwrap();
                self.loaded.push_front(pair);
            }
            return;
        }
        let show = a.album(show.id).map_or(show, |book| &book.show);
        if self.requests.contains(&show.id)
            || self.failed.contains(&(show.id, !show.artwork.is_empty()))
        {
            return;
        }
        if a.network.art.try_send(show.clone()).is_ok() {
            self.requests.insert(show.id);
        }
    }
    pub fn show(&self, p: &mut Painter, show: &Show, cx: f32, cy: f32, size: f32, turn: f32) {
        if let Some((_, tex)) = self.loaded.iter().find(|(id, _)| *id == show.id) {
            p.turned(
                tex.0,
                cx,
                cy,
                size,
                size,
                turn,
                1. - turn.abs() / 88.,
                1200.,
            );
        } else {
            // A printed mountain jacket keeps the shelf usable without artwork.
            let x = cx - size / 2.;
            let y = cy - size / 2.;
            let a = show.id as usize % 4;
            let sky = [0xef7d48, 0x77ada0, 0xd8a54b, 0x8a97c5][a];
            let back = [0x954631, 0x39766e, 0x845630, 0x544a77][a];
            p.rect(x, y, size, size, 1., rgb(sky));
            p.circle(cx + size * 0.19, cy + size * 0.005, size * 0.19, PAPER);
            for (i, peaks) in [
                [0.65, 0.42, 0.53, 0.31, 0.54, 0.46, 0.7],
                [0.76, 0.63, 0.68, 0.5, 0.72, 0.66, 0.77],
            ]
            .iter()
            .enumerate()
            {
                let color = if i == 0 { rgb(back) } else { INK };
                for (j, w) in peaks.windows(2).enumerate() {
                    let left = x + size * j as f32 / 6.;
                    let right = left + size / 6.;
                    let bottom = y + size;
                    p.triangle(
                        (left, y + w[0] * size),
                        (left, bottom),
                        (right, bottom),
                        color,
                    );
                    p.triangle(
                        (left, y + w[0] * size),
                        (right, bottom),
                        (right, y + w[1] * size),
                        color,
                    );
                }
            }
            if size >= 100. {
                let lines = p.wrap(&show.name, size * 0.86, size * 0.105, Bold);
                for (j, l) in lines.iter().take(2).enumerate() {
                    p.text_mid(
                        l,
                        x + size * 0.07,
                        y + size * (0.115 + j as f32 * 0.126),
                        size * 0.105,
                        Bold,
                        INK,
                    );
                }
                p.text_mid(
                    "XM   /   FM",
                    x + size * 0.076,
                    y + size * 0.90,
                    size * 0.063,
                    Bold,
                    PAPER,
                );
            }
            if turn != 0. {
                p.rect(x, y, size, size, 0., rgba(0x0b191b, 95));
            }
        }
    }
}

pub fn mountain(p: &Painter, x: f32, y: f32, u: f32) {
    for (i, f) in [0.34, 0.72, 1., 0.52, 0.78, 0.36].iter().enumerate() {
        p.rect(
            x + i as f32 * u * 0.22,
            y - u * f / 2.,
            u * 0.14,
            u * f,
            u * 0.07,
            ORANGE,
        );
    }
}
pub fn record(p: &Painter, cx: f32, cy: f32, r: f32, angle: f32) {
    p.circle(cx, cy, r + 1., rgb(0x536563));
    p.circle(cx, cy, r, rgb(0x0a1014));
    for i in 0..16 {
        let a = r * (0.36 + i as f32 * 0.039);
        p.ring(cx, cy, a, a + 1.2, 0., 360., rgb(0x263033));
    }
    for a in [angle + 32., angle + 206.] {
        p.ring(cx, cy, r * 0.34, r * 0.973, a, a + 21., rgba(0xc4e8db, 24));
        p.ring(
            cx,
            cy,
            r * 0.34,
            r * 0.973,
            a + 23.,
            a + 26.,
            rgba(0xc4e8db, 50),
        );
    }
    p.circle(cx, cy, r * 0.334, ORANGE);
    p.circle(cx, cy, r * 0.085, PAPER);
    p.circle(cx, cy, r * 0.036, INK);
}
