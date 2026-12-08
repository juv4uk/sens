//! transport.rs — stdio framing only. Reads `Content-Length`-framed
//! JSON-RPC messages from stdin and writes framed messages to stdout.
//! Knows nothing about the language and nothing about LSP methods.

use std::io::{self, BufRead, Write};

/// Bound framing memory before trusting a peer-controlled Content-Length.
const MAX_MESSAGE_BYTES: usize = 64 * 1024 * 1024;
/// Bound the entire header section, including the terminating blank line.
const MAX_HEADER_BYTES: usize = 8 * 1024;

/// Read one bounded header line without allowing read_line to grow an
/// attacker-controlled String before checking its length.
fn read_header_line(
    input: &mut impl BufRead,
    remaining: usize,
) -> io::Result<Option<String>> {
    let mut bytes = Vec::with_capacity(128.min(remaining));
    loop {
        let available = input.fill_buf()?;
        if available.is_empty() {
            // Match the framing contract: EOF before the blank separator is
            // a clean end of input, not a partially accepted header.
            return Ok(None);
        }

        let newline = available.iter().position(|byte| *byte == b'\n');
        let take = newline.map_or(available.len(), |index| index + 1);
        if take > remaining.saturating_sub(bytes.len()) {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                "LSP header exceeds byte limit",
            ));
        }

        bytes.extend_from_slice(&available[..take]);
        input.consume(take);
        if newline.is_some() {
            break;
        }
    }

    String::from_utf8(bytes)
        .map(Some)
        .map_err(|error| io::Error::new(io::ErrorKind::InvalidData, error))
}

/// One incoming message's raw JSON text, or None on clean EOF.
pub fn read_message(input: &mut impl BufRead) -> io::Result<Option<String>> {
    let mut content_length: Option<usize> = None;
    let mut header_bytes = 0usize;
    loop {
        let remaining = MAX_HEADER_BYTES.saturating_sub(header_bytes);
        let Some(line) = read_header_line(input, remaining)? else {
            return Ok(None);
        };
        header_bytes += line.len();
        let line = line.trim_end();
        if line.is_empty() {
            break; // end of headers
        }
        if let Some(value) = line.strip_prefix("Content-Length:") {
            let parsed = value.trim().parse::<usize>().map_err(|error| {
                io::Error::new(io::ErrorKind::InvalidData, error)
            })?;
            if content_length.replace(parsed).is_some() {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidData,
                    "duplicate Content-Length header",
                ));
            }
        }
        // Other headers (Content-Type) are ignored per spec.
    }
    let Some(length) = content_length else {
        // A body without a length cannot be trusted; drop it by refusing
        // to proceed — a robust server must not spin or crash here.
        return Ok(None);
    };
    if length > MAX_MESSAGE_BYTES {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "LSP message exceeds 64 MiB limit",
        ));
    }
    let mut buffer = vec![0u8; length];
    input.read_exact(&mut buffer)?;
    String::from_utf8(buffer)
        .map(Some)
        .map_err(|error| io::Error::new(io::ErrorKind::InvalidData, error))
}

pub fn write_message(output: &mut impl Write, json: &str) -> io::Result<()> {
    write!(output, "Content-Length: {}\r\n\r\n", json.len())?;
    output.write_all(json.as_bytes())?;
    output.flush()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn reads_a_small_message() {
        let mut input = Cursor::new(b"Content-Length: 2\r\n\r\n{}".to_vec());
        assert_eq!(read_message(&mut input).unwrap().as_deref(), Some("{}"));
    }

    #[test]
    fn rejects_oversized_content_length_before_reading_body() {
        let header = format!("Content-Length: {}\r\n\r\n", MAX_MESSAGE_BYTES + 1);
        let mut input = Cursor::new(header.into_bytes());
        let error = read_message(&mut input).expect_err("oversized message must be rejected");
        assert_eq!(error.kind(), io::ErrorKind::InvalidData);
        assert!(error.to_string().contains("64 MiB"));
    }

    #[test]
    fn accepts_header_section_exactly_at_byte_limit() {
        let prefix = "X-Padding: ";
        let tail = "\r\nContent-Length: 2\r\n\r\n";
        let padding_len = MAX_HEADER_BYTES - prefix.len() - tail.len();
        let header = format!("{prefix}{}{tail}", "x".repeat(padding_len));
        assert_eq!(header.len(), MAX_HEADER_BYTES);

        let mut bytes = header.into_bytes();
        bytes.extend_from_slice(b"{}");
        let mut input = Cursor::new(bytes);
        assert_eq!(read_message(&mut input).unwrap().as_deref(), Some("{}"));
    }

    #[test]
    fn rejects_unterminated_oversized_header_without_growing_unbounded() {
        let mut input = Cursor::new(vec![b'X'; MAX_HEADER_BYTES + 1]);
        let error = read_message(&mut input).expect_err("oversized header must be rejected");
        assert_eq!(error.kind(), io::ErrorKind::InvalidData);
        assert!(error.to_string().contains("header exceeds byte limit"));
    }

    #[test]
    fn rejects_duplicate_content_length_headers() {
        let mut input = Cursor::new(
            b"Content-Length: 2\r\nContent-Length: 3\r\n\r\n{}x".to_vec(),
        );
        let error = read_message(&mut input).expect_err("duplicate lengths must be rejected");
        assert_eq!(error.kind(), io::ErrorKind::InvalidData);
        assert!(error.to_string().contains("duplicate Content-Length"));
    }

    #[test]
    fn rejects_invalid_content_length() {
        let mut input = Cursor::new(b"Content-Length: enormous\r\n\r\n".to_vec());
        let error = read_message(&mut input).expect_err("invalid length must be rejected");
        assert_eq!(error.kind(), io::ErrorKind::InvalidData);
    }
}
