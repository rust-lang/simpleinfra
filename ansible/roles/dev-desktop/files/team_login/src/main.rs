const TEAM_URL: &str = "https://team-api.infra.rust-lang.org/v1/permissions/dev_desktop.json";

use miniserde::Deserialize;
use reqwest::blocking::Client;
use std::collections::HashSet;
use std::process::Command;
use std::process::Output;

#[derive(Deserialize)]
struct All {
    github_users: Vec<String>,
}

fn cmd(cmd: &str, args: &[&str]) -> std::io::Result<Output> {
    Command::new(cmd).args(args).output()
}

/// Downloads `url` and returns the response body. The HTTP status code is not checked.
fn download(client: &Client, url: &str) -> reqwest::Result<Vec<u8>> {
    Ok(client.get(url).send()?.bytes()?.into())
}

const KEY_DIR: &str = "/etc/ssh/authorized_keys/";

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let client = Client::builder()
        .user_agent("rust-lang/simpleinfra (infra@rust-lang.org)")
        // Don't follow redirects: only use the response of the requested URL.
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .unwrap();
    let data = download(&client, TEAM_URL).unwrap();

    let data = String::from_utf8(data).unwrap();
    let all: All = miniserde::json::from_str(&data).unwrap();
    let mut users = HashSet::new();
    for username in all.github_users {
        let url = format!("https://github.com/{username}.keys");
        // Pick a user name that won't conflict with system users
        let username = format!("gh-{username}");

        users.insert(username.clone());
        // Get the keys the user added to their github account.
        // Do this every time the cronjob runs so that they get their new keys if necessary.
        let keys = download(&client, &url).expect("failed to download user's keys");
        let keys = String::from_utf8(keys).unwrap();
        std::fs::write(format!("{KEY_DIR}{username}"), keys).expect("Failed to create key file");

        // Check if user exists
        let id = cmd("id", &[&username]).expect("failed to run `id` command");
        if id.status.success() {
            continue;
        }

        // If user does not exist, create it
        assert!(
            cmd("useradd", &["--create-home", &username])?
                .status
                .success(),
            "failed to create user"
        );

        // Get them ssh access
        assert!(
            cmd("usermod", &["-a", "-G", "dev-desktop-allow-ssh", &username])?
                .status
                .success(),
            "failed to give user ssh access"
        );

        // Set their default shell
        assert!(
            cmd("usermod", &["--shell", "/usr/bin/bash", &username])?
                .status
                .success(),
            "failed to set the default shell"
        );
    }

    // Delete all keys for users that weren't on the list
    for entry in std::fs::read_dir(KEY_DIR)? {
        let entry = entry?;
        let path = entry.path();
        if path.is_file() {
            if let Some(stem) = path.file_stem() {
                if let Some(stem) = stem.to_str() {
                    if stem.starts_with("gh-") && !users.contains(stem) {
                        std::fs::remove_file(path)?;
                    }
                }
            }
        }
    }
    Ok(())
}
