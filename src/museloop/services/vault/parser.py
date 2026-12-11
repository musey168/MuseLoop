"""Pure, bounded parser for untrusted vault note text."""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Any, Optional

import yaml

from museloop.models.memory import MemoryType
from museloop.models.relationship import (
    VALID_ORIGINS,
    VALID_STATUSES,
    VALID_TYPES,
)
from museloop.services.secret_gate import (
    normalize_line_endings,
    pattern_names,
    scan_for_secrets,
)
from museloop.services.vault.findings import FindingCode, finding_severity
from museloop.services.vault.identity import validate_museloop_key

MAX_MUSELOOP_LINKS = 64
MAX_MUSELOOP_LINK_TARGET_CHARS = 256
MAX_MUSELOOP_SECRET_OK = 64
_MUSELOOP_FIELDS = frozenset({"key", "type", "managed", "links", "secret_ok"})
_MUSELOOP_LINK_FIELDS = frozenset({"to", "type", "status", "origin", "confidence"})
# One acceptance names one finding: the pattern that fired and the SHA-256 of
# the exact span it matched. Both members are required and nothing else is
# allowed, so a bare ``secret_ok: true`` or a pattern-only entry is an invalid
# museloop block and the note is quarantined rather than silently trusted (#644).
_MUSELOOP_SECRET_OK_FIELDS = frozenset({"pattern", "sha256"})
_SHA256_HEX_RE = re.compile(r"\A[0-9a-f]{64}\Z")


@dataclass(frozen=True)
class FrontmatterRegion:
    raw: str
    body: str
    start: int
    end: int


@dataclass(frozen=True)
class MuseloopBlockLocations:
    """Exact top-level ``museloop`` entry spans in a frontmatter mapping."""

    spans: tuple[tuple[int, int], ...]
    indentation: str


@dataclass(frozen=True)
class ParseResult:
    frontmatter: dict[str, Any]
    museloop: dict[str, Any]
    region: FrontmatterRegion
    finding_code: Optional[FindingCode] = None
    finding_detail: Optional[str] = None


def _quarantined(region: FrontmatterRegion, code: FindingCode, detail: str) -> ParseResult:
    return ParseResult({}, {}, region, code, detail)


def frontmatter_boundary(text: str) -> Optional[tuple[FrontmatterRegion, str]]:
    """Return the raw frontmatter region and its fence newline, if present.

    A leading BOM is ignored only for fence recognition and remains outside the
    returned region.  The closing fence must occupy a complete line, matching
    the parser's existing boundary rule rather than accepting ``---suffix``.
    """
    offset = 1 if text.startswith("\ufeff") else 0
    source = text[offset:]
    newline = "\r\n" if source.startswith("---\r\n") else "\n"
    opening = f"---{newline}"
    if not source.startswith(opening):
        return None
    closing_pattern = r"(?m)^---(?:\r\n|\Z)" if newline == "\r\n" else r"(?m)^---(?:\n|\Z)"
    closing_match = next(
        (match for match in re.finditer(closing_pattern, source[len(opening) :])),
        None,
    )
    if closing_match is None:
        raise ValueError("frontmatter_malformed")
    closing = len(opening) + closing_match.start()
    end = len(opening) + closing_match.end()
    raw_end = (
        closing - len(newline) if source[closing - len(newline) : closing] == newline else closing
    )
    raw = source[len(opening) : raw_end]
    return FrontmatterRegion(raw, source[end:], offset, offset + end), newline


def split_frontmatter(text: str, max_frontmatter_bytes: int) -> FrontmatterRegion:
    """Split YAML frontmatter and refuse an over-cap region before YAML sees it."""
    boundary = frontmatter_boundary(text)
    if boundary is None:
        offset = 1 if text.startswith("\ufeff") else 0
        return FrontmatterRegion("", text[offset:], offset, offset)
    region, _newline = boundary
    raw = region.raw
    if len(raw.encode("utf-8")) > max_frontmatter_bytes:
        raise ValueError("frontmatter_too_large")
    return region


def locate_top_level_museloop_blocks(raw: str) -> MuseloopBlockLocations:
    """Locate semantic top-level ``museloop`` entries without interpreting text lines.

    The token check mirrors ``parse_note`` before this second YAML load path can
    compose an anchored document.  The returned indentation lets writers append
    a replacement entry to uniformly indented mappings without changing shape.
    """
    try:
        if _has_yaml_anchor_or_alias(raw):
            raise ValueError("frontmatter_unsafe")
        document = yaml.compose(raw, Loader=yaml.SafeLoader)
    except (yaml.YAMLError, RecursionError) as exc:
        raise ValueError("frontmatter_malformed") from exc
    if not isinstance(document, yaml.MappingNode):
        return MuseloopBlockLocations((), "")

    indentation = _line_indentation(raw, document.start_mark.index)
    spans = tuple(
        _mapping_entry_span(raw, key, value)
        for key, value in document.value
        if isinstance(key, yaml.ScalarNode) and key.value == "museloop"
    )
    return MuseloopBlockLocations(spans, indentation)


def _has_yaml_anchor_or_alias(raw: str) -> bool:
    return any(
        isinstance(token, (yaml.tokens.AnchorToken, yaml.tokens.AliasToken))
        for token in yaml.scan(raw, Loader=yaml.SafeLoader)
    )


def _line_indentation(raw: str, index: int) -> str:
    line_start = raw.rfind("\n", 0, index) + 1
    return raw[line_start:index]


def _mapping_entry_span(raw: str, key: yaml.Node, value: yaml.Node) -> tuple[int, int]:
    """Return the full source span for one mapping entry, including ``?`` syntax."""
    start = key.start_mark.index
    line_start = raw.rfind("\n", 0, start) + 1
    prefix = raw[line_start:start]
    if prefix.lstrip(" \t").startswith("?"):
        start = line_start
    end = value.end_mark.index
    # PyYAML includes trailing document blank lines in a final mapping value's
    # end mark. Retain those separators; only the entry's final newline belongs
    # to the span being excised.
    if raw[:end].endswith("\r\n\r\n"):
        end -= len("\r\n")
    elif raw[:end].endswith("\n\n"):
        end -= len("\n")
    return start, end


def parse_note(text: str, *, max_frontmatter_bytes: int, secret_gate: str) -> ParseResult:
    """Parse text only; invalid frontmatter is represented as a quarantine finding."""
    try:
        region = split_frontmatter(text, max_frontmatter_bytes)
    except ValueError as exc:
        region = FrontmatterRegion("", text, 0, 0)
        if str(exc) == "frontmatter_too_large":
            return _quarantined(region, FindingCode.FRONTMATTER_TOO_LARGE, "frontmatter byte cap")
        return _quarantined(region, FindingCode.FRONTMATTER_MALFORMED, "unterminated frontmatter")
    if not region.raw:
        return ParseResult({}, {}, region)
    try:
        if _has_yaml_anchor_or_alias(region.raw):
            return _quarantined(region, FindingCode.FRONTMATTER_UNSAFE, "YAML anchor or alias")
        loaded = yaml.safe_load(region.raw)
    except (yaml.YAMLError, RecursionError):
        return _quarantined(region, FindingCode.FRONTMATTER_MALFORMED, "invalid YAML")
    if loaded is None:
        loaded = {}
    if not isinstance(loaded, dict):
        return _quarantined(region, FindingCode.INVALID_MUSELOOP_BLOCK, "frontmatter must be an object")
    museloop = loaded.get("museloop", {})
    if museloop is None:
        museloop = {}
    if not isinstance(museloop, dict):
        return _quarantined(region, FindingCode.INVALID_MUSELOOP_BLOCK, "museloop must be an object")
    try:
        _validate_museloop(museloop)
    except ValueError as exc:
        code = (
            FindingCode.KEY_INVALID
            if str(exc).startswith("museloop.key")
            else FindingCode.INVALID_MUSELOOP_BLOCK
        )
        return _quarantined(region, code, str(exc))
    return ParseResult(loaded, museloop, region)


def _validate_museloop(museloop: dict[str, Any]) -> None:
    unknown = set(museloop) - _MUSELOOP_FIELDS
    if unknown:
        raise ValueError("museloop contains unknown member")
    if "key" in museloop:
        validate_museloop_key(museloop["key"])
    if "type" in museloop and museloop["type"] not in {item.value for item in MemoryType}:
        raise ValueError("museloop.type is invalid")
    if "managed" in museloop and not isinstance(museloop["managed"], bool):
        raise ValueError("museloop.managed must be a boolean")
    links = museloop.get("links")
    if links is not None and (not isinstance(links, list) or len(links) > MAX_MUSELOOP_LINKS):
        raise ValueError("museloop.links must be a list of at most 64 objects")
    for link in links or ():
        _validate_museloop_link(link)
    if "secret_ok" in museloop:
        _validate_secret_ok(museloop["secret_ok"])


def _validate_secret_ok(value: Any) -> None:
    """Refuse every acceptance shape except a list of ``{pattern, sha256}`` objects."""
    if not isinstance(value, list) or len(value) > MAX_MUSELOOP_SECRET_OK:
        raise ValueError(
            "museloop.secret_ok must be a list of at most 64 {pattern, sha256} objects; "
            "a boolean or a bare pattern name is not an acceptance"
        )
    known = set(pattern_names())
    for entry in value:
        if not isinstance(entry, dict) or set(entry) != _MUSELOOP_SECRET_OK_FIELDS:
            raise ValueError("museloop.secret_ok entries must have exactly pattern and sha256")
        if not isinstance(entry["pattern"], str) or entry["pattern"] not in known:
            raise ValueError("museloop.secret_ok[].pattern must name a known secret pattern")
        if not isinstance(entry["sha256"], str) or not _SHA256_HEX_RE.match(entry["sha256"]):
            raise ValueError("museloop.secret_ok[].sha256 must be 64 lowercase hex characters")


def secret_acceptances(museloop: Any) -> tuple[tuple[str, str], ...]:
    """Return the validated ``(pattern, sha256)`` pairs of a ``museloop`` block.

    Fail-closed: anything that does not validate yields no acceptances, so a
    read-time caller that sees frontmatter edited after reconcile redacts
    everything rather than honouring a malformed entry.
    """
    if not isinstance(museloop, dict) or "secret_ok" not in museloop:
        return ()
    try:
        _validate_secret_ok(museloop["secret_ok"])
    except ValueError:
        return ()
    return tuple((entry["pattern"], entry["sha256"]) for entry in museloop["secret_ok"])


def _validate_museloop_link(link: Any) -> None:
    if not isinstance(link, dict):
        raise ValueError("museloop.links must contain only objects")
    unknown = set(link) - _MUSELOOP_LINK_FIELDS
    if unknown:
        raise ValueError("museloop.links contains unknown member")
    if not isinstance(link.get("to"), str) or not link["to"].strip():
        raise ValueError("museloop.links[].to must be a non-empty string")
    if len(link["to"]) > MAX_MUSELOOP_LINK_TARGET_CHARS or any(
        ord(character) < 32 or ord(character) == 127 for character in link["to"]
    ):
        raise ValueError("museloop.links[].to contains unsupported characters or exceeds 256 characters")
    for key, values in (
        ("type", VALID_TYPES),
        ("status", VALID_STATUSES),
        ("origin", VALID_ORIGINS),
    ):
        if key in link and link[key] not in values:
            raise ValueError(f"museloop.links[].{key} is invalid")
    if "confidence" in link and (
        isinstance(link["confidence"], bool)
        or not isinstance(link["confidence"], (int, float))
        or not 0 <= link["confidence"] <= 1
    ):
        raise ValueError("museloop.links[].confidence must be between 0 and 1")


def secret_scan_text(region: FrontmatterRegion) -> str:
    """The one body text the secret gate scans, fingerprints and redacts.

    Every vault surface that feeds note text to the gate goes through here: the
    scan that raises ``secret_detected``, ``vault scan --fingerprints``, the
    acceptance report and the reader's read-boundary redaction. They must agree
    byte for byte, because a fingerprint is the SHA-256 of a matched span and a
    pattern may match across a line break, so a surface that scans a different
    rendering of the same note silently matches different spans.

    Only the frontmatter is dropped, and CRLF is LF-normalised because the scan
    normalises the whole note before it parses while the reader parses the file
    as written. Nothing else is touched. A presentation transform such as the
    reader's leading-H1 strip is not part of the scanned text and must run on
    the redaction's output, never on its input.
    """
    return normalize_line_endings(region.body)


def classify_secret(body: str, *, secret_gate: str) -> Optional[tuple[FindingCode, str, str]]:
    """Return the content-free secret finding with explicit mapping gate severity."""
    pattern = scan_for_secrets(body)
    if pattern is None:
        return None
    return (
        FindingCode.SECRET_DETECTED,
        finding_severity(FindingCode.SECRET_DETECTED, secret_gate=secret_gate),
        pattern,
    )
