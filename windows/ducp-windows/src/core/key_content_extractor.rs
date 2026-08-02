use regex::Regex;

use super::settings::TextStrategy;

#[derive(Default)]
pub struct KeyContentExtractor;

#[derive(Debug)]
struct Match<'a> {
    start: usize,
    end: usize,
    value: &'a str,
}

impl KeyContentExtractor {
    /// Keeps short and single-line selections intact. Long multi-line text is reduced only when
    /// it contains one of ducp's explicit deterministic patterns; no semantic or AI inference is
    /// involved.
    pub fn resolved_text(&self, text: &str, strategy: TextStrategy) -> String {
        if strategy != TextStrategy::KeyContent
            || text
                .chars()
                .filter(|character| !character.is_whitespace())
                .count()
                <= 120
            || !text.contains(['\n', '\r'])
        {
            return text.to_owned();
        }

        let matches = explicit_matches(text);
        if matches.is_empty() {
            text.to_owned()
        } else {
            matches.join("\n")
        }
    }
}

fn explicit_matches(text: &str) -> Vec<String> {
    let code_blocks = code_blocks(text);
    let mut found = Vec::new();
    found.extend(captures(text, field_label_regex(), 1));
    found.extend(matches(text, url_regex()));
    found.extend(matches(text, email_regex()));
    found.extend(matches(text, phone_regex()));
    found.extend(captures(text, list_item_regex(), 1));
    found.extend(table_cell_matches(text));

    found.retain(|candidate| {
        !code_blocks
            .iter()
            .any(|block| block.start <= candidate.start && candidate.end <= block.end)
    });

    let mut ordered = code_blocks;
    ordered.extend(found);
    ordered.sort_by_key(|candidate| candidate.start);

    let mut values = Vec::new();
    for candidate in ordered {
        let value = candidate.value.trim();
        if !value.is_empty() && !values.iter().any(|existing| existing == value) {
            values.push(value.to_owned());
        }
    }
    values
}

fn captures<'a>(text: &'a str, regex: &Regex, group: usize) -> Vec<Match<'a>> {
    regex
        .captures_iter(text)
        .filter_map(|captures| {
            let full = captures.get(0)?;
            let value = captures.get(group)?;
            Some(Match {
                start: full.start(),
                end: full.end(),
                value: value.as_str(),
            })
        })
        .collect()
}

fn matches<'a>(text: &'a str, regex: &Regex) -> Vec<Match<'a>> {
    regex
        .find_iter(text)
        .map(|matched| Match {
            start: matched.start(),
            end: matched.end(),
            value: matched.as_str(),
        })
        .collect()
}

fn code_blocks(text: &str) -> Vec<Match<'_>> {
    captures(text, code_block_regex(), 1)
}

fn table_cell_matches(text: &str) -> Vec<Match<'_>> {
    let lines = line_spans(text);
    let mut result = Vec::new();

    for (index, line) in lines.iter().enumerate() {
        if !is_separator_row(line.text) || index == 0 {
            continue;
        }
        let columns = cell_count(line.text);
        let header = &lines[index - 1];
        if columns == 0 || !is_table_row(header.text, columns) {
            continue;
        }
        append_cells(text, header, &mut result);

        let mut data_index = index + 1;
        while let Some(data_line) = lines.get(data_index) {
            if !is_table_row(data_line.text, columns) {
                break;
            }
            append_cells(text, data_line, &mut result);
            data_index += 1;
        }
    }
    result
}

#[derive(Clone, Copy)]
struct LineSpan<'a> {
    start: usize,
    text: &'a str,
}

fn line_spans(text: &str) -> Vec<LineSpan<'_>> {
    let mut result = Vec::new();
    let mut start = 0;
    for line_with_end in text.split_inclusive('\n') {
        let line = line_with_end.strip_suffix('\n').unwrap_or(line_with_end);
        let line = line.strip_suffix('\r').unwrap_or(line);
        result.push(LineSpan { start, text: line });
        start += line_with_end.len();
    }
    if start < text.len() {
        result.push(LineSpan {
            start,
            text: &text[start..],
        });
    }
    result
}

fn is_separator_row(row: &str) -> bool {
    let mut inner = row.trim_matches(char::is_whitespace);
    if let Some(stripped) = inner.strip_prefix('|') {
        inner = stripped;
    }
    if let Some(stripped) = inner.strip_suffix('|') {
        inner = stripped;
    }
    !inner.is_empty()
        && inner
            .chars()
            .all(|character| character.is_whitespace() || matches!(character, '|' | '-' | ':'))
}

fn is_table_row(row: &str, columns: usize) -> bool {
    row.contains('|') && !is_separator_row(row) && cell_count(row) == columns
}

fn cell_count(row: &str) -> usize {
    let mut inner = row.trim_matches(char::is_whitespace);
    if let Some(stripped) = inner.strip_prefix('|') {
        inner = stripped;
    }
    if let Some(stripped) = inner.strip_suffix('|') {
        inner = stripped;
    }
    inner.split('|').count()
}

fn append_cells<'a>(text: &'a str, line: &LineSpan<'a>, result: &mut Vec<Match<'a>>) {
    let mut segment_start = 0;
    for segment in line.text.split_inclusive('|') {
        let value_end = segment.strip_suffix('|').map_or(segment.len(), str::len);
        let raw = &segment[..value_end];
        let value = raw.trim_matches(char::is_whitespace);
        if !value.is_empty() {
            let leading = raw.len() - raw.trim_start_matches(char::is_whitespace).len();
            let start = line.start + segment_start + leading;
            result.push(Match {
                start,
                end: start + value.len(),
                value: &text[start..start + value.len()],
            });
        }
        segment_start += segment.len();
    }
}

fn field_label_regex() -> &'static Regex {
    static REGEX: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    REGEX.get_or_init(|| {
        Regex::new(r"(?mi)^[ \t]*(?:Key|URL|关键词|链接)[ \t]*[:：][ \t]*(.+)$")
            .expect("field label regex is valid")
    })
}

fn url_regex() -> &'static Regex {
    static REGEX: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    REGEX.get_or_init(|| Regex::new(r"https?://[^\s]+").expect("URL regex is valid"))
}

fn email_regex() -> &'static Regex {
    static REGEX: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    REGEX.get_or_init(|| {
        Regex::new(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}").expect("email regex is valid")
    })
}

fn phone_regex() -> &'static Regex {
    static REGEX: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    REGEX.get_or_init(|| {
        Regex::new(
            r"(?:\+?\d{1,3}[\s.-]?)?(?:\(\d{2,5}\)[\s.-]?)?\d{3,4}[\s.-]\d{3,4}(?:[\s.-]\d{3,4})?",
        )
        .expect("phone regex is valid")
    })
}

fn list_item_regex() -> &'static Regex {
    static REGEX: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    REGEX.get_or_init(|| {
        Regex::new(r"(?m)^[ \t]*(?:-|\*|\d+\.)[ \t]+(.+)$").expect("list regex is valid")
    })
}

fn code_block_regex() -> &'static Regex {
    static REGEX: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    REGEX.get_or_init(|| {
        Regex::new(r"(?m)^[ \t]{0,3}```[^\n]*\r?\n(?s:(.*?))(?:^[ \t]{0,3}```[ \t]*(?:\r?\n|$)|\z)")
            .expect("code block regex is valid")
    })
}
