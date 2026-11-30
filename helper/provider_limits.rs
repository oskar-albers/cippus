use monocode_core::{
    provider::{self, Kind},
    scm, usage,
};

fn discover_harnesses(catalog: bool) {
    let known = Kind::ALL.into_iter().filter_map(|kind| {
        let path = if kind == Kind::Antigravity {
            scm::resolve_gui_binary("agy").or_else(|| provider::resolve(kind))
        } else {
            provider::resolve(kind)
        }
        .filter(|path| path.is_file());
        (catalog || path.is_some()).then(|| {
            serde_json::json!({
                "id": kind.id(), "name": kind.label(), "path": path,
            })
        })
    });
    let other = [
        ("gemini", "Gemini CLI"),
        ("copilot", "GitHub Copilot CLI"),
        ("aider", "Aider"),
        ("amp", "Amp"),
        ("augment", "Augment Code"),
        ("cline", "Cline"),
        ("goose", "Goose"),
        ("kilo", "Kilo Code"),
        ("qwen", "Qwen Code"),
        ("kiro-cli", "Kiro CLI"),
        ("droid", "Factory Droid"),
        ("codebuff", "Codebuff"),
        ("crush", "Crush"),
        ("trae", "Trae CLI"),
        ("mistral-vibe", "Mistral Vibe"),
        ("muse", "Muse Code"),
        ("kimi", "Kimi Code"),
        ("minimax", "MiniMax"),
        ("zcode", "ZCode"),
    ]
    .into_iter()
    .filter_map(|(command, name)| {
        let path = scm::resolve_gui_binary(command);
        (path.is_some() || (catalog && command == "gemini")).then(|| {
            serde_json::json!({
                "id": command, "name": name, "path": path,
            })
        })
    });
    let mut found: Vec<_> = known.chain(other).collect();
    found.sort_by(|a, b| a["name"].as_str().cmp(&b["name"].as_str()));
    println!("{}", serde_json::Value::Array(found));
}

fn main() {
    let arguments: Vec<_> = std::env::args().skip(1).collect();
    let has = |flag: &str| arguments.iter().any(|arg| arg == flag);
    if has("--discover") || has("--catalog") {
        discover_harnesses(has("--catalog"));
        return;
    }
    let json = has("--json");
    let skip_claude = has("--skip-claude");
    let only = arguments.iter().find_map(|arg| arg.strip_prefix("--only="));
    let native = ["antigravity", "claude", "codex", "opencode", "devin", "pi"];
    let extra = [
        "omp", "cursor", "grok", "muse", "kimi", "minimax", "zcode", "glm", "gemini",
    ];
    let providers: Vec<_> = if let Some(only) = only {
        native
            .into_iter()
            .chain(extra)
            .filter(|id| only.split(',').any(|wanted| *id == wanted))
            .collect()
    } else {
        native[..3].to_vec()
    };
    let mut quotas = serde_json::Map::new();
    let omp = std::sync::OnceLock::new();
    std::thread::scope(|scope| {
        let probes = providers
            .into_iter()
            .filter(|id| !skip_claude || *id != "claude")
            .map(|id| {
                let omp = &omp;
                (
                    id,
                    scope.spawn(move || {
                        if native.contains(&id) {
                            return usage::fetch(Kind::parse(id).expect("known provider"));
                        }
                        if matches!(id, "muse" | "zcode" | "gemini") {
                            return usage::fetch_extra_usage(id, None);
                        }
                        if id == "glm" {
                            let direct = usage::fetch_extra_usage(id, None);
                            if direct.as_ref().err().is_none_or(|error| !error.unavailable) {
                                return direct;
                            }
                        }
                        let payload = omp.get_or_init(usage::read_omp_usage);
                        match payload {
                            Ok(value) => usage::fetch_extra_usage(id, Some(value)),
                            Err(error) if id != "glm" => Err(error.clone()),
                            Err(_) => usage::fetch_extra_usage(id, None),
                        }
                    }),
                )
            })
            .collect::<Vec<_>>();
        for (id, probe) in probes {
            let result = probe.join().expect("quota reader panicked");
            if json {
                if id == "claude" {
                    let retry_after = result.as_ref().err().and_then(|error| {
                        error
                            .message
                            .strip_prefix("Claude quota rate limited; retry after ")?
                            .strip_suffix(" seconds")?
                            .parse::<u64>()
                            .ok()
                    });
                    if let Some(seconds) = retry_after {
                        quotas.insert(id.into(), serde_json::json!({"retryAfter": seconds}));
                    }
                }
                match result {
                    Ok(snapshot) => {
                        let mut data = serde_json::Map::new();
                        for (key, minutes) in [
                            ("fiveHour", 300),
                            ("daily", 1440),
                            ("weekly", 10_080),
                            ("monthly", 43_200),
                        ] {
                            if let Some(window) = snapshot
                                .windows
                                .iter()
                                .filter(|w| w.minutes == minutes)
                                .max_by(|a, b| a.used_percent.total_cmp(&b.used_percent))
                            {
                                data.insert(
                                    key.into(),
                                    serde_json::json!(100. - window.used_percent.clamp(0., 100.)),
                                );
                                data.insert(
                                    format!("{key}Reset"),
                                    serde_json::json!(window.resets_at),
                                );
                            }
                        }
                        quotas.insert(id.into(), data.into());
                    }
                    Err(error) => {
                        let entry = quotas.entry(id).or_insert_with(|| serde_json::json!({}));
                        entry["error"] = error.message.into();
                    }
                }
                continue;
            }
            println!("{}", Kind::parse(id).map_or(id, Kind::label));
            match result {
                Ok(snapshot) => {
                    for (i, window) in snapshot.windows.iter().enumerate() {
                        let group = snapshot.window_groups.get(i).map_or("", String::as_str);
                        println!(
                            "  {:<3} {:>3.0}% remaining  {:<21} {}",
                            window.label(),
                            100. - window.used_percent.clamp(0., 100.),
                            window.reset_label(usage::now_ms()),
                            group,
                        );
                    }
                }
                Err(error) => println!("  {}", error.message),
            }
            println!();
        }
    });
    if json {
        println!("{}", serde_json::Value::Object(quotas));
    }
}
