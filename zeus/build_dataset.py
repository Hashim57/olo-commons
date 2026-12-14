#!/usr/bin/env python3
"""Build the Zeus training and eval sets from Olo Commons.

Pulls atoms through the public olo_export RPC (read-only, anon key), then makes
claim verification examples three ways: supported, contradicted (one fact
changed by a rule), not_covered (passages from unrelated atoms). Provenance is
kept on every passage. The eval split is chosen by a stable hash of the atom id,
so atoms never move between splits as the Commons grows.

Usage:
  python zeus/build_dataset.py --supabase-url https://X.supabase.co --anon-key KEY \
      [--out zeus/data] [--max-atoms 7000] [--eval-share 0.1]
  python zeus/build_dataset.py --snapshot commons.json      # offline, from the snapshot branch

The offline snapshot (git show origin/snapshot:commons.json, also served by
jsDelivr) holds each atom's id, title, text (the summary, at most 600
characters), url, source, licence and date. Built from it, the examples use the
same atom ids and so the same frozen eval split, but shorter passages than a
live build, and meta.json says "from": "snapshot" so the counts are not mistaken
for a live build. The cloud training job always builds from the live export.
"""
import argparse, hashlib, json, os, random, re, sys, time
from datetime import datetime, timezone
import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import quality  # noqa: E402  (zeus/quality.py: the ingester's stub and Wikidata housekeeping rules)

YEAR_RE = re.compile(r"\b(1[5-9]\d\d|20[0-3]\d)\b")
NUM_RE = re.compile(r"\b(\d{2,}(?:[.,]\d+)?)\b")
# A figure inside square brackets is a citation or footnote mark, not a value: "memory dynamics [14] achieves",
# "translator-writing systems [12, 15, 19, 20, 25]", "displaced. [1]". Found on 2026-12-14: three train contradictions
# whose only edit was such a mark ("[14]" to "[18]", labelled contradicted), which teach that a citation number is a
# fact. hard_value_shift skips them (in_brackets); contradict() is shared with the frozen eval split and draws from the
# shared generator, so it is left as it is and the train filter drop_mark_edits takes its mark edits out afterwards.
BRACKETED_RE = re.compile(r"\[[^\[\]]{0,60}\]")


def in_brackets(text, start, end):
    """True when text[start:end] lies inside a bracketed span like "[14]" or "[12, 15, 19]"."""
    return any(m.start() < start and end < m.end() for m in BRACKETED_RE.finditer(text))


SENT_RE = re.compile(r"(?<=[.!?])\s+(?=[A-Z])")


def enough(atoms, max_atoms):
    """True once the rows read so far hold max_atoms usable atoms, so paging can stop. The cap is on
    usable atoms, not on rows read (see cap_usable), so junk rows do not use up the budget."""
    return len(quality.usable_atoms(atoms)[0]) >= max_atoms


# One page of the export is retried this many times in all, waiting FETCH_BACKOFF[i] seconds before attempt i + 2.
# Added on 2026-11-25: run 42 (v32) stopped in the cloud job's second build when one keyless export page read
# nothing for 60 s (ReadTimeout on bfldflbkebyapfagsxnr.supabase.co); the same endpoint answered in about a second
# before and after, and the workflow's own build two minutes earlier had read every page. A transient stall of one
# request should not cost a training day.
FETCH_ATTEMPTS = 4
FETCH_BACKOFF = (5, 15, 45)
RETRY_STATUS = {429, 500, 502, 503, 504}


def fetch_page(do_request, attempts=FETCH_ATTEMPTS, backoff=FETCH_BACKOFF, sleep=time.sleep):
    """do_request() -> requests.Response, retried on a timeout, a dropped connection, 429 or a 5xx; any other
    error status raises at once (a 4xx is a bug, not weather). The last failure is raised as it came."""
    for i in range(attempts):
        last = i == attempts - 1
        try:
            r = do_request()
        except (requests.exceptions.Timeout, requests.exceptions.ConnectionError) as err:
            if last:
                raise
            print(f"export page: {type(err).__name__}, retry {i + 1} of {attempts - 1} in {backoff[min(i, len(backoff) - 1)]} s", file=sys.stderr)
        else:
            if r.status_code not in RETRY_STATUS or last:
                r.raise_for_status()
                return r
            print(f"export page: HTTP {r.status_code}, retry {i + 1} of {attempts - 1} in {backoff[min(i, len(backoff) - 1)]} s", file=sys.stderr)
        sleep(backoff[min(i, len(backoff) - 1)])


def fetch_atoms(url, key, max_atoms):
    atoms, after = [], "1970-01-01T00:00:00Z"
    h = {"apikey": key, "Authorization": f"Bearer {key}", "Content-Type": "application/json"}
    while not enough(atoms, max_atoms):
        r = fetch_page(lambda: requests.post(f"{url}/rest/v1/rpc/olo_export", headers=h, json={"p_after": after, "p_limit": 500}, timeout=60))
        page, nxt = export_page(r.json())
        if not page:
            break
        atoms.extend(page)
        if not nxt or nxt == after or len(page) < 500:
            break
        after = nxt
    return atoms


def fetch_atoms_keyless(export_url, max_atoms):
    """The same pages through olo-query's keyless export (GET ?export=1), so a cloud job needs no key."""
    atoms, after = [], "1970-01-01T00:00:00Z"
    while not enough(atoms, max_atoms):
        r = fetch_page(lambda: requests.get(export_url, params={"export": 1, "after": after, "limit": 500}, timeout=60))
        page, nxt = export_page(r.json())
        if not page:
            break
        atoms.extend(page)
        if not nxt or nxt == after or len(page) < 500:
            break
        after = nxt
    return atoms


CAP_MODES = ("oldest", "newest", "hash")


def cap_rank(atom_id):
    """Where an atom falls in the stable order the "hash" cap mode uses: a number in [0, 1) from the SHA-256 of
    its id, independent of when the atom was added, so an atom keeps its place as the Commons grows and the
    kept set changes only at the edge of the cut. Uses different hex digits from stable_split, so the two are
    independent: the eval share of the kept atoms stays about eval_share whichever cap mode is used."""
    return int(hashlib.sha256(atom_id.encode()).hexdigest()[8:16], 16) / 0xFFFFFFFF


def cap_usable(atoms, max_atoms, mode="oldest"):
    """The atoms a build sees: the quality filter (quality.usable_atoms) first, then max_atoms of what it kept,
    chosen by mode. "oldest" (the default, and what every measured version so far was built on) keeps the
    first max_atoms in export order, so once the Commons is larger than the cap the training set stops
    following it: on the 2026-11-11 snapshot 8,229 atoms were usable and the 1,229 newest never entered a
    build. "newest" keeps the last max_atoms, so every build follows the Commons and the whole set turns over.
    "hash" keeps the max_atoms with the lowest cap_rank, a sample spread over the Commons' whole history that
    changes only at the edge of the cut as atoms are added. Order within the kept set is export order in every
    mode, so the splits that follow see the atoms as they always did.
    Until 2026-11-10 the cap came first and the filter second, so on the 2026-11-09 snapshot 877 of the 7,000
    slots went to atoms the filter then dropped (835 stubs, 42 Wikidata housekeeping items) and the build saw
    6,123 atoms; the same rows now give 7,000 usable ones. Returns (kept, dropped, read) with dropped the
    filter's counts over every row read and read the number of rows read."""
    if mode not in CAP_MODES:
        raise ValueError(f"cap mode must be one of {CAP_MODES}, not {mode!r}")
    kept, dropped = quality.usable_atoms(atoms)
    if mode == "oldest":
        kept = kept[:max_atoms]
    elif mode == "newest":
        kept = kept[max(0, len(kept) - max_atoms):]
    else:
        chosen = {a["id"] for a in sorted(kept, key=lambda a: (cap_rank(a["id"]), a["id"]))[:max_atoms]}
        kept = [a for a in kept if a["id"] in chosen]
    return kept, dropped, len(atoms)


SNAPSHOT_URL = "https://raw.githubusercontent.com/Hashim57/olo-commons/snapshot/commons.json"


def load_snapshot(path_or_url):
    """The snapshot's JSON from a local file, or downloaded when given a URL (what `--snapshot` with no value does).
    The training workflow falls back to `--snapshot` when the live export is down; before this it had nothing to open."""
    if re.match(r"^https?://", str(path_or_url)):
        r = requests.get(path_or_url, timeout=120, headers={"User-Agent": "zeus-build-dataset/1"})
        r.raise_for_status()
        return r.json()
    with open(path_or_url, encoding="utf-8") as f:
        return json.load(f)


def atoms_from_snapshot(snap):
    """Atoms (the export's shape) from the offline snapshot's compact rows: {"fields": [...], "atoms": [[...], ...]}.
    text becomes summary; there is no content and no created_at."""
    fields = snap.get("fields") or []
    out = []
    for row in snap.get("atoms") or []:
        a = dict(zip(fields, row))
        if not a.get("id") or not a.get("text"):
            continue
        out.append({"id": a["id"], "title": a.get("title") or "", "summary": a["text"], "content": "", "url": a.get("url") or "",
                    "source": a.get("source") or "", "licence": a.get("licence"), "published_at": a.get("published_at")})
    return out


def export_page(body):
    """olo_export returns {"atoms": [...], "next_after": ts, "licence_note": ...}.
    Older builds returned a bare list. Accept both; return (atoms, next_after)."""
    if isinstance(body, dict):
        atoms = body.get("atoms") or []
        return atoms, body.get("next_after") or (atoms[-1].get("created_at") if atoms else None)
    if isinstance(body, list):
        return body, (body[-1].get("created_at") if body else None)
    return [], None


def sentences(text):
    text = re.sub(r"\s+", " ", text or "").strip()
    return [s.strip() for s in SENT_RE.split(text) if 40 <= len(s.strip()) <= 300]


def stable_split(atom_id, eval_share):
    v = int(hashlib.sha256(atom_id.encode()).hexdigest()[:8], 16) / 0xFFFFFFFF
    return "eval" if v < eval_share else "train"


def passage(a, text=None):
    return {"id": a["id"][:8], "source": a.get("source") or a.get("source_slug") or "", "url": a.get("url", ""), "text": (text or a.get("summary") or a.get("content") or "")[:900]}


# Pairs of words whose swap reverses the meaning of a sentence without touching
# any number or name. These make the negatives a model cannot solve by spotting
# an unfamiliar digit. Only whole words are swapped, case preserved.
FLIPS = [("before", "after"), ("increase", "decrease"), ("increased", "decreased"), ("increases", "decreases"),
         ("higher", "lower"), ("highest", "lowest"), ("larger", "smaller"), ("largest", "smallest"), ("more", "fewer"),
         ("north", "south"), ("east", "west"), ("northern", "southern"), ("eastern", "western"),
         ("first", "last"), ("earliest", "latest"), ("oldest", "youngest"), ("older", "younger"),
         ("above", "below"), ("inside", "outside"), ("positive", "negative"), ("rise", "fall"), ("rising", "falling"),
         ("born", "died"), ("founded", "dissolved"), ("began", "ended"), ("opened", "closed"), ("won", "lost"),
         ("supports", "contradicts"), ("confirmed", "rejected"), ("accepted", "rejected"), ("always", "never"),
         ("male", "female"), ("son", "daughter"), ("brother", "sister"), ("father", "mother"), ("king", "queen"),
         ("can", "cannot"), ("is", "is not"), ("was", "was not"), ("are", "are not"), ("were", "were not")]
FLIP_MAP = {}
for _a, _b in FLIPS:
    FLIP_MAP.setdefault(_a, _b)
    FLIP_MAP.setdefault(_b, _a)


def flip_relation(sentence, rng):
    """Swap one relation word for its opposite. Returns (new_sentence, what_changed) or None."""
    words = re.findall(r"[A-Za-z]+(?: not)?", sentence)
    cands = [w for w in words if w.lower() in FLIP_MAP]
    if not cands:
        return None
    w = rng.choice(cands)
    repl = FLIP_MAP[w.lower()]
    if w[0].isupper():
        repl = repl[0].upper() + repl[1:]
    new = re.sub(r"\b" + re.escape(w) + r"\b(?! not)", repl, sentence, count=1)
    if new == sentence:
        return None
    return new, f"relation {w} -> {repl}"


def contradict(sentence, rng, other_titles, prefer_relation=False):
    """Change exactly one fact by rule. Returns (new_sentence, what_changed) or None.
    Half the time (or always with prefer_relation) a relation flip is tried first,
    so the contradicted set is not only changed digits."""
    if prefer_relation or rng.random() < 0.5:
        f = flip_relation(sentence, rng)
        if f:
            return f
    years = YEAR_RE.findall(sentence)
    if years:
        y = rng.choice(years)
        ny = str(int(y) + rng.choice([-7, -3, 2, 5, 11]))
        return sentence.replace(y, ny, 1), f"year {y} -> {ny}"
    nums = [n for n in NUM_RE.findall(sentence) if not YEAR_RE.fullmatch(n)]
    if nums:
        n = rng.choice(nums)
        try:
            base = float(n.replace(",", ""))
            nn = str(int(base * rng.choice([0.5, 2, 3]))) if base == int(base) else f"{base * 2:.1f}"
            return sentence.replace(n, nn, 1), f"number {n} -> {nn}"
        except ValueError:
            pass
    caps = re.findall(r"\b[A-Z][a-z]{3,}(?: [A-Z][a-z]{3,})?\b", sentence)
    if caps and other_titles:
        c = rng.choice(caps)
        t = rng.choice(other_titles)
        if t and t != c:
            return sentence.replace(c, t, 1), f"name {c} -> {t}"
    return flip_relation(sentence, rng)


STOP = set("""about above after again also among an and any are because been before being between both but by can could did does
during each from further had has have having here into its itself just more most much near only other over same should some such
than that their them then there these they this those through under until very was were what when where which while with would
your years year first after known used called including""".split())
WORD_RE = re.compile(r"[A-Za-z][A-Za-z'-]{3,}")


def content_words(text):
    """Lower-cased words of four letters or more that carry meaning (stop words dropped)."""
    return {w.lower() for w in WORD_RE.findall(text or "") if w.lower() not in STOP}


# One-slot cache for near_misses: the content words of every atom in the pool and
# an inverted index from word to pool positions. build() and build_eval2() call
# near_misses once per atom against the same pool, and recomputing every atom's
# words on every call made the build quadratic in regex work (more than five
# minutes on the 5,645-atom snapshot of 2026-11-04). The cache holds a reference
# to the pool it was built for, so a different list (or one that changed length)
# rebuilds it, and the results are the same as before, in the same order.
_NEAR_INDEX = {"pool": None, "n": -1, "words": None, "inv": None}


def _near_index(pool):
    c = _NEAR_INDEX
    if c["pool"] is not pool or c["n"] != len(pool):
        words, inv = [], {}
        for i, o in enumerate(pool):
            w = content_words((o.get("summary") or o.get("content") or "") + " " + (o.get("title") or ""))
            words.append(w)
            for x in w:
                inv.setdefault(x, []).append(i)
        c.update(pool=pool, n=len(pool), words=words, inv=inv)
    return c["words"], c["inv"]


def near_misses(claim, a, pool, k=3, max_cover=0.6):
    """Atoms that share words with the claim but do not cover it: the hard kind of
    not_covered, where topic matching would wrongly say supported. Ranked by how
    many claim words they share. An atom is refused when its text holds more than
    max_cover of the claim's content words (it might really support the claim),
    or when it is the claim's own atom. Returns [] when nothing shares a word.
    Only atoms sharing at least one claim word are looked at (the inverted index
    in _near_index); the others scored zero and were skipped anyway."""
    cw = content_words(claim)
    if not cw:
        return []
    words, inv = _near_index(pool)
    cand = set()
    for w in cw:
        cand.update(inv.get(w, ()))
    scored = []
    for i in sorted(cand):
        o = pool[i]
        if o["id"] == a["id"]:
            continue
        text = (o.get("summary") or o.get("content") or "")
        if claim[:60] in text:
            continue
        shared = len(cw & words[i])
        if shared == 0 or shared / len(cw) > max_cover:
            continue
        scored.append((shared, o["id"], o))
    scored.sort(key=lambda t: (-t[0], t[1]))
    return [o for _, _, o in scored[:k]]


def build(atoms, eval_share, seed=7, near_miss=True):
    rng = random.Random(seed)
    # Near-miss negatives use their own generator and go to train only, so the
    # frozen eval split stays byte-identical to earlier builds and scores stay
    # comparable across versions.
    hard_rng = random.Random(seed + 1)
    order_rng = random.Random(seed + 3)
    usable = [a for a in atoms if sentences(a.get("summary") or a.get("content") or "")]
    titles = [a.get("title", "") for a in usable if a.get("title")]
    out = {"train": [], "eval": []}
    hard = []
    for a in usable:
        split = stable_split(a["id"], eval_share)
        sents = sentences(a.get("summary") or a.get("content") or "")
        claim = rng.choice(sents)
        others = rng.sample([o for o in usable if o["id"] != a["id"]], k=min(2, len(usable) - 1))
        # The true passage used to come first in every example, and eval2 showed Zeus had learnt
        # that (41 percent when it comes last, v8). Train passages are shuffled with their own
        # generator; the frozen eval split keeps the old order so its scores stay comparable.
        def ordered(ps):
            if split == "train":
                ps = list(ps)
                order_rng.shuffle(ps)
            return ps
        # supported
        out[split].append({"claim": claim, "passages": ordered([passage(a)] + [passage(o) for o in others]), "label": "supported",
                           "evidence": [{"passage": a["id"][:8], "quote": claim[:160]}],
                           "rationale": "The passage states the claim directly.", "atom_id": a["id"]})
        # contradicted
        c = contradict(claim, rng, [t for t in titles if t != a.get("title")])
        if c:
            out[split].append({"claim": c[0], "passages": ordered([passage(a)] + [passage(o) for o in others]), "label": "contradicted",
                               "evidence": [{"passage": a["id"][:8], "quote": claim[:160]}],
                               "rationale": f"The passage gives a different value ({c[1]}).", "atom_id": a["id"]})
        # not covered
        far = rng.sample([o for o in usable if o["id"] != a["id"]], k=min(3, len(usable) - 1))
        out[split].append({"claim": claim, "passages": [passage(o) for o in far], "label": "not_covered", "evidence": [],
                           "rationale": "None of the passages mention this.", "atom_id": a["id"]})
        # not covered, near miss: related passages that still do not state the claim
        if near_miss and split == "train":
            near = near_misses(claim, a, usable)
            if near:
                hard_rng.shuffle(near)
                hard.append({"claim": claim, "passages": [passage(o) for o in near], "label": "not_covered", "evidence": [],
                                   "rationale": "The passages are on a related topic, but none of them states this claim.",
                                   "atom_id": a["id"], "kind": "near_miss"})
    for k in out:
        rng.shuffle(out[k])
    # Insert near misses after the shuffle, with their own generator, so the main
    # generator's draws (and so the eval split and the plain train order) do not move.
    for ex in hard:
        out["train"].insert(hard_rng.randrange(len(out["train"]) + 1), ex)
    return out


def build_eval2(atoms, eval_share, seed=7):
    """The harder, versioned eval split (eval2.jsonl), over the same eval atoms as the frozen
    split and nothing else, so it never overlaps training. Three patterns a 7B model does
    not get for free from the rule-made split: near-miss not_covered (passages on the
    topic that do not state the claim), relation-flip contradictions (both terms of the
    comparison present, one word changed), and supported claims whose true passage comes
    last among four, so passage order gives nothing away. Its own generator (seed + 2)
    leaves the frozen split and the training order untouched."""
    rng = random.Random(seed + 2)
    usable = [a for a in atoms if sentences(a.get("summary") or a.get("content") or "")]
    titles = [a.get("title", "") for a in usable if a.get("title")]
    out = []
    for a in usable:
        if stable_split(a["id"], eval_share) != "eval":
            continue
        sents = sentences(a.get("summary") or a.get("content") or "")
        claim = rng.choice(sents)
        near = near_misses(claim, a, usable)
        if near:
            out.append({"claim": claim, "passages": [passage(o) for o in near], "label": "not_covered", "evidence": [],
                        "rationale": "The passages are on a related topic, but none of them states this claim.", "atom_id": a["id"], "kind": "near_miss"})
        c = contradict(claim, rng, [t for t in titles if t != a.get("title")], prefer_relation=True)
        if c and c[1].startswith("relation"):
            others = rng.sample([o for o in usable if o["id"] != a["id"]], k=min(2, len(usable) - 1))
            ps = [passage(a)] + [passage(o) for o in others]
            rng.shuffle(ps)
            out.append({"claim": c[0], "passages": ps, "label": "contradicted", "evidence": [{"passage": a["id"][:8], "quote": claim[:160]}],
                        "rationale": f"The passage says the opposite ({c[1]}).", "atom_id": a["id"], "kind": "relation_flip"})
        distractors = rng.sample([o for o in usable if o["id"] != a["id"]], k=min(3, len(usable) - 1))
        out.append({"claim": claim, "passages": [passage(o) for o in distractors] + [passage(a)], "label": "supported",
                    "evidence": [{"passage": a["id"][:8], "quote": claim[:160]}], "rationale": "The last passage states the claim directly.",
                    "atom_id": a["id"], "kind": "true_passage_last"})
    rng.shuffle(out)
    return out


def count_gold(gold_dir, skip_eval=False):
    """(number of files, number of valid examples) in a directory of jsonl files.
    A line counts only if it parses and carries claim, passages, label and
    evidence. With skip_eval, files named *-eval.jsonl (held-out imported sets)
    are left out, since they never train."""
    files = n = 0
    for p in sorted(os.listdir(gold_dir)) if os.path.isdir(gold_dir) else []:
        if not p.endswith(".jsonl") or (skip_eval and p.endswith("-eval.jsonl")):
            continue
        files += 1
        for line in open(os.path.join(gold_dir, p), encoding="utf-8"):
            line = line.strip()
            if not line:
                continue
            try:
                ex = json.loads(line)
            except json.JSONDecodeError:
                continue
            if all(k in ex for k in ("claim", "passages", "label", "evidence")) and ex["label"] in ("supported", "contradicted", "not_covered"):
                n += 1
    return files, n



# ---------------------------------------------------------------------------
# Harder train negatives (generator "hard-v2"; "hard-v1" until 2026-11-18). Train split only.
#
# The rule-made negatives in build() change one token, and their not_covered
# passages come from unrelated atoms. What VitaminC tests is closer: minimal,
# contrastive edits of a single fact, and claims that sit right next to a
# passage without being stated by it. The generators below make that kind of
# example from the claim's own atom: every hard example keeps the true passage
# among its passages, and each atom gives a contrastive set (a supported
# sentence and its edited twins over the very same passages), so the model has
# to look at the edit rather than at the topic.
#
# They run after build() and never draw from its generators, so eval.jsonl and
# eval2.jsonl stay byte-identical, and --no-hard-negatives reproduces the train
# split of earlier builds exactly. Each atom draws from its own generator,
# seeded by its id, so its hard examples do not move when other atoms are added
# (only its two distractor passages can). Every hard example carries
# "generator": HARD_NEGATIVES_VERSION; bump it when a rule changes, so a
# training run says which generator made its data (meta.json records it too).
# hard-v2 (2026-11-18): the hedge_drop not_covered rule joined the family. Every
# atom's draw changes with it (a fifth name in the sample), so the whole hard set
# is new; cloud/recipe.py caps hard-v2 as it capped hard-v1 and keeps the hedge
# and modal rows whole.
# 2026-11-19: order_swap gained a role pattern ("A defeated B" -> "B defeated A"). It touches only sentences
# that match it (4 of 36,857 train rows on the 2026-11-19 snapshot; every other atom's draw is unchanged,
# because the shuffle sees the same list), so the generator stays hard-v2 rather than make a retrain due
# for a handful of rows; bump it with the next rule that moves the set.
# 2026-11-22: hedge_drop gained the hedges of a conclusion ("appears to be", "seems to be", "is likely to be"
# and their past and perfect forms). Same reasoning: only sentences that match them change.
# 2026-11-24: value_shift gained the unit confusion ("1.5 metres (5 feet)" -> "5 metres"). Same reasoning:
# a sentence without a bracketed conversion draws exactly as before.
# 2026-12-02: order_swap gained a direction pattern ("a flight from Toronto to London" -> "from London to
# Toronto"), only after a verb of movement and only between two names that are not months, days or compass
# points, so a span ("reaching from Hokitika to Haast") or a period is left alone. 18 passage sentences (13 distinct) behind
# the 2026-12-02 build match it; every other atom's draw is unchanged, so the generator stays hard-v2.
# ---------------------------------------------------------------------------
HARD_NEGATIVES_VERSION = "hard-v2"
MAX_YEAR = 2026  # a fixed bound for shifted years (not today's date), so builds are deterministic

# Antonym pairs that FLIPS does not have. Symmetric pairs flip both ways; one-way
# pairs flip left to right only (their right side already flips to something else,
# or the reverse reads badly). Only lower-case occurrences are flipped, so names
# such as "Upper Silesia" or "Major League" are never touched.
EXTRA_FLIPS = [("rose", "fell"), ("rises", "falls"), ("risen", "fallen"), ("grew", "shrank"), ("growing", "shrinking"),
               ("gained", "lost"), ("earlier", "later"),
               ("win", "lose"), ("wins", "loses"), ("winning", "losing"), ("winner", "loser"),
               ("allow", "forbid"), ("allows", "forbids"), ("permitted", "prohibited"), ("legal", "illegal"),
               ("maximum", "minimum"), ("longer", "shorter"), ("longest", "shortest"), ("faster", "slower"),
               ("fastest", "slowest"), ("stronger", "weaker"), ("strongest", "weakest"), ("heavier", "lighter"),
               ("wider", "narrower"), ("deeper", "shallower"), ("warmer", "cooler"), ("hotter", "colder"),
               ("improved", "worsened"), ("improves", "worsens"), ("improve", "worsen"),
               ("enhances", "impairs"), ("enhanced", "impaired"), ("enhance", "impair"),
               ("upregulated", "downregulated"), ("upregulation", "downregulation"), ("upregulates", "downregulates"),
               ("activates", "inhibits"), ("activated", "inhibited"), ("activation", "inhibition"), ("activate", "inhibit"),
               ("promotes", "suppresses"), ("promoted", "suppressed"), ("promote", "suppress"),
               ("presence", "absence"), ("majority", "minority"), ("successful", "unsuccessful"),
               ("efficient", "inefficient"), ("effective", "ineffective"), ("sufficient", "insufficient"),
               ("stable", "unstable"), ("consistent", "inconsistent"), ("complete", "incomplete"),
               ("imports", "exports"), ("imported", "exported"), ("major", "minor"), ("public", "private"),
               ("urban", "rural"), ("internal", "external"), ("indoor", "outdoor"), ("upstream", "downstream"),
               ("ascending", "descending"), ("beneficial", "harmful"), ("advantage", "disadvantage"),
               ("strengthened", "weakened"), ("strengthen", "weaken"), ("accelerated", "slowed"),
               ("overestimated", "underestimated"), ("overestimate", "underestimate"), ("surplus", "deficit"),
               ("victory", "defeat"), ("predecessor", "successor"), ("preceded", "followed"),
               ("senior", "junior"), ("acute", "chronic"), ("benign", "malignant"), ("dominant", "recessive"),
               ("hydrophobic", "hydrophilic"), ("aerobic", "anaerobic"), ("voluntary", "mandatory"),
               ("declined", "rose"), ("declining", "rising"), ("richer", "poorer"),
               # Verdicts (2026-12-09): a confirmation of guilt read as an exoneration is the shape of the first
               # gold line of 9 December ("find him guilty" against "cleared him"); Wikinews and court records
               # carry many such sentences and no pair here turned one. Not "conviction": "his religious
               # conviction" is a belief, not a verdict.
               ("convicted", "acquitted"),
               ("upheld", "overturned"), ("upholds", "overturns"), ("uphold", "overturn")]
EXTRA_ONE_WAY = [("early", "late"), ("less", "more"), ("upper", "lower"), ("approved", "rejected"), ("defeated", "lost to"),
                 ("reduced", "increased"), ("reduces", "increases"), ("reduce", "increase"), ("reduction", "increase"),
                 ("northeast", "southwest"), ("northwest", "southeast"), ("southeast", "northwest"), ("southwest", "northeast"),
                 # one way: "innocent civilians" must never become "guilty civilians"; "not guilty" is refused by
                 # the negation check before the word
                 ("guilty", "innocent")]
EXTRA_FLIP_MAP = {}
for _a, _b in EXTRA_FLIPS:
    EXTRA_FLIP_MAP.setdefault(_a, _b)
    EXTRA_FLIP_MAP.setdefault(_b, _a)
for _a, _b in EXTRA_ONE_WAY:
    EXTRA_FLIP_MAP.setdefault(_a, _b)
# never re-flip a word that FLIPS already flips: those negatives exist already
EXTRA_FLIP_MAP = {k: v for k, v in EXTRA_FLIP_MAP.items() if k not in FLIP_MAP}

# Concession and cause trade places (2026-12-07): "survived despite the fire" -> "survived because of the fire",
# "although the sample was small" -> "because the sample was small". Every name, number and verb stays; only the
# link between the two halves turns, which is the shape of a third of the hand-written contradictions (the gold
# of 6 and 7 December: "despite" made "because", a refusal kept "even though" the condition held). The phrase is
# matched whole, at the sentence start or after a space, and keeps its capital; "not because of", "not only
# because" and "partly because" are left alone (a negated or qualified cause does not reverse cleanly), and so
# is a phrase inside a quotation (_contra_ok). Each pair is one way: a cause becomes a concession and a
# concession a cause, never "despite" -> "in spite of".
CONCESSION_FLIPS = [("despite", "because of"), ("in spite of", "because of"), ("although", "because"), ("even though", "because"),
                    ("because of", "despite"), ("owing to", "despite"), ("thanks to", "despite"), ("due to", "despite"),
                    ("because", "although")]
CONCESSION_RE = re.compile(r"(?<![\w-])(?:" + "|".join(re.escape(a) for a in sorted((a for a, _ in CONCESSION_FLIPS), key=len, reverse=True)) + r")(?![\w-])", re.I)
CONCESSION_MAP = {a: b for a, b in CONCESSION_FLIPS}
CONCESSION_QUALIFIERS = {"not", "only", "partly", "partially", "mainly", "largely", "mostly", "solely", "simply", "just", "precisely", "perhaps", "possibly", "probably", "if", "but"}


def concession_flips(s):
    """The (start, end, replacement) edits that turn a cause into a concession or back in sentence s
    (CONCESSION_FLIPS); the longest phrase wins at each position, so "because of" is never read as
    "because". A phrase is skipped when a qualifier or a negation sits just before it, or when the
    replacement already occurs in s (the sentence may then state both)."""
    out = []
    lower = s.lower()
    for m in CONCESSION_RE.finditer(s):
        start, end = m.start(), m.end()
        phrase = lower[start:end]
        repl = CONCESSION_MAP.get(phrase)
        if not repl:
            continue
        before = _words(s[:start])
        if before and (before[-1] in CONCESSION_QUALIFIERS or before[-1] in NEGATORS):
            continue
        # "due to open in May" is a schedule, not a cause: "due to" counts only before a noun phrase
        if phrase == "due to" and not re.match(r"\s+(?:(?:the|an?|its|their|his|her|this|that|these|those|lack|poor|heavy|severe|high|low|rising|falling|increased|reduced|strong|weak|bad)\b|[A-Z])", s[end:]):
            continue
        # "despite of the rich literature" would read "because of of"; "Although common, ..." has no clause to turn
        if phrase in ("despite", "in spite of") and re.match(r"\s+of\b", s[end:]):
            continue
        if phrase in ("although", "even though", "because") and re.match(r"\s+[\w-]+,", s[end:]):
            continue
        if re.search(r"(?<![\w-])" + re.escape(repl) + r"(?![\w-])", lower):
            continue
        if s[start].isupper():
            repl = repl[0].upper() + repl[1:]
        out.append((start, end, repl))
    return out

# One generation nearer or further (2026-12-10): "her great-great-grandmother Victoria" -> "her great-grandmother
# Victoria", "his grandson" -> "his great-grandson". Every name and the line of descent stay; only the number of
# generations changes, which no passage can hold both ways for the same two people. The shape of the gold line of
# 10 December (Victoria made a generation closer to Elizabeth II) that no rule made: FLIPS turns a son into a
# daughter, never a grandson into a great-grandson. Only lower-case kin words with "grand" in them, so "Grandson"
# as a surname, a "grandfather clock" or a "grandfather clause" (not a person) and "grandfathered" are left alone,
# and only when the word the edit makes is not already in the sentence. A run of "great-" loses one; a bare
# "grand-" word gains one.
GENERATION_RE = re.compile(r"(?<![\w-])((?:great-)*)(grand(?:father|mother|son|daughter|parent|child)(?:s|ren)?)(?![\w-])(?! (?:clock|clocks|clause|clauses|rights|paradox)\b)")


def generation_shifts(s):
    """The (start, end, replacement) edits that move a kin word one generation nearer or further in
    sentence s (GENERATION_RE): "great-great-grandmother" -> "great-grandmother", "great-grandson" ->
    "grandson", "grandfather" -> "great-grandfather". Lower case only; an edit whose result already
    occurs in s is skipped."""
    out = []
    for m in GENERATION_RE.finditer(s):
        greats, kin = m.group(1), m.group(2)
        if not re.fullmatch(r"grand(?:father|mother|son|daughter|parent|child)(?:s|children)?|grandchildren", kin):
            continue
        repl = greats[len("great-"):] + kin if greats else "great-" + kin
        if re.search(r"(?<![\w-])" + re.escape(repl) + r"(?![\w-])", s):
            continue
        out.append((m.start(), m.end(), repl))
    return out

NEGATORS = {"not", "no", "never", "neither", "nor", "none", "without", "cannot", "nobody", "nothing", "nowhere"}
HEDGES = {"may", "might", "could", "would", "can", "whether", "if", "possibly", "perhaps", "probably", "likely", "unlikely",
          "hypothesis", "hypothesized", "hypothesised", "hypothesize", "suggest", "suggests", "suggested", "speculated", "or"}
ENGLISH_MARKERS = {"the", "of", "and", "is", "was", "with", "that", "for", "were", "are", "has", "by"}
MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
# a sentence that asks or supposes rather than asserts ("we test whether X improves Y"): flipping it does not contradict the passage
UNASSERTED_RE = re.compile(r"\b(whether|if|hypothes\w*)\b", re.I)
CAP_SPAN_RE = re.compile(r"\b[A-Z][a-z]{2,}(?: [A-Z][a-z]{2,}){0,2}\b")
NUM_TOKEN_RE = re.compile(r"(?<![\w.,/=\-])(\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?)(?![\w/\-]|[.,]\d)")


def _quote_spans(s):
    """Character ranges inside double or curly quotes. Edits are never made there:
    a flip inside a quotation changes what someone said, not the fact."""
    return [(m.start(), m.end()) for m in re.finditer(r'"[^"]*"|\u201c[^\u201d]*\u201d|\u2018[^\u2019]*\u2019', s)]


def _in_quote(s, start, end):
    return any(a <= start and end <= b for a, b in _quote_spans(s))


def _words(text):
    return re.findall(r"[a-z]+(?:'[a-z]+)?", (text or "").lower())


def _negated(text):
    return any(w in NEGATORS or w.endswith("n't") for w in _words(text))


def _blocked_before(s, start, k=3):
    """True when one of the k words before position start negates or hedges it
    ("did not increase", "may increase", "increase or decrease"): an edit there does
    not reliably change the truth."""
    return any(w in NEGATORS or w in HEDGES or w.endswith("n't") for w in _words(s[:start])[-k:])


def _norm(text):
    return re.sub(r"\s+", " ", (text or "").lower()).strip(" .")


def _in_any(phrase, texts):
    p = _norm(phrase)
    return bool(p) and any(p in _norm(t) for t in texts)


def _absent(word, texts):
    """True when word (or its stem, so "humans" also catches "human") occurs in none of texts."""
    w = word.lower()
    stem = re.sub(r"(ies|es|s|ed|d)$", "", w) if len(w) > 5 else w
    pat = re.compile(r"\b" + re.escape(stem if len(stem) >= 4 else w), re.I)
    return not any(pat.search(t or "") for t in texts)


def _window(s, start, end, k=2):
    """The span s[start:end] with k words of context on each side."""
    return " ".join(s[:start].split()[-k:] + [s[start:end]] + s[end:].split()[:k])


def _english(s):
    return len(set(_words(s)) & ENGLISH_MARKERS) >= 2


def _contra_ok(s, new, start, new_end, texts):
    """A contradiction counts only when it changed the sentence, the edit is not inside a
    quotation, and neither the new claim nor the edited span with two words of context on
    each side is written in any passage (else a passage might state both, and the label
    would be noise). start and new_end delimit the edit in new."""
    return (new != s and not _in_quote(new, start, max(new_end, start + 1)) and not _in_quote(s, start, start + 1)
            and not _in_any(new, texts) and not _in_any(_window(new, start, new_end), texts))


def _apply(s, start, end, repl):
    return s[:start] + repl + s[end:], start + len(repl)


def hard_antonym_flip(s, texts, rng):
    """One lower-case word swapped for its antonym from EXTRA_FLIPS (rose -> fell, allow -> forbid,
    activates -> inhibits, earlier -> later). Refused when the antonym is already in the sentence
    (it may hold too), when a negation or hedge comes just before, or inside a quotation."""
    lower = s.lower()
    cands = [(m.start(), m.end(), EXTRA_FLIP_MAP[m.group(0)]) for m in re.finditer(r"(?<![\w-])[a-z]+(?![\w-])", s) if m.group(0) in EXTRA_FLIP_MAP
             and not re.search(r"\b" + re.escape(EXTRA_FLIP_MAP[m.group(0)]) + r"\b", lower) and not _blocked_before(s, m.start())
             and not (m.group(0).startswith("allow") and s[m.end():m.end() + 4] == " for")
             and not re.search(r"[a-z]\s[A-Z][a-z]+\s$", s[:m.start()])]  # "Ulmus minor", "Asia Minor": part of a name
    # A cause made a concession or the reverse (CONCESSION_FLIPS). Appended only when the sentence holds one, so
    # every other sentence shuffles and draws exactly as before and the generator stays hard-v2.
    cands += concession_flips(s)
    # One generation nearer or further (generation_shifts), appended the same way and for the same reason.
    cands += [(a, b, r) for a, b, r in generation_shifts(s) if not _blocked_before(s, a)]
    rng.shuffle(cands)
    for start, end, repl in cands:
        new, ne = _apply(s, start, end, repl)
        if _contra_ok(s, new, start, ne, texts):
            return new, f"{s[start:end]} -> {repl}"
    return None


CHANGE_VERBS = re.compile(r"\b(increased|decreased|rose|fell|grew|declined|dropped|reduced|improved|went|risen|fallen|climbed|changed|increase|decrease|rise|fall|growth|decline)\b", re.I)
VAL = r"\$?\d[\d,]*(?:\.\d+)?%?"
NAME = r"(?!(?:The|This|That|These|Those|Its|Their|Each|Our|Such|Both|All|Most|One)\b)[A-Z][a-z]{2,}(?: [A-Z][a-z]{2,}){0,2}"


# Capitalised words that open a clause and are not part of a name ("After Smith defeated Jones").
LEAD_WORDS = {"After", "Before", "When", "While", "Since", "During", "Later", "Then", "However", "Although", "Under", "With", "From", "Following", "Eventually", "Finally"}

# A journey's two ends trade places only after a verb of movement; a span ("stretching from A to B"), a range or a
# list ("leaders from Mao Zedong to Douglas MacArthur") reads the same both ways and is not touched.
MOVE_VERBS = re.compile(r"\b(flight|flights|flew|fly|flies|flying|train|trains|bus|buses|ferry|ferries|boat|ship|shipped|sailed|sails|sailing|voyage|journey|journeys|travelled|traveled|travels|travel|travelling|traveling|moved|moving|moves|migrating|migrated|migrate|carrying|carried|carries|taking|took|takes|smuggle|smuggled|smuggling|flows|flowed|flowing|drive|driving|drove|drives|ran|runs|running|route|railway|line|road|highway|marched|marching|walked|walking|cycled|rode|riding|fled|fleeing|exile|exiled|translates|translated|transferred|transfer|deported|evacuated|relocated|commute|commutes|commuted|pipeline|expedition|crossing|crossed)\b", re.I)
NOT_A_PLACE = {"January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December",
               "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "North", "South", "East", "West",
               "Spring", "Summer", "Autumn", "Winter", "Fall"}


def hard_order_swap(s, texts, rng):
    """Two values or names that both stay in the sentence trade places, so nothing new appears
    and only the order carries the fact: "rose from 10 to 20" -> "rose from 20 to 10",
    "10 and 20, respectively" -> "20 and 10, respectively", "A is larger than B" -> "B is larger than A",
    "A defeated B" -> "B defeated A" (a role swap), "a flight from Toronto to London" -> "from London to Toronto"
    (a direction swap, after a verb of movement only), "developed by A and published by B" -> "developed by B and
    published by A" (a credits swap: two different roles, two names), "A, the son of B" -> "B, the son of A" (a
    kinship swap: a relation with a direction, two names)."""
    pats = []
    m = re.search(r"\bfrom (" + VAL + r") to (" + VAL + r")(?![\w])", s)
    if m and CHANGE_VERBS.search(s) and m.group(1) != m.group(2):
        pats.append((m.span(1), m.span(2), "from-to"))
    m = re.search(r"\b(" + VAL + r") and (" + VAL + r")(?: [a-z]+)?,? respectively\b", s)  # an optional unit: "12 and 19 days, respectively"
    if m and m.group(1) != m.group(2):
        pats.append((m.span(1), m.span(2), "respectively"))
    m = re.search(r"\b(" + NAME + r") (?:is|was|are|were) (?:\w+er|more \w+|less \w+) than (?:the )?(" + NAME + r")\b", s)
    if m and not set(m.group(1).split()) & set(m.group(2).split()):
        pats.append((m.span(1), m.span(2), "comparison"))
    # Who did it to whom: "Lincoln defeated Douglas" -> "Douglas defeated Lincoln". Only verbs whose two sides cannot
    # trade places and keep the fact (not "married" or "met"); the gold set's relation swaps are mostly this shape.
    m = re.search(r"\b(" + NAME + r") (?:defeated|beat|succeeded|replaced|acquired|preceded|outpolled) (" + NAME + r")\b(?! (?:club|side|team|squad|player|forces|army)\b)", s)  # "beat Norwegian club Brann": an adjective, not the side
    if m and not set(m.group(1).split()) & set(m.group(2).split()) \
            and m.group(1).split()[0] not in LEAD_WORDS and m.group(2).split()[0] not in LEAD_WORDS:
        pats.append((m.span(1), m.span(2), "role"))
    # Where a journey starts and ends: "a flight from Toronto to London" -> "from London to Toronto". Only after a verb
    # of movement, only between two names (a particle after either, "Tierra del Fuego", means the name was cut short,
    # so no swap), never a month, a day, a season or a compass point, and not a span or a range.
    m = re.search(r"\bfrom ((?:the )?" + NAME + r") (?:to|into) ((?:the )?" + NAME + r")\b(?! (?:del|de|la|von|van|der|of|y)\b)", s)
    if m:
        ends = [re.sub(r"^the ", "", m.group(i)) for i in (1, 2)]
        if MOVE_VERBS.search(s[:m.start()]) and not re.search(r"\b(ranging|ranged|range|ranges|varying|varies|varied|anywhere|stretching|stretches|stretched|reaching|reaches|spanning|spans|spanned|covering|covers|extending|extends|everything|everyone|anything|all the way)\s*$", s[:m.start()], re.I) \
                and not set(ends[0].split()) & set(ends[1].split()) \
                and not ({ends[0].split()[0], ends[1].split()[0]} & NOT_A_PLACE) \
                and ends[0].split()[0] not in LEAD_WORDS and ends[1].split()[0] not in LEAD_WORDS \
                and not re.match(r"\s(?:del|de|la|von|van|der|of|y)\b", s[m.end(1):]):
            pats.append((m.span(1), m.span(2), "direction"))
    # Two credits with two different roles: "developed by ImaginEngine, and published by Ubisoft" -> the names trade
    # places and each is now credited with the other's role. Only when the roles differ (the same role twice is a
    # list, not a pair), the names share no word, and neither is cut short by a particle ("by Pérez de Cuéllar").
    m = CREDITS_RE.search(s)
    if m and m.group("r1").lower() != m.group("r2").lower() and not set(m.group("a").split()) & set(m.group("b").split()) \
            and not re.match(r"\s(?:del|de|la|von|van|der|of|y|&)\b", s[m.end("a"):]) and not re.match(r"\s(?:del|de|la|von|van|der|of|y|&)\b", s[m.end("b"):]) \
            and m.group("a").split()[0] not in LEAD_WORDS and m.group("b").split()[0] not in LEAD_WORDS:
        pats.append((m.span("a"), m.span("b"), "credits"))
    # Who is whose: "Yamato Takeru, the son of Emperor Keiko" -> "Emperor Keiko, the son of Yamato Takeru". Only
    # relations that cannot hold both ways (a son's father is not his son; a brother's brother is), two different
    # names (a father and a son share a surname, so one shared word is allowed here, unlike the credits above),
    # neither cut short by a particle or a regnal number ("son of Henry VIII", "Duke of Kent").
    m = KIN_RE.search(s)
    if m and m.group("a") != m.group("b") \
            and not re.match(r"\s(?:del|de|la|von|van|der|of|y|&|[IVX]+\b)", s[m.end("b"):]) and not re.match(r"\s(?:del|de|la|von|van|der|of|y|&|[IVX]+\b)", s[m.end("a"):]) \
            and m.group("a").split()[0] not in LEAD_WORDS and m.group("b").split()[0] not in LEAD_WORDS:
        pats.append((m.span("a"), m.span("b"), "kinship"))
    rng.shuffle(pats)
    for (s1, e1), (s2, e2), what in pats:
        a, b = s[s1:e1], s[s2:e2]
        new = s[:s1] + b + s[e1:s2] + a + s[e2:]
        if not _blocked_before(s, s1) and _contra_ok(s, new, s1, e2, texts):
            return new, f"order swapped ({what}): {a} and {b}"
    return None


# "NAME, the son of NAME" and "NAME was the son of NAME": the kinship, teaching and succession lines of biographies.
# Each relation here has a direction (a father is not his son's son, a successor not her predecessor's successor), so
# the two names trading places states a fact the passage denies while every word stays. Symmetric relations (brother,
# sister, wife, husband, cousin, partner, rival, ally) are left out: "A, the brother of B" holds the other way too.
# The second name must end the phrase (a stop, a conjunction, a verb, a preposition or an article follows), so "the
# daughter of Lebanese immigrants" and "a disciple of the Greek philosopher" give no name; a four-word run such as
# "British Prime Minister Tony Blair" is longer than a name and gives none either, which loses a swap but never
# makes a wrong one. On the 2026-12-06 Commons (19,792 atoms) 7 sentences carry the shape and 4 swap; the shape is
# rare in the Commons and common in the gold set's relation contradictions, which is why it is taught.
KIN_ROLES = r"(?:son|daughter|father|mother|grandson|granddaughter|grandfather|grandmother|nephew|niece|uncle|aunt|student|pupil|teacher|mentor|successor|predecessor|widow|widower|heir|heiress|disciple|apprentice|godson|goddaughter|godfather|godmother|stepson|stepdaughter|stepfather|stepmother|father-in-law|mother-in-law|son-in-law|daughter-in-law)"
KIN_ADJ = r"(?:(?:eldest|elder|oldest|older|younger|youngest|only|first|second|third|fourth|adopted|illegitimate|natural|surviving|posthumous|favourite|favorite|former|future) )?"
KIN_RE = re.compile(r"\b(?P<a>" + NAME + r")(?:,| (?:is|was|became)) (?:the |an? )?" + KIN_ADJ + r"(?P<rel>" + KIN_ROLES + r") of (?:the )?(?P<b>" + NAME + r")(?=[,.;:!?)]|$|\s(?:and|or|who|whom|whose|which|was|is|were|are|has|had|have|became|died|born|in|at|on|by|from|since|until|during|after|before|when|while|for|with|as|to|but|that|the|an?|his|her|their|its|[IVX]+|de|del|la|von|van|der|of|y|&)\b)")


# "<role> by NAME, and <other role> by NAME": the credit lines of films, games, books, buildings and records. The
# roles are past participles that name a part in making a thing; two of them on two names is one fact each, and
# trading the names states two facts the passage denies.
CREDIT_ROLES = r"(?:developed|published|written|directed|produced|designed|built|composed|founded|edited|translated|illustrated|narrated|presented|hosted|created|owned|operated|sponsored|coached|managed|chaired|financed|commissioned|painted|sculpted|photographed|arranged|conducted|performed|recorded|released|distributed|manufactured|printed|funded|organised|organized|administered|adapted|scored|choreographed)"
CREDITS_RE = re.compile(r"\b(?P<r1>" + CREDIT_ROLES + r") by (?P<a>" + NAME + r")(?:,| and|, and) (?P<r2>" + CREDIT_ROLES + r") by (?P<b>" + NAME + r")\b")


AUX_NOT_RE = re.compile(r"\b(is|was|are|were|has|have|had|does|do|did|will|could|should|can) not (?!only\b|just\b|merely\b|necessarily\b|least\b|all\b|always\b|until\b|yet\b|even\b|to\b)(?=[a-z])")
CONTRACTIONS = {"isn't": "is", "wasn't": "was", "aren't": "are", "weren't": "were", "hasn't": "has", "haven't": "have", "hadn't": "had",
                "doesn't": "does", "didn't": "did", "won't": "will", "can't": "can", "couldn't": "could"}
IRREGULAR_PP = {"been", "become", "done", "gone", "made", "seen", "shown", "taken", "given", "found", "won", "held", "led", "built",
                "written", "known", "grown", "begun", "brought", "kept", "lost", "met", "paid", "sold", "told", "thought"}
NOT_AFTER_AUX = {"also", "still", "now", "then", "often", "always", "usually", "soon", "already", "since", "the", "a", "an", "its",
                 "their", "his", "her", "been", "seen", "even", "ten", "children", "women", "men", "eleven", "seven", "garden", "kitchen"}


def hard_negation(s, texts, rng):
    """Insert or remove one negation, grammatically: "has been" -> "has not been",
    "will open" -> "will not open", "did not win" -> "did win", "wasn't" -> "was".
    Insertion only into a sentence with no negation at all; removal only when the sentence
    has exactly one (so no double negatives). Hedged sentences are left alone."""
    ws = _words(s)
    if any(w in HEDGES for w in ws):
        return None
    n_neg = sum(1 for w in ws if w in NEGATORS or w.endswith("n't"))
    edits = []
    if n_neg == 0:
        for m in re.finditer(r"\b(has|have|had|will) ([a-z]+)\b", s):
            aux, nxt = m.group(1), m.group(2)
            if nxt in NOT_AFTER_AUX and nxt != "been":
                continue
            if aux == "will" or nxt in IRREGULAR_PP or nxt.endswith("ed"):
                edits.append((m.start(2), m.start(2), "not ", f"{aux} -> {aux} not"))
    elif n_neg == 1:
        m = AUX_NOT_RE.search(s)
        if m:
            edits.append((m.end(1), m.end(1) + 4, "", f"{m.group(1)} not -> {m.group(1)}"))
        for c, base in CONTRACTIONS.items():
            for m in re.finditer(r"\b" + re.escape(c) + r"(?![\w'])", s, re.I):
                if m.group(0).islower():
                    edits.append((m.start(), m.end(), base, f"{c} -> {base}"))
    rng.shuffle(edits)
    for start, end, repl, what in edits:
        new, ne = _apply(s, start, end, repl)
        if _contra_ok(s, new, start, ne, texts):
            return new, f"negation {what}"
    return None


def _fmt_like(orig, value):
    """value written the way orig was (thousands commas, decimal places)."""
    if "." in orig:
        return f"{value:.{len(orig.split('.')[1])}f}"
    v = int(round(value))
    return f"{v:,}" if "," in orig else str(v)


def _digits(tok):
    return len(tok.replace(",", "").split(".")[0])


# A measurement written with its conversion in brackets: "1.5 metres (5 feet)", "100 kilograms (220 pounds)",
# "574.8 km/h (357 mph)". The two units must differ; the claim then takes the converted figure with the
# first unit ("5 metres"), which is a wrong value made of two right figures, the slip a reader makes and a
# digit check cannot see (gold-2026-11-24, kind unit_confusion). Units are listed by family so that the
# bracket really is a conversion and not a second measurement ("5 metres (2 lanes)").
UNIT_FAMILIES = [
    ("metres?|meters?|m|feet|foot|ft|kilometres?|kilometers?|km|miles?|mi|centimetres?|centimeters?|cm|inches|inch|in|yards?|yd|millimetres?|millimeters?|mm"),
    ("kilograms?|kg|pounds?|lb|lbs|grams?|g|ounces?|oz|tonnes?|tons?|stone"),
    ("square (?:kilometres?|kilometers?|miles?|metres?|meters?|feet)|sq (?:km|mi|m|ft)|km2|hectares?|ha|acres?"),
    ("litres?|liters?|l|gallons?|gal|millilitres?|milliliters?|ml|cubic (?:metres?|meters?|feet)"),
    ("km/h|kph|mph|miles per hour|kilometres per hour|kilometers per hour|knots?|m/s"),
    ("°C|°F|degrees Celsius|degrees Fahrenheit|C|F"),
]
UNIT_CONVERSION_RE = re.compile(
    r"(?<![\w.,/=\-])(\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?) ?(" + "|".join(UNIT_FAMILIES) + r")"
    r" \((?:about |approximately |roughly |some |c\. |nearly |over |around )?(\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?) ?(" + "|".join(UNIT_FAMILIES) + r")\)(?![\w/\-])")


def _unit_family(unit):
    for i, fam in enumerate(UNIT_FAMILIES):
        if re.fullmatch(fam, unit):
            return i
    return None


def unit_confusion_edits(s):
    """(start, end, replacement, what) for each conversion in s: the bracketed figure put under the first
    unit, the bracket dropped. Only when the two units are of one family and differ, and the figures differ."""
    out = []
    for m in UNIT_CONVERSION_RE.finditer(s):
        v1, u1, v2, u2 = m.group(1), m.group(2), m.group(3), m.group(4)
        if u1 == u2 or v1 == v2 or _unit_family(u1) is None or _unit_family(u1) != _unit_family(u2):
            continue
        repl = f"{v2} {u1}" if s[m.start(2) - 1] == " " else f"{v2}{u1}"
        out.append((m.start(), m.end(), repl, f"unit {m.group(0)} -> {repl}"))
    return out


def hard_value_shift(s, texts, rng):
    """A year, month or number changed to a plausible neighbour rather than an absurd one: a year
    by one to three (never past MAX_YEAR), a month to one of the three on either side, a number by
    a fifth to a half of itself with the same number of digits (a percentage stays at most 100),
    or (2026-11-24) a measurement given with its conversion in brackets rewritten with the converted
    figure under the first unit ("1.5 metres (5 feet)" -> "5 metres"; unit_confusion_edits).
    The new value must appear in no passage, so the claim cannot be another stated fact."""
    edits = unit_confusion_edits(s)
    for m in YEAR_RE.finditer(s):
        if s[m.end():m.end() + 1] in ("-", "\u2013", "/", "s") or s[max(0, m.start() - 1):m.start()] in ("-", "\u2013", "/"):
            continue  # ranges (1990-1995) and decades (1990s) are left alone
        if in_brackets(s, m.start(), m.end()):
            continue  # "[1994]": a citation mark
        y = int(m.group(0))
        for d in rng.sample([-3, -2, -1, 1, 2, 3], 6):
            if y + d <= MAX_YEAR:
                edits.append((m.start(), m.end(), str(y + d), f"year {y} -> {y + d}"))
                break
    for m in re.finditer(r"\b(" + "|".join(MONTHS) + r")\b(?= \d| of \d)", s):
        if m.group(0) == "May":
            continue
        nm = MONTHS[(MONTHS.index(m.group(0)) + rng.choice([-3, -2, -1, 1, 2, 3])) % 12]
        edits.append((m.start(), m.end(), nm, f"month {m.group(0)} -> {nm}"))
    for m in NUM_TOKEN_RE.finditer(s):
        tok = m.group(1)
        if YEAR_RE.fullmatch(tok) or in_brackets(s, m.start(1), m.end(1)):
            continue  # a year, or a citation mark like "[14]" or "[12, 15, 19]"
        prev = s[:m.start()].split()[-1:]
        nxt = s[m.end():].split()[:1]
        if prev and prev[0][:1].isupper() and m.start() > len(prev[0]) + 1:
            continue  # "Apollo 11", "Chapter 12": an identifier, not a quantity
        if (prev and (prev[0].endswith("=") or prev[0].strip(",.") in MONTHS)) or (nxt and (nxt[0].startswith("=") or nxt[0].strip(",.") in MONTHS)):
            continue  # "t = 2", "24 February": a variable or a day of the month
        if re.match(r"%? ?(CI|confidence)\b", s[m.end():]):
            continue  # the level of a confidence interval, not a result
        v = float(tok.replace(",", ""))
        if v < 2:
            continue
        pct = s[m.end():m.end() + 1] == "%" or s[m.end():m.end() + 8] == " percent"
        nv = None
        if v < 10 and "." not in tok:
            nv = rng.choice([x for x in (v - 2, v - 1, v + 1, v + 2) if x >= 2 and x != v])
        else:
            plain = tok.replace(",", "").split(".")[0]
            zeros = min(len(plain) - len(plain.rstrip("0")), len(plain) - 1) if "." not in tok else 0
            for f in rng.sample([0.5, 0.6, 0.7, 0.8, 1.25, 1.4, 1.5, 1.8], 8):
                cand = v * f if "." in tok else round(v * f / 10 ** zeros) * 10 ** zeros
                if cand != v and _digits(_fmt_like(tok, cand)) == _digits(tok) and not (pct and cand > 100):
                    nv = cand
                    break
        if nv is None:
            continue
        new_tok = _fmt_like(tok, nv)
        if new_tok != tok:
            edits.append((m.start(1), m.end(1), new_tok, f"number {tok} -> {new_tok}"))
    rng.shuffle(edits)
    for start, end, repl, what in edits:
        if any(re.search(r"(?<![\w.,])" + re.escape(repl) + r"(?!\w|[.,]\d)", t) for t in texts):
            continue
        new, ne = _apply(s, start, end, repl)
        if _contra_ok(s, new, start, ne, texts):
            return new, what
    return None


# A name is only swapped in a slot that marks its kind: the word before it. "in Warsaw" and
# "in Paris" are both places, "by Hart" and "by Curie" both agents.
SLOT_WORDS = {"in", "at", "by", "from", "near", "to", "with", "against", "under", "than", "between"}


def _name_slots(text):
    """(name, slot word, start, end) for each clean capitalised name in text: right after a slot word,
    not glued to a hyphen or digit, and not part of a longer capitalised run ("Liga Nacional de ...")."""
    out = []
    for m in CAP_SPAN_RE.finditer(text):
        name, before, after = m.group(0), text[:m.start()], text[m.end():]
        prev = before.split()[-1:] if before.endswith(" ") else []
        nxt = after.split()[:1]
        if not prev or prev[0] not in SLOT_WORDS or name.split()[0] in MONTHS:
            continue
        if after[:1] in ("-", "'", "\u2019") or (nxt and (nxt[0][:1].isupper() or nxt[0][:1].isdigit() or nxt[0] in ("de", "of", "del", "la"))):
            continue
        out.append((name, prev[0], m.start(), m.end()))
    return out


def hard_entity_swap(s, own_text, texts, rng):
    """A year, a name or (since 12 December 2026) a counted quantity in the sentence swapped for another
    of the same kind that the SAME passage mentions elsewhere: the hardest substitution, because the
    new value is on topic and really is in the passage. Names are matched by their slot (the same
    preposition before both, e.g. "in Warsaw" and "in Paris"), the same number of words, and no shared
    word. Quantities are matched by the word they count ("140 species" takes the passage's "two
    species", never its "40 metres"), so the claim gives a real figure to the wrong fact, the shape of
    the Mallotus gold line of 12 December (140 species moved from Asia to Africa), which the value
    shift can never make because it refuses every figure a passage holds."""
    edits = []
    years_s = set(YEAR_RE.findall(s))
    for y in sorted(years_s):
        for z in sorted(set(YEAR_RE.findall(own_text)) - years_s):
            for m in re.finditer(r"(?<![\w\-\u2013/])" + y + r"(?![\w\-\u2013/])", s):
                edits.append((m.start(), m.end(), z, f"year {y} -> {z} (from the same passage)"))
    mine = counted_quantities(s)
    values_s = {_quantity_value(t) for t, _, _, _ in mine}
    elsewhere = {}
    for tok, unit, _, _ in counted_quantities(own_text.replace(s, " . ")):
        if _quantity_value(tok) not in values_s:  # "eight camps" and "8 camps" are the same figure
            elsewhere.setdefault(unit, set()).add(tok)
    for tok, unit, start, end in mine:
        for z in sorted(elsewhere.get(unit, ()), key=str.lower):
            if _quantity_value(z) != _quantity_value(tok):
                repl = z.capitalize() if tok[:1].isupper() or (start == 0 and z[:1].isalpha()) else z.lower()
                edits.append((start, end, repl, f"number {tok} -> {repl} (from the same passage)"))
    others = {}
    for name, slot, _, _ in _name_slots(own_text.replace(s, " . ")):
        others.setdefault((slot, len(name.split())), set()).add(name)
    for span, slot, start, end in _name_slots(s):
        for o in sorted(others.get((slot, len(span.split())), ())):
            if o not in s and not set(o.split()) & set(span.split()):
                edits.append((start, end, o, f"name {span} -> {o} (from the same passage)"))
    rng.shuffle(edits)
    for start, end, repl, what in edits[:12]:
        new, ne = _apply(s, start, end, repl)
        if not _blocked_before(s, start) and _contra_ok(s, new, start, ne, texts):
            return new, what
    return None


SMALL_COUNTS = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
                "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "hundred": 100}

MONTH_WORDS = {m.lower() for m in MONTHS}
# A quantity and the word it counts: "140 species", "seven more floors", "12%" (the % is the unit). Years, the
# minutes of a time ("16:00 UTC"), and word numbers only from SMALL_COUNTS.
COUNTED_RE = re.compile(r"(?<![\w.,/=:\-])(\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?|" + "|".join(SMALL_COUNTS) + r")(?![\w/\-]|[.,]\d)"
                        r"(?:(%)| (?:more |further |additional |new |other )?([a-z]{3,}))", re.I)


def _quantity_value(tok):
    return float(SMALL_COUNTS[tok.lower()]) if tok.lower() in SMALL_COUNTS else float(tok.replace(",", ""))


def counted_quantities(text):
    """(number token, unit, start, end of the token) for each quantity text gives with the word it counts:
    the unit is "%" or the counted word lower-cased ("species", "floors"); years, identifiers ("Apollo 11")
    and days of the month ("24 February") are not quantities."""
    out = []
    for m in COUNTED_RE.finditer(text):
        tok = m.group(1)
        if YEAR_RE.fullmatch(tok):
            continue
        before = text[:m.start()].rstrip()
        prev = before.split()[-1:]
        head = before[:-len(prev[0])].rstrip() if prev else ""
        if prev and prev[0][:1].isupper() and tok[:1].isdigit() and head and head[-1] not in ".!?;:":
            continue  # "Apollo 11": an identifier, not a quantity ("About 140 species" opens its sentence)
        unit = "%" if m.group(2) else m.group(3).lower()
        if unit in MONTH_WORDS or (prev and prev[0].strip(",.") in MONTHS):
            continue  # "24 February", "February 24": a day of the month
        out.append((tok, unit, m.start(1), m.end(1)))
    return out

# "180 of 202 tasks", "nine of ten benchmarks", "32 of the 33 shots": a part of a stated total
PART_OF_RE = re.compile(r"\b(\d{1,3}(?:,\d{3})*|\d+|" + "|".join(SMALL_COUNTS) + r") of (?:the |its |their |all )?(\d{1,3}(?:,\d{3})*|\d+|" + "|".join(SMALL_COUNTS) + r")(?= [a-z])", re.I)


def _count(word):
    w = word.lower().replace(",", "")
    return SMALL_COUNTS.get(w) if w in SMALL_COUNTS else (int(w) if w.isdigit() else None)


def hard_quantifier(s, texts, rng):
    """A quantifier turned to its opposite: "all X" -> "no X", "all of the" -> "none of the",
    "none of" -> "all of", "most X" -> "few X". Fixed phrases (at all, after all, all but, the most)
    are left alone. Since 2026-11-23 also a part made the whole: "180 of 202 tasks convert" ->
    "all 202 tasks convert", "nine of ten benchmarks" -> "all ten benchmarks", "32 of the 33 shots" ->
    "all 33 shots", only when the part is smaller than the total (so "all" is false), and not for
    "one of the" (an example, not a count) or a percentage."""
    edits = []
    for m in PART_OF_RE.finditer(s):
        part, total = _count(m.group(1)), _count(m.group(2))
        if part is None or total is None or part >= total or total < 2 or m.group(1).lower() == "one":
            continue
        if re.match(r"\s*(?:%|percent\b|per cent\b)", s[m.end():]):
            continue
        edits.append((m.start(), m.end(), "all " + m.group(2), f"{m.group(1)} of {m.group(2)} -> all {m.group(2)}"))
    for m in re.finditer(r"\b[Aa]ll (?=of\b)", s):
        edits.append((m.start(), m.start() + 3, "none", "all of -> none of"))
    # "All X ..." and "Most X ..." only as the subject at the start of the sentence, where "No X" and
    # "Few X" read naturally ("across all levels" -> "across no levels" would not)
    m = re.match(r"All (?!but\b|over\b)(?=[a-z]+s\b)", s)
    if m:
        edits.append((0, 3, "no", "all -> no"))
    for m in re.finditer(r"\b[Nn]one of\b", s):
        edits.append((m.start(), m.start() + 4, "all", "none of -> all of"))
    for m in re.finditer(r"\b[Mm]ost (?=of the\b)", s):
        if _words(s[:m.start()])[-1:] not in (["the"], ["a"], ["at"]):
            edits.append((m.start(), m.start() + 4, "few", "most of -> few of"))
    m = re.match(r"Most (?=[a-z]+s\b)", s)
    if m and not s[5:].split()[0].endswith("ous"):
        edits.append((0, 4, "few", "most -> few"))
    rng.shuffle(edits)
    for start, end, repl, what in edits:
        if s[start].isupper():
            repl = repl.capitalize()
        new, ne = _apply(s, start, end, repl)
        if not _blocked_before(s, start, k=2) and _contra_ok(s, new, start, ne, texts):
            return new, f"quantifier {what}"
    return None


# not_covered twins keep the sentence's people, places and things but say something
# about them that no passage states. Every content word the edit adds must be absent
# from every passage of the example (so the claim is not accidentally entailed), and
# the sentence must carry no negation (so a strengthening cannot turn into a flip).
MODAL_SHIFTS = [("may", "will"), ("might", "will"), ("is expected to", "has been shown to"), ("are expected to", "have been shown to"),
                ("was expected to", "was shown to"), ("were expected to", "were shown to"), ("was proposed", "was adopted"),
                ("were proposed", "were adopted"), ("has been proposed", "has been adopted"), ("have been proposed", "have been adopted"),
                ("suggests that", "proves that"), ("suggest that", "prove that"), ("suggested that", "proved that"),
                ("is associated with", "causes"), ("are associated with", "cause"), ("was associated with", "caused"),
                ("were associated with", "caused"), ("is linked to", "causes"), ("are linked to", "cause"), ("was linked to", "caused"),
                ("were linked to", "caused"), ("is correlated with", "causes"), ("are correlated with", "cause"),
                ("is designed to", "has been shown to"), ("are designed to", "have been shown to"),
                ("a potential", "a proven"), ("as potential", "as proven"), ("a possible", "a proven")]
SCOPE_SHIFTS = [("in mice", "in humans"), ("in rats", "in humans"), ("in animals", "in humans"), ("in animal models", "in humans"),
                ("in vitro", "in patients"), ("in cell lines", "in patients"), ("in adults", "in children"), ("in children", "in adults"),
                ("in women", "in men"), ("in men", "in women"), ("in Europe", "worldwide"), ("in the United States", "worldwide")]
# Each relation shift applies only when its context word is in the sentence, so "produced by" becomes
# "directed by" for a film and never for a car.
FILM_MUSIC = r"\b(film|movie|album|song|single|series|episode|documentary|play|opera|musical|show|soundtrack|video)s?\b"
MEDICAL = r"\b(patients?|disease|infection|cancer|disorder|symptoms|syndrome|condition|drug|therapy|clinical)\b"
BAND_GROUP = r"\bmember of (the )?([\w-]+ ){0,3}(band|party|group|club|society|team|committee|association|organi[sz]ation|movement|collective|duo|trio)s?\b"
COUNTRIES = ["France", "Germany", "Spain", "Italy", "Portugal", "Poland", "Sweden", "Norway", "Finland", "Denmark", "Austria", "Greece",
             "Ireland", "Belgium", "Iceland", "Switzerland", "Canada", "Mexico", "Brazil", "Argentina", "Chile", "Peru", "Colombia",
             "China", "Japan", "India", "Pakistan", "Indonesia", "Vietnam", "Thailand", "Australia", "Egypt", "Nigeria", "Kenya",
             "Ethiopia", "Turkey", "Iran", "Russia", "Ukraine", "Romania", "Hungary", "Morocco"]
RELATION_SHIFTS = [("directed by", "produced by", FILM_MUSIC), ("produced by", "directed by", FILM_MUSIC),
                   ("written by", "directed by", FILM_MUSIC), ("composed by", "performed by", FILM_MUSIC),
                   ("performed by", "composed by", FILM_MUSIC), ("designed by", "built by", r"\b(building|bridge|church|house|tower|ship|station|hall|stadium|museum)\b"),
                   ("built by", "designed by", r"\b(building|bridge|church|house|tower|ship|station|hall|stadium|museum)\b"),
                   ("founded by", "funded by", None), ("funded by", "founded by", None), ("studied at", "taught at", None),
                   ("taught at", "studied at", None), ("was nominated for", "won", None), ("were nominated for", "won", None),
                   ("member of", "founder of", BAND_GROUP), ("treats", "prevents", MEDICAL), ("reduces", "eliminates", None),
                   ("detects", "predicts", None), ("detect", "predict", None)]
# Added clauses only go on sentences that report a finding (research) or an event (everything else),
# so the clause reads as a plausible extra detail rather than as noise a model could spot by its oddness.
# Each pool is drawn in a seeded random order and the first clause whose content words are absent from every
# passage is used, so a wider pool means fewer sentences refused and fewer repeats of one string: with the four
# general and three research clauses of hard-v2 the 676 added_clause rows of the 5 December 2026 build used six
# strings, the commonest 165 times, a shortcut a model can learn as "this ending means not covered". The cause
# clauses ("after an engine failure") answer the near-miss gold lines that add a cause the passage never gives.
ADDONS_RESEARCH = [", a result later replicated in a second independent cohort", ", according to a later independent review",
                   ", a finding that held in every subgroup analysed", ", with the effect strongest among older participants",
                   ", although the authors caution that the sample was small", ", a pattern that disappeared after adjusting for income",
                   ", an effect confirmed in a follow-up trial two years later", ", with no difference between male and female participants",
                   ", which the authors attribute to a change in diet", ", a result the funding agency has since disputed"]
ADDONS_GENERAL = [", according to a later independent review", " despite strong public opposition", " after years of delays",
                  " with support from the national government", " after a lengthy legal dispute", " following a public referendum",
                  " at a ceremony attended by foreign dignitaries", " as part of a wider programme of reforms",
                  " under a scheme funded by private donors", ", the first of its kind in the country", " in response to a court ruling",
                  " after a fire destroyed its predecessor", " because of an engine failure", " to replace an earlier wooden structure",
                  " following a merger with its main rival", " after the original architect resigned"]
FINDING_RE = re.compile(r"\b(found|find|finds|showed|shows|show|demonstrated|demonstrates|revealed|reveals|observed|improved|improves|reduced|reduces|increased|increases|achieved|achieves|outperformed|outperforms|associated)\b")
EVENT_RE = re.compile(r"\b(founded|opened|built|released|elected|formed|established|published|launched|signed|appointed|completed|introduced|created|began|premiered|inaugurated|constructed|acquired)\b")
RESEARCH_SOURCES = {"arxiv", "pubmed"}


def _nc_ok(s, new, added, texts):
    """A not_covered edit counts only when it changed the sentence, the new claim is in no passage,
    and every content word it added (there must be one) is absent from all passages."""
    words = [w for w in content_words(added) if len(w) >= 4]
    return new != s and bool(words) and not _in_any(new, texts) and all(_absent(w, texts) for w in words)


def _phrase_edits(s, table, rng):
    out = [(m.start(), m.end(), dst, src) for src, dst in table for m in re.finditer(r"\b" + re.escape(src) + r"\b", s)]
    rng.shuffle(out)
    return out


def hard_modal_shift(s, texts, rng):
    """A hedge, plan or correlation stated as certain, done or causal: "may reduce" -> "will reduce",
    "is associated with" -> "causes", "was proposed" -> "was adopted", "suggests that" -> "proves that".
    The passage says less than the claim, so it does not cover it."""
    if _negated(s):
        return None
    for start, end, dst, src in _phrase_edits(s, MODAL_SHIFTS, rng):
        if _in_quote(s, start, end):
            continue
        new, _ = _apply(s, start, end, dst)
        if dst == "will":
            nxt = s[end:].split()[:1]
            # "may" as a modal: lower case, after the subject, before a bare verb
            if start > 0 and nxt and re.fullmatch(r"[a-z]+", nxt[0]) and new != s and not _in_any(new, texts) and _absent("will", texts):
                return new, f"modal {src} -> {dst}"
        elif _nc_ok(s, new, dst, texts):
            return new, f"modal {src} -> {dst}"
    return None


# The hedges of encyclopedic prose (Wikipedia, Wikinews), as opposed to MODAL_SHIFTS' research
# register: an adverb or an attribution that says the writer does not vouch for the fact.
# Dropping it turns "Reputedly, she was the model for Diana Scott" into "She was the model for
# Diana Scott", which the passage does not establish: not_covered, never contradicted. Added on
# 2026-11-18 after eval3's modal_shift pattern stayed the weakest at 0.667 in v24 and the gold
# set kept needing hand-written hedge examples (gold-2026-11-17 and -18).
HEDGE_ADVERBS = ["reputedly", "allegedly", "reportedly", "supposedly", "purportedly", "apparently", "presumably", "possibly",
                 "probably", "arguably", "seemingly", "ostensibly"]
HEDGE_LEADS = ["according to legend", "according to tradition", "according to some sources", "according to some accounts",
               "according to local tradition", "by some accounts", "legend has it that", "tradition holds that", "it is said that",
               "it is believed that", "it is thought that", "it is claimed that"]
# (pattern, replacement): a hedged verb group and the plain one it stands in for
HEDGE_WORDS = r"(?:said|believed|thought|reputed|claimed|rumou?red|supposed|alleged)"
# "allegedly" in a news sentence usually hedges an accusation; dropping it would state a named person's guilt
# as fact, so sentences about violent crime are left alone whatever the label would be.
CRIME_RE = re.compile(r"\b(kill(?:ed|ing)?|murder\w*|slit|stabb\w*|shot|shoot\w*|rap(?:e|ed|ing)|assault\w*|abus\w*|molest\w*|strangl\w*|beat(?:en|ing)?|attack(?:ed|ing)?)\b", re.I)
HEDGE_VERBS = [(r"\b(is|are|was|were) " + HEDGE_WORDS + r" to be\b", r"\1"),
               (r"\bis " + HEDGE_WORDS + r" to have been\b", "was"), (r"\bare " + HEDGE_WORDS + r" to have been\b", "were"),
               (r"\b(?:was|were) " + HEDGE_WORDS + r" to have been\b", "had been"),
               (r"\b(?:is|are) " + HEDGE_WORDS + r" to have ([a-z]+ed)\b", r"\1"),
               (r"\b(?:may|might|could) have been\b", "was"), (r"\b(?:may|might) have ([a-z]+ed)\b", r"\1"),
               # 2026-11-22: the hedges of a conclusion ("appears to be clinically applicable", "seems to be the oldest",
               # "is likely to be"), which abstracts and articles both use; gold-2026-11-22 needed one by hand
               (r"\b(?:appears|seems) to be\b", "is"), (r"\b(?:appear|seem) to be\b", "are"), (r"\b(?:appeared|seemed) to be\b", "was"),
               (r"\b(?:appears|seems) to have been\b", "was"), (r"\b(?:appear|seem) to have been\b", "were"),
               (r"\b(is|are|was|were) likely to be\b", r"\1"), (r"\b(?:is|are) likely to have been\b", "was")]


def hard_hedge_drop(s, texts, rng):
    """An encyclopedic hedge removed, so the claim states as fact what the passage only reports as
    reputed, alleged, believed or possible: "Reputedly, she was the model" -> "She was the model",
    "is believed to have been built in 1847" -> "was built in 1847", "may have been born in Leeds" ->
    "was born in Leeds". Refused inside a quotation, when the sentence is negated (a dropped hedge
    next to a negation does not reliably weaken it), when more than one hedge is present (dropping one
    leaves the claim hedged), when a passage states the plain sentence anyway, and in a sentence about
    violent crime (an "allegedly" dropped there states a named person's guilt as fact)."""
    if _negated(s) or CRIME_RE.search(s):
        return None
    hits = []
    for w in HEDGE_ADVERBS:
        for m in re.finditer(r"(^|, |\s)(" + w + r")(, |\s|(?=[.;:,])|$)", s, re.I):
            hits.append(("adverb", m, w))
    for lead in HEDGE_LEADS:
        for m in re.finditer(r"^" + re.escape(lead) + r",? ", s, re.I):
            hits.append(("lead", m, lead))
    for pat, repl in HEDGE_VERBS:
        for m in re.finditer(pat, s):
            hits.append(("verb", m, m.group(0), m.expand(repl)))
    if len(hits) != 1:
        return None  # none, or more than one hedge
    consumed = set(_words(hits[0][1].group(0)))  # the words the drop itself takes out ("likely" in "is likely to be")
    other_hedges = [w for w in _words(s) if w in HEDGES and w not in HEDGE_ADVERBS and w not in ("may", "might", "could") and w not in consumed]
    if other_hedges:
        return None  # a hedge of another kind the drop would leave in place
    kind, m = hits[0][0], hits[0][1]
    if _in_quote(s, m.start(), m.end()):
        return None
    if kind == "adverb":
        left, right = m.group(1), m.group(3)
        if m.start() == 0:
            new = s[m.end():]
        else:
            joiner = (", " if left == " " else " ") if right.startswith(",") else (" " if right.strip(" ") == "" and right else "")
            new = s[:m.start()] + joiner + s[m.end():]
    elif kind == "lead":
        new = s[m.end():]
    else:
        new = s[:m.start()] + hits[0][3] + s[m.end():]
    new = re.sub(r"\s+", " ", new).strip()
    new = re.sub(r"\s+([,.;:])", r"\1", new)
    if not new or new == s:
        return None
    new = new[0].upper() + new[1:]
    # the plain sentence is a substring of the hedged one when the hedge led it, so the check
    # for a passage that states it anyway looks at the texts with the hedged sentence taken out
    if len(_words(new)) < 5 or _in_any(new, [t.replace(s, " ") for t in texts]):
        return None
    return new, f"hedge dropped: {hits[0][2]}"


def hard_scope_shift(s, texts, rng):
    """The finding carried to a group or place the passage never mentions: "in mice" -> "in humans",
    "in adults" -> "in children", "in France" -> "in France and Japan" (the added country is in no passage)."""
    if _negated(s):
        return None
    edits = _phrase_edits(s, SCOPE_SHIFTS, rng)
    for m in re.finditer(r"\b(in|across|throughout) (" + "|".join(COUNTRIES) + r")\b(?![\u2019'])(?! [A-Z])", s):
        absent = [c for c in COUNTRIES if c != m.group(2) and _absent(c, texts)]
        if absent:
            edits.append((m.start(2), m.end(2), f"{m.group(2)} and {rng.choice(absent)}", m.group(2)))
    for start, end, dst, src in edits:
        prev, after = _words(s[:start])[-2:], s[end:]
        if "only" in prev or "exclusively" in prev or _in_quote(s, start, end):
            continue
        if re.match(r" [A-Z\d]", after) or (" and " in dst and re.match(r" (and|or)\b", after)):
            continue
        if dst == "worldwide" and not re.match(r"[.;]|$|, [a-z]| (where|since|for|by|until|from)\b", after):
            continue  # "in the United States Army", "in Australia and New Zealand": the place is part of something longer
        new, _ = _apply(s, start, end, dst)
        if _nc_ok(s, new, dst[len(src):] if dst.startswith(src) else dst, texts):
            return new, f"scope {src} -> {dst}"
    return None


def hard_relation_shift(s, texts, rng):
    """The same people and things in a different relation that the passage neither states nor rules
    out: "directed by" -> "produced by", "studied at" -> "taught at", "was nominated for" -> "won",
    "treats" -> "prevents"."""
    if _negated(s):
        return None
    ctxs = {src: ctx for src, dst, ctx in RELATION_SHIFTS}
    for start, end, dst, src in _phrase_edits(s, [(a, b) for a, b, _ in RELATION_SHIFTS], rng):
        ctx = ctxs[src]
        # the context word must sit right before the phrase ("a 1958 film directed by"); for "member of"
        # and "treats" it may be anywhere in the sentence ("treats X as Y" is never a treatment)
        near = s if src in ("member of", "treats") else " ".join(s[:start].split()[-4:])
        if _in_quote(s, start, end) or (ctx and not re.search(ctx, near, re.I)) or (src == "treats" and re.search(r"\bas\b", s[end:])):
            continue
        new, _ = _apply(s, start, end, dst)
        if _nc_ok(s, new, dst, texts):
            return new, f"relation {src} -> {dst}"
    return None


def hard_added_clause(s, texts, rng, source=""):
    """The true sentence plus a qualifier or clause no passage supports ("..., according to a later
    independent review", "... in a randomized controlled trial"). The first part is covered, the
    added part is not, so the whole claim is not_covered."""
    if not re.search(r"[A-Za-z0-9)]\.$", s) or len(s) > 240 or _negated(s) or _quote_spans(s):
        return None
    pool = ADDONS_RESEARCH if source in RESEARCH_SOURCES else ADDONS_GENERAL
    if not (FINDING_RE if source in RESEARCH_SOURCES else EVENT_RE).search(s):
        return None
    for add in rng.sample(pool, len(pool)):
        new = s[:-1] + add + "."
        if _nc_ok(s, new, add, texts):
            return new, "added:" + add.lstrip(", ")
    return None


CONTRA_GENERATORS = ["antonym_flip", "order_swap", "negation", "value_shift", "entity_swap", "quantifier"]
NC_GENERATORS = ["modal_shift", "scope_shift", "relation_shift", "added_clause", "hedge_drop"]
HARD_RATIONALE = {
    "antonym_flip": "The passage says the opposite ({}).",
    "order_swap": "The passage gives the same values or names the other way round ({}).",
    "negation": "The passage states the reverse of the claim ({}).",
    "value_shift": "The passage gives a different value ({}).",
    "entity_swap": "The passage gives a different one, though both appear in it ({}).",
    "quantifier": "The passage gives the opposite quantity ({}).",
    "modal_shift": "The passage states this only as possible, planned or associated; the claim states it as certain, done or causal.",
    "scope_shift": "The passage is about a different group or place; it says nothing about the one in the claim.",
    "relation_shift": "The passage names the same people and things but does not state this relation between them.",
    "added_clause": "The passage supports the first part of the claim, but nothing in it supports the added part.",
    "hedge_drop": "The passage reports this only as reputed, alleged, believed or possible; the claim states it as fact, which the passage does not establish.",
}


def run_hard_generator(name, s, own_text, texts, rng, source=""):
    """One named hard generator on sentence s: (new_claim, what_changed) or None."""
    if name == "entity_swap":
        return hard_entity_swap(s, own_text, texts, rng)
    if name == "added_clause":
        return hard_added_clause(s, texts, rng, source)
    return globals()["hard_" + name](s, texts, rng)


def hard_examples_for_atom(a, sents, distractors, rng, taken=()):
    """The contrastive set for one atom: a sentence s as supported, plus up to one contradicted and
    one not_covered twin of s, all over the same passages (the atom and its distractors, in one
    shuffled order). Sentences already used as a supported claim are tried last. Contradicted twins
    quote s, an exact substring of the atom's passage; not_covered twins carry no evidence. Returns []
    when no rule applies cleanly."""
    own = passage(a)
    if not own["text"]:
        return []
    ps = [own] + [passage(o) for o in distractors]
    rng.shuffle(ps)
    texts = [p["text"] for p in ps]
    cands = [x for x in sents if x in own["text"] and _english(x)]
    rng.shuffle(cands)
    cands.sort(key=lambda x: x in taken)
    best = None
    for s in cands:
        got = []
        for family in (CONTRA_GENERATORS, NC_GENERATORS):
            if family is CONTRA_GENERATORS and UNASSERTED_RE.search(s):
                continue
            for name in rng.sample(family, len(family)):
                r = run_hard_generator(name, s, own["text"], texts, rng, a.get("source") or "")
                if r:
                    got.append((name, r))
                    break
        if got and (best is None or len(got) > len(best[1])):
            best = (s, got)
        if len(got) == 2:
            break
    if not best:
        return []
    s, got = best
    base = {"passages": ps, "atom_id": a["id"], "pair": f"{a['id']}:{HARD_NEGATIVES_VERSION}", "generator": HARD_NEGATIVES_VERSION}
    out = [dict(base, claim=s, label="supported", evidence=[{"passage": own["id"], "quote": s}],
                rationale="The passage states the claim directly.", kind="hard_twin_supported")]
    for name, (new, what) in got:
        if name in CONTRA_GENERATORS:
            out.append(dict(base, claim=new, label="contradicted", evidence=[{"passage": own["id"], "quote": s}],
                            rationale=HARD_RATIONALE[name].format(what), kind="hard_" + name, edit=what))
        else:
            out.append(dict(base, claim=new, label="not_covered", evidence=[], rationale=HARD_RATIONALE[name], kind="hard_" + name, edit=what))
    return out


def add_hard_negatives(train, atoms, eval_share, seed=7):
    """Insert the hard-v1 contrastive sets into train (in place) and return them. Train atoms only,
    and distractor passages from train atoms only. Each atom draws from a generator seeded by its id;
    insertion positions come from their own generator (seed + 5). Nothing here draws from build()'s
    generators, so the frozen eval split, eval2 and the order of the existing train examples stay put."""
    usable = [a for a in atoms if sentences(a.get("summary") or a.get("content") or "")]
    pool = [a for a in usable if stable_split(a["id"], eval_share) == "train"]
    taken = {}
    for ex in train:
        if ex.get("label") == "supported":
            taken.setdefault(ex.get("atom_id"), set()).add(ex["claim"])
    hard, seen = [], set()
    for i, a in enumerate(pool):
        if len(pool) < 3:
            break
        if a["id"] in seen:
            continue  # an atom listed twice (the snapshot has a few) gives one contrastive set, not two copies
        seen.add(a["id"])
        rng = random.Random(f"{seed}:{HARD_NEGATIVES_VERSION}:{a['id']}")
        picks = rng.sample(range(len(pool) - 1), 2)
        distractors = [pool[j if j < i else j + 1] for j in picks]
        sents = sentences(a.get("summary") or a.get("content") or "")
        hard.extend(hard_examples_for_atom(a, sents, distractors, rng, taken.get(a["id"], set())))
    ins = random.Random(seed + 5)
    for ex in hard:
        train.insert(ins.randrange(len(train) + 1), ex)
    return hard


def compose_contra(s, texts, rng):
    """A hard-v1 contradiction of sentence s (the first rule that applies cleanly), for compose.py. None when no rule applies."""
    if UNASSERTED_RE.search(s) or not _english(s):
        return None
    for name in rng.sample(CONTRA_GENERATORS, len(CONTRA_GENERATORS)):
        r = run_hard_generator(name, s, next((t for t in texts if s in t), ""), texts, rng)
        if r:
            return r
    return None


def add_composed_train(train, atoms, eval_share, seed=7):
    """compose-v2 (zeus/compose.py): two-passage claims, century and decade paraphrases, train atoms only."""
    import compose
    return compose.add_composed(train, atoms, eval_share, compose_contra, seed)


def add_longdoc_train(train, atoms, eval_share, seed=7):
    """longdoc-v1 (zeus/longdoc.py): claims inside long documents of several atoms, train atoms only."""
    import longdoc
    return longdoc.add_longdoc(train, atoms, eval_share, compose_contra, seed)


def drop_malformed_name_edits(rows):
    """The train rows without the rule-made name contradictions that are not a name swap (quality.malformed_name_edit:
    a title put in where a name was, or a sentence opener taken out), and the count dropped by reason. Train only:
    the frozen eval files keep theirs, and eval.score_by_edit scores them apart as "name_malformed" instead. Added
    on 2026-11-23, when 2,215 of the 2,923 name edits in train turned out to be such claims ("Utah Man pleads guilty
    in wife's death a decision model catch these risks at runtime?" labelled contradicted)."""
    kept, by_reason = [], {}
    for ex in rows:
        # rules-v1 rows only (they carry no "generator"): hard-v2's entity swap writes the same rationale over a
        # type-matched swap, and its rows are its own generator's to judge
        rule_made = ex.get("label") == "contradicted" and not ex.get("generator")
        reasons = quality.malformed_name_edit(ex.get("rationale", ""), [p.get("text", "") for p in ex.get("passages", [])]) if rule_made else None
        if reasons:
            for r in reasons:
                by_reason[r] = by_reason.get(r, 0) + 1
            continue
        kept.append(ex)
    return kept, len(rows) - len(kept), dict(sorted(by_reason.items()))


MARK_EDIT_RE = re.compile(r"^(?:number|year) ([^\s)]+) -> ([^\s)]+)")


def mark_edit(claim, quote, rationale):
    """True when a rule-made number or year contradiction edited a figure inside square brackets: the claim with
    that bracketed figure put back equals the sentence it was made from (quote: the first 160 characters of it).
    "memory dynamics [14] achieves" to "[18]" is a changed citation, not a changed fact."""
    m = MARK_EDIT_RE.search(rationale.replace("The passage gives a different value (", ""))
    if not m:
        return False
    old, new = m.group(1), m.group(2)
    for b in BRACKETED_RE.finditer(claim):
        span = b.group(0)
        if new not in span:
            continue
        back = claim[:b.start()] + span.replace(new, old, 1) + claim[b.end():]
        if back[:len(quote)] == quote:
            return True
    return False


def drop_mark_edits(rows):
    """The train rows without the rule-made contradictions whose only edit is a figure in square brackets (mark_edit),
    and the count. Train only, like drop_malformed_name_edits: the frozen eval files keep theirs. Added 2026-12-14,
    when three train rows taught "[14]" against "[18]" as a contradiction."""
    kept, dropped = [], 0
    for ex in rows:
        ev = ex.get("evidence") or []
        quote = ev[0].get("quote", "") if ev and isinstance(ev[0], dict) else ""
        if ex.get("label") == "contradicted" and not ex.get("generator") and mark_edit(ex.get("claim", ""), quote, ex.get("rationale", "")):
            dropped += 1
            continue
        kept.append(ex)
    return kept, dropped


# Project Gutenberg's catalogue summaries end with this note (the marc520 field gutendex and the RDF record both
# carry); it is stored as the last words of the atom and so of its last sentence, which SENT_RE never splits off
# because the note opens with a bracket, not a capital. A passage cut at 600 or 900 characters can end inside it.
SOURCE_NOTICE = "(This is an automatically generated summary.)"
SOURCE_NOTICE_RE = re.compile(r"\s*\(This is an automatically generated summary\.\)")
# The negation rule applied to the note itself gives a "contradiction" whose only edit is in the note.
SOURCE_NOTICE_EDITED_RE = re.compile(r"\(This is not an automatically generated summ")


def _without_trailing_notice(text):
    """`text` without the note, or a cut-off start of it, at its end; unchanged when it does not end so."""
    at = text.rfind("(This")
    if at < 0:
        return text
    tail = text[at:].rstrip()
    if tail and SOURCE_NOTICE.startswith(tail):
        return text[:at].rstrip()
    return text


def strip_source_notices(rows):
    """The train rows with the Gutenberg source notice taken out of claims and evidence quotes, and the counts.
    A claim is a sentence someone might assert, and nobody asserts "(This is an automatically generated summary.)";
    an evidence quote that ends with it quotes the catalogue's note as if it were part of the fact. Passages keep
    the note, because the live Commons serves it and Zeus must read past it there. Train only: the frozen eval
    files keep theirs so their scores stay comparable (on 2026-12-01, 170 train claims and 67 quotes carried it or a
    cut-off start of it, against 3 claims in eval.jsonl, 6 in eval2 and 3 in eval3). A quote with the note in its middle is left alone,
    since it must stay an exact substring of its passage. Dropped: a claim that is nothing but the note, and a
    rule-made contradiction whose edit is in the note ("This is not an automatically generated summary", 17 rows
    on 2026-12-01), which taught a contradiction that is not about the book."""
    kept, claims, quotes, dropped, edited = [], 0, 0, 0, 0
    for ex in rows:
        claim = ex.get("claim", "")
        if SOURCE_NOTICE_EDITED_RE.search(claim):
            edited += 1
            continue
        cleaned = _without_trailing_notice(re.sub(r"\s+", " ", SOURCE_NOTICE_RE.sub("", claim)).strip())
        if cleaned != claim:
            if not cleaned:
                dropped += 1
                continue
            ex = dict(ex, claim=cleaned)
            claims += 1
        evidence, changed = [], False
        for q in ex.get("evidence") or []:
            quote = q.get("quote", "") if isinstance(q, dict) else ""
            cut = _without_trailing_notice(quote)
            if cut != quote and cut:
                evidence.append(dict(q, quote=cut))
                quotes += 1
                changed = True
            else:
                evidence.append(q)
        if changed:
            ex = dict(ex, evidence=evidence)
        kept.append(ex)
    return kept, {"claims": claims, "quotes": quotes, "dropped": dropped, "dropped_edited_notice": edited}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--supabase-url", default=os.environ.get("SUPABASE_URL", "https://bfldflbkebyapfagsxnr.supabase.co"))
    ap.add_argument("--anon-key", default=os.environ.get("SUPABASE_ANON_KEY"))
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "data"))
    ap.add_argument("--max-atoms", type=int, default=7000)
    ap.add_argument("--cap-mode", choices=CAP_MODES, default="oldest",
                    help="which usable atoms the cap keeps once the Commons is larger than --max-atoms: the oldest (default; what every measured version was built on), the newest, or a stable hash sample of the whole Commons (see cap_usable)")
    ap.add_argument("--eval-share", type=float, default=0.1)
    ap.add_argument("--no-near-miss", action="store_true", help="leave out the near-miss not_covered examples (train only)")
    ap.add_argument("--no-hard-negatives", action="store_true", help=f"leave out the {HARD_NEGATIVES_VERSION} contrastive train negatives (train only; eval is never affected)")
    ap.add_argument("--no-compose", action="store_true", help="leave out the compose-v2 train examples (two-passage claims, century and decade paraphrases; train only)")
    ap.add_argument("--no-longdoc", action="store_true", help="leave out the longdoc-v1 train examples (claims inside long documents; train only)")
    ap.add_argument("--no-restate", action="store_true", help="leave out the restate-v1 train examples (supported claims restated in other words; train only)")
    ap.add_argument("--no-bound", action="store_true", help="leave out the bound-v1 train examples (a number of a sentence bounded, once true and once false; train only)")
    ap.add_argument("--keep-malformed-names", action="store_true", help="keep the rule-made name contradictions that are not a name swap in train (dropped since 2026-11-23; see drop_malformed_name_edits)")
    ap.add_argument("--snapshot", nargs="?", const=SNAPSHOT_URL, metavar="PATH_OR_URL",
                    help=f"build offline from the snapshot branch's commons.json (a local copy or a URL) instead of the live Commons; with no value, download {SNAPSHOT_URL}")
    args = ap.parse_args()
    # With the public anon key, read through PostgREST; without it, through the keyless export;
    # with --snapshot, from the offline file or its published copy (the workflow's fallback when the export is down).
    # The live reads stop paging once they hold the cap in usable atoms, which is right for the oldest-first cap
    # only; the other modes need the whole Commons before they can choose.
    fetch_cap = args.max_atoms if args.cap_mode == "oldest" else sys.maxsize
    if args.snapshot:
        atoms = atoms_from_snapshot(load_snapshot(args.snapshot))
    elif args.anon_key:
        atoms = fetch_atoms(args.supabase_url, args.anon_key, fetch_cap)
    else:
        atoms = fetch_atoms_keyless(f"{args.supabase_url}/functions/v1/olo-query", fetch_cap)
    # The same quality rules the ingester applies (zeus/quality.py): each id once, no stubs, no Wikidata
    # categories or templates. Applied before any split, so a junk atom is neither a claim nor a passage,
    # and before the cap, so a junk atom does not take a slot from a real one (cap_usable).
    atoms, dropped, atoms_read = cap_usable(atoms, args.max_atoms, args.cap_mode)
    data = build(atoms, args.eval_share, near_miss=not args.no_near_miss)
    hard = [] if args.no_hard_negatives else add_hard_negatives(data["train"], atoms, args.eval_share)
    composed = [] if args.no_compose else add_composed_train(data["train"], atoms, args.eval_share)
    longdocs = [] if args.no_longdoc else add_longdoc_train(data["train"], atoms, args.eval_share)
    import restate
    restated = [] if args.no_restate else restate.add_restated(data["train"])
    import bound
    bounded = [] if args.no_bound else bound.add_bounded(data["train"], atoms, args.eval_share)
    data["eval2"] = build_eval2(atoms, args.eval_share)
    name_dropped, name_reasons = 0, {}
    if not args.keep_malformed_names:
        data["train"], name_dropped, name_reasons = drop_malformed_name_edits(data["train"])
    data["train"], notice_counts = strip_source_notices(data["train"])
    data["train"], mark_dropped = drop_mark_edits(data["train"])
    os.makedirs(args.out, exist_ok=True)
    for split in ("train", "eval", "eval2"):
        with open(os.path.join(args.out, f"{split}.jsonl"), "w") as f:
            for ex in data[split]:
                f.write(json.dumps(ex, ensure_ascii=False) + "\n")
    # eval3: its own module and generator, over the eval atoms only (see zeus/eval3.py and DATA_CARD.md).
    import eval3
    ev3 = eval3.build_eval3(atoms, args.eval_share)
    with open(os.path.join(args.out, "eval3.jsonl"), "w", encoding="utf-8") as f:
        f.write(eval3.dumps(ev3))
    with open(os.path.join(args.out, "eval3.manifest.json"), "w") as f:
        json.dump(eval3.manifest(ev3, args.eval_share, "snapshot" if args.snapshot else "live"), f, indent=2)
    gold_files, n_gold = count_gold(os.path.join(args.out, "gold"))
    imported_files, n_imported = count_gold(os.path.join(args.out, "imported"), skip_eval=True)
    by_label = {l: sum(1 for ex in data["train"] if ex["label"] == l) for l in ("supported", "contradicted", "not_covered")}
    meta = {"built_at": datetime.now(timezone.utc).isoformat(), "atoms": len(atoms), "atoms_read": atoms_read, "atoms_dropped": dropped, "train": len(data["train"]), "eval": len(data["eval"]), "eval2": len(data["eval2"]),
            "eval3": len(ev3), "eval3_version": eval3.EVAL3_VERSION,
            "gold_files": gold_files, "gold": n_gold, "imported_files": imported_files, "imported": n_imported,
            "train_total": len(data["train"]) + n_gold + n_imported, "train_by_label": by_label,
            "train_near_miss": sum(1 for ex in data["train"] if ex.get("kind") == "near_miss"),
            "from": "snapshot" if args.snapshot else "live", "cap_mode": args.cap_mode, "max_atoms": args.max_atoms}
    # which generators made the train split, so a training run can say what it trained on
    meta["train_generators"] = ["rules-v1"] + ([] if args.no_hard_negatives else [HARD_NEGATIVES_VERSION])
    import compose
    meta["train_generators"] = meta["train_generators"] + ([] if args.no_compose else [compose.COMPOSE_VERSION])
    import longdoc
    meta["train_generators"] = meta["train_generators"] + ([] if args.no_longdoc else [longdoc.LONGDOC_VERSION])
    meta["train_generators"] = meta["train_generators"] + ([] if args.no_restate else [restate.RESTATE_VERSION])
    meta["train_generators"] = meta["train_generators"] + ([] if args.no_bound else [bound.BOUND_VERSION])
    meta["train_bounded_by_kind"] = {k: sum(1 for ex in bounded if ex["kind"] == k) for k in sorted({ex["kind"] for ex in bounded})}
    meta["train_restated_by_kind"] = {k: sum(1 for ex in restated if ex["kind"] == k) for k in sorted({ex["kind"] for ex in restated})}
    meta["train_filters"] = ([] if args.keep_malformed_names else ["name-check-v1"]) + ["notice-v1", "marks-v1"]
    meta["train_dropped_malformed_name"] = {"rows": name_dropped, "by_reason": name_reasons}
    meta["train_dropped_mark_edit"] = mark_dropped
    meta["train_notice_stripped"] = notice_counts
    meta["train_hard_by_kind"] = {k: sum(1 for ex in hard if ex["kind"] == k) for k in sorted({ex["kind"] for ex in hard})}
    meta["train_composed_by_kind"] = {k: sum(1 for ex in composed if ex["kind"] == k) for k in sorted({ex["kind"] for ex in composed})}
    meta["train_longdoc_by_kind"] = {k: sum(1 for ex in longdocs if ex["kind"] == k) for k in sorted({ex["kind"] for ex in longdocs})}
    with open(os.path.join(args.out, "meta.json"), "w") as f:
        json.dump(meta, f, indent=2)
    print(json.dumps(meta))


if __name__ == "__main__":
    main()
