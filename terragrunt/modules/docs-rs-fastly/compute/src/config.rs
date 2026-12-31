use fastly::ConfigStore;
use std::{fmt::Display, str::FromStr};
use tracing::warn;

pub(crate) trait ConfigStoreExt {
    /// Get and parse an optional setting. Logs a warning when it can't be parsed.
    fn get_parsed<T: FromStr<Err: Display>>(&self, key: &str) -> Option<T>;

    /// Like `get_parsed`, but also logs a warning when the setting is missing.
    fn get_parsed_or_warn<T: FromStr<Err: Display>>(&self, key: &str) -> Option<T>;
}

impl ConfigStoreExt for ConfigStore {
    fn get_parsed<T: FromStr<Err: Display>>(&self, key: &str) -> Option<T> {
        let value = self.get(key)?;
        value
            .parse()
            .inspect_err(|err| warn!(key, value, %err, "can't parse setting in config store"))
            .ok()
    }

    fn get_parsed_or_warn<T: FromStr<Err: Display>>(&self, key: &str) -> Option<T> {
        if !self.contains(key) {
            warn!(key, "missing setting in config store");
        }
        self.get_parsed(key)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use test_case::test_case;

    // The stores are defined in `fastly.toml`
    #[test_case("test_config", "challenge_difficulty" => Some(16); "valid")]
    #[test_case("test_config", "something-else" => None; "missing")]
    #[test_case("test_config_invalid", "challenge_difficulty" => None; "invalid")]
    fn parses_settings(store: &str, key: &str) -> Option<u32> {
        let config = ConfigStore::open(store);
        let value = config.get_parsed(key);
        assert_eq!(config.get_parsed_or_warn(key), value);
        value
    }
}
