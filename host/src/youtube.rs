const ALLOWED_DOMAINS: &[&str] = &[
    "youtube.com",
    "youtube-nocookie.com",
    "youtu.be",
    "ytimg.com",
    "googlevideo.com",
    "google.com",
    "gstatic.com",
    "googleusercontent.com",
    "googleapis.com",
    "ggpht.com",
];

pub fn is_allowed_url(uri: &str) -> bool {
    let Some(rest) = uri.strip_prefix("https://") else {
        return false;
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    if authority.is_empty()
        || !authority.is_ascii()
        || authority
            .bytes()
            .any(|b| b.is_ascii_whitespace() || matches!(b, b'@' | b':' | b'\\'))
    {
        return false;
    }
    let host = authority.to_ascii_lowercase();
    ALLOWED_DOMAINS
        .iter()
        .any(|domain| host == *domain || host.ends_with(&format!(".{domain}")))
}

pub const LOCAL_ORIGIN: &str = "https://app.vise-youtube/";

pub fn is_local_url(uri: &str) -> bool {
    uri == "about:blank" || uri.starts_with(LOCAL_ORIGIN)
}

pub fn is_navigation_allowed(uri: &str, remote: bool) -> bool {
    if uri == "about:blank" {
        true
    } else if remote {
        is_allowed_url(uri)
    } else {
        is_local_url(uri)
    }
}

pub fn is_message_source_allowed(source: &str, remote: bool) -> bool {
    if remote {
        is_allowed_url(source)
    } else {
        source.starts_with(LOCAL_ORIGIN)
    }
}

#[cfg(test)]
mod tests {
    use super::{is_allowed_url, is_local_url, is_message_source_allowed, is_navigation_allowed};

    #[test]
    fn allows_youtube_and_required_google_services() {
        for uri in [
            "https://m.youtube.com/",
            "https://www.youtube.com/watch?v=abc",
            "https://www.youtube-nocookie.com/embed/abc",
            "https://youtu.be/abc",
            "https://i.ytimg.com/vi/abc/hqdefault.jpg",
            "https://rr1---sn-example.googlevideo.com/videoplayback",
            "https://consent.google.com/",
            "https://accounts.google.com/",
            "https://www.gstatic.com/youtube/img/buffer.svg",
        ] {
            assert!(is_allowed_url(uri), "{}", uri);
        }
    }

    #[test]
    fn rejects_other_sites_and_malformed_authorities() {
        for uri in [
            "http://m.youtube.com/",
            "https://example.com/",
            "https://youtube.com.evil.example/",
            "https://evil.example@youtube.com/",
            "https://youtube.com:444/",
            "https://youtube.com\\@evil.example/",
            "https://app.vise-youtube/",
        ] {
            assert!(!is_allowed_url(uri), "{}", uri);
        }
    }

    #[test]
    fn recognizes_only_the_local_app_origin() {
        assert!(is_local_url("about:blank"));
        assert!(is_local_url(
            "https://app.vise-youtube/apps/youtube/index.html"
        ));
        assert!(!is_local_url("https://app.vise-youtube.evil.example/"));
        assert!(!is_local_url("https://m.youtube.com/"));
    }

    #[test]
    fn remote_pages_cannot_reach_local_game_apis() {
        let local = "https://app.vise-youtube/apps/youtube/index.html";
        assert!(is_navigation_allowed(local, false));
        assert!(!is_navigation_allowed(local, true));
        assert!(is_navigation_allowed("https://m.youtube.com/", true));
        assert!(!is_navigation_allowed("https://m.youtube.com/", false));
        assert!(is_navigation_allowed("about:blank", true));
        assert!(is_message_source_allowed(local, false));
        assert!(!is_message_source_allowed(local, true));
        assert!(is_message_source_allowed("https://m.youtube.com/", true));
        assert!(!is_message_source_allowed("https://m.youtube.com/", false));
    }
}
