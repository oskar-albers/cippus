use super::{now_ms, FetchError, Snapshot, Window};
use crate::{accounts::login, provider::Kind};
use serde_json::Value;
use std::{io::Read, time::Duration};

pub fn read_omp_usage() -> Result<Value, FetchError> {
    let output = login::cli_output(
        Kind::Omp,
        &["usage", "--json", "--redact", "--no-extensions"],
        &Default::default(),
    )
    .map_err(FetchError::unavailable)?;
    serde_json::from_str(&output)
        .map_err(|_| FetchError::failed("Update Oh My Pi to a version with JSON quota reporting."))
}

pub fn fetch_extra_usage(id: &str, omp: Option<&Value>) -> Result<Snapshot, FetchError> {
    match id {
        "gemini" => fetch_gemini(),
        "muse" => {
            let output = login::named_cli_output("muse", &["usage", "--json"])
                .map_err(FetchError::unavailable)?;
            let value: Value = serde_json::from_str(&output).map_err(|_| {
                FetchError::failed("Update Muse Code and sign in to see your quota.")
            })?;
            parse_muse(&value)
        }
        "zcode" | "glm" => match zcode_snapshot(id) {
            Ok(snapshot) => Ok(snapshot),
            Err(error) if id == "glm" && error.unavailable && omp.is_some() => {
                parse_omp(omp.unwrap(), id)
            }
            Err(error) => Err(error),
        },
        _ => parse_omp(
            omp.ok_or_else(|| {
                FetchError::unavailable("Install Oh My Pi and connect this account there.")
            })?,
            id,
        ),
    }
}

fn snapshot(windows: Vec<Window>, empty: &str) -> Result<Snapshot, FetchError> {
    if windows.is_empty() {
        return Err(FetchError::unavailable(empty));
    }
    Ok(Snapshot {
        windows,
        updated_at: now_ms(),
        ..Default::default()
    })
}

fn parse_omp(value: &Value, id: &str) -> Result<Snapshot, FetchError> {
    let provider_ids: &[&str] = match id {
        "omp" => &[],
        "cursor" => &["cursor"],
        "grok" => &["xai-oauth"],
        "kimi" => &["kimi-code", "kimi-code-global"],
        "minimax" => &["minimax-code"],
        "glm" => &["zai"],
        _ => {
            return Err(FetchError::unavailable(
                "No built-in quota reader for this provider.",
            ))
        }
    };
    let windows = value["reports"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|report| {
            provider_ids.is_empty()
                || report["provider"]
                    .as_str()
                    .is_some_and(|id| provider_ids.contains(&id))
        })
        .flat_map(|report| report["limits"].as_array().into_iter().flatten())
        .filter_map(|limit| {
            let window = &limit["window"];
            let minutes = match window["id"].as_str() {
                Some("monthly" | "1mo") => 43_200,
                Some("weekly" | "1w") => 10_080,
                Some("daily" | "1d") => 1440,
                Some("session" | "5h") if window["durationMs"].is_null() => 300,
                _ => {
                    let millis = window["durationMs"].as_u64()?;
                    if millis % 60_000 != 0 {
                        return None;
                    }
                    let minutes = millis / 60_000;
                    if (40_320..=44_640).contains(&minutes) {
                        43_200
                    } else {
                        minutes
                    }
                }
            };
            if !matches!(minutes, 300 | 1440 | 10_080 | 43_200) {
                return None;
            }
            let amount = &limit["amount"];
            let fraction = amount["usedFraction"]
                .as_f64()
                .or_else(|| amount["remainingFraction"].as_f64().map(|left| 1. - left))
                .or_else(|| {
                    let total = amount["limit"].as_f64().filter(|n| *n > 0.)?;
                    amount["used"]
                        .as_f64()
                        .map(|n| n / total)
                        .or_else(|| amount["remaining"].as_f64().map(|n| 1. - n / total))
                })?;
            Some(Window {
                used_percent: (fraction * 100.).clamp(0., 100.),
                minutes,
                resets_at: window["resetsAt"].as_i64().filter(|n| *n > 0),
            })
        })
        .collect();
    snapshot(windows, "Oh My Pi did not report a quota for this account.")
}

fn fetch_gemini() -> Result<Snapshot, FetchError> {
    let project = [
        "NOTCH_GEMINI_PROJECT",
        "GOOGLE_CLOUD_PROJECT",
        "GOOGLE_CLOUD_PROJECT_ID",
    ]
    .into_iter()
    .find_map(|name| std::env::var(name).ok().filter(|s| !s.trim().is_empty()))
    .ok_or_else(|| {
        FetchError::unavailable("Set NOTCH_GEMINI_PROJECT to your Gemini Code Assist project.")
    })?;
    let home = std::env::var_os("GEMINI_CLI_HOME")
        .map(std::path::PathBuf::from)
        .or_else(crate::accounts::home)
        .ok_or_else(|| FetchError::unavailable("Gemini CLI configuration was not found."))?;
    let file = std::fs::File::open(home.join(".gemini/oauth_creds.json")).map_err(|_| {
        FetchError::unavailable("A file-backed Gemini CLI Google sign-in is required.")
    })?;
    let auth: Value = serde_json::from_reader(file.take(1024 * 1024))
        .map_err(|_| FetchError::failed("Gemini sign-in configuration could not be read."))?;
    let token = auth["access_token"]
        .as_str()
        .filter(|token| !token.is_empty() && !token.bytes().any(|byte| byte.is_ascii_control()))
        .ok_or_else(|| FetchError::unavailable("Sign in to Gemini CLI to see its quota."))?;
    if auth["expiry_date"]
        .as_i64()
        .is_none_or(|expiry| expiry <= now_ms())
    {
        return Err(FetchError::unavailable(
            "Refresh the Google sign-in in Gemini CLI.",
        ));
    }
    let response = ureq::AgentBuilder::new()
        .timeout(Duration::from_secs(10))
        .redirects(0)
        .build()
        .post("https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota")
        .set("Authorization", &format!("Bearer {token}"))
        .set("Content-Type", "application/json")
        .send_string(&serde_json::json!({"project": project.trim()}).to_string())
        .map_err(|_| FetchError::failed("Gemini Code Assist quota request failed."))?;
    let value: Value = serde_json::from_reader(response.into_reader().take(1024 * 1024))
        .map_err(|_| FetchError::failed("Gemini quota response could not be read."))?;
    parse_gemini(&value)
}

fn parse_gemini(value: &Value) -> Result<Snapshot, FetchError> {
    let windows = value["buckets"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|bucket| {
            let remaining = bucket["remainingFraction"]
                .as_f64()
                .filter(|n| (0. ..=1.).contains(n))?;
            let resets_at = bucket["resetTime"]
                .as_str()
                .and_then(|date| chrono::DateTime::parse_from_rfc3339(date).ok())
                .map(|date| date.timestamp_millis());
            Some(Window {
                used_percent: (1. - remaining) * 100.,
                minutes: 1440,
                resets_at,
            })
        })
        .collect();
    snapshot(windows, "Gemini Code Assist did not report quota buckets.")
}

fn parse_muse(value: &Value) -> Result<Snapshot, FetchError> {
    if value["schemaVersion"].as_u64() != Some(1) {
        return Err(FetchError::failed(
            "Muse Code returned an unsupported quota response.",
        ));
    }
    let windows = [("window", 300), ("weekly", 10_080)]
        .into_iter()
        .filter_map(|(key, minutes)| {
            let window = &value["allowance"][key];
            let used_percent = window["usedPercent"]
                .as_f64()
                .filter(|n| *n >= 0.)?
                .min(100.);
            Some(Window {
                used_percent,
                minutes,
                resets_at: window["resetsAtMs"].as_i64().filter(|n| *n > 0),
            })
        })
        .collect();
    snapshot(
        windows,
        "Sign in to a Muse Code subscription to see its quota.",
    )
}

fn zcode_snapshot(id: &str) -> Result<Snapshot, FetchError> {
    let (key, host) = if id == "glm" {
        [
            ("ZAI_CODING_PLAN_API_KEY", "api.z.ai"),
            ("ZHIPU_CODING_PLAN_API_KEY", "open.bigmodel.cn"),
        ]
        .into_iter()
        .find_map(|(variable, host)| {
            std::env::var(variable)
                .ok()
                .filter(|s| !s.trim().is_empty())
                .map(|key| (key, host.to_string()))
        })
        .ok_or_else(|| {
            FetchError::unavailable(
                "Set a Coding Plan API key or connect a GLM account in Oh My Pi.",
            )
        })?
    } else {
        let home = crate::accounts::home()
            .ok_or_else(|| FetchError::unavailable("ZCode configuration not found."))?;
        let file = std::fs::File::open(home.join(".zcode/cli/config.json")).map_err(|_| {
            FetchError::unavailable("A compatible local ZCode plan configuration was not found.")
        })?;
        let config: Value = serde_json::from_reader(file.take(1024 * 1024))
            .map_err(|_| FetchError::failed("ZCode plan configuration could not be read."))?;
        zcode_credentials(&config).ok_or_else(|| {
            FetchError::unavailable("Select a Z.ai or BigModel Coding Plan in ZCode.")
        })?
    };
    let key = key.trim();
    if key.is_empty() || key.bytes().any(|byte| byte.is_ascii_control()) {
        return Err(FetchError::unavailable("The Coding Plan key is invalid."));
    }
    let response = ureq::AgentBuilder::new()
        .timeout(Duration::from_secs(10))
        .redirects(0)
        .build()
        .get(&format!("https://{host}/api/monitor/usage/quota/limit"))
        .set("Authorization", key)
        .call()
        .map_err(|_| FetchError::failed("Coding Plan usage request failed."))?;
    let value: Value = serde_json::from_reader(response.into_reader().take(1024 * 1024))
        .map_err(|_| FetchError::failed("Coding Plan usage response could not be read."))?;
    parse_zcode(&value)
}

fn zcode_credentials(config: &Value) -> Option<(String, String)> {
    let model = config["model"]
        .as_str()
        .or_else(|| config["model"]["main"].as_str())?;
    let (provider, model_id) = model.split_once('/')?;
    if provider.is_empty() || model_id.is_empty() {
        return None;
    }
    let options = &config["provider"][provider]["options"];
    let url = url::Url::parse(options["baseURL"].as_str()?).ok()?;
    let host = url.host_str()?;
    if url.scheme() != "https"
        || url.port_or_known_default() != Some(443)
        || !matches!(host, "api.z.ai" | "open.bigmodel.cn" | "dev.bigmodel.cn")
    {
        return None;
    }
    Some((options["apiKey"].as_str()?.to_owned(), host.to_owned()))
}

fn parse_zcode(value: &Value) -> Result<Snapshot, FetchError> {
    let windows = value["data"]["limits"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|limit| {
            let count = limit["number"].as_u64().filter(|n| *n > 0)?;
            let unit = limit["unit"].as_u64()?;
            let minutes = if limit["type"] == "TIME_LIMIT" && unit == 5 && count == 1 {
                43_200
            } else {
                count.checked_mul(match unit {
                    1 => 1440,
                    3 => 60,
                    5 => 1,
                    6 => 10_080,
                    _ => return None,
                })?
            };
            let used_percent = match limit["usage"].as_f64().filter(|n| *n > 0.) {
                Some(total) => limit["currentValue"]
                    .as_f64()
                    .or_else(|| limit["remaining"].as_f64().map(|left| total - left))
                    .map(|used| used / total * 100.),
                None => None,
            }
            .or_else(|| limit["percentage"].as_f64())?
            .clamp(0., 100.);
            Some(Window {
                minutes,
                used_percent,
                resets_at: limit["nextResetTime"].as_i64().filter(|n| *n > 0),
            })
        })
        .collect();
    snapshot(windows, "The Coding Plan did not return quota periods.")
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn reads_selected_omp_report_and_ignores_indefinite_balances() {
        let value = json!({"reports":[
            {"provider":"cursor","limits":[
                {"window":{"id":"monthly","resetsAt":1800000000000_i64},"amount":{"usedFraction":0.42}},
                {"window":{"id":"prepaid"},"amount":{"usedFraction":1}}
            ]},
            {"provider":"xai-oauth","limits":[{"window":{"durationMs":604800000},"amount":{"used":7,"limit":10}}]}
        ]});
        let cursor = parse_omp(&value, "cursor").unwrap();
        assert_eq!(cursor.windows.len(), 1);
        assert_eq!(cursor.windows[0].used_percent, 42.);
        assert_eq!(cursor.windows[0].minutes, 43_200);
        assert_eq!(
            parse_omp(&value, "grok").unwrap().windows[0].used_percent,
            70.
        );
        assert!(parse_omp(&value, "minimax").is_err());
    }

    #[test]
    fn muse_and_coding_plan_preserve_real_periods() {
        let muse =
            parse_muse(&json!({"schemaVersion":1,"allowance":{"weekly":{"usedPercent":102}}}))
                .unwrap();
        assert_eq!(muse.windows[0].used_percent, 100.);
        let z = parse_zcode(
            &json!({"data":{"limits":[{"unit":3,"number":5,"usage":100,"remaining":26}]}}),
        )
        .unwrap();
        assert_eq!(z.windows[0].minutes, 300);
        assert_eq!(z.windows[0].used_percent, 74.);
    }

    #[test]
    fn gemini_reads_quota_buckets_without_inventing_missing_percentages() {
        let g = parse_gemini(&json!({"buckets":[
            {"remainingFraction":0.25,"resetTime":"2026-12-01T00:00:00Z"},
            {"remainingAmount":"50"}
        ]}))
        .unwrap();
        assert_eq!(g.windows.len(), 1);
        assert_eq!(g.windows[0].used_percent, 75.);
        assert_eq!(g.windows[0].minutes, 1440);
        assert!(g.windows[0].resets_at.is_some());
    }

    #[test]
    fn only_coding_plan_hosts_receive_zcode_credentials() {
        let config = |url| json!({"model":"plan/model","provider":{"plan":{"options":{"baseURL":url,"apiKey":"test"}}}});
        assert!(zcode_credentials(&config("https://api.z.ai/api/coding/paas/v4")).is_some());
        assert!(zcode_credentials(&config("https://api.z.ai:444")).is_none());
        assert!(zcode_credentials(&config("https://api.z.ai.example.invalid")).is_none());
    }
}
