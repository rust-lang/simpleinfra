//! The format of the challenge cookie, see [`super::Challenge`] for how it is used.

use fastly::{Error, error::Context as _};
use hmac::{
    Hmac, Mac,
    digest::{CtOutput, Output},
};
use sha2::{Digest, Sha256};
use std::{
    fmt,
    net::IpAddr,
    str::FromStr,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

/// What we send to the browser: `<expires>.<mac>`.
#[derive(PartialEq)] // `CtOutput` compares in constant time
pub(super) struct Token {
    expires: SystemTime,
    /// Our signature over the client IP and `expires`.
    mac: CtOutput<Hmac<Sha256>>,
}

impl Token {
    /// Create a token that only works for this client IP.
    pub(super) fn sign(mac: &Hmac<Sha256>, client_ip: IpAddr, expires: SystemTime) -> Self {
        let timestamp = expires
            .duration_since(UNIX_EPOCH)
            .expect("expiry is after the epoch")
            .as_secs();
        let mac = mac
            .clone()
            .chain_update(format!("{client_ip}|{timestamp}"))
            .finalize();
        Self { expires, mac }
    }

    pub(super) fn expires(&self) -> SystemTime {
        self.expires
    }
}

impl FromStr for Token {
    type Err = Error;

    fn from_str(token: &str) -> Result<Self, Self::Err> {
        let (expires, mac) = token.split_once('.').context("missing mac")?;
        let expires = expires.parse().context("invalid expiry")?;

        let mut bytes = Output::<Hmac<Sha256>>::default();
        hex::decode_to_slice(mac, &mut bytes).context("invalid mac")?;

        Ok(Self {
            expires: UNIX_EPOCH
                .checked_add(Duration::from_secs(expires))
                .context("expiry is out of range")?,
            mac: CtOutput::new(bytes),
        })
    }
}

impl fmt::Display for Token {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let expires = self
            .expires
            .duration_since(UNIX_EPOCH)
            .expect("expiry is after the epoch");
        write!(
            f,
            "{}.{}",
            expires.as_secs(),
            hex::encode(self.mac.as_bytes())
        )
    }
}

/// What the browser sends back in the cookie: `<expires>.<mac>.<nonce>`.
pub(super) struct Solution {
    token: Token,
    /// The number the browser had to find.
    nonce: u64,
}

impl Solution {
    pub(super) fn token(&self) -> &Token {
        &self.token
    }

    /// Zero bits at the start of the hash, counts up to 32.
    pub(super) fn leading_zeros(&self) -> u32 {
        let digest = Sha256::digest(self.to_string());
        let start = u32::from_be_bytes(digest[..4].try_into().expect("digest has 32 bytes"));
        start.leading_zeros()
    }
}

impl fmt::Display for Solution {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}.{}", self.token, self.nonce)
    }
}

impl FromStr for Solution {
    type Err = Error;

    fn from_str(solution: &str) -> Result<Self, Self::Err> {
        let (token, nonce) = solution.rsplit_once('.').context("missing nonce")?;
        Ok(Self {
            token: token.parse()?,
            nonce: nonce.parse().context("invalid nonce")?,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::challenge::testing::{EXPIRES, IP, KEY, OTHER_IP, SOLUTION, at};
    use hmac::KeyInit as _;
    use test_case::test_case;

    // Existing cookies become invalid when the token for the same input changes.
    #[test_case(KEY, IP, at(EXPIRES) => true; "same input")]
    #[test_case(KEY, IP, at(EXPIRES) + Duration::from_millis(500) => true; "ignores fractions")]
    #[test_case(b"other-key", IP, at(EXPIRES) => false; "other key")]
    #[test_case(KEY, OTHER_IP, at(EXPIRES) => false; "other ip")]
    fn signs_same_mac(key: &[u8], ip: IpAddr, expires: SystemTime) -> bool {
        let mac = Hmac::new_from_slice(key).unwrap();
        let token = Token::sign(&mac, ip, expires).to_string();
        SOLUTION.strip_suffix(".59779") == Some(token.as_str())
    }

    #[test]
    fn mac_depends_on_expiry() {
        let mac = Hmac::new_from_slice(KEY).unwrap();
        let sign = |expires| Token::sign(&mac, IP, at(expires)).mac;
        assert!(sign(EXPIRES) != sign(EXPIRES + 1));
    }

    #[test_case(59778 => 0; "hash starts with fe")]
    #[test_case(0 => 1; "hash starts with 6c")]
    #[test_case(1 => 5; "hash starts with 04")]
    #[test_case(59779 => 16; "hash starts with 0000c9")]
    fn leading_zeros(nonce: u64) -> u32 {
        let mut solution = SOLUTION.parse::<Solution>().unwrap();
        solution.nonce = nonce;
        solution.leading_zeros()
    }

    #[test]
    fn solution_round_trip() {
        let solution = SOLUTION.parse::<Solution>().unwrap();
        assert_eq!(solution.token.expires, at(EXPIRES));
        assert_eq!(solution.nonce, 59779);
        assert_eq!(solution.to_string(), SOLUTION);
    }

    // `{}` is replaced with 62 valid hex digits, a MAC has 64
    #[test_case("1.{}ab.2" => true; "valid")]
    #[test_case("" => false; "empty")]
    #[test_case("." => false; "one dot")]
    #[test_case(".." => false; "two dots")]
    #[test_case("1" => false; "only expiry")]
    #[test_case("x.{}ab.2" => false; "expiry is not a number")]
    #[test_case("1.{}.2" => false; "mac too short")]
    #[test_case("1.{}abcd.2" => false; "mac too long")]
    #[test_case("1.{}xy.2" => false; "mac is not hex")]
    #[test_case("-1.{}ab.2" => false; "negative expiry")]
    #[test_case("1.{}ab.x" => false; "nonce is not a number")]
    #[test_case("1.{}ab." => false; "empty nonce")]
    #[test_case("1.{}ab.99999999999999999999" => false; "nonce too large")]
    #[test_case("1.{}ab.2.3" => false; "too many parts")]
    fn parses_solution(solution: &str) -> bool {
        solution
            .replace("{}", &"0".repeat(62))
            .parse::<Solution>()
            .is_ok()
    }
}
