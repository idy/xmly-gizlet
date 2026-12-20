use crate::profile::Profile;
use pinyin::ToPinyin;
use std::collections::HashSet;

pub const KEYS: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890";
const TERMS: &str = "相声 评书 历史 有声书 睡前故事 读书 脱口秀 知识 科技 文学 自然 旅行 访谈 童话 亲子 英语 商业 财经 电台 广播剧 散文 古典音乐 中国历史 诗歌 白噪音 故事会 三体 明朝那些事儿 单田芳 郭德纲 于谦 侯宝林 马三立 西游记 红楼梦 三国演义 水浒传 聊斋志异 七侠五义 岳飞传 济公传 资治通鉴 唐诗 宋词 神话 百家讲坛 科学史评话 为你读诗 经典传统相声 盗墓笔记 鲁迅 史记 经济学 心理学 晓书童 世界史 小说 国学 神探 武侠 侦探 放松 助眠 喜剧 广播 逻辑 电影 英语口语 喜马拉雅";

#[derive(Default)]
pub struct Keyboard {
    pub text: String,
    pub key: usize,
    pub choice: Option<usize>,
    pub matches: Vec<String>,
}
impl Keyboard {
    pub fn update(&mut self, s: &Profile) {
        self.choice = None;
        let query = self.text.to_lowercase();
        let mut seen = HashSet::new();
        let mut candidates = vec![];
        for label in s
            .queries
            .iter()
            .map(String::as_str)
            .chain(TERMS.split_whitespace())
            .chain(s.recent.iter().chain(&s.saved).map(|a| a.name.as_str()))
        {
            if !seen.insert(label) {
                continue;
            }
            let mut full = String::new();
            let mut initials = String::new();
            for p in label.to_pinyin().flatten() {
                full.push_str(p.plain());
                initials.push_str(p.first_letter());
            }
            let rank = if query.is_empty() || full == query || initials == query {
                0
            } else if full.starts_with(&query) || initials.starts_with(&query) {
                1
            } else if full.contains(&query)
                || initials.contains(&query)
                || label.to_lowercase().contains(&query)
            {
                2
            } else {
                continue;
            };
            candidates.push((rank, label));
        }
        candidates.sort_by_key(|x| x.0);
        self.matches = candidates
            .into_iter()
            .take(6)
            .map(|x| x.1.to_owned())
            .collect();
        if !query.is_empty() {
            self.matches.push(self.text.clone())
        }
    }
    pub fn current(&self) -> Option<&str> {
        self.matches
            .get(self.choice.unwrap_or(0))
            .map(String::as_str)
    }
}
#[test]
fn pinyin_and_initials() {
    for (q, name) in [
        ("GdG", "郭德纲"),
        ("santi", "三体"),
        ("sgyy", "三国演义"),
        ("5411224", "5411224"),
    ] {
        let mut k = Keyboard {
            text: q.into(),
            ..Default::default()
        };
        k.update(&Profile::default());
        assert_eq!(k.current(), Some(name));
    }
}
