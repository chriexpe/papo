//! Owns the two password routes of a signed-in account, as the pinned backend answers them: a
//! change is prepared before it is made and ends every session, and an owner gets a one-use link
//! for somebody else. Consuming such a link stays with `connections`.

use serde::Deserialize;
use serde_json::json;

use super::{Auth, connections::valid_password};
use crate::{
    Config,
    response::{Reply, problem},
};

/// Where the pinned backend's links lead, whichever server made them.
const LINK_BASE: &str = "https://papo.cyberasilo.online/passwordchange/";

/// When a link stops working. Nothing here waits for it.
const LINK_EXPIRES_AT: &str = "2031-01-01T00:00:00Z";

#[derive(Deserialize)]
struct ChangeRequest {
    password: String,
}

impl Auth {
    /// Answers `POST /users/{id}/reset` and `PUT /users/{id}/password`; `None` for other routes.
    /// `owner` is the server's owner, who alone may make a link for another account.
    pub(crate) fn password_request(
        &mut self,
        config: &Config,
        method: &str,
        path: &str,
        user: Option<&str>,
        owner: Option<&str>,
        body: &[u8],
    ) -> Option<Reply> {
        let fields: Vec<_> = path.trim_matches('/').split('/').collect();
        let (target, changes) = match (method, &fields[..]) {
            ("POST", ["users", target, "reset"]) => (*target, false),
            ("PUT", ["users", target, "password"]) => (*target, true),
            _ => return None,
        };
        let Some(user) = user else {
            return Some(problem(401, "unauthorized", path));
        };
        Some(match (changes, target == user) {
            (false, true) => {
                self.prepared.insert(user.to_owned());
                Reply::json(200, json!({"response": "User password is set to reset"}))
            }
            (false, false) if owner == Some(user) => self.link(path, target),
            (true, true) => self.change_password(config, path, user, body),
            _ => problem(403, "forbidden", path),
        })
    }

    fn link(&mut self, path: &str, target: &str) -> Reply {
        if !self.users.values().any(|user| user.id == target) {
            return problem(404, "not-found", path);
        }
        let token = self.issue_reset(target);
        Reply::json(
            200,
            json!({"reset_url": format!("{LINK_BASE}{token}"), "expires_at": LINK_EXPIRES_AT}),
        )
    }

    fn change_password(&mut self, config: &Config, path: &str, user: &str, body: &[u8]) -> Reply {
        let Ok(request) = serde_json::from_slice::<ChangeRequest>(body) else {
            return problem(400, "invalid-param", path);
        };
        if !self.prepared.contains(user) {
            return problem(409, "no-reset-password", path);
        }
        if !valid_password(config, &request.password) {
            return problem(400, "invalid-param", path);
        }
        let Some(account) = self.users.values_mut().find(|account| account.id == user) else {
            return problem(404, "not-found", path);
        };
        account.password = request.password;
        self.prepared.remove(user);
        self.sessions.revoke_user(user);
        Reply::json(
            200,
            json!({"response": "User password updated successfully"}),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Two registered accounts, the first of them signed in, and their IDs.
    fn accounts() -> (Auth, String, String) {
        let mut auth = Auth::new();
        for name in ["first-user", "second-user"] {
            let body = json!({"username": name, "password": password(0)}).to_string();
            let config = Config::default();
            let reply = auth.handle(&config, "POST", "/auth/register", None, body.as_bytes());
            assert_eq!(reply.status, 201);
        }
        assert_eq!(sign_in(&mut auth, 0), 200);
        let id = |name| auth.user_of(name).unwrap().to_owned();
        let (first, second) = (id("first-user"), id("second-user"));
        (auth, first, second)
    }

    fn password(variant: u8) -> String {
        format!("Aabcdefghijklmnop!{variant}")
    }

    fn sign_in(auth: &mut Auth, variant: u8) -> u16 {
        let body = json!({"username": "first-user", "password": password(variant)}).to_string();
        let config = Config::default();
        auth.handle(&config, "POST", "/auth/login", None, body.as_bytes())
            .status
    }

    fn change(auth: &mut Auth, user: &str) -> u16 {
        let path = format!("/users/{user}/password");
        let body = json!({"password": password(1)}).to_string();
        let config = Config::default();
        auth.password_request(&config, "PUT", &path, Some(user), None, body.as_bytes())
            .unwrap()
            .status
    }

    fn reset(auth: &mut Auth, user: &str, target: &str, owner: Option<&str>) -> Reply {
        let path = format!("/users/{target}/reset");
        let config = Config::default();
        auth.password_request(&config, "POST", &path, Some(user), owner, b"")
            .unwrap()
    }

    #[test]
    fn a_change_has_to_be_prepared_works_once_and_ends_the_sessions() {
        let (mut auth, first, _) = accounts();
        assert_eq!(change(&mut auth, &first), 409);
        assert_eq!(reset(&mut auth, &first, &first, None).status, 200);
        assert_eq!(auth.sessions.active(&first).len(), 1);
        assert_eq!(change(&mut auth, &first), 200);
        assert!(auth.sessions.active(&first).is_empty());
        assert_eq!(change(&mut auth, &first), 409);
        assert_eq!(sign_in(&mut auth, 0), 401);
        assert_eq!(sign_in(&mut auth, 1), 200);
    }

    #[test]
    fn only_the_owner_gets_a_link_for_somebody_else() {
        let (mut auth, first, second) = accounts();
        assert_eq!(reset(&mut auth, &second, &first, None).status, 403);
        assert_eq!(
            reset(&mut auth, &second, &first, Some(&first)).status,
            403,
            "somebody else owns it"
        );
        let reply = reset(&mut auth, &second, &first, Some(&second));
        assert_eq!(reply.status, 200);
        let body = reply.body.unwrap();
        let token = body["reset_url"].as_str().unwrap();
        let token = token.strip_prefix(LINK_BASE).unwrap();
        let body = json!({"token": token, "password": password(1)}).to_string();
        let config = Config::default();
        let used = auth.handle(
            &config,
            "POST",
            "/auth/password_reset",
            None,
            body.as_bytes(),
        );
        assert_eq!(used.status, 200);
        assert_eq!(sign_in(&mut auth, 1), 200);
    }

    #[test]
    fn other_routes_and_strangers_are_not_answered_here() {
        let (mut auth, first, _) = accounts();
        let config = Config::default();
        for (method, path) in [("PUT", "/users/x/status"), ("GET", "/users/x/reset")] {
            let reply = auth.password_request(&config, method, path, Some(&first), None, b"");
            assert!(reply.is_none());
        }
        let path = format!("/users/{first}/reset");
        let reply = auth.password_request(&config, "POST", &path, None, None, b"");
        assert_eq!(reply.unwrap().status, 401);
    }
}
