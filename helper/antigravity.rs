use super::{now_ms, FetchError, Snapshot, Window};
use std::process::Command;

pub(super) fn fetch() -> Result<Snapshot, FetchError> {
    let binary = crate::scm::resolve_gui_binary("agy")
        .ok_or_else(|| FetchError::unavailable("Install and sign in to the Antigravity CLI."))?;
    let output = Command::new(binary)
        .current_dir(std::env::temp_dir())
        .args([
            "--print-timeout",
            "10s",
            "--output-format",
            "text",
            "-p",
            "/usage",
        ])
        .output()
        .map_err(|err| FetchError::failed(err.to_string()))?;
    if !output.status.success() {
        return Err(FetchError::failed(
            "Could not read Antigravity quotas. Check agy sign-in and try refreshing.",
        ));
    }
    parse(&String::from_utf8_lossy(&output.stdout))
}

fn parse(output: &str) -> Result<Snapshot, FetchError> {
    let mut snapshot = Snapshot {
        updated_at: now_ms(),
        ..Default::default()
    };
    for line in output.lines() {
        let fields: Vec<_> = line.split('\t').map(str::trim).collect();
        let [group, limit, percent, reset] = fields.as_slice() else {
            continue;
        };
        let minutes = match *limit {
            "Five Hour Limit Remaining" => 300,
            "Weekly Limit Remaining" => 10_080,
            _ => continue,
        };
        let Some(remaining) = percent
            .strip_suffix('%')
            .and_then(|n| n.parse::<f64>().ok())
        else {
            continue;
        };
        if group.is_empty() || !(0. ..=100.).contains(&remaining) {
            continue;
        }
        snapshot.window_groups.push((*group).into());
        snapshot.windows.push(Window {
            used_percent: 100. - remaining,
            minutes,
            resets_at: chrono::DateTime::parse_from_rfc3339(reset)
                .ok()
                .map(|date| date.timestamp_millis()),
        });
    }
    if snapshot.windows.is_empty() {
        return Err(FetchError::failed(
            "Antigravity CLI did not report model quotas.",
        ));
    }
    Ok(snapshot)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_grouped_remaining_percentages_and_resets() {
        let snapshot = parse(concat!(
            "Gemini Models\tWeekly Limit Remaining\t83%\t2026-12-06T12:53:51Z\n",
            "Claude and GPT models\tFive Hour Limit Remaining\t100%\t2026-11-30T01:54:48Z\n",
            "Gemini Models\tFive Hour Limit Remaining\t101%\t2026-11-29T23:33:23Z\n",
        ))
        .unwrap();
        assert_eq!(
            snapshot.window_groups,
            ["Gemini Models", "Claude and GPT models"]
        );
        assert_eq!(snapshot.windows.len(), 2);
        assert_eq!(snapshot.windows[0].used_percent, 17.);
        assert_eq!(snapshot.windows[0].minutes, 10_080);
        assert_eq!(snapshot.windows[0].resets_at, Some(1_796_561_631_000));
        assert_eq!(snapshot.windows[1].used_percent, 0.);
        assert_eq!(snapshot.windows[1].minutes, 300);
        assert!(parse("sign in first").is_err());
    }
}
