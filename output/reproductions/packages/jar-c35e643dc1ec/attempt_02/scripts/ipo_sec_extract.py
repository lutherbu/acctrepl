"""Offline, input-bound SEC prospectus cue extraction for the assigned IPO build.

The helper never fetches files. It accepts only the runner's prepared file list
and the frozen preparation metadata. Its output is private construction data.
"""
from __future__ import annotations

import argparse
import calendar
import csv
from decimal import Decimal, InvalidOperation
import gzip
import html
import json
import re
import sys
import unicodedata
from collections import Counter, defaultdict
from datetime import date, datetime
from pathlib import Path

ACC = re.compile(r"\d{10}-\d{2}-\d{6}")
FORM_REG = {"S-1", "S-1/A", "SB-2", "SB-2/A", "S-2", "S-2/A", "S-3", "S-3/A", "S-11", "S-11/A", "F-1", "F-1/A"}
FORM_FINAL = re.compile(r"424B(?:1|2|3|4|5)(?:/A)?$")
AMOUNT = r"(?:\$\s*)?([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,4})?|[0-9]+(?:\.[0-9]{1,4})?)"
RANGE_RE = re.compile(r"(?i)(?:between|from|of\s+)?\s*" + AMOUNT + r"\s*(?:and|to|[-\u2010\u2011\u2012\u2013\u2014])\s*" + AMOUNT)
RANGE_CUE = re.compile(r"(?i)(?:initial\s+(?:public\s+)?offering\s+price|initial\s+price\s+range|public\s+offering\s+price|offering\s+price\s+range|price\s+range|price\s+to\s+(?:the\s+)?public|offering\s+price\s+will\s+be)")
FILE_NO = re.compile(r"(?i)(?:FILE[\s_-]+NUMBER|FILE[\s_-]+NO\.?|REGISTRATION[\s_-]+NO\.?)\s*[:#>]?[\s>]*(333\s*[-\u2010\u2011\u2012\u2013\u2014]\s*\d+)")
PRICE_RE = re.compile(r"(?i)(?:price\s+to\s+(?:the\s+)?public|public\s+offering\s+price|initial\s+public\s+offering\s+price)\D{0,70}" + AMOUNT)
DATE_RE = re.compile(r"(?i)(?:prospectus|dated|as\s+of)\s+(?:dated\s+)?([A-Z][a-z]+\s+\d{1,2},\s+20\d{2})")
NUM = re.compile(r"(?<![A-Za-z])\$?\s*([0-9]{1,3}(?:,[0-9]{3})+(?:\.\d{1,4})?|[0-9]{4,}(?:\.\d{1,4})?)")


def norm_form(value: str) -> str:
    return re.sub(r"\s+", " ", value.strip()).upper()


def money(value: str | None) -> float | None:
    if not value:
        return None
    try:
        return float(value.replace(",", ""))
    except ValueError:
        return None


def find_doc(raw: bytes, expected_form: str) -> tuple[bytes, bytes, bool]:
    """Return header, primary document body, and whether sequence 1 matched."""
    head = b""
    hm = re.search(rb"(?is)<SEC-HEADER[^>]*>(.*?)</SEC-HEADER>", raw)
    if hm:
        head = hm.group(1)
    docs = list(re.finditer(rb"(?is)<DOCUMENT[^>]*>(.*?)</DOCUMENT>", raw))
    if not docs:
        return head, raw, False
    candidates = []
    for m in docs:
        block = m.group(1)
        typ = re.search(rb"(?im)^\s*<TYPE>\s*([^\r\n<]+)", block)
        seq = re.search(rb"(?im)^\s*<SEQUENCE>\s*([^\r\n<]+)", block)
        text = re.search(rb"(?is)<TEXT[^>]*>(.*?)</TEXT>", block)
        if not text:
            continue
        f = norm_form(typ.group(1).decode("ascii", "ignore")) if typ else ""
        sn = seq.group(1).strip() if seq else b""
        candidates.append((f, sn, text.group(1)))
    for form, seq, body in candidates:
        if seq == b"1" and form == norm_form(expected_form):
            return head, body, True
    for form, seq, body in candidates:
        if form == norm_form(expected_form):
            return head, body, False
    return head, candidates[0][2], False


def file_numbers(value: str) -> set[str]:
    out = set()
    for m in FILE_NO.finditer(value):
        out.add(re.sub(r"\s+", "", m.group(1)).replace("\u2010", "-").replace("\u2011", "-").replace("\u2012", "-").replace("\u2013", "-").replace("\u2014", "-"))
    return out


def _share_values(block: str, label: re.Pattern) -> tuple[list[tuple[float, str]], bool]:
    values: list[tuple[float, str]] = []
    for m in label.finditer(block):
        tail = block[m.end():m.end() + 240]
        number = NUM.search(tail)
        if not number:
            continue
        value = money(number.group(1))
        if value is None or value < 0:
            continue
        context = block[max(0, m.start() - 80):min(len(block), m.end() + number.end() + 100)].lower()
        scale = 1000000.0 if re.search(r"\bmillion(?:s)?\b", context) else 1000.0 if re.search(r"\bthousand(?:s)?\b", context) else 1.0
        value *= scale
        class_match = re.search(r"(?i)\bclass\s+([A-Z])\b", m.group(0)) or re.search(
            r"(?i)\bclass\s+([A-Z])\b", block[max(0, m.start() - 30):m.end()])
        cls = class_match.group(1).upper() if class_match else ""
        values.append((value, cls))
    return values, bool(values)


def _resolve_share_values(values: list[tuple[float, str]]) -> tuple[float | None, bool]:
    if not values:
        return None, False
    by_class: dict[str, set[float]] = defaultdict(set)
    unclass: set[float] = set()
    for value, cls in values:
        if cls:
            by_class[cls].add(value)
        else:
            unclass.add(value)
    if any(len(v) != 1 for v in by_class.values()):
        return None, True
    if len(unclass) > 1:
        return None, True
    if by_class and not unclass:
        return sum(next(iter(v)) for v in by_class.values()), False
    if not by_class and len(unclass) == 1:
        return next(iter(unclass)), False
    if by_class and len(unclass) == 1:
        class_sum = sum(next(iter(v)) for v in by_class.values())
        if abs(class_sum - next(iter(unclass))) <= 1:
            return class_sum, False
    return None, True


def extract_share_terms_compat(text: str, issuer_name: str = "", extra_aliases: list[str] | None = None) -> dict:
    """Require offer and cover counts to reconcile with a post-offer balance."""
    num = r"(?<![.($\d,])(?P<num>[1-9](?:\d{0,2}(?:,\d{3}){1,3}|\d{0,10}))(?![\d,.]\d)(?!\.\d)\b"
    number = re.compile(num)
    primary = re.compile(r"(?:\b(?:shares?|stock)\s+(?:to be |being )?(?:offered|sold)(?: in (?:this|the) offering)?(?: by (?:us(?! and)|our company))?\s*(?! by (?:the |our )?selling)|\bwe\s+are\s+offering|\b(?:common|ordinary)\s+stock\s+we\s+are\s+offering)(?:\s*\(\d+\))?[\s.:–-]{0,30}" + num, re.I)
    primary_named = re.compile(r"\b(?:shares?|stock)\s+(?:to be |being )?(?:offered|sold)\s+by\s+(?!(?:(?:the|our)\s+)?selling\b|us\b|our\s+company\b)(?P<issuer>[^;\n\d]{2,100}?)[\s,:–-]{0,30}" + num, re.I)
    secondary = re.compile(r"\b(?:shares?|stock)\s+(?:to be |being )?(?:offered|sold) by (?:the |our )?selling (?:stockholders?|shareholders?|securityholders?|share owners?)(?:\s*\(\d+\))?[\s.:–-]{0,30}" + num, re.I)
    post = re.compile(r"\b(?:shares?|stock)\s+(?:to be |that will be |to remain )?outstanding\s+(?:immediately )?(?:after|following|upon)(?: completion of)?\s+(?:this|the|our)\s+offering", re.I)
    postnum = re.compile(r"^(?:\s*\(\s*\d+\s*\))?[\s.:–-]{0,20}" + num, re.I)
    cover_count = re.compile(num + r"\s+(?:(?:million|thousand)s?\s+)?(?:class\s+[ab]\s+)?(?:common |ordinary )?shares\b", re.I)
    total_post = re.compile(r"\btotal(?: common stock| shares)?(?: to be outstanding)?[\s:–-]{0,30}" + num, re.I)
    all_primary = re.compile(r"(?i)(?:\bno\s+(?:shares?|securities?)\s+(?:are\s+)?(?:being\s+)?(?:offered|sold)\s+by\s+(?:the\s+)?(?:selling\s+)?(?:stockholders?|shareholders?)\b|\b(?:selling\s+)?(?:stockholders?|shareholders?)\s+(?:are|will be)\s+not\s+(?:selling|offering)\s+any\s+shares\b|\ball\s+shares\s+(?:are|will be)\s+(?:being\s+)?(?:offered|sold)\s+by\s+(?:us|our company)\b)")

    def scaled(m: re.Match, source_text: str, group: str = "num") -> float:
        value = float(m.group(group).replace(",", ""))
        near = source_text[max(0, m.start() - 45):min(len(source_text), m.end() + 45)].lower()
        if re.search(r"\b(?:shares?|stock)\s*(?:\(\s*)?in\s+millions?\b|\bmillions?\s+(?:of\s+)?shares?\b|\b\d[\d,.]*\s+millions?\s+shares?\b|\b(?:shares?|stock)\b.{0,85}\b\d[\d,.]*\s+millions?\b", near):
            value *= 1000000
        elif re.search(r"\b(?:shares?|stock)\s*(?:\(\s*)?in\s+thousands?\b|\bthousands?\s+(?:of\s+)?shares?\b|\b\d[\d,.]*\s+thousands?\s+shares?\b|\b(?:shares?|stock)\b.{0,85}\b\d[\d,.]*\s+thousands?\b", near):
            value *= 1000
        return value

    suffixes = {"inc", "incorporated", "corp", "corporation", "co", "company", "ltd", "limited", "llc", "plc", "holdings", "holding", "lp", "llp"}
    stop_words = {"the", "of", "and", "for", "at", "on"}
    generic_words = {"american", "bank", "capital", "company", "financial", "global", "group", "holdings", "international", "investment", "national", "new", "services", "systems", "technology", "technologies", "united", "world"}
    issuer_aliases = set()
    for candidate_name in [issuer_name, *(extra_aliases or [])]:
        issuer_words = [x.lower() for x in re.findall(r"[A-Za-z0-9]+", candidate_name)
                        if x.lower() not in suffixes | stop_words and len(x) > 1]
        if len(issuer_words) >= 2 and any(x not in generic_words for x in issuer_words):
            issuer_aliases.add("".join(issuer_words))
            if any(x not in generic_words for x in issuer_words[:2]):
                if len(issuer_words[0]) >= 4 and issuer_words[0] not in generic_words:
                    issuer_aliases.add(issuer_words[0])
                issuer_aliases.add("".join(issuer_words[:2]))
        elif len(issuer_words) == 1 and (any(c.isdigit() for c in issuer_words[0]) or
                                         (len(issuer_words[0]) >= 4 and issuer_words[0] not in generic_words)):
            issuer_aliases.add(issuer_words[0])

    def issuer_present(value: str) -> bool:
        compact = re.sub(r"[^a-z0-9]", "", value.lower())
        return any(len(alias) >= 4 and alias in compact for alias in issuer_aliases)

    def cover_primary_support(prior: str, pval: float) -> bool:
        if all_primary.search(prior):
            return True
        for count_match in cover_count.finditer(prior):
            if abs(scaled(count_match, prior) - pval) > 1:
                continue
            context = prior[max(0, count_match.start() - 150):min(len(prior), count_match.end() + 150)]
            direct_company = bool(re.search(r"(?i)\bwe\s+are\s+offering\b|\ball\s+of\s+(?:the\s+)?(?:common\s+stock|shares?)\b.{0,100}\b(?:sold|offered)\s+by\s+us\b", context))
            named_company = issuer_present(context) and bool(re.search(r"(?i)\b(?:is|are)\s+offering\b|\b(?:sold|offered)\s+by\b", context))
            all_sold_by_name = issuer_present(context) and bool(re.search(r"(?i)\ball\s+of\s+(?:the\s+)?(?:common\s+stock|shares?)\b.{0,100}\b(?:sold|offered)\b", context))
            if direct_company or named_company or all_sold_by_name:
                return True
        return False

    candidates = []
    post_values_all = []
    compat_needed = False
    # The initial Offering summary sits near the filing front. Later sections
    # repeat outstanding-share language for holders, options, and pro formas;
    # keep candidate anchors inside the front summary area.
    src = text[:80000]
    all_anchors = [m for m in post.finditer(src) if m.start() > 2800]
    anchors = all_anchors
    if all_anchors:
        # Use the first post-offer summary table in this filing. Later body text
        # repeats per-class counts for options and historical periods.
        first = all_anchors[0]
        end = min(len(src), first.end() + 5000)
        section_break = re.search(
            r"(?i)\b(?:use\s+of\s+proceeds|risk\s+factors|voting\s+rights|"
            r"principal\s+and\s+selling\s+stockholders|management's\s+discussion)\b",
            src[first.end():end],
        )
        if section_break:
            end = first.end() + section_break.start()
        anchors = [m for m in all_anchors if m.start() < end]

    def post_count(anchor: re.Match) -> tuple[float | None, list[float]]:
        block_end = min(len(src), anchor.start() + 430)
        close_anchors = [m for m in anchors if anchor.start() <= m.start() < block_end]
        classes = {}
        post_values = []
        for pa in close_anchors:
            tail = src[pa.end():block_end]
            amount = postnum.search(tail)
            if not amount:
                continue
            val = scaled(amount, tail)
            class_match = re.search(r"(?i)\bclass\s+([AB])\b", pa.group(0))
            cls = class_match.group(1).upper() if class_match else ""
            post_values.append((val, cls))
            if cls:
                classes[cls] = val
        sub = src[anchor.start():block_end]
        class_rows = {}
        for cls in ("A", "B"):
            cm = re.search(r"(?is)\bclass\s+" + cls + r"\b.{0,130}?" + num, sub)
            if cm:
                nm = number.search(cm.group(0))
                if nm:
                    class_rows[cls] = scaled(nm, cm.group(0))
        pair = class_rows if len(class_rows) >= 2 else classes
        if len(pair) >= 2:
            class_sum = sum(pair.values())
            bare = total_post.search(sub)
            value = scaled(bare, sub) if bare else class_sum
            if abs(value - class_sum) > 1:
                return None, [x[0] for x in post_values]
        elif post_values:
            value = post_values[0][0]
        else:
            return None, []
        return value, [x[0] for x in post_values]

    for anchor in anchors:
        window = src[max(0, anchor.start() - 1010):anchor.start()]
        post_val, post_values = post_count(anchor)
        post_values_all.extend(post_values)
        if post_val is None:
            continue
        pri_matches = list(primary.finditer(window)) + list(primary_named.finditer(window))
        pri = {scaled(m, window) for m in pri_matches}
        sec = {scaled(m, window) for m in secondary.finditer(window)}
        if len(pri) != 1 or len(sec) > 1:
            continue
        pval = next(iter(pri))
        sval = next(iter(sec)) if sec else 0.0
        offer = pval + sval
        seller_signal = bool(re.search(r"(?i)\b(?:selling\s+(?:share|stock)|offered\s+by\s+(?:the|our)\s+selling|secondary\s+shares?)", window))
        upto = max(0, min(18000, anchor.start() - 1010))
        prior = src[:upto]
        explicit_primary = bool(all_primary.search(window)) or any(
            bool(re.search(r"(?i)\b(?:offered|sold)\s+by\s+(?:us|our company)\b|\bwe\s+are\s+offering\b", m.group(0))) or
            ("issuer" in m.re.groupindex and issuer_present(m.group("issuer"))) or
            issuer_present(window[max(0, m.start() - 100):min(len(window), m.end() + 100)])
            for m in pri_matches)
        if not sec and not explicit_primary:
            explicit_primary = cover_primary_support(prior, pval)
        if not sec and pval > 0 and not explicit_primary and not all_primary.search(window):
            continue
        prior_counts = {scaled(m, prior) for m in cover_count.finditer(prior)}
        if offer not in prior_counts:
            continue
        if post_val < offer:
            continue
        offer_context = window[max(0, pri_matches[0].start() - 90):]
        overallot = int(bool(re.search(r"(?i)\b(?:including|inclusive of)\b.{0,100}\b(?:over[- ]?allot(?:ment)?|option to purchase additional shares?)\b", offer_context)))
        candidates.append((offer, sval, post_val, int(sval == 0 and explicit_primary), overallot))

    distinct = set(candidates)
    if len(distinct) == 1:
        offer, secondary_n, post_n, all_primary_cue, overallot = next(iter(distinct))
        return {"offer": offer, "secondary": secondary_n, "post": post_n,
                "all_primary": all_primary_cue, "ambiguous": 0, "source": 1,
                "cover_primary": None, "cover_total": offer, "overallot": overallot}
    post_n = next(iter(set(post_values_all))) if len(set(post_values_all)) == 1 else None
    return {"offer": None, "secondary": None, "post": post_n,
            "all_primary": 0, "ambiguous": int(bool(distinct) or len(set(post_values_all)) > 1),
            "source": int(bool(anchors)), "cover_primary": None, "cover_total": None,
            "overallot": 0}
def extract_share_terms(text: str, issuer_name: str = "", extra_aliases: list[str] | None = None) -> dict:
    """Require offer and cover counts to reconcile with a post-offer balance."""
    num = r"(?<![.($\d,])(?P<num>[1-9](?:\d{0,2}(?:,\d{3}){1,3}|\d{0,10}))(?![\d,.]\d)(?!\.\d)\b"
    number = re.compile(num)
    primary = re.compile(r"(?:\b(?:shares?|stock)\s+(?:to be |being )?(?:offered|sold)(?: in (?:this|the) offering)?(?: by (?:us(?! and)|our company))?\s*(?! by (?:the |our )?selling)|\bwe\s+are\s+(?:offering|selling)|\b(?:common|ordinary)\s+stock\s+we\s+are\s+(?:offering|selling)|\bby\s+(?:us(?! and)|our company))(?:\s*\(\d+\))?[\s.:–-]{0,30}" + num, re.I)
    primary_named = re.compile(r"\b(?:shares?|stock)\s+(?:to be |being )?(?:offered|sold)\s+by\s*[:–-]?\s*(?!\s*(?:(?:the|our)\s+)?selling\b|\s*(?:us\b|our\s+company\b))(?P<issuer>[^;\n\d]{2,100}?)[\s,:–-]{0,30}" + num, re.I)
    ipo_by_primary = re.compile(
        r"(?i)\b(?:initial\s+public\s+offering|IPO)\s+of\s+" + num +
        r"\s+shares?(?:\s+of\s+(?:(?:our|the)\s+)?(?:class\s+[A-Z]\s+)?(?:common|ordinary)\s+stock)?\s+by\s+(?P<issuer>[^.;\n]{2,100})"
    )
    secondary_patterns = [
        re.compile(r"(?:\b(?:shares?|stock)\s+(?:to be |being )?(?:offered|sold) by (?:the |our )?selling (?:stockholders?|shareholders?|securityholders?|share owners?)(?:\s+in\s+(?:this|the)\s+offering)?(?:\s*\(\d+\))?[\s.:–-]{0,30}|\b(?:the|our)?\s*Selling\s+(?:stockholders?|shareholders?|securityholders?)(?:\s+[^.;\n]{1,90})?\s+(?:are|is|will be)\s+(?:offering|selling)\s+(?:an?\s+)?(?:additional\s+)?(?:\s*\(\d+\))?[\s.:–-]{0,30}|\b(?:by\s+(?:the|our)\s+)?Selling\s+(?:stockholders?|shareholders?|securityholders?)(?:\s*,?\s*including\b.{0,160}?)?(?:\s+shares?)?\s*[:–-]?[\s.:–-]{0,30}|\b(?:common|ordinary)\s+stock\s+(?:the|our)\s+selling\s+(?:stockholders?|shareholders?)\s+(?:are|is|will be)\s+(?:offering|selling)(?:\s*\(\d+\))?[\s.:–-]{0,30})" + num, re.I | re.S),
        re.compile(r"(?i)\b[A-Z][A-Za-z0-9&.', -]{1,90}?,\s+as\s+selling\s+(?:stockholders?|shareholders?),?\s+(?:is|are|will be)\s+(?:offering|selling)\s+(?:an?\s+)?(?:additional\s+)?" + num + r"\s+shares?\b"),
    ]
    post = re.compile(r"\b(?:shares?|stock)\s+(?:(?:to be |that will be )?(?:issued and )?|to remain )?outstanding\s+(?:immediately )?(?:after|following|upon)(?: completion of)?\s+(?:this|the|our)\s+offering", re.I)
    total_post_anchor = re.compile(r"\btotal\s+(?:common stock|shares?)\s+(?:(?:to be|that will be)\s+)?outstanding\s+(?:immediately\s+)?(?:after|following|upon)(?:\s+completion\s+of)?\s+(?:this|the|our)\s+offering", re.I)
    postnum = re.compile(r"^(?:\s*\(\s*\d+\s*\))?[\s.:–-]{0,20}" + num, re.I)
    cover_count = re.compile(num + r"\s+(?:(?:million|thousand)s?\s+)?(?:class\s+[ab]\s+)?(?:common |ordinary )?shares\b", re.I)
    total_post = re.compile(r"\btotal(?: common stock| shares)?(?: to be outstanding)?[\s:–-]{0,30}" + num, re.I)
    all_primary = re.compile(r"(?i)(?:\bno\s+(?:shares?|securities?)\s+(?:are\s+)?(?:being\s+)?(?:offered|sold)\s+by\s+(?:the\s+)?(?:selling\s+)?(?:stockholders?|shareholders?)\b|\b(?:selling\s+)?(?:stockholders?|shareholders?)\s+(?:are|will be)\s+not\s+(?:selling|offering)\s+any\s+shares\b|\ball\s+shares\s+(?:are|will be)\s+(?:being\s+)?(?:offered|sold)\s+by\s+(?:us|our company)\b)")

    def scaled(m: re.Match, source_text: str, group: str = "num") -> float:
        value = float(m.group(group).replace(",", ""))
        near = source_text[max(0, m.start() - 45):min(len(source_text), m.end() + 45)].lower()
        if re.search(r"\b(?:shares?|stock)\s*(?:\(\s*)?in\s+millions?\b|\bmillions?\s+(?:of\s+)?shares?\b|\b\d[\d,.]*\s+millions?\s+shares?\b|\b(?:shares?|stock)\b.{0,85}\b\d[\d,.]*\s+millions?\b", near):
            value *= 1000000
        elif re.search(r"\b(?:shares?|stock)\s*(?:\(\s*)?in\s+thousands?\b|\bthousands?\s+(?:of\s+)?shares?\b|\b\d[\d,.]*\s+thousands?\s+shares?\b|\b(?:shares?|stock)\b.{0,85}\b\d[\d,.]*\s+thousands?\b", near):
            value *= 1000
        return value

    def total_offer_label(m: re.Match, source_text: str) -> bool:
        """Do not treat an aggregate Total row as issuer primary shares."""
        prefix = source_text[max(0, m.start() - 80):m.start()]
        return bool(re.search(
            r"(?is)\btotal(?:\s+number\s+of)?(?:\s+(?:common|ordinary))?\s*$",
            prefix,
        ))

    suffixes = {"inc", "incorporated", "corp", "corporation", "co", "company", "ltd", "limited", "llc", "plc", "holdings", "holding", "lp", "llp"}
    stop_words = {"the", "of", "and", "for", "at", "on"}
    generic_words = {"american", "bank", "capital", "company", "financial", "global", "group", "holdings", "international", "investment", "national", "new", "services", "systems", "technology", "technologies", "united", "world"}
    issuer_aliases = set()
    for candidate_name in [issuer_name, *(extra_aliases or [])]:
        issuer_words = [x.lower() for x in re.findall(r"[A-Za-z0-9]+", candidate_name)
                        if x.lower() not in suffixes | stop_words and len(x) > 1]
        if len(issuer_words) >= 2 and any(x not in generic_words for x in issuer_words):
            issuer_aliases.add("".join(issuer_words))
            # Matched CIK-series issuers often appear under a shorter first-two-word
            # brand in the allocation table; allow it only when it carries a
            # non-generic token from the trusted company name.
            if any(x not in generic_words for x in issuer_words[:2]):
                if len(issuer_words[0]) >= 4 and issuer_words[0] not in generic_words:
                    issuer_aliases.add(issuer_words[0])
                issuer_aliases.add("".join(issuer_words[:2]))
        elif len(issuer_words) == 1 and (any(c.isdigit() for c in issuer_words[0]) or
                                         (len(issuer_words[0]) >= 4 and issuer_words[0] not in generic_words)):
            issuer_aliases.add(issuer_words[0])

    def issuer_present(value: str) -> bool:
        compact = re.sub(r"[^a-z0-9]", "", value.lower())
        return any(len(alias) >= 4 and alias in compact for alias in issuer_aliases)

    def named_seller_supported(name: str, prior: str, pval: float) -> bool:
        """Require a named nonissuer seller to be corroborated by the cover."""
        compact_name = re.sub(r"[^a-z0-9]", "", name.lower())
        if len(compact_name) < 4:
            return False
        for count_match in cover_count.finditer(prior):
            if abs(scaled(count_match, prior) - pval) > 1:
                continue
            context = prior[max(0, count_match.start() - 210):min(len(prior), count_match.end() + 210)]
            compact_context = re.sub(r"[^a-z0-9]", "", context.lower())
            if compact_name not in compact_context or not issuer_present(context):
                continue
            seller_relation = re.search(
                r"(?i)\b(?:sole|majority|controlling|principal)?\s*(?:stockholder|shareholder|owner)\b.{0,180}\b(?:offering|selling|sell)\b|"
                r"\b(?:is|are|was|were)\s+selling\s+(?:its|their|all|the entire)\b.{0,100}\b(?:ownership|shares?)\b|"
                r"\b(?:will|shall)\s+not\s+receive\b.{0,100}\bproceeds\b|"
                r"\ball\s+(?:of\s+)?(?:the\s+)?(?:shares?|common stock)\b.{0,100}\b(?:sold|offered)\s+by\b",
                context,
            )
            if seller_relation:
                return True
        return False

    def full_secondary_supported(source_text: str, offer: float) -> bool:
        for count_match in cover_count.finditer(source_text):
            if abs(scaled(count_match, source_text) - offer) > 1:
                continue
            context = source_text[max(0, count_match.start() - 260):min(len(source_text), count_match.end() + 260)]
            if re.search(
                r"(?i)\b(?:is|are|will be|has been|have been)\s+selling\s+(?:all(?:\s+of)?(?:\s+the)?|its entire|their entire)\b.{0,120}\bshares?\b|"
                r"\ball\s+of\s+the\s+shares?\b.{0,120}\b(?:sold|selling|offered)\b",
                context,
            ):
                return True
        return False

    def cover_primary_support(prior: str, pval: float) -> bool:
        if all_primary.search(prior):
            return True
        for count_match in cover_count.finditer(prior):
            if abs(scaled(count_match, prior) - pval) > 1:
                continue
            context = prior[max(0, count_match.start() - 150):min(len(prior), count_match.end() + 150)]
            direct_company = bool(re.search(r"(?i)\bwe\s+are\s+(?:offering|selling)\b|\ball\s+of\s+(?:the\s+)?(?:common\s+stock|shares?)\b.{0,100}\b(?:sold|offered)\s+by\s+us\b", context))
            named_company = issuer_present(context) and bool(re.search(r"(?i)\b(?:is|are)\s+(?:offering|selling)\b|\b(?:sold|offered)\s+by\b", context))
            all_sold_by_name = issuer_present(context) and bool(re.search(r"(?i)\ball\s+of\s+(?:the\s+)?(?:common\s+stock|shares?)\b.{0,100}\b(?:sold|offered)\b", context))
            if direct_company or named_company or all_sold_by_name:
                return True
        return False

    candidates = []
    post_values_all = []
    ambiguous_offers = set()
    source_conflict = False
    option_only_secondary = False
    has_named_seller = False
    compat_needed = False
    src = text[:80000]
    cover_src = src[:12000]
    all_anchors = [m for m in post.finditer(src) if m.start() > 2800]
    anchors = all_anchors
    if all_anchors:
        first = all_anchors[0]
        end = min(len(src), first.end() + 5000)
        section_break = re.search(
            r"(?i)\b(?:use\s+of\s+proceeds|risk\s+factors|voting\s+rights|"
            r"principal\s+and\s+selling\s+stockholders|management's\s+discussion)\b",
            src[first.end():end],
        )
        if section_break:
            end = first.end() + section_break.start()
        anchors = [m for m in all_anchors if m.start() < end]

    def post_count(anchor: re.Match) -> tuple[float | None, list[float], bool]:
        """Resolve the complete post-offer balance in one local Offering table."""
        boundary = re.compile(
            r"(?i)\b(?:use\s+of\s+proceeds|risk\s+factors|voting\s+rights|"
            r"common\s+stock\s+to\s+be\s+held\s+by)\b"
        )
        nearby = [m for m in anchors if abs(m.start() - anchor.start()) <= 900]
        # Keep only anchors that share a continuous summary block. A new section
        # heading or a holder-ownership table starts a different denominator.
        linked = [anchor]
        for candidate in nearby:
            lo, hi = sorted((candidate.start(), anchor.start()))
            if candidate is not anchor and not boundary.search(src[lo:hi]):
                linked.append(candidate)
        # post begins at "stock outstanding"; include the class label just
        # before that token so A/B rows remain distinct and summable.
        group_start = max(0, min(m.start() for m in linked) - 160)
        group_end = max(m.end() for m in linked)
        trailing = src[group_end:min(len(src), group_end + 1400)]
        stop_match = boundary.search(trailing)
        if stop_match:
            group_end += stop_match.start()
        else:
            group_end = min(len(src), group_end + 700)
        sub = src[group_start:group_end]
        post_tail = sub[max(0, anchor.end() - group_start):]

        class_rows: dict[str, set[float]] = defaultdict(set)
        unqualified: set[float] = set()
        explicit_totals: set[float] = set()
        post_values: list[float] = []
        for pa in linked:
            label = src[max(group_start, pa.start() - 150):pa.end()]
            tail = src[pa.end():min(group_end, pa.end() + 220)]
            amount = postnum.search(tail)
            if not amount:
                continue
            value = scaled(amount, tail)
            post_values.append(value)
            cls_matches = list(re.finditer(r"(?i)\bclass\s+([A-Z])\s+common stock\b", label))
            cls_match = cls_matches[-1] if cls_matches else None
            if re.search(r"(?i)\btotal\s+common stock\b", label):
                explicit_totals.add(value)
            elif cls_match:
                class_rows[cls_match.group(1).upper()].add(value)
            else:
                unqualified.add(value)

        # Some tables put one generic post-offer heading before class rows, then
        # a reconciled Total row. Read only the short summary ending at the first
        # use-of-proceeds or shareholder-ownership row.
        if not class_rows:
            class_lead = re.compile(r"(?i)\bclass\s+([A-Z])\s+common stock\b")
            for lead in class_lead.finditer(post_tail):
                row_end = min(len(post_tail), lead.end() + 180)
                nxt = class_lead.search(post_tail, lead.end(), row_end)
                if nxt:
                    row_end = nxt.start()
                row = post_tail[lead.end():row_end]
                amount = re.search(num + r"\s+shares?\b", row, re.I)
                if amount and not re.search(r"(?i)\b(?:owned\s+by|over[- ]?allotment|option\s+to\s+purchase)\b", post_tail[max(0, lead.start()-80):row_end]):
                    class_rows[lead.group(1).upper()].add(scaled(amount, row))

        for total_anchor in total_post_anchor.finditer(sub):
            tail = sub[total_anchor.end():min(len(sub), total_anchor.end() + 220)]
            amount = postnum.search(tail)
            if amount:
                explicit_totals.add(scaled(amount, tail))

        # Plain Total rows are valid only inside the post-offer summary and only
        # when their amount is supported by the nearby class rows or the anchor.
        bare_total_re = re.compile(r"(?i)\btotal\b(?!\s+class)\s*[:.\-–]?\s*" + num + r"\s+shares?\b")
        table_totals = set()
        for total_match in bare_total_re.finditer(post_tail):
            context = post_tail[max(0, total_match.start()-80):total_match.end()]
            if not re.search(r"(?i)\b(?:option|over[- ]?allotment|owned\s+by|held\s+by)\b", context):
                table_totals.add(scaled(total_match, post_tail))

        # The NTELOS style states the ordinary-common count and the estimated
        # Class B count in one sentence after a Total common-stock label.
        additive_re = re.compile(
            r"(?is)" + num + r"\s+shares?\s+of\s+(?:our\s+)?common stock\s*,?\s*"
            r"(?:and\s+)?(?:an?\s+)?estimated\s+" + num.replace("num", "num2") +
            r"\s+shares?\s+of\s+(?:our\s+)?class\s+(?P<class>[A-Z])\s+common stock\b"
        )
        additive = []
        for match in additive_re.finditer(post_tail):
            additive.append((scaled(match, post_tail), scaled(match, post_tail, "num2"), match.group("class").upper()))

        if len(explicit_totals) > 1 or len(table_totals) > 1:
            return None, post_values, True
        if explicit_totals:
            total = next(iter(explicit_totals))
            matching_additions = [(base, extra) for base, extra, _ in additive if abs(base-total) <= 0.5]
            if matching_additions and len({extra for _, extra in matching_additions}) == 1:
                total += matching_additions[0][1]
            class_values = {cls: next(iter(vals)) for cls, vals in class_rows.items() if len(vals) == 1}
            if any(len(vals) > 1 for vals in class_rows.values()):
                return None, post_values, True
            if len(class_values) >= 2 and abs(sum(class_values.values()) - total) > 0.5:
                return None, post_values, True
            return total, post_values, False
        if table_totals:
            total = next(iter(table_totals))
            class_values = {cls: next(iter(vals)) for cls, vals in class_rows.items() if len(vals) == 1}
            if any(len(vals) > 1 for vals in class_rows.values()):
                return None, post_values, True
            if len(class_values) >= 2 and abs(sum(class_values.values()) - total) > 0.5:
                return None, post_values, True
            return total, post_values, False
        if any(len(vals) > 1 for vals in class_rows.values()):
            return None, post_values, True
        class_values = {cls: next(iter(vals)) for cls, vals in class_rows.items() if len(vals) == 1}
        if len(class_values) >= 2:
            mentioned = set(x.upper() for x in re.findall(r"(?i)\bclass\s+([A-Z])\s+common stock\b", post_tail))
            if mentioned - set(class_values):
                return None, post_values, True
            return sum(class_values.values()), post_values, False
        if len(class_values) == 1:
            mentioned = set(x.upper() for x in re.findall(r"(?i)\bclass\s+([A-Z])\s+common stock\b", post_tail))
            if mentioned - set(class_values):
                return None, post_values, True
            return next(iter(class_values.values())), post_values, False
        if len(unqualified) > 1:
            return None, post_values, True
        if unqualified:
            return next(iter(unqualified)), post_values, False
        return None, post_values, False

    for anchor in anchors:
        window = src[max(0, anchor.start() - 2400):anchor.start()]
        post_val, post_values, post_class_unsupported = post_count(anchor)
        post_values_all.extend(post_values)
        named_matches = list(primary_named.finditer(window))
        upto = max(0, min(18000, anchor.start() - 1010))
        prior = src[:upto]
        named_sellers = [m for m in named_matches
                         if not issuer_present(m.group("issuer")) and
                         named_seller_supported(m.group("issuer"), prior, scaled(m, window))]
        has_named_seller = has_named_seller or bool(named_sellers)
        named_issuer = [m for m in named_matches
                        if issuer_present(m.group("issuer")) or
                        (m not in named_sellers and cover_primary_support(prior, scaled(m, window)))]
        named_unresolved = [m for m in named_matches
                            if m not in named_sellers and m not in named_issuer]
        external_num_spans = [m.span("num") for m in named_unresolved + named_sellers]
        generic_primary = [m for m in primary.finditer(window)
                           if not total_offer_label(m, window)
                           if not any(m.start("num") < end and m.end("num") > start
                                      for start, end in external_num_spans)]
        pri_matches = generic_primary + named_issuer
        pri = {scaled(m, window) for m in pri_matches}
        # Cover wording can state the issuer's allocation before the summary
        # table. Include it only when the text explicitly says the IPO count is
        # offered by the named issuer.
        cover_primary_matches = [m for m in primary.finditer(cover_src)
                                 if not total_offer_label(m, cover_src)]
        pri.update(scaled(m, cover_src) for m in cover_primary_matches)
        cover_ipo_matches = list(ipo_by_primary.finditer(cover_src))
        pri.update(scaled(m, cover_src) for m in cover_ipo_matches)
        if pri_matches or named_matches:
            compat_needed = True
        def option_only_seller(m: re.Match, source_text: str) -> bool:
            option = r"(?:over[- ]?allot(?:ment)?|option\s+to\s+(?:purchase|buy)\b)"
            seller = r"(?:selling\s+(?:stockholders?|shareholders?)|from\s+(?:the\s+)?selling\s+(?:stockholders?|shareholders?))"
            num_start = m.start("num") if "num" in m.re.groupindex else m.start()
            before_count = source_text[max(0, num_start - 260):num_start]
            # Only classify this number as an option count when the option
            # wording precedes the number. A base seller count may share a row
            # with a later parenthetical option amount.
            return bool(re.search(option + r".{0,220}" + seller, before_count, re.I | re.S))

        def respective_pair(m: re.Match, source_text: str) -> bool:
            """A joint issuer/seller sentence with respectively needs both amounts."""
            left = source_text.rfind(". ", 0, m.start()) + 1
            period = source_text.find(". ", m.end())
            right = period if period >= 0 else min(len(source_text), m.end() + 500)
            context = source_text[left:right]
            return bool(re.search(r"(?i)\brespectively\b", context) and
                        len(list(cover_count.finditer(context))) >= 2)

        def aggregate_before_of_which(m: re.Match, source_text: str) -> bool:
            """Skip the total in a cover sentence that later states its seller part."""
            tail = source_text[m.end():min(len(source_text), m.end() + 700)]
            qualifier = re.search(
                r"(?is)\bof\s+which\b.{0,360}\bselling\s+(?:stockholders?|shareholders?)\b"
                r".{0,120}\b(?:are|is|will\s+be)\s+(?:offering|selling)\b",
                tail,
            )
            return bool(qualifier and list(cover_count.finditer(tail, qualifier.end())))
        def explicit_share_count(m: re.Match, source_text: str) -> bool:
            right = source_text[m.end("num"):min(len(source_text), m.end("num") + 35)]
            return bool(re.search(r"(?i)\bshares?\b", right))
        local_sec_matches = []
        for m in (m for pattern in secondary_patterns for m in pattern.finditer(window)):
            if not explicit_share_count(m, window):
                continue
            if option_only_seller(m, window):
                option_only_secondary = True
                continue
            local_sec_matches.append(m)
        local_sec_matches.extend(named_sellers)
        cover_sec_matches = []
        for m in (m for pattern in secondary_patterns for m in pattern.finditer(cover_src)):
            if not explicit_share_count(m, cover_src):
                continue
            if option_only_seller(m, cover_src):
                option_only_secondary = True
                continue
            if respective_pair(m, cover_src) or aggregate_before_of_which(m, cover_src):
                continue
            cover_sec_matches.append(m)
        sec_matches = local_sec_matches + cover_sec_matches
        table_pri = {scaled(m, window) for m in pri_matches}
        cover_pri = ({scaled(m, cover_src) for m in cover_primary_matches} |
                     {scaled(m, cover_src) for m in cover_ipo_matches})
        table_sec = {scaled(m, window) for m in local_sec_matches}
        cover_sec = {scaled(m, cover_src) for m in cover_sec_matches}
        if ((table_pri and cover_pri and table_pri != cover_pri) or
                (table_sec and cover_sec and table_sec != cover_sec)):
            source_conflict = True
        sec = ({scaled(m, window) for m in local_sec_matches} |
               {scaled(m, cover_src) for m in cover_sec_matches})
        cover_counts = {scaled(m, cover_src) for m in cover_count.finditer(cover_src)}
        if len(pri) == 1 and sec:
            p_candidate = next(iter(pri))
            reconciled = {s for s in sec if p_candidate + s in cover_counts or
                          (p_candidate in cover_counts and s in cover_counts)}
            if reconciled:
                sec = reconciled
            elif p_candidate in cover_counts:
                # Ignore nearby holder counts that do not reconcile with a
                # distinct seller allocation while the issuer count equals the
                # cover total.
                sec = set()
        unresolved_values = {scaled(m, window) for m in named_unresolved}
        unresolved_values -= {scaled(m, cover_src) for m in ipo_by_primary.finditer(cover_src)}
        if len(pri) > 1 or len(sec) > 1 or (unresolved_values & (pri | sec)):
            continue
        pval = next(iter(pri)) if pri else 0.0
        sval = next(iter(sec)) if sec else 0.0
        if pval <= 0 and sval <= 0:
            continue
        offer = pval + sval
        if pval <= 0 and sval > 0 and not (named_sellers or full_secondary_supported(cover_src, offer)):
            continue
        explicit_primary = bool(all_primary.search(window)) or any(
            bool(re.search(r"(?i)\b(?:offered|sold)\s+by\s+(?:us|our company)\b|\bby\s+(?:us|our company)\b|\bwe\s+are\s+offering\b", m.group(0))) or
            ("issuer" in m.re.groupindex and issuer_present(m.group("issuer")))
            for m in pri_matches)
        explicit_primary = explicit_primary or any(
            bool(re.search(r"(?i)\bwe\s+are\s+(?:offering|selling)\b", m.group(0))) or
            ("issuer" in m.re.groupindex and m.group("issuer").strip())
            for m in cover_primary_matches)
        if not sec and pval > 0 and not explicit_primary:
            explicit_primary = cover_primary_support(prior, pval)
        if not sec and pval > 0 and not explicit_primary and not all_primary.search(window):
            continue
        if offer not in cover_counts and not (pval > 0 and sval > 0 and
                                              pval in cover_counts and sval in cover_counts):
            continue
        if post_val is None:
            if post_class_unsupported:
                ambiguous_offers.add((offer, sval))
            continue
        if post_val < offer:
            continue
        anchor_matches = pri_matches or local_sec_matches
        offer_context = (window[max(0, anchor_matches[0].start() - 90):]
                         if anchor_matches and anchor_matches[0].end() <= len(window) else "")
        overallot = int(bool(re.search(r"(?i)\b(?:including|inclusive of)\b.{0,100}\b(?:over[- ]?allot(?:ment)?|option to purchase additional shares?)\b", offer_context)))
        candidates.append((offer, sval, post_val, int(sval == 0 and explicit_primary), overallot, int(bool(sec))))

    distinct = set(candidates)
    if source_conflict:
        post_n = next(iter(set(post_values_all))) if len(set(post_values_all)) == 1 else None
        return {"offer": None, "secondary": None, "post": post_n,
                "all_primary": 0, "ambiguous": 1, "source": 1,
                "cover_primary": None, "cover_total": None, "overallot": 0,
                "named_secondary": int(has_named_seller), "post_class_ambiguous": 0,
                "secondary_evidence": 0,
                "option_only_secondary": int(option_only_secondary)}
    compat = extract_share_terms_compat(text, issuer_name, extra_aliases) if compat_needed else None
    compat_complete = bool(compat and compat["offer"] is not None and compat["secondary"] is not None and
                           compat["post"] is not None and not compat["ambiguous"])
    matching_post_ambiguity = any((candidate[0], candidate[1]) in ambiguous_offers for candidate in distinct)
    if len(distinct) == 1 and not matching_post_ambiguity:
        offer, secondary_n, post_n, all_primary_cue, overallot, secondary_evidence = next(iter(distinct))
        # The earlier compatibility parser does not sum named post-offer share
        # classes. Keep its disagreement on offer allocation as a conflict, but
        # do not treat a class-denominator difference as contradictory evidence.
        if compat_complete and not has_named_seller and not secondary_evidence and any(abs(a-b) > 0.5 for a, b in zip(
                (offer, secondary_n), (compat["offer"], compat["secondary"]))):
            return {"offer": None, "secondary": None, "post": post_n,
                    "all_primary": 0, "ambiguous": 1, "source": 1,
                    "cover_primary": None, "cover_total": None, "overallot": 0,
                    "named_secondary": int(has_named_seller), "post_class_ambiguous": 0,
                    "secondary_evidence": int(secondary_evidence),
                    "option_only_secondary": int(option_only_secondary)}
        return {"offer": offer, "secondary": secondary_n, "post": post_n,
                "all_primary": all_primary_cue, "ambiguous": 0, "source": 1,
                "cover_primary": None, "cover_total": offer, "overallot": overallot,
                "named_secondary": int(has_named_seller), "post_class_ambiguous": 0,
                "secondary_evidence": int(secondary_evidence),
                "option_only_secondary": int(option_only_secondary)}
    if compat_complete and not matching_post_ambiguity and not has_named_seller:
        compat["source"] = 2
        compat["option_only_secondary"] = int(option_only_secondary)
        return compat
    post_n = next(iter(set(post_values_all))) if len(set(post_values_all)) == 1 else None
    return {"offer": None, "secondary": None, "post": post_n,
            "all_primary": 0, "ambiguous": int(bool(distinct) or bool(ambiguous_offers) or len(set(post_values_all)) > 1),
            "source": int(bool(anchors)), "cover_primary": None, "cover_total": None,
            "overallot": 0, "named_secondary": int(has_named_seller),
            "post_class_ambiguous": int(bool(ambiguous_offers)), "secondary_evidence": 0,
            "option_only_secondary": int(option_only_secondary)}


def to_text(raw: bytes) -> str:
    value = raw.decode("utf-8", "replace")
    if "\ufffd" in value:
        value = raw.decode("cp1252", "replace")
    value = re.sub(r"(?is)<(script|style)[^>]*>.*?</\1\s*>", " ", value)
    value = re.sub(r"(?is)<\s*(?:br|hr|/p|/div|/tr|/td|/th|/li|/h[1-6])\b[^>]*>", " \n ", value)
    value = re.sub(r"(?s)<[^>]{1,20000}>", " ", value)
    value = html.unescape(value).replace("\xa0", " ")
    value = re.sub(r"[\t\r ]+", " ", value)
    value = re.sub(r" *\n *", "\n", value)
    return value


def filed_text(meta: dict) -> str:
    return str(meta.get("filed", ""))


def load_rank_lookup(path: Path) -> list[tuple[str, str, list[float | str]]]:
    import xlrd
    book = xlrd.open_workbook(str(path), on_demand=True)
    sh = book.sheet_by_name("Sheet1")
    if sh.row_values(0)[4:9] != ["Rank0104", "Rank0507", "Rank0809", "Rank1011", "Rank1217"]:
        raise ValueError("underwriter rank periods differ from the reviewed workbook")
    norm = lambda v: re.sub(r"[^a-z0-9]", "", str(v).lower())
    out = []
    for i in range(1, sh.nrows):
        name = str(sh.cell_value(i, 0)).strip()
        key = norm(name)
        if not key:
            continue
        ranks = sh.row_values(i, 4, 9)
        out.append((key, name, ranks))
    out.sort(key=lambda x: (-len(x[0]), x[0]))
    return out


def _bank_simple(value: str) -> str:
    value = unicodedata.normalize("NFKD", value).lower().replace("&", " and ")
    value = re.sub(r"\s+\((?:[A-Z]{2,10}|\w+-\w+)\)$", "", value, flags=re.I)
    value = " ".join(re.sub(r"[.,]", "", value).split())
    value = re.sub(r"(?:\s+\b(?:incorporated|inc|corp(?:oration)?|ltd|llc|lp|limited|plc|company|co|llp))+$", "", value)
    if value.endswith(" and"):
        value = value[:-4]
    return re.sub(r"[^a-z0-9]", "", value)


BRAND_PATTERNS = {
    "jp": re.compile(r"(?i)j\.?\s*p\.?\s*morgan"),
    "ml": re.compile(r"(?i)(?:(?:BofA|Bank of America)\s+)?merrill\s+lynch"),
    "cs": re.compile(r"(?i)credit\s+suisse(?:\s+first\s+boston)?"),
    "ub": re.compile(r"(?i)ubs(?:\s+investment\s+bank)?"),
    "ci": re.compile(r"(?i)citi(?:group)?"),
    "sg": re.compile(r"(?i)s\.?\s*g\.?\s*cowen"),
}
OTHER_BANK = re.compile(r"(?i)goldman|morgan\s+stanley|lehman|bear[ ,]+stearns|banc\s+of\s+america|deutsche\s+bank|jefferies|stifel|barclays|a\.?\s*g\.?\s*edwards|wachovia|piper\s+jaffray|william\s+blair|wells\s+fargo|thomas\s+weisel|bmo\s+capital|raymond\s+james|robert\s+w\.?\s*baird|oppenheimer|fbr\s+capital|friedman[ ,]+billings|needham|rbc\s+capital")


def cover_brand(raw_body: bytes) -> str:
    text = to_text(raw_body)[:160000]
    divider = re.search(r"(?i)criminal offense|criminal offence|approved or disapproved|delivery of (?:these|the) (?:shares|common)|expect to deliver", text)
    if not divider:
        return ""
    stop = re.search(r"(?i)\btable of contents\b|\bprospectus summary\b", text[divider.end():])
    end = divider.end() + stop.start() if stop else min(len(text), divider.end() + 1120)
    segment = text[divider.end():min(end, divider.end() + 1120)]
    matches = []
    for brand, pattern in BRAND_PATTERNS.items():
        m = pattern.search(segment)
        if m:
            matches.append((m.start(), brand))
    other = OTHER_BANK.search(segment)
    if other:
        matches.append((other.start(), "other"))
    return min(matches)[1] if matches else ""


def _brand_for_name(name: str) -> str:
    n = _bank_simple(name)
    if "merrilllynch" in n or ("bankofamerica" in n and "merrill" in n):
        return "ml"
    if "jpmorgan" in n or n.startswith("jpm"):
        return "jp"
    if "creditsuisse" in n:
        return "cs"
    if "ubs" in n:
        return "ub"
    if "citigroup" in n or n.startswith("citi"):
        return "ci"
    if "sgcowen" in n:
        return "sg"
    return ""


def _period_ranks(matches: list[tuple[str, list[float | str]]]) -> list[float | str]:
    out: list[float | str] = []
    for j in range(5):
        vals = set()
        for _, ranks in matches:
            if j < len(ranks):
                v = ranks[j]
                if isinstance(v, (int, float)) and 0 <= v <= 10:
                    vals.add(float(v))
        out.append(next(iter(vals)) if len(vals) == 1 else "")
    return out


def lead_underwriter(raw_body: bytes, rank_lookup: list[tuple[str, str, list[float | str]]]) -> tuple[str, list[float | str], int, int, int]:
    """Read the unique first allocation row, not a later prose mention."""
    table_start = re.compile(r"(?i)<table(?=[\s>])[^>]{0,1800}>")
    amount_start = re.compile(r"\s+(?:\d{1,3}(?:,\d{3})+|\d{4,11})(?=\D|$)")
    header_words = re.compile(r"(?i)\b(?:number|of|the|class(?:\s+[AB])?|underwriters?|shares?|firm|commitment|purchased|purchase|to|IPO|sold|our|names?|syndicate|dealers?|by|initial|common|stock|units?|ordinary|be|each|minimum|new)\b")
    col_word = re.compile(r"(?i)underwriters?|bank")
    raw = raw_body.decode("cp1252", "replace")
    candidates = []
    for item in table_start.finditer(raw):
        start = item.end()
        sub = raw[start:start + 5500]
        end = re.search(r"(?i)</table\s*>", sub)
        if end:
            sub = sub[:end.start()]
        if re.search(r"(?i)<table[\s>]", sub):
            continue
        core = _plain(sub)
        first_amount = amount_start.search(core)
        if not first_amount or first_amount.start() > 193:
            continue
        before = core[:first_amount.start()]
        if not re.search(r"(?i)\b(?:shares?|units?|common stock)\b", before):
            continue
        lead = _plain(raw[max(0, item.start() - 2600):item.start()])[-670:]
        header_ok = bool(col_word.search(before) or (col_word.search(lead) and re.search(
            r"(?i)opposite|listed below|following table|agreed to purchase|underwriting agreement", lead)))
        if not header_ok:
            continue
        name = re.sub(r"\s+", " ", before).strip()
        while name:
            m = header_words.match(name)
            if not m:
                break
            name = name[m.end():].strip(" :-.,·")
        name = name.replace(" .", "").strip(" .:-")
        if not (4 <= len(re.sub(r"[^a-z0-9]", "", name.lower())) <= 75):
            continue
        if re.search(r"(?i)share|total|over.allot|price|common|selling|issuance|[=$%]|underwrit|capitalization|outstanding|offering", name):
            continue
        candidates.append((name, header_ok))
    if len(candidates) != 1:
        return "", ["", "", "", "", ""], len(candidates), int(len(candidates) > 1), 0
    name, header_ok = candidates[0]
    simple = _bank_simple(name)
    exact = [(workbook_name, ranks) for _, workbook_name, ranks in rank_lookup
             if len(_bank_simple(workbook_name)) >= 4 and _bank_simple(workbook_name) == simple]
    direct_ranks = _period_ranks(exact)
    ranks = list(direct_ranks)
    source = 1 if any(isinstance(x, (int, float)) for x in direct_ranks) else 0
    b = _brand_for_name(name)
    cb = cover_brand(raw_body)
    if b and cb == b:
        tokens = {
            "jp": ("jpmorgan", "jpmorgansecurities"),
            "ml": ("merrilllynch", "bofamerrill"),
            "cs": ("creditsuisse",),
            "ub": ("ubs",),
            "ci": ("citigroup",),
            "sg": ("sgcowen",),
        }[b]
        alias_rows = []
        for _, workbook_name, row_ranks in rank_lookup:
            nw = _bank_simple(workbook_name)
            if any(tok in nw for tok in tokens):
                alias_rows.append((workbook_name, row_ranks))
        alias_ranks = _period_ranks(alias_rows)
        filled = False
        for j, value in enumerate(direct_ranks):
            if not isinstance(value, (int, float)) and isinstance(alias_ranks[j], (int, float)):
                ranks[j] = alias_ranks[j]
                filled = True
        if filled:
            source = 2
    return name, ranks, len(candidates), 0, source


def parse_one(meta: dict, path: Path, rank_lookup: list[tuple[str, str, list[float | str]]], issuer_aliases: list[str] | None = None) -> dict:
    with path.open("rb") as f:
        magic = f.read(2)
    raw = checked_document(meta, path)
    hdr, body, seq1 = find_doc(raw, meta["form"])
    head_text = hdr.decode("latin1", "replace")
    raw_text = body.decode("latin1", "replace")
    form = meta["form"]
    text = to_text(body)
    header_files = file_numbers(head_text)
    cover_files = file_numbers(text[:12000])
    raw_files = file_numbers(raw_text[:100000])
    file_no_conflict = 0
    file_no_source = 0
    if len(header_files) == 1:
        filing_no = next(iter(header_files))
        file_no_source = 1
        if cover_files and (filing_no not in cover_files or len(cover_files) > 1):
            file_no_conflict = 1
    elif len(header_files) > 1:
        filing_no = ""
        file_no_conflict = 1
    elif len(cover_files) == 1:
        filing_no = next(iter(cover_files))
        file_no_source = 2
    elif len(cover_files) > 1:
        filing_no = ""
        file_no_conflict = 1
    elif len(raw_files) == 1:
        filing_no = next(iter(raw_files))
        file_no_source = 3
    elif len(raw_files) > 1:
        filing_no = ""
        file_no_conflict = 1
    else:
        filing_no = ""
    header_cik = ""
    cm = re.search(r"(?i)CENTRAL INDEX KEY:\s*0*(\d+)", head_text)
    if cm:
        header_cik = str(int(cm.group(1)))
    header_acc = ""
    am = re.search(r"(?i)ACCESSION NUMBER:\s*(\d{10}-\d{2}-\d{6})", head_text)
    if am:
        header_acc = am.group(1)
    header_form = ""
    fm = re.search(r"(?i)CONFORMED SUBMISSION TYPE:\s*([^\r\n]+)", head_text)
    if fm:
        header_form = norm_form(fm.group(1))
    header_date = ""
    dm = re.search(r"(?i)FILED AS OF DATE:\s*(\d{8})", head_text)
    if dm:
        header_date = dm.group(1)
    issuer_name = ""
    nm = re.search(r"(?im)(?:COMPANY[ -]CONFORMED[ -]NAME|CONFORMED NAME):\s*([^\r\n]+)", head_text)
    if nm:
        issuer_name = re.sub(r"\s+", " ", nm.group(1)).strip()
    accepted = ""
    acm = re.search(r"(?i)</?ACCEPTANCE-DATETIME>?:?\s*(\d{14})", head_text)
    if acm:
        accepted = acm.group(1)

    uwname, uwranks, uwcount, uwambig, uwsource = lead_underwriter(body, rank_lookup) if FORM_FINAL.fullmatch(norm_form(form)) else ("", ["", "", "", "", ""], 0, 0, 0)
    front = text[:160000]
    rng = None
    ranges = []
    seen_ranges = set()
    for m in RANGE_RE.finditer(front[:90000]):
        left = max(0, m.start() - 150)
        right = min(len(front), m.end() + 160)
        context = front[left:right]
        a, b = map(money, m.groups())
        if a is None or b is None or a <= 0 or b <= a or b / a > 8:
            continue
        if RANGE_CUE.search(context) and (a, b) not in seen_ranges:
            seen_ranges.add((a, b))
            ranges.append((a, b, m.start(), context.lower().count("range")))
    if ranges:
        rng = ranges[0]
    price = None
    pm = PRICE_RE.search(front[:70000])
    if pm:
        price = money(pm.group(1))
    cusip = ""
    cm2 = re.search(r"(?i)\bCUSIP(?:\s+(?:NO\.?|NUMBER))?\s*[:#]?\s*([0-9A-Z]{6,9})\b", front[:50000])
    if cm2:
        cusip = cm2.group(1).upper()
    share_terms = extract_share_terms(front, issuer_name, issuer_aliases)
    offer_ct = share_terms["offer"]
    secondary_ct = share_terms["secondary"]
    post_ct = share_terms["post"]
    offer_ct_overallot = share_terms["overallot"]
    offer_ct_scale = 1.0
    secondary_ct_scale = 1.0
    post_ct_scale = 1.0
    all_primary_cue = share_terms["all_primary"]
    no_secondary = bool(all_primary_cue)
    share_ambig = share_terms["ambiguous"]
    share_source = share_terms["source"]
    datem = DATE_RE.search(front[:20000])
    cover_date = ""
    if datem:
        try:
            cover_date = datetime.strptime(datem.group(1), "%B %d, %Y").date().isoformat()
        except ValueError:
            cover_date = ""
    # These flags summarize disclosed cues; they do not decide underwriting type.
    contract_cue = bool(re.search(r"(?i)(?:firm[- ]commitment|purchase\s+all\s+of\s+the\s+shares|underwriting\s+agreement)", front[:250000]))
    firm_commit_cue = bool(re.search(r"(?i)(?:firm[- ]commitment|underwriters?.{0,180}(?:have|has)\s+agreed.{0,180}(?:purchase|buy)|underwriters?.{0,180}(?:will|shall)\s+purchase.{0,180}shares|underwriters?['’]?\s+obligation.{0,180}(?:purchase|buy).{0,180}shares)", text))
    best_efforts_cue = bool(re.search(r"(?i)\bbest[- ]efforts?\b.{0,120}\b(?:offering|underwriting|basis|placement)\b|\bunderwriters?\b.{0,120}\bbest[- ]efforts?\b", text))
    no_purchase_obligation = bool(re.search(r"(?i)\bunderwriters?\b.{0,140}\bnot\s+(?:be\s+)?(?:obligated|required)\s+to\s+(?:purchase|buy)\b", text))
    firm_conflict = int(firm_commit_cue and (best_efforts_cue or no_purchase_obligation))
    auction_cue = bool(re.search(r"(?i)(?:auction[- ]based|auction\s+mechanism|modified\s+dutch\s+auction)", front[:100000]))
    units_cue = bool(re.search(r"(?i)(?:limited\s+partnership\s+units?|units\s+offered|common\s+units?)", front[:50000]))
    share_cue = bool(re.search(r"(?i)\b(?:class\s+[A-Z]\s+)?common\s+(?:stock|shares?)\b|\bordinary\s+(?:stock|shares?)\b", front[:80000]))
    ads_cue = bool(re.search(r"(?i)\b(?:american\s+depositary\s+(?:shares?|receipts?)|ADS|ADR)\b", front[:80000]))
    return {
        "input_id": meta["input_id"], "cik": "C" + meta["cik"].zfill(10), "accession": meta["accession"],
        "form": form, "filed": filed_text(meta), "file_no": filing_no,
        "file_no_conflict": file_no_conflict, "file_no_source": file_no_source,
        "accepted": (accepted[:8] + "-" + accepted[8:] if accepted else ""),
        "issuer_name": issuer_name,
        "body_cusip": cusip,
        "header_cik_present": int(bool(header_cik)),
        "header_acc_present": int(bool(header_acc)),
        "header_form_present": int(bool(header_form)),
        "header_date_present": int(bool(header_date)),
        "header_cik_ok": int(bool(header_cik) and header_cik == meta["cik"]),
        "header_acc_ok": int(bool(header_acc) and header_acc == meta["accession"]),
        "header_form_ok": int(bool(header_form) and header_form == norm_form(form)),
        "header_date_ok": int(bool(header_date) and header_date == meta["filed"].replace("-", "")),
        "primary_seq1": int(seq1), "gzip": int(magic == b"\x1f\x8b"),
        "range_low": rng[0] if rng else None, "range_high": rng[1] if rng else None,
        "range_n": len(ranges), "offer_price": price,
        "offer_shares_cue": offer_ct, "secondary_shares_cue": secondary_ct,
        "post_shares_cue": post_ct, "offer_shares_overallot": offer_ct_overallot,
        "offer_shares_scale": offer_ct_scale, "secondary_shares_scale": secondary_ct_scale,
        "post_shares_scale": post_ct_scale, "cover_date": cover_date,
        "no_secondary_cue": int(no_secondary), "all_primary_cue": int(all_primary_cue),
        "share_ambig": int(share_ambig), "share_source": int(share_source),
        "underwriter": uwname,
        "underwriter_matches": uwcount,
        "underwriter_ambig": uwambig,
        "underwriter_source": uwsource,
        "rank0104": uwranks[0], "rank0507": uwranks[1], "rank0809": uwranks[2],
        "rank1011": uwranks[3], "rank1217": uwranks[4],
        "contract_cue": int(contract_cue), "firm_commitment_cue": int(firm_commit_cue),
        "best_efforts_cue": int(best_efforts_cue), "firm_conflict": firm_conflict,
        "auction_cue": int(auction_cue), "units_cue": int(units_cue),
        "share_cue": int(share_cue), "ads_cue": int(ads_cue),
        "body_chars": len(text),
    }


CELL = re.compile(r"<[^>]{1,8192}>", re.S)
TAB = re.compile(r"(?i)<table(?:[ >\t\r\n])")
ENDTAB = re.compile(r"(?i)</table\s*>")
DATE_PART = re.compile(r"(?i)\b(Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?\s+([0-3]?\d)(?!\d)")
DATE_FULL = re.compile(r"(?i)\b(Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?\s+([0-3]?\d),?\s+((?:19|20)\d{2})\b")
DATE_NUM = re.compile(r"\b((?:19|20)\d{2})[-/]([01]?\d)[-/]([0-3]?\d)\b")
AMOUNT_ROW = re.compile(r"(?<![.\d,])(?P<sign>\(\s*\$?\s*|[-−]\s*)?(?P<val>(?:\d{1,3}(?:\s*,\s*\d{3})+|\d+)(?:\.\d{1,6})?)\s*(?P<end>\))?(?![.,]\d)")
ASSET_ROW = re.compile(r"(?i)\btotal\s+assets\b")
NET_ROW = re.compile(r"(?i)\bnet\s+(?:(?:consolidated|combined|comprehensive)\s+)?(?:income|earnings|loss|profit|deficit)\b")
CASH_ROW = re.compile(r"(?i)(?:\b(?:net\s+|total\s+)?cash(?:\s+flows?)?.{0,105}?(?:operating\s+(?:activities|operations)|from\s+operations))")


def _plain(s: str) -> str:
    return " ".join(html.unescape(CELL.sub(" ", s)).replace("−", "-").replace("–", "-").replace("\xad", "").split())


def financial_rows(raw_body: bytes, form: str, input_id: str) -> list[dict]:
    """Conservative SEC table cues for named financial statement rows.

    These are candidates for exact-value/date corroboration, not a document-wide
    assumption that a number belongs to a financial statement.
    """
    if not FORM_FINAL.fullmatch(norm_form(form)):
        return []
    source = raw_body.decode("cp1252", "replace")
    out = []
    for tm in TAB.finditer(source):
        em = ENDTAB.search(source, tm.end(), tm.end() + 370000)
        if not em:
            continue
        sub = source[tm.start():em.start()]
        if re.search(r"(?i)<table[ >\n\r\t]", sub[10:]):
            continue
        if not re.search(r"(?i)asset|income|earning|operating|loss|profit", sub):
            continue
        typed = bool(re.search(r"(?i)<tr[ >\r\t\n]", sub))
        raw_lines = re.split(r"(?i)<tr(?=[ >\t\r\n])[^>]{0,4000}>", sub) if typed else sub.splitlines()
        lines = [_plain(x) for x in raw_lines]
        lines = [x for x in lines if x]
        lead = _plain(source[max(0, tm.start() - 1600):tm.start()])[-500:]
        if not lines:
            continue
        header = lead + " " + " ".join(lines[:16])
        low_head = header.lower()
        if re.search(r"(?i)pro\s+forma|unaudited\s+pro\s+forma", low_head):
            continue
        monthdays = set()
        for mon, day in DATE_PART.findall(header):
            monthdays.add((list(calendar.month_abbr).index(mon[:3].title()), int(day)))
        years = {int(y) for y in re.findall(r"\b(?:19[89]|20[01])\d\b", header)}
        dates = set()
        for mon, day, yr in DATE_FULL.findall(header):
            dates.add(f"{int(yr):04d}-{list(calendar.month_abbr).index(mon[:3].title()):02d}-{int(day):02d}")
        for yr, mo, day in DATE_NUM.findall(header):
            try:
                dates.add(date(int(yr), int(mo), int(day)).isoformat())
            except ValueError:
                pass
        for yr in years:
            for mo, day in monthdays:
                try:
                    dates.add(date(yr, mo, day).isoformat())
                except ValueError:
                    pass
        units = 1000 if re.search(r"(?i)\b(?:in\s+)?thousands(?:\s+of\s+dollars)?\b", low_head) else 1000000 if re.search(r"(?i)\b(?:in\s+)?millions(?:\s+of\s+dollars)?\b", low_head) else 0
        foreign = bool(re.search(r"(?i)\b(?:canadian|cdn\.?|CAD|euros?|pounds sterling|AUD)\b|[€£]", low_head))
        for line in lines:
            low = line.lower()
            category = "assets" if ASSET_ROW.search(low[:100]) else "cash" if CASH_ROW.search(low[:220]) else "net" if NET_ROW.search(low[:100]) else ""
            if not category or len(line) > 2500 or not re.search(r"\d", line):
                continue
            if category == "net" and re.search(r"per (?:common |ordinary |basic |diluted )?share|tax expense|diluted|available to|attributable to", low[:120]):
                continue
            if re.search(r"(?i)%|margin|per share", low):
                continue
            vals = []
            for m in AMOUNT_ROW.finditer(line):
                try:
                    val = Decimal(re.sub(r"[, ]", "", m.group("val")))
                    if m.group("sign") or m.group("end"):
                        val = -val
                    vals.append(str(val))
                except InvalidOperation:
                    continue
            if not vals:
                continue
            out.append({
                "input_id": input_id, "category": category, "unit_scale": units,
                "foreign_currency": int(foreign), "dates": "|".join(sorted(dates)),
                "years": "|".join(str(y) for y in sorted(years)),
                "amounts": "|".join(vals),
            })
    return out


def amount_hit(expected: str, amounts: list[Decimal], unit_scale: int) -> bool:
    try:
        v = Decimal(str(expected))
    except InvalidOperation:
        return False
    if abs(v) < Decimal("0.0005"):
        return False
    scales = (unit_scale,) if unit_scale else (1000, 1000000)
    return any(abs(v * scale - obs) <= (Decimal("0.501") if scale == 1000000 else Decimal("0.0005"))
               for scale in scales for obs in amounts)


def date_hit(row: dict, date_text: str) -> bool:
    return bool(date_text and date_text in row["dates"].split("|"))


def verify_target(target: dict, stmt_rows: list[dict]) -> dict:
    """Require signed amounts and exact dates on named rows in one 424B."""
    opening, current = target["opening"], target["datadate"]
    rows = [r for r in stmt_rows if r["input_id"] == target["final_input_id"] and not r["foreign_currency"]]
    def hits(category: str, field: str, date_text: str) -> list[dict]:
        try:
            val = Decimal(str(target[field]))
        except InvalidOperation:
            return []
        found = []
        for row in rows:
            if row["category"] != category or not date_hit(row, date_text):
                continue
            nums = [Decimal(x) for x in row["amounts"].split("|") if x]
            if amount_hit(str(val), nums, int(row["unit_scale"])):
                found.append(row)
        return found
    arows = []
    for row in rows:
        if row["category"] != "assets":
            continue
        nums = [Decimal(x) for x in row["amounts"].split("|") if x]
        if date_hit(row, opening) and date_hit(row, current) and amount_hit(target["prior_at"], nums, int(row["unit_scale"])) and amount_hit(target["cur_at"], nums, int(row["unit_scale"])):
            arows.append(row)
    netrow = hits("net", "net", current)
    cashrow = hits("cash", "cash", current)
    return {
        "cand_id": target["cand_id"], "assets_pair_match": int(bool(arows)),
        "net_match": int(bool(netrow)), "cash_match": int(bool(cashrow)),
        "all_values_exact_date": int(bool(arows) and bool(netrow) and bool(cashrow)),
        "n_asset_rows": len(arows), "n_net_rows": len(netrow), "n_cash_rows": len(cashrow),
    }


def load_inputs(prep_path: Path, file_list: Path) -> tuple[dict, list[dict], dict[str, Path]]:
    prep = json.loads(prep_path.read_text(encoding="utf-8"))
    metas = {}
    all_ids = {item["id"] for item in prep["inputs"]}
    for item in prep["inputs"]:
        if not item["id"].startswith("sec_"):
            continue
        vals = {}
        for x in item["identifiers"]:
            k, v = x.split(": ", 1)
            vals[k] = v
        metas[item["id"]] = {"input_id": item["id"], "cik": str(int(vals["issuer CIK"])),
                             "accession": vals["SEC accession"], "form": vals["SEC form"],
                             "filed": vals["SEC filing date"], "sha256": item["sha256"],
                             "bytes": item["bytes"]}
    rows = []
    filemap = {}
    with file_list.open(encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f, delimiter="\t")
        if reader.fieldnames != ["ordinal", "input_id", "filename"]:
            raise ValueError("prepared file list has an unexpected header")
        for row in reader:
            if row["input_id"] not in all_ids or row["input_id"] in filemap:
                raise ValueError("the runner's file list contains an unknown or repeated input ID")
            filemap[row["input_id"]] = Path(row["filename"])
            if row["input_id"] in metas:
                meta = dict(metas[row["input_id"]])
                meta["path"] = row["filename"]
                rows.append(meta)
    if len(filemap) != len(all_ids) or len(rows) != len(metas) or len({r["input_id"] for r in rows}) != len(rows):
        raise ValueError("the SEC file list does not cover each frozen SEC input exactly once")
    return prep, rows, filemap


def checked_document(meta: dict, path: Path) -> bytes:
    """Verify prepared source bytes before selecting the SEC primary text."""
    if not path.is_file():
        raise FileNotFoundError("a prepared input listed by the runner is missing")
    raw_container = path.read_bytes()
    import hashlib
    if len(raw_container) != meta["bytes"] or hashlib.sha256(raw_container).hexdigest() != meta["sha256"]:
        raise ValueError("a prepared SEC input differs from its frozen size or SHA-256")
    return gzip.decompress(raw_container) if raw_container[:2] == b"\x1f\x8b" else raw_container


def _company_name_key(name: str) -> tuple[str, ...]:
    suffixes = {"inc", "incorporated", "corp", "corporation", "co", "company", "ltd", "limited", "llc", "plc", "holdings", "holding", "lp", "llp"}
    stop = {"the", "of", "and", "for", "at", "on"}
    generic = {"american", "bank", "capital", "company", "financial", "global", "group", "holdings", "international", "investment", "national", "new", "services", "systems", "technology", "technologies", "united", "world"}
    words = tuple(x.lower() for x in re.findall(r"[A-Za-z0-9]+", name)
                  if x.lower() not in suffixes | stop and len(x) > 1)
    if len(words) >= 2 and any(x not in generic for x in words):
        return words
    if len(words) == 1 and (any(c.isdigit() for c in words[0]) or
                            (len(words[0]) >= 8 and words[0] not in generic)):
        return words
    return ()


def resolve_company_aliases(header_name: str, frame_names: list[str]) -> tuple[list[str], int, int]:
    """Use only safe, mutually consistent registrant/frame names as aliases."""
    def unique_safe(values: list[str]) -> list[tuple[str, tuple[str, ...]]]:
        out = []
        seen = set()
        for name in values:
            key = _company_name_key(name)
            norm = "".join(key)
            if key and norm not in seen:
                out.append((name, key))
                seen.add(norm)
        return out

    header = unique_safe([header_name])
    frame = unique_safe(frame_names)
    pairs = header + frame
    conflict = 0
    keys = [x[1] for x in pairs]
    for i, left in enumerate(keys):
        for right in keys[i + 1:]:
            common = set(left) & set(right)
            strong_common = any(len(x) >= 4 or any(c.isdigit() for c in x) for x in common)
            if not strong_common:
                conflict = 1
    source = 3 if header and frame else 2 if frame else 1 if header else 0
    aliases = list(dict.fromkeys(x[0] for x in pairs))
    return ([] if conflict else aliases), source if not conflict else 0, conflict


def extract_share_alias_pass(items: list[dict], aliases_path: Path, out_path: Path) -> None:
    by_id = {x["input_id"]: x for x in items}
    grouped: dict[str, list[dict]] = defaultdict(list)
    with aliases_path.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            iid = row.get("range_input_id", "").strip()
            if not iid:
                raise ValueError("share alias row has no registration input ID")
            if iid not in by_id:
                raise ValueError("share alias row references a source outside the frozen SEC manifest")
            grouped[iid].append(row)
    if not grouped:
        raise ValueError("share alias map is empty")
    by_key = {}
    for iid, rows in grouped.items():
        meta = by_id[iid]
        if norm_form(meta["form"]) not in FORM_REG:
            raise ValueError("share alias target is not an assigned registration statement")
        keys = {(r.get("cik_key", "").strip(), r.get("series", "").strip()) for r in rows}
        key_conflict = len(keys) != 1 or any(not cik or not series for cik, series in keys)
        frame_names = []
        for r in rows:
            frame_names.extend([r.get("sec_name", ""), r.get("sdc_name", ""), r.get("ipo_name", "")])
        raw = checked_document(meta, Path(meta["path"]))
        header, body, _ = find_doc(raw, meta["form"])
        header_text = header.decode("latin1", "replace")
        body_text = to_text(body)
        header_files = file_numbers(header_text)
        cover_files = file_numbers(body_text[:12000])
        raw_files = file_numbers(raw.decode("latin1", "replace")[:100000])
        series_conflict = False
        if len(header_files) == 1:
            parsed_series = next(iter(header_files))
            series_conflict = bool(cover_files and (parsed_series not in cover_files or len(cover_files) > 1))
        elif len(header_files) > 1:
            parsed_series = ""
            series_conflict = True
        elif len(cover_files) == 1:
            parsed_series = next(iter(cover_files))
        elif len(cover_files) > 1:
            parsed_series = ""
            series_conflict = True
        elif len(raw_files) == 1:
            parsed_series = next(iter(raw_files))
        elif len(raw_files) > 1:
            parsed_series = ""
            series_conflict = True
        else:
            parsed_series = "NOFILE"
        expected_cik = meta["cik"].zfill(10)
        key_conflict = key_conflict or series_conflict or any(cik != expected_cik or series != parsed_series for cik, series in keys)
        m = re.search(r"(?im)(?:COMPANY[ -]CONFORMED[ -]NAME|CONFORMED NAME):\s*([^\r\n]+)", header_text)
        header_name = re.sub(r"\s+", " ", m.group(1)).strip() if m else ""
        names, source, name_conflict = resolve_company_aliases(header_name, frame_names)
        conflict = int(key_conflict or name_conflict)
        if conflict:
            names = []
            source = 0
        front = body_text[:160000]
        terms = extract_share_terms(front, header_name, names)
        by_key[iid] = {
            "range_input_id": iid,
            "offer_shares_cue": terms["offer"],
            "secondary_shares_cue": terms["secondary"],
            "post_shares_cue": terms["post"],
            "all_primary_cue": terms["all_primary"],
            "no_secondary_cue": int(bool(terms["all_primary"])),
            "share_ambig": terms["ambiguous"],
            "offer_shares_overallot": terms["overallot"],
            "named_secondary_cue": terms.get("named_secondary", 0),
            "post_class_ambig_cue": terms.get("post_class_ambiguous", 0),
            "secondary_evidence_cue": terms.get("secondary_evidence", 0),
            "option_only_secondary_cue": terms.get("option_only_secondary", 0),
            "offer_shares_scale": 1.0,
            "secondary_shares_scale": 1.0,
            "post_shares_scale": 1.0,
            "share_source": terms["source"],
            "alias_source": source,
            "alias_conflict": conflict,
        }
    cols = ["range_input_id", "offer_shares_cue", "secondary_shares_cue", "post_shares_cue",
            "all_primary_cue", "no_secondary_cue", "share_ambig", "offer_shares_overallot",
            "named_secondary_cue", "post_class_ambig_cue", "secondary_evidence_cue",
            "option_only_secondary_cue", "offer_shares_scale", "secondary_shares_scale", "post_shares_scale", "share_source",
            "alias_source", "alias_conflict"]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=cols)
        writer.writeheader()
        writer.writerows(by_key.values())
    print("IPO share alias extract:", json.dumps({
        "input_ids": len(by_key),
        "terms_complete": sum(r["offer_shares_cue"] is not None and r["secondary_shares_cue"] is not None and r["post_shares_cue"] is not None for r in by_key.values()),
        "alias_source_header_and_frame": sum(r["alias_source"] == 3 for r in by_key.values()),
        "alias_source_safe_frame": sum(r["alias_source"] == 2 for r in by_key.values()),
        "alias_source_none": sum(r["alias_source"] == 0 for r in by_key.values()),
        "alias_conflicts": sum(r["alias_conflict"] for r in by_key.values()),
    }, sort_keys=True))


def deterministic_smoke(rows: list[dict]) -> list[dict]:
    by_cik = defaultdict(list)
    for r in rows:
        by_cik[r["cik"]].append(r)
    year_by_cik = {}
    for cik, group in by_cik.items():
        finals = [x for x in group if FORM_FINAL.fullmatch(norm_form(x["form"]))]
        if finals:
            year_by_cik[cik] = int(sorted(finals, key=lambda x: (x["filed"], x["accession"]))[-1]["filed"][:4])
    periods = [(2001, 2004), (2005, 2007), (2008, 2010), (2011, 2013)]
    selected = []
    for lo, hi in periods:
        cs = [c for c, y in year_by_cik.items() if lo <= y <= hi]
        cs.sort(key=lambda c: __import__("hashlib").sha256(c.encode()).hexdigest())
        selected.extend(cs[:6])
    chosen = set(selected)
    if len(chosen) != 24:
        raise ValueError("bounded smoke cohort did not identify 24 distinct issuers")
    return [r for r in rows if r["cik"] in chosen]


def write_rows(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    cols = ["input_id", "cik", "accession", "form", "filed", "file_no", "file_no_conflict", "file_no_source", "accepted", "issuer_name", "body_cusip", "header_cik_present",
            "header_acc_present", "header_form_present", "header_date_present", "header_cik_ok",
            "header_acc_ok", "header_form_ok", "header_date_ok", "primary_seq1", "gzip",
            "range_low", "range_high", "range_n", "offer_price", "offer_shares_cue",
            "secondary_shares_cue", "post_shares_cue", "no_secondary_cue", "all_primary_cue", "share_ambig", "share_source",
            "offer_shares_overallot", "offer_shares_scale",
            "secondary_shares_scale", "post_shares_scale", "cover_date", "underwriter", "underwriter_ambig", "underwriter_source", "rank0104",
            "rank0507", "rank0809", "rank1011", "rank1217", "underwriter_matches", "contract_cue",
            "firm_commitment_cue",
            "best_efforts_cue", "firm_conflict", "auction_cue", "units_cue", "share_cue", "ads_cue", "body_chars"]
    with path.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=cols, extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)


def write_reference_files(prep: dict, filemap: dict[str, Path], outdir: Path) -> dict:
    """Create SAS-readable copies of the three reviewed reference downloads."""
    meta = {x["id"]: x for x in prep["inputs"]}
    for input_id in ("ipo_rank", "rit_age", "sic49"):
        item = meta[input_id]
        path = filemap[input_id]
        if not path.is_file() or path.stat().st_size != item["bytes"]:
            raise ValueError("a reviewed reference download is absent or has a changed size")
        import hashlib
        h = hashlib.sha256()
        with path.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
        if h.hexdigest() != item["sha256"]:
            raise ValueError("a reviewed reference download has a changed checksum")
    import xlrd
    import openpyxl
    rank_book = xlrd.open_workbook(str(filemap["ipo_rank"]), on_demand=True)
    rank_sheet = rank_book.sheet_by_name("Sheet1")
    rank_head = rank_sheet.row_values(0)
    periods = ["Rank0104", "Rank0507", "Rank0809", "Rank1011", "Rank1217"]
    if rank_head[4:9] != periods:
        raise ValueError("rank workbook period columns changed")
    outdir.mkdir(parents=True, exist_ok=True)
    with (outdir / "ipo_rank.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.writer(f); w.writerow(["underwriter", "rank0104", "rank0507", "rank0809", "rank1011", "rank1217"])
        for i in range(1, rank_sheet.nrows):
            w.writerow([rank_sheet.cell_value(i, 0), *rank_sheet.row_values(i, 4, 9)])
    age_book = openpyxl.load_workbook(filemap["rit_age"], read_only=True, data_only=True, keep_links=False)
    age_sheet = age_book["Sheet1"]
    rows = age_sheet.iter_rows(values_only=True)
    head = list(next(rows))
    if head[5] != "VC" or head[9] != "CRSP Perm":
        raise ValueError("Field-Ritter workbook columns changed")
    with (outdir / "ipo_age_vc.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.writer(f); w.writerow(["offerkey", "name", "ticker", "cusip", "adr", "vc", "dual", "postshares", "internet", "crsp_perm", "founding", "rollup"])
        for r in rows:
            if str(r[0]).isdecimal() and 20010101 <= int(r[0]) <= 20131231:
                w.writerow([*r[:12]])
    with __import__("zipfile").ZipFile(filemap["sic49"]) as z:
        text = z.read("Siccodes49.txt").decode("utf-8-sig")
    mapping = []
    current = None
    for line in text.splitlines():
        if m := re.match(r"^\s*(\d{1,2})\s+([A-Za-z0-9]+)\s+", line):
            current = int(m.group(1))
        if m := re.match(r"^\s*(\d{4})-(\d{4})", line):
            if current is None:
                raise ValueError("an SIC range precedes its French 49 group")
            mapping.extend((sic, current) for sic in range(int(m.group(1)), int(m.group(2)) + 1))
    if len({x[0] for x in mapping}) != len(mapping) or len({x[1] for x in mapping}) != 49:
        raise ValueError("French 49 SIC ranges are incomplete or overlapping")
    with (outdir / "sic49.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.writer(f); w.writerow(["sic", "ff49"]); w.writerows(mapping)
    return {"rank_rows": rank_sheet.nrows - 1, "age_rows": len([1 for r in age_sheet.iter_rows(min_row=2, values_only=True) if str(r[0]).isdecimal() and 20010101 <= int(r[0]) <= 20131231]), "sic_codes": len(mapping), "sic_groups": len({x[1] for x in mapping})}


def summarize(rows: list[dict]) -> dict:
    return {
        "documents": len(rows), "issuers": len({r["cik"] for r in rows}),
        "forms": dict(Counter(r["form"] for r in rows)),
        "header_cik_matches": sum(r["header_cik_ok"] for r in rows),
        "header_cik_present": sum(r["header_cik_present"] for r in rows),
        "header_accession_matches": sum(r["header_acc_ok"] for r in rows),
        "header_accession_present": sum(r["header_acc_present"] for r in rows),
        "header_form_matches": sum(r["header_form_ok"] for r in rows),
        "header_form_present": sum(r["header_form_present"] for r in rows),
        "header_date_matches": sum(r["header_date_ok"] for r in rows),
        "header_date_present": sum(r["header_date_present"] for r in rows),
        "acceptance_times_present": sum(bool(r["accepted"]) for r in rows),
        "sequence_one_matches": sum(r["primary_seq1"] for r in rows),
        "range_documents": sum(r["range_low"] is not None for r in rows),
        "priced_final_documents": sum(FORM_FINAL.fullmatch(norm_form(r["form"])) is not None and r["offer_price"] is not None for r in rows),
        "issuer_names_present": sum(bool(r["issuer_name"]) for r in rows),
        "cusip_cues_present": sum(bool(r["body_cusip"]) for r in rows),
        "initial_share_cues": sum(r["offer_shares_cue"] is not None for r in rows),
        "post_share_cues": sum(r["post_shares_cue"] is not None for r in rows),
        "explicit_no_secondary_cues": sum(r["no_secondary_cue"] for r in rows),
        "share_parse_ambiguous": sum(r["share_ambig"] for r in rows),
        "share_source_primary_parser": sum(r["share_source"] == 1 for r in rows),
        "share_source_compatibility_parser": sum(r["share_source"] == 2 for r in rows),
        "firm_commitment_cues": sum(r["firm_commitment_cue"] for r in rows),
        "best_efforts_cues": sum(r["best_efforts_cue"] for r in rows),
        "firm_commitment_conflicts": sum(r["firm_conflict"] for r in rows),
        "auction_cues": sum(r["auction_cue"] for r in rows),
        "units_cues": sum(r["units_cue"] for r in rows),
        "common_share_cues": sum(r["share_cue"] for r in rows),
        "ads_cues": sum(r["ads_cue"] for r in rows),
        "ranked_final_cues": sum(bool(r["underwriter"]) for r in rows),
        "allocation_row_exact_rank": sum(r["underwriter_source"] == 1 for r in rows),
        "cover_brand_rank": sum(r["underwriter_source"] == 2 for r in rows),
        "ambiguous_allocation_rows": sum(r["underwriter_ambig"] for r in rows),
        "missing_file_numbers": sum(not r["file_no"] for r in rows),
        "file_number_conflicts": sum(r["file_no_conflict"] for r in rows),
        "file_number_header": sum(r["file_no_source"] == 1 for r in rows),
        "file_number_cover": sum(r["file_no_source"] == 2 for r in rows),
        "file_number_raw_fallback": sum(r["file_no_source"] == 3 for r in rows),
        "ambiguous_range_documents": sum(r["range_n"] > 1 for r in rows),
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preparation", required=True, type=Path)
    ap.add_argument("--file-list", type=Path, default=None)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--smoke", action="store_true")
    ap.add_argument("--verify", type=Path, default=None, help="verify Compustat candidate rows against their exact final prospectus")
    ap.add_argument("--share-aliases", type=Path, default=None, help="reparse assigned registration share terms with matched CIK-series issuer aliases")
    a = ap.parse_args()
    fl = a.file_list or Path(__import__("os").environ["ACCTREPL_INPUT_LIST"])
    prep, items, filemap = load_inputs(a.preparation, fl)
    if a.share_aliases is not None:
        extract_share_alias_pass(items, a.share_aliases, a.out)
        return
    if a.verify is not None:
        by_id = {x["input_id"]: x for x in items}
        targets = list(csv.DictReader(a.verify.open(encoding="utf-8", newline="")))
        needed = {x["final_input_id"] for x in targets}
        if any(x not in by_id for x in needed):
            raise ValueError("accounting target references an input absent from the frozen manifest")
        cache: dict[str, list[dict]] = {}
        results = []
        for target in targets:
            iid = target["final_input_id"]
            if iid not in cache:
                meta = by_id[iid]
                path = Path(meta["path"])
                raw = checked_document(meta, path)
                hdr, body, seq1 = find_doc(raw, meta["form"])
                if not FORM_FINAL.fullmatch(norm_form(meta["form"])):
                    raise ValueError("accounting target is not a final prospectus input")
                cache[iid] = financial_rows(body, meta["form"], iid)
            results.append(verify_target(target, cache[iid]))
        with a.out.open("w", encoding="utf-8", newline="") as fh:
            writer = csv.DictWriter(fh, fieldnames=["cand_id", "assets_pair_match", "net_match", "cash_match", "all_values_exact_date", "n_asset_rows", "n_net_rows", "n_cash_rows"])
            writer.writeheader(); writer.writerows(results)
        print("IPO statement verification:", json.dumps({"targets": len(results), "documents": len(cache), "all_values_exact_date": sum(x["all_values_exact_date"] for x in results)}, sort_keys=True))
        return
    selected = deterministic_smoke(items) if a.smoke else items
    rank_lookup = load_rank_lookup(filemap["ipo_rank"])
    parsed = [parse_one(x, Path(x["path"]), rank_lookup) for x in selected]
    s = summarize(parsed)
    if a.smoke:
        write_rows(a.out, parsed)
        stmt_docs = Counter()
        stmt_counts = Counter()
        for x in selected:
            if not FORM_FINAL.fullmatch(norm_form(x["form"])):
                continue
            raw = checked_document(x, Path(x["path"]))
            _, body, _ = find_doc(raw, x["form"])
            rows = financial_rows(body, x["form"], x["input_id"])
            if rows:
                stmt_docs[x["input_id"]] = 1
            for row in rows:
                stmt_counts[row["category"]] += 1
        s["financial_statement_documents_with_named_rows"] = len(stmt_docs)
        s["named_statement_rows"] = dict(stmt_counts)
        refs = write_reference_files(prep, filemap, a.out.parent)
        print("IPO SEC smoke:", json.dumps(s, sort_keys=True))
        print("IPO reference smoke:", json.dumps(refs, sort_keys=True))
        if s["issuers"] != 24:
            raise ValueError("bounded SEC cohort did not contain 24 distinct issuers")
        for key in ("header_cik", "header_accession", "header_form", "header_date"):
            if s[key + "_present"] != s[key + "_matches"]:
                raise ValueError("a present SEC header identifier disagrees with frozen metadata")
        return
    write_rows(a.out, parsed)
    refs = write_reference_files(prep, filemap, a.out.parent)
    print("IPO SEC extract:", json.dumps(s, sort_keys=True))
    print("IPO reference extract:", json.dumps(refs, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print("IPO SEC extraction failed:", type(exc).__name__, file=sys.stderr)
        raise
