"""Atom quality rules shared with the ingester, so Zeus trains on the same Commons the ingester would keep.

Three rules, ported line for line from functions/olo-ingest/text.ts (isStub, with isLinkNotice, isRightsNotice,
isCatalogueRecord, isShelfMark and withoutPhysicalDescription) and
functions/olo-ingest/sources.ts (wikidataHousekeeping); tests/text_test.ts and
zeus/tests/test_quality.py hold the same examples so the two stay in step.

Why here as well: the Commons stored stubs before the ingester had the gate
(a third of the archive_org atoms on 2026-11-03: "new book new book", "Author:
X Author: X") and Wikidata categories and templates ("Category:Buildings in
Trapani: Wikimedia category"). Until sql/010 has removed them, and in any older
snapshot, build_dataset.py would turn 104 of them into claims and passages
("conway game bots murder conway game bots murder" as a supported claim).
usable_atoms() drops them, and drops an atom id seen twice (the keyless export
repeated the last atom of every page before export.ts kept the cursor's
microseconds), before any split is made.
"""
import re

WORD_RE = re.compile(r"[^\W\d_]{2,}")

STUB_MIN_DISTINCT = 6       # fewer different words than this is a label, not a description
STUB_REPEAT_DISTINCT = 12   # below this many different words, a text made mostly of repeats is a stub...
STUB_REPEAT_RATIO = 0.4     # ...when fewer than this share of its words are distinct
STUB_MIN_REST = 40          # characters the body must still have once the title and the authors are taken out
STUB_LINK_REST = 160        # characters a body holding a link, an email address or a domain must have once those are taken out

# Links, email addresses and bare domains, the parts of a body that point elsewhere (LINK_RE in text.ts).
LINK_RE = re.compile(r"https?://\S+|www\.\S+|[A-Za-z0-9_.+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+|\b[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*\.(?:com|org|net|info|ir|io|co|edu|gov|me|tk|ru|de|uk)\b(?:/\S*)?")

# An email address anywhere in a text (EMAIL_RE in text.ts).
EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}")

RIGHTS_MAX_WORDS = 60   # a body with more words than this says something beyond its legal standing

# The words of a sentence about an item's legal standing or the origin of its record, not about the item (RIGHTS_RE in text.ts).
RIGHTS_RE = re.compile(r"\b(?:public domain|copyright(?:ed)?|all rights reserved|no known (?:copyright )?restrictions|metadata|crossref|source url|full record)\b", re.I)

CATALOGUE_MIN_LABELS = 3            # a body with fewer "Label: value" fields than this is read as prose
CATALOGUE_MAX_WORDS_PER_LABEL = 5   # ...and one with more words than this per field is prose with headings (a structured abstract)

# "Label: " fields: a capitalised word, up to three more words, a colon and a space (LABEL_RE in text.ts).
LABEL_RE = re.compile(r"(?:^|\s)(?:[A-Z][\w'\u2019.-]*(?: (?:[a-z]+|[A-Z][\w'\u2019.-]*)){0,3}): (?=\S)")

SHELF_MIN_SEGMENTS = 5            # a body divided into fewer parts than this is read as prose
SHELF_MAX_WORDS_PER_SEGMENT = 4   # ...and one with a part longer than this holds a sentence, not a shelf mark

# Separators between the parts of a shelf mark or a path: a spaced dash of any length, a bar, a slash, a chevron or a double colon (SEGMENT_RE in text.ts).
SEGMENT_RE = re.compile(r"\s(?:[\u2013\u2014-]|\||/|>|\u00bb|::)\s")

# A library catalogue's physical description at the start of a body ("ix, 203 pages : 24 cm") and its standard notes (PHYSICAL_RE and CATALOGUE_NOTES_RE in text.ts).
FILE_MAX_WORDS_PER_TAG = 6   # a part between commas longer than this is a phrase, not a collection tag

# A quoted run of at least three characters standing on its own (QUOTED_RE in text.ts): opened at the start or after a
# space, a comma or a bracket, closed before the end or a space, a comma or a stop, so an apostrophe inside a word opens nothing.
QUOTED_RE = re.compile(r"(?:^|(?<=[\s,;:(]))(?:'[^']{3,}?'|\"[^\"]{3,}?\"|\u2018[^\u2019]{3,}?\u2019|\u201c[^\u201d]{3,}?\u201d)(?=$|[\s,;:.)])")
FILENAME_RE = re.compile(r"\bfile ?name\s*:", re.I)
SENTENCE_END_RE = re.compile(r"[.!?](?:\s|$)")

# An item record: a scanned object described as an object (DIMENSIONS_RE, WEIGHT_RE, COPYRIGHT_STATUS_RE, DEDICATION_RE and
# ETEXT_CREDIT_RE in text.ts). A measurement with a unit and the side it measures; the object's weight; the copyright status
# of an American item ("No copyright notice evident", "Rule 5 of the United States Copyright Statutes"); an uploader placing
# their own work in the public domain; the digitiser's credit ("Etext created by ...").
DIMENSIONS_RE = re.compile(r"\bdimensions?\b(?:[^.;]|\.\d){0,80}\b(?:width|height|length|diameter|thickness)\b|\d\s*(?:\"|''|\u201d|inch(?:es)?|in\.|millimet(?:er|re)s?|mm|cm)\s*(?:in\s+)?(?:width|height|length|diameter|thickness)\b", re.I)
WEIGHT_RE = re.compile(r"\b(?:weight|weighs|weighing)\b(?:[^.;]|\.\d){0,40}\b(?:grams?|g|ounces?|oz|kilograms?|kg|pounds?|lbs?)\b", re.I)
COPYRIGHT_STATUS_RE = re.compile(r"\bno copyright (?:notice|registration)(?: or (?:notice|registration))?\b[^.;,]{0,20}\b(?:evident|found|filed|on file|appears|appeared|located)\b|\brule 5 of the (?:united states|u\.?s\.?) copyright\b", re.I)
DEDICATION_RE = re.compile(r"\b(?:created|digiti[sz]ed|scanned|written|photographed|uploaded|e[- ]?text created) by [A-Z][\w.'\u2019-]+(?: [A-Z][\w.'\u2019-]+){1,3}\b[^.]{0,40}\b(?:and (?:is|are|was|released|placed|dedicated)|released)\b[^.]{0,60}\bpublic domain\b|\breleased (?:into|to|in) the public domain by [A-Z][\w.'\u2019-]+(?: [A-Z][\w.'\u2019-]+){1,3}\b", re.I)
ETEXT_CREDIT_RE = re.compile(r"\be[- ]?text created by [A-Z]", re.I)

# A mirrored library record: the field headers of a Library of Congress item page as a mirror copies them into the
# Internet Archive's description field, in capitals and without colons (LIBRARY_HEADER_RE in text.ts).
LIBRARY_MIN_HEADERS = 3       # a body with fewer upper-case field headers than this is read as prose
LIBRARY_HEADER_WITHIN = 120   # ...and the first header must come this early (right after the title), or the capitals are prose
LIBRARY_HEADER_RE = re.compile(r"(?:^|\s)(MEDIUM|CREATED / PUBLISHED|CONTRIBUTOR NAMES|SUBJECTS|NOTES|FORMAT|SOURCE|REPOSITORY|REPRODUCTION NUMBER|CALL NUMBER|DIGITAL ID|LCCN|CREDIT|RIGHTS|PROVENANCE|PART OF)(?=\s)")
# The catalogue pages two European libraries copy into their descriptions (text.ts, LIBRARY_SHELF_FIELD_RE,
# LIBRARY_DETAILS_RE and LIBRARY_FAMA_FIELD_RE): the Bibliotheque Sainte-Genevieve's shelf-mark field and Sudoc pointer,
# and the Universidad de Sevilla's Fama page from its "More details" button on. Case sensitive, as in text.ts.
LIBRARY_SHELF_FIELD_RE = re.compile(r"\bCote du document\s*:|\bNotice (?:dans le )?Sudoc\b")
LIBRARY_DETAILS_RE = re.compile(r"(?:^|\s)M\u00e1s detalles\b")
LIBRARY_FAMA_FIELD_RE = re.compile(r"\b(?:SIGNATURA|DESCR\. F\u00cdSICA|CLASIFICAC\.|PUBLICACI\u00d3N)\s|\bCat\u00e1logo Fama\b")
LIBRARY_FAMA_MIN_FIELDS = 2   # a body with this many distinct Fama fields is the catalogue page even without its "Mas detalles" button

# The groups of a pagination ("xlviii, 1021, [1] pages", "viii, 379 p., [5] leaves of plates", "4 t. en 2 v.", "3 volumes in 6"), as the
# ingester reads them since 16 December 2026 (PAGINATION_GROUP, PAGINATION_UNIT and PAGINATION in text.ts).
PAGINATION_GROUP = r"\[?(?:\d+|[xivlc]+)\]?"
PAGINATION_UNIT = r"(?:p\.|pages?|v\.|t\.|volumes?|leaves|h\.|unnumbered (?:pages?|leaves))"
PAGINATION = rf"(?:{PAGINATION_GROUP}, )*{PAGINATION_GROUP} {PAGINATION_UNIT}(?: of plates)?(?: (?:en|in) \d+(?: v\.)?)?"
PHYSICAL_RE = re.compile(rf"^(?:{PAGINATION}(?:, {PAGINATION})*|volumes?|\d+ (?:volume|guide|portfolio) \((?:unpaged|\d+ p\.?)\))[^A-Za-z0-9]*(?:(?:ill\.?|illustrations|col\.|colou?r|maps?|ports?\.?|facsims?\.?|music|charts?|plates)[^A-Za-z0-9]*)*(?:\d+(?: x \d+)? cm\.?)?", re.I)
# The catalogue's apparatus notes (CATALOGUE_NOTES_RE in text.ts): since 2026-12-29 the page reference may be bracketed or
# roman and list volumes ("(p. lxxxii-lxxxvi)", "(v. 1, pages xv-xxiv; v. 3, p. xv-xix)", "in v. 2", "Bibliography : p. [463]-467").
PAGE_REF = r"\[?(?:\d+|[xivlc]+)\]?(?: ?- ?\[?(?:\d+|[xivlc]+)\]?)?"
CATALOGUE_NOTES_RE = re.compile(rf"\bIncludes? (?:bibliographical references?|bibliography|bibliographies|index(?:es)?|discography|filmography)(?: \([^()]{{0,80}}\))?(?: and index(?:es)?)?(?: in v\. ?\d+)?\.?|\bBibliograph(?:y|ie|ia) ?: ?(?:p\.|pages?|S\.) ?{PAGE_REF}\.?", re.I)
# A cataloguer's citation of a part of the work by its heading and pages (PART_NOTE_RE in text.ts): '"Index auctorum": v.[2],
# p. [xcii]-cv', '"Roster of the Sherman brigade": p. 933-1104'. A quotation followed by anything else is left alone.
PART_NOTE_RE = re.compile(rf'"[^"]{{3,200}}" ?(?:\([^()]{{0,40}}\))? ?: ?(?:v\. ?\[?\d+\]?,? ?)?(?:p\.|pages?|S\.|l\.) ?{PAGE_REF}\.?')
# The pagination note of a work in volumes (PAGED_NOTE_RE in text.ts): "Paged continuously: 2 p. l., 102 p.; 2 p. l., [103]-214 p."
PAGED_NOTE_RE = re.compile(r"\bPaged continuously\b(?:,? incl\. plates)?(?: ?: ?(?:[\d\[\],.;\- ]|p\. l\.|p\.|l\b|v\.|leaves|pages?)+)?")

NAMESPACE_RE = re.compile(r"^(Category|Template|Module|Wikipedia|Portal|Help|MediaWiki|File|Draft|Book|Wikidata|Property|Lexeme):", re.I)
PAGE_KIND_RE = re.compile(r"^Wikimedia (category|disambiguation page|list article|template|project page|internal item|module|navigational template|KML file|set index article|permanent duplicate item|human name disambiguation page)\b|^(taxonomy|navigational|infobox|stub|citation) template$", re.I)


def clean(s):
    return " ".join(str(s or "").split())


def words(s):
    return WORD_RE.findall(str(s or "").lower())


def is_link_notice(body):
    """True when a body is a pointer, not a description: it holds a link, an email address or a domain, and
    once those are taken out (and a text written twice is read once) fewer than STUB_LINK_REST characters are
    left ("for details please visit ketabpedia.com", stored 21 times under different archive_org items)."""
    b = clean(body)
    if not LINK_RE.search(b):
        return False
    rest = clean(LINK_RE.sub(" ", b))
    h = (len(rest) - 1) // 2
    if len(rest) > 20 and rest[h] == " " and rest[:h] == rest[h + 1:]:
        rest = rest[:h]
    return len(rest) < STUB_LINK_REST


def oncely(s):
    """A text written twice in a row ("X X"), read once; anything else unchanged."""
    h = (len(s) - 1) // 2
    return s[:h] if len(s) > 40 and s[h] == " " and s[:h] == s[h + 1:] else s


def is_rights_notice(body):
    """True when a body is a rights notice, not a description: every sentence says where the item stands legally or
    where its record came from, at most RIGHTS_MAX_WORDS words in all ("This paper is in the public domain in USA.
    Metadata comes from the CrossRef API, see full record in the source URL below.", the fixed description of the
    Internet Archive's journal scans uploaded from CrossRef records; 2 archive_org atoms on the 2026-11-11 snapshot,
    no atom of any other source)."""
    b = oncely(clean(body))
    if not b or len(words(b)) > RIGHTS_MAX_WORDS:
        return False
    sentences = [x.strip() for x in re.split(r"[.!?]\s+", b) if x.strip()]
    return bool(sentences) and all(RIGHTS_RE.search(x) for x in sentences)


def is_catalogue_record(body):
    """True when a body is a catalogue record, not a description: at least CATALOGUE_MIN_LABELS "Label: value"
    fields with at most CATALOGUE_MAX_WORDS_PER_LABEL words per field. Delpher newspaper issues ("Title: Algemeen
    Handelsblad Datum: 22-05-1861 Editie: Dag Plaats van uitgave: Amsterdam ...") and Indian gazettes ("Gazette
    Type: Extraordinary Date: 2022-05-26 Department: ...") were 365 of the 999 archive_org atoms on the 2026-11-07
    snapshot; no atom of any other source matched (the closest, an abstract written as a list of citations, has
    6.6 words per label; a structured abstract has 19 or more)."""
    b = oncely(clean(body))
    labels = len(LABEL_RE.findall(b))
    if labels < CATALOGUE_MIN_LABELS:
        return False
    return len(words(b)) / labels <= CATALOGUE_MAX_WORDS_PER_LABEL


def is_shelf_mark(body):
    """True when a body is a shelf mark, not a description: at least SHELF_MIN_SEGMENTS parts joined by spaced dashes,
    bars or slashes, each of at most SHELF_MAX_WORDS_PER_SEGMENT words ("Karnataka State Archives - Mysore - Gazettes -
    Gazette-6 - HRS-Historical Record Section - R - 369 (ID 102517)", 76 archive_org atoms on the 2026-11-08 snapshot,
    no atom of any other source)."""
    segs = [s.strip() for s in SEGMENT_RE.split(oncely(clean(body))) if s.strip()]
    return len(segs) >= SHELF_MIN_SEGMENTS and all(len(words(s)) <= SHELF_MAX_WORDS_PER_SEGMENT for s in segs)


def is_file_record(body):
    """True when a body is a file record, not a description (isFileRecord in text.ts): the item's file name or title in
    quotation marks with nothing around it but the names of its collections ("SPS, SPS-Srinagar, Funded-By-IKS-MoE,IKS-SPS
    Filename: 'Bharatiya Sangeet Ka Itihas ... - Sangeet Research Academy'", "'Shola E Khamosh By Kalidas Gupta Raza Urdu
    Poetry Bombay 1965 - Subh E Ummid Publications', Nazki Collection"). At least one quoted run with no sentence inside
    it; outside the quotes no sentence end and at most FILE_MAX_WORDS_PER_TAG words between commas; and either the quotes
    hold half the body or a "Filename:" field names them. 8 archive_org atoms on the 2026-11-15 snapshot, 6 of them
    stored since 11 November, no atom of any other source."""
    b = oncely(clean(body))
    if not b:
        return False
    quoted = [m.group(0) for m in QUOTED_RE.finditer(b)]
    if not quoted:
        return False
    if any(SENTENCE_END_RE.search(q[1:-1]) for q in quoted):
        return False
    rest = FILENAME_RE.sub(" ", QUOTED_RE.sub(" ", b))
    if SENTENCE_END_RE.search(rest):
        return False
    tags = [t.strip() for t in re.split(r"[,;]", rest) if t.strip()]
    if any(len(words(t)) > FILE_MAX_WORDS_PER_TAG for t in tags):
        return False
    return sum(len(q) for q in quoted) * 2 >= len(b) or FILENAME_RE.search(b) is not None


QUOTED_END_RE = re.compile(r"""^(.*[,:;.])?\s*(?:'([^"“”]{3,})'|"([^"“”]{3,})"|‘([^‘’]{3,})’|“([^“”]{3,})”)\s*[.,]?$""")
QUOTED_TITLE_MIN_WORDS = 3
QUOTED_TITLE_MIN_SHARE = 0.8
QUOTED_TITLE_MAX_EXTRA = 4
QUOTED_TITLE_MAX_BEFORE = 12


def is_quoted_title(title, body):
    """True when a body is the item's own title in quotation marks, with at most the name of a collection in front of it
    (isQuotedTitle in text.ts): the records is_file_record misses because the title holds an abbreviation ("by Pt. Durga
    Prasad Sharma") or the collection has a name of more than six words. 30 archive_org atoms on the live Commons of
    26 December 2026, no atom of any other source."""
    def tokens(s):
        return re.findall(r"[^\W_]+", s.lower())
    m = QUOTED_END_RE.match(oncely(clean(body)))
    if not m:
        return False
    inside, named = tokens(next(g for g in m.groups()[1:] if g is not None)), set(tokens(clean(title)))
    if len(named) < QUOTED_TITLE_MIN_WORDS or len(tokens(m.group(1) or "")) > QUOTED_TITLE_MAX_BEFORE:
        return False
    return len(named & set(inside)) >= len(named) * QUOTED_TITLE_MIN_SHARE and sum(w not in named for w in inside) <= QUOTED_TITLE_MAX_EXTRA


def is_item_record(body):
    """True when a body is an item record, not a description (isItemRecord in text.ts): a scanned object described as an
    object, by its dimensions and weight, its copyright status ("No copyright notice evident, Public Domain under Rule 5 of
    the United States Copyright Statutes"), the uploader's dedication of their own work to the public domain or the
    digitiser's credit ("Etext created by ..."). The rule is the copyright status, or the dedication, or the credit, or a
    dimensions clause together with a weight; a dimensions clause alone is kept (a paper measures proteins, a news story
    gives a display's size). 57 archive_org atoms on the 2026-11-16 snapshot, 54 of them stored since 10 November, among
    them a baptismal certificate, a home inspection report with a street address and class rosters naming private people;
    no atom of any other source."""
    b = oncely(clean(body))
    if not b:
        return False
    return bool(COPYRIGHT_STATUS_RE.search(b) or DEDICATION_RE.search(b) or ETEXT_CREDIT_RE.search(b) or (DIMENSIONS_RE.search(b) and WEIGHT_RE.search(b)))


def is_library_record(body):
    """True when a body is a mirrored library record, not a description (isLibraryRecord in text.ts): the fields of a
    Library of Congress item page copied with their headers in capitals ("L'Elegante valse brillante MEDIUM 1 score
    CREATED / PUBLISHED 1843 SOURCE http://www.loc.gov/item/... CREDIT (Library of Congress) ... RIGHTS The ... collection
    is in the public domain ... PROVENANCE (this copy) Mirrored from loc.gov"). At least LIBRARY_MIN_HEADERS distinct
    headers, the first within LIBRARY_HEADER_WITHIN characters, and a rights sentence somewhere. 4 archive_org atoms on
    the live Commons of 2026-11-23, stored since the 22nd when a mirror began uploading the sheet-music collection; no
    other atom of any source has even two of these headers. Also true (since 2026-11-26) for the catalogue pages of the
    Bibliotheque Sainte-Genevieve ("Cote du document : DELTA 53987 FA ... Notice Sudoc") and of the Universidad de
    Sevilla (a body opening "M\u00e1s detalles" that names a Fama field such as SIGNATURA): 11 archive_org atoms of the
    15,820 on the live Commons that day match the whole rule, no atom of any other source. Since 2026-12-14 the button
    counts anywhere in the body (Sevilla's newspaper issues put the month first: "A\u00f1o 1960. Abril M\u00e1s detalles
    PUBLICACI\u00d3N ...") and LIBRARY_FAMA_MIN_FIELDS distinct Fama fields are the page on their own (some issues copy
    it without the button): 11 more archive_org atoms of the 23,994 on the live Commons that day, all newspaper
    issues, no atom of any other source."""
    b = oncely(clean(body))
    if not b:
        return False
    fama = {f.strip() for f in LIBRARY_FAMA_FIELD_RE.findall(b)}
    if LIBRARY_SHELF_FIELD_RE.search(b) or (LIBRARY_DETAILS_RE.search(b) and fama) or len(fama) >= LIBRARY_FAMA_MIN_FIELDS:
        return True
    found, first = set(), -1
    for m in LIBRARY_HEADER_RE.finditer(b):
        found.add(m.group(1))
        if first < 0:
            first = m.start(1)
    if len(found) < LIBRARY_MIN_HEADERS or first > LIBRARY_HEADER_WITHIN:
        return False
    return any(RIGHTS_RE.search(x) for x in re.split(r"[.!?]\s+", b))


HEARING_RECORD_START_RE = re.compile(r"^Government Publishing Office\b")
HEARING_RECORD_FIELD_RE = re.compile(r"\bGPO Document Source: ")


def is_hearing_record(body):
    """Mirror of isHearingRecord in text.ts: a Government Publishing Office hearing record copied into the Internet
    Archive's description (the publisher's name first, the "GPO Document Source:" field somewhere), whose fields are
    all in the title, the date and the identifier already. The 13 on the live Commons of 15 December 2026 were all
    archive_org."""
    b = clean(body)
    return bool(HEARING_RECORD_START_RE.match(b) and HEARING_RECORD_FIELD_RE.search(b))


# A catalogue's contents note for a work in volumes (VOLUME_MARK_RE, VOLUME_SEPARATOR_RE and CONTENTS_LABEL_RE in text.ts): parts
# divided by the MARC double dash, each starting with a volume mark ("v. 1.", "Vol.1:", "T. II (", "v. 4, pt. 1.", "Appendix to volume 1.").
VOLUME_MARK_RE = re.compile(r"^(?:(?:v|vols?|t|pt|bd|no)\.? ?(?:\d+|[IVXLC]+)(?:-(?:\d+|[IVXLC]+))?(?:, pt\.? ?\d+)?(?:[.:]|(?= \())|(?:appendix|supplement|index|atlas)(?: to (?:v|vol|volume)\.? ?\d+)?[.:])", re.I)
VOLUME_SEPARATOR_RE = re.compile(r"\s*--\s*")
CONTENTS_LABEL_RE = re.compile(r"^[A-Za-z]+(?: [a-z]+){0,2}: ")


def is_volume_list(body):
    """Mirror of isVolumeList in text.ts: a contents note for a work in volumes stored as the whole description ("v. 1.
    A-Hezekiah -- v. 2. Hi-Rossini -- v. 3. Rossmann-Zwyssig"). Once the physical description, the catalogue notes and one
    leading label ("Contiene:") are off, two or more parts divided by the double dash, every one starting with a volume
    mark. A note that mentions volumes in a sentence or a list divided by semicolons is kept. The 5 on the live Commons of
    16 December 2026 were all archive_org."""
    b = clean(body)
    m = PHYSICAL_RE.match(b)
    rest = b[m.end():] if m and m.group(0).strip() else b
    rest = CONTENTS_LABEL_RE.sub("", re.sub(r"^[^A-Za-z0-9\[]+", "", clean(CATALOGUE_NOTES_RE.sub(" ", rest))), 1)
    parts = [p.strip() for p in VOLUME_SEPARATOR_RE.split(rest) if p.strip()]
    return len(parts) >= 2 and all(VOLUME_MARK_RE.match(p) for p in parts)


# A library catalogue's notes on a serial, copied into an Internet Archive description (SERIAL_STRONG_RES, SERIAL_WEAK_RES,
# SERIAL_MIN_WEAK in text.ts, since 28 December 2026). The notes run into one another without a stop, so the body is read as a
# whole: one strong marker, written only by a cataloguer, is enough; two different weak ones are needed, since each alone could
# open a sentence of prose. Capitals count, as the notes begin with them. 82 archive_org atoms on the live Commons of that day,
# read one by one, and no atom of any other source.
SERIAL_STRONG_RES = [re.compile(p) for p in (
    r"\b(?:SERBIB|PREMARC)/SERLOC merged record\b",
    r"\bLatest issue consulted\b",
    r"\bDescription based on\b",
    r"\bACQN: ",
    r"\bIssued also in [A-Z][a-z]+(?: and [A-Z][a-z]+)? under title\b",
    r"\bVols?\. for \d",
    r"\bISSN \d{4}-\d{3}[\dX]\b",
    r"\bFormed by the union of\b",
    r"\bContinued by: ",
)]
SERIAL_WEAK_RES = [re.compile(p) for p in (
    r"\bEditors?: [A-Z\d]",
    r"\bPublished(?: by)?: [A-Z]",
    r"\bIssued by: [A-Z]",
    r"\b(?:Imprint|Title|Sub-?title) varies\b",
    r"\bSome (?:issues|vols?\.|numbers) ",
    r"\bEach (?:vol\.|volume|issue|no\.) (?:issued|has) ",
    r"\bTitle from (?:cover|caption|masthead)\b",
    r"\bIssues? for \d",
    r"\bMode of access: ",
    r"\bSupersedes\b",
    r"\bAbsorbed\b",
    r"\b(?:Suspended publication|Publication suspended)\b",
    r"\bIssued (?:jointly )?with: ?[A-Z]",
    r"\bIndexed (?:in|by): ",
    r"\bto form(?: its)?:? [A-Z]",
    r"\bMerged with\b",
    r"\bSupplements accompany\b",
    r"\bHas supplements\b",
    r"\bContinues: ",
)]
SERIAL_MIN_WEAK = 2


def is_serial_record(body):
    """Mirror of isSerialRecord in text.ts: a catalogue's record of a serial, not a description of what it says."""
    b = clean(body)
    if not b:
        return False
    if any(r.search(b) for r in SERIAL_STRONG_RES):
        return True
    return sum(1 for r in SERIAL_WEAK_RES if r.search(b)) >= SERIAL_MIN_WEAK


# A sentence that credits whoever made or uploaded the digital copy, or points the reader to another page for the
# description (UPLOAD_CREDIT_RE in text.ts, since 6 December 2026): "Uploaded by Public.Resource.Org. Please see our page on
# the California Building Standards Commission for more information on these documents.", "Book digitized by Google from the
# library of Harvard University and uploaded to the Internet Archive by user tpb." It must start the body or follow a sentence
# end, so a scan mentioned in passing is left alone; a dot inside a name ("Public.Resource.Org") does not end the sentence.
# Since 1 January 2027 the sentence end before the credit may be followed by a closing quotation mark, "originally" may come
# before the verb and "from the microfilm" after it, a single capital letter's stop ("U.S.") does not end the credit, and
# the credit ends at a sentence end, the end of the body or an address, which goes with it: '... warfare." Digitized by
# the Combined Arms Research Library Digital Library, US Army Combined Arms Center. http://cgsc.cdmhost.com/cdm/',
# "Digitized from the microfilm by http://www.fultonhistory.com." (57 archive_org bodies on the live Commons of that day,
# no atom of any other source). The ingester cuts it from the stored archive_org description since the same day.
UPLOAD_CREDIT_RE = re.compile(r"(?:^|(?<=[.!?]\s)|(?<=[.!?][\"\u201d']\s))(?:(?:this |the )?(?:best |digital )?(?:book|item|text|volume|novel|file|copy|scan|pdf)s?\s+(?:was\s+|is\s+|has been\s+|were\s+|are\s+)?)?(?:originally\s+)?(?:created and uploaded|digiti[sz]ed(?: from (?:the )?(?:original|microfilm|microfiche|print)s?(?: copy| edition)?)?|scanned|uploaded|contributed|archived)\s+by\s+(?:[^.!?\s]|\s(?!https?://)|(?<=\b[A-Z])\.|[.!?](?!\s|$))*(?:[.!?](?=\s|$)|(?=\s*https?://)|$)(?:\s*https?://[^\s]+)?|(?:^|(?<=[.!?]\s))please (?:see|visit) (?:our|the|this) (?:page|website|site|homepage)\b[^.!?]*(?:[.!?](?=\s|$)|$)", re.I)


def without_upload_credit(body):
    """Mirror of withoutUploadCredit in text.ts: the body with its upload credits and "please see our page" pointers taken
    out; a body without one comes back unchanged. Missing from this mirror from 6 to 16 December 2026, so the build kept
    two archive_org atoms the ingester refuses (a California Code of Regulations volume with only the Public.Resource.Org
    line, and an uploader's name with a file name)."""
    if not UPLOAD_CREDIT_RE.search(body):
        return body
    return clean(UPLOAD_CREDIT_RE.sub(" ", body))


def without_physical_description(body):
    """A body with its library physical description and catalogue notes taken out ("ix, 203 pages : 24 cm Includes
    bibliographical references and index" becomes ""); a body with no physical description comes back unchanged."""
    m = PHYSICAL_RE.match(body)
    if not m or not m.group(0).strip():
        return body
    return clean(CATALOGUE_NOTES_RE.sub(" ", body[m.end():]))


# A clause end in a catalogue note (NOTE_CLAUSE_END_RE in text.ts): a stop, a question mark or an exclamation mark before
# a space, unless it closes one of the abbreviations catalogues write (ABBREV_END_RE: "v.", "p.", "t.p.", "cf.", "etc.",
# "ed.", "pt.", a single letter), or a spaced double dash, the MARC separator between contents and notes. Python's re
# has no variable-width lookbehind, so the abbreviation check is made on the text before each stop.
CLAUSE_END_RE = re.compile(r"([.!?](?=\s)|\s--\s)")
ABBREV_END_RE = re.compile(r"(?:^|(?<=\W))(?:[A-Za-z]|p|pp|v|vol|vols|no|nos|ed|eds|cf|etc|pt|pts|t\.p|t\.-p|ill|col|ca|fl|jr|sr|st|mr|mrs|dr|rev|illus|facsim|port|ports)$", re.I)
# A cataloguer's note about the copy in hand, where its title was read from, or how its record was made (COPY_NOTE_RE in
# text.ts): "Title from cover", "Mode of access: Internet", "Vol. 2 has title: ...", "Bookplate of ...", "Signed on
# flyleaf: ...", "VUL copy lacks title page", "Of this book 358 copies have been printed", "cf. Pref.", and since 2026-12-29
# the collation formula ("Signatures: pi⁴ a-y⁸ z¹⁰", "Segn.: [pi]² a² B-2E¹²") and "Vol. [2] has title: ...". Formulaic, so it
# counts anywhere in a clause and the clause is cut from the phrase to its end.
COPY_NOTE_RE = re.compile(r"\btitle (?:from|taken from|supplied from|devised from) (?:the )?(?:cover|spine|caption|colophon|container|label|half[- ]title|t\.-?p\.|title page|title screen|first page|header|running title|wrapper|jacket|verso)|\bmode of access\s*:|\bbookplate of\b|\bsigned on (?:the )?(?:fly-?leaf|title page|t\.-?p\.|cover|verso)|\b(?:copy|copies) (?:lacks?|wanting|imperfect|has|have) (?:[\w'\u2019-]+ )?(?:t\.-?p\.|title page|title-page|pages?|leaves|plates?|cover|wrappers?|errata|ms\.|manuscript|bookplate|signature|stamp|label|advertisements?)|\bimperfect copy\b|\bof this (?:book|edition|work|volume|number) \d[\d,]* copies\b|\b(?:vols?|v)\. ?\[?\d+\]?(?:-\[?\d+\]?)? (?:has|have|with) (?:(?:a )?special |(?:a )?separate |(?:a )?added |an? )?(?:t\.-?p\.|title page|title|imprint)|\b(?:special|added|separate|engraved) t\.-?p\.|\bcf\. pref\.?|\berrata slip\b|\badvertisements? on (?:p\.|pages?|endpapers|cover)|\bitems? with physical damage\b|\breproduction of (?:the )?original\b|\bphotocopy\. [A-Z]|\bno\. \d+ of (?:an edition of )?\d+ copies\b|\b(?:signatures|segn\.|collation) ?: ", re.I)
# Notes that are the whole clause, read only at its start (VARIES_NOTE_RE, GIFT_NOTE_RE, MICROFORM_RE in text.ts): prose
# says "the title varies" and "the gift of a telescope" mid-sentence, and "Gift of" keeps its capital.
VARIES_NOTE_RE = re.compile(r"^\s*(?:sub-?title|imprint|title|publisher|editors?|frequency|place of publication|numbering|spine title|cover title|caption title|running title|added t\.-?p\.|pagination|size) varies\b", re.I)
GIFT_NOTE_RE = re.compile(r"^\s*Gift of [A-Z]")
MICROFORM_RE = re.compile(r"^\s*micro(?:fiche|film|form)s?\.?\s*$", re.I)


def _note_clauses(body):
    """The body split at NOTE_CLAUSE_END_RE as text.ts splits it: clauses at even indexes, the separators kept between them."""
    parts, last = [], 0
    for m in CLAUSE_END_RE.finditer(body):
        if m.group(0)[0] in ".!?" and ABBREV_END_RE.search(body[:m.start()]):
            continue
        parts.append(body[last:m.start()])
        parts.append(m.group(0))
        last = m.end()
    parts.append(body[last:])
    return parts


def without_copy_notes(body):
    """A body with its cataloguer's notes taken out (withoutCopyNotes in text.ts), so that what is left is what the
    record says about the work; a body without one comes back unchanged, separators included. Each clause is cut from
    its first formulaic note phrase to its end, a clause that is only a "varies" note, a gift note or the word
    Microfiche goes whole, and the catalogue's apparatus notes (CATALOGUE_NOTES_RE), its citations of parts of the work
    (PART_NOTE_RE) and its pagination note (PAGED_NOTE_RE) go too. On the live Commons of 2026-12-14 (23,994 atoms) this
    made 8 archive_org atoms stubs and no atom of any other source; the notes added on 2026-12-29 made 7 more on that
    day's 31,559 atoms, touched 97 archive_org bodies in all and no atom of any other source."""
    parts = _note_clauses(body)
    cut = False
    for i in range(0, len(parts), 2):
        c = parts[i]
        if MICROFORM_RE.match(c) or VARIES_NOTE_RE.match(c) or GIFT_NOTE_RE.match(c):
            parts[i] = ""
            cut = True
            continue
        m = COPY_NOTE_RE.search(c)
        if m:
            parts[i] = c[:m.start()]
            cut = True
    if not cut and not CATALOGUE_NOTES_RE.search(body) and not PART_NOTE_RE.search(body) and not PAGED_NOTE_RE.search(body):
        return body
    return clean(PAGED_NOTE_RE.sub(" ", PART_NOTE_RE.sub(" ", CATALOGUE_NOTES_RE.sub(" ", "".join(parts)))))


STUB_RULES = ("empty", "label", "repeat", "link_notice", "catalogue_record", "shelf_mark", "rights_notice", "file_record", "quoted_title", "item_record", "library_record", "hearing_record", "volume_list", "serial_record", "no_rest")


def stub_reason(title, summary, content, authors=None):
    """The name of the rule that makes an atom a stub, or None when it carries knowledge. The rules run in the
    ingester's order (isStub in text.ts), so the first that fires is named: "empty" (no body), "label" (fewer than
    STUB_MIN_DISTINCT different words), "repeat" (one line written over and over), "link_notice", "catalogue_record",
    "shelf_mark", "rights_notice", "file_record", "quoted_title", "item_record", "library_record" (a Library of Congress page copied by a
    mirror), "hearing_record" (a Government Publishing Office hearing page copied the same way), "volume_list" (a contents
    note for a work in volumes), "serial_record" (a catalogue's notes on a periodical, run together), and "no_rest" (nothing beyond the title, the authors, a physical description, the
    cataloguer's notes on the copy and the upload credits, without_copy_notes and without_upload_credit)."""
    s, c = clean(summary), clean(content)
    body = c if len(c) >= len(s) else s
    if not body:
        return "empty"
    w = words(body)
    distinct = len(set(w))
    if distinct < STUB_MIN_DISTINCT:
        return "label"
    if distinct < STUB_REPEAT_DISTINCT and distinct / len(w) < STUB_REPEAT_RATIO:
        return "repeat"
    if is_link_notice(body):
        return "link_notice"
    if is_catalogue_record(body):
        return "catalogue_record"
    if is_shelf_mark(body):
        return "shelf_mark"
    if is_rights_notice(body):
        return "rights_notice"
    if is_file_record(body):
        return "file_record"
    if is_quoted_title(title, body):
        return "quoted_title"
    if is_item_record(body):
        return "item_record"
    if is_library_record(body):
        return "library_record"
    if is_hearing_record(body):
        return "hearing_record"
    if is_volume_list(body):
        return "volume_list"
    if is_serial_record(body):
        return "serial_record"
    rest = " " + without_copy_notes(without_physical_description(body)).lower() + " "
    for name in [title] + list(authors or []):
        n = clean(name).lower()
        if len(n) >= 3:
            rest = rest.replace(n, " ")
    return "no_rest" if len(without_upload_credit(clean(rest))) < STUB_MIN_REST else None


def has_email_address(*parts):
    """True when a title, summary or content carries an email address (hasEmailAddress in text.ts). The Commons stores
    no personal data, and an address in a description is an uploader's contact line or a take-down notice, never a fact
    about the item (35 atoms on the 2026-11-12 snapshot, 34 archive_org and 1 openalex). The "@" used as an alias mark
    in Indian court records does not match."""
    return any(EMAIL_RE.search(clean(p)) for p in parts)


COURT_RE = re.compile(r"\b(?:high court|supreme court|court of judicature|district court|sessions? court|court of appeals?|tribunal|chief judicial magistrate|court of [a-z]+(?: and [a-z]+)? at [a-z]+|(?:mr\.?|mrs\.?|smt\.?|sri|dr\.?|the hon[\u2019']?ble(?: mr\.?| mrs\.?| sri| dr\.?)?) justice)\b", re.I)
CASE_RE = re.compile(r"\b(?:writ petition|criminal (?:appeal|revision|misc)|civil (?:appeal|writ|revision|misc)|special appeal|revision petition|misc\.? petition|cr\.? ?misc\.?|crl\.? ?m(?:isc)?\.?|w\.? ?p\.? ?(?:no|nos)|(?:no|nos)\.?\s*:?\s*\d+(?:[-/]\w+)?\s*(?:/|of)\s*(?:19|20)?\d{2}(?:\d{2})?)\b", re.I)
PARTY_RE = re.compile(r"\b(?:versus|vs?\.)\s|\b(?:petitioner|respondent|appellant|applicant|accused|coram|between)s?\b|\bhon[\u2019']?ble\b|\blearned counsel\b|\b[swdr]/o\b", re.I)


def is_court_record(title, summary, content):
    """True when a text is a court record (isCourtRecord in text.ts): it names a court (in the title or the body), a
    case and the parties, all three. The Internet Archive mirrors the Indian High Court judgments corpus as scanned
    orders whose description is the OCR of the first page, naming private people as accused and petitioners with their
    parentage and village (78 atoms on the 2026-11-14 snapshot, 75 of them matched here, no atom of any other source).
    The Commons stores no personal data, so neither does a Zeus training set."""
    s, c = clean(summary), clean(content)
    body = c if len(c) >= len(s) else s
    if not body:
        return False
    return bool(COURT_RE.search(clean(title) + " " + body) and CASE_RE.search(body) and PARTY_RE.search(body))


def is_stub(title, summary, content, authors=None):
    """True when an atom carries no knowledge: a label, one line repeated, a notice that points elsewhere, a catalogue
    record, a shelf mark, a rights notice, or nothing beyond its title, authors and physical description (stub_reason names which)."""
    return stub_reason(title, summary, content, authors) is not None


def wikidata_housekeeping(label, desc):
    """True for a Wikidata item that describes a Wikimedia page (category, template, disambiguation page) and not a thing in the world."""
    return bool(NAMESPACE_RE.search(str(label or "")) or PAGE_KIND_RE.search(str(desc or "").strip()))


WIKIDATA_TAIL_RE = re.compile(r"\.? ?Described in \d+ Wikimedia projects\.?$")


def wikidata_description(a):
    """The description part of a wikidata atom. The connector writes the summary as "<label>: <description>." and the
    content as "<label>. <description>. Described in N Wikimedia projects."; the live export gives the summary, the
    snapshot gave both joined until 2026-11-09 and gives the content alone since (scripts/build_snapshot.py
    join_once). All three read the same here: the label and the "Described in" sentence are taken off. Since 2026-11-23 the
    connector may follow the description with a facts sentence ("Instance of human; country of citizenship Russia; ..."),
    which stays in what is returned: the housekeeping patterns are anchored at the start, and no housekeeping item is
    stored with facts (the connector refuses it before it reads any claim)."""
    title, summary = str(a.get("title") or ""), str(a.get("summary") or "")
    desc = summary
    for sep in (": ", ". "):
        if title and summary.startswith(title + sep):
            desc = summary[len(title) + len(sep):]
            break
    # the joined form repeats the label and the description after the first one: keep the first
    again = desc.find(". " + title + ". ") if title else -1
    if again >= 0:
        desc = desc[:again]
    return WIKIDATA_TAIL_RE.sub("", desc).rstrip(".").strip()


def usable_atoms(atoms):
    """The atoms a build should see: each id once, no stubs, no atom carrying an email address, no court record, no Wikidata housekeeping items,
    and (since 15 December 2026) each atom's text with its invisible characters taken out before the rules read it (with_text_cleaned).
    Returns (kept, counts) with counts = {"duplicate": n, "stub": n, "email": n, "court_record": n, "housekeeping": n, "stub_by_rule": {rule: n}, "text_cleaned": n},
    where stub_by_rule names the rule that refused each stub (STUB_RULES), so a build can say which rule did the work, and
    text_cleaned counts the atoms whose text changed."""
    seen, kept = set(), []
    counts = {"duplicate": 0, "stub": 0, "email": 0, "court_record": 0, "housekeeping": 0, "stub_by_rule": {}, "text_cleaned": 0}
    for a in atoms:
        aid = a.get("id")
        if aid in seen:
            counts["duplicate"] += 1
            continue
        seen.add(aid)
        cleaned = with_text_cleaned(a)
        if cleaned is not a:
            counts["text_cleaned"] += 1
            a = cleaned
        reason = stub_reason(a.get("title"), a.get("summary"), a.get("content"), a.get("authors"))
        if reason:
            counts["stub"] += 1
            counts["stub_by_rule"][reason] = counts["stub_by_rule"].get(reason, 0) + 1
            continue
        if has_email_address(a.get("title"), a.get("summary"), a.get("content")):
            counts["email"] += 1
            continue
        if is_court_record(a.get("title"), a.get("summary"), a.get("content")):
            counts["court_record"] += 1
            continue
        if (a.get("source") or a.get("source_slug")) == "wikidata" and wikidata_housekeeping(a.get("title"), wikidata_description(a)):
            counts["housekeeping"] += 1
            continue
        kept.append(a)
    return kept, counts


# ---------------------------------------------------------------------------- invisible characters
# Mirror of withoutInvisibles in text.ts (inside clean() since 15 December 2026). A few characters print nothing and
# split a word in two for the exact-quote check Zeus is scored on: the soft hyphen ("environ<U+00AD>mentally"), the
# zero-width space ("Cyber <U+200B><U+200B>Bullying"), the direction marks and embeddings ("Salamanca<U+200E>, Espana"),
# the word joiner and the byte-order mark. The C1 controls (U+0080 to U+009F) are Windows-1252 bytes read as code
# points ("<U+0091>High<U+0092>", "(1980<U+0096>2010)") and are decoded by that table; the undefined positions and the
# C0 controls become a space. The zero-width joiner and non-joiner stay between two letters (Persian, Malayalam and
# Kannada shape words with them) and go next to a space, a digit, ASCII punctuation, a few common marks or the end of
# the text. sql/032 rewrites the atoms stored before the ingester had the rule; until it has run, and in any older
# snapshot, this keeps a passage's text and a quote taken from it on the same bytes.
CP1252 = {
    0x80: "\u20ac", 0x82: "'", 0x83: "\u0192", 0x84: '"', 0x85: "...", 0x86: "\u2020", 0x87: "\u2021", 0x88: "\u02c6", 0x89: "\u2030",
    0x8A: "\u0160", 0x8B: "\u2039", 0x8C: "\u0152", 0x8E: "\u017d", 0x91: "'", 0x92: "'", 0x93: '"', 0x94: '"', 0x95: "\u2022",
    0x96: "-", 0x97: "-", 0x98: "\u02dc", 0x99: "\u2122", 0x9A: "\u0161", 0x9B: "\u203a", 0x9C: "\u0153", 0x9E: "\u017e", 0x9F: "\u0178",
}
CONTROL_RE = re.compile("[\x01-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]")
INVISIBLE_RE = re.compile("[\u00ad\u200b\u200e\u200f\u202a-\u202e\u2060-\u2064\u2066-\u2069\ufeff]")
NON_LETTER = "\\s0-9!-/:-@\\x5b-\\x60{-~\u00ab\u00bb\u060c\u061b\u061f\u201c\u201d\u2018\u2019\u2026"
JOINER_BEFORE_RE = re.compile("(^|[" + NON_LETTER + "])[\u200c\u200d]+")
JOINER_AFTER_RE = re.compile("[\u200c\u200d]+(?=[" + NON_LETTER + "]|$)")


def without_invisibles(s):
    """The text without its invisible characters and with its Windows-1252 controls decoded; a clean text comes back
    unchanged (whitespace included: the caller collapses it, as clean() does in text.ts)."""
    t = CONTROL_RE.sub(lambda m: CP1252.get(ord(m.group(0)), " "), str(s or ""))
    t = INVISIBLE_RE.sub("", t)
    t = JOINER_BEFORE_RE.sub(lambda m: m.group(1), t)
    return JOINER_AFTER_RE.sub("", t)


# ---------------------------------------------------------------------------- extract rules by source
# Mirrors of two rules the ingester applies as it reads a source, not inside clean(), so they run here only on that
# source's atoms. Wikinews (withoutFileNames in text.ts, 17 December 2026): the name of a picture deleted from
# Wikimedia Commons stays in the extract as the plain text "File:Name.jpg", with its caption dropped ("File:Oskar
# Lafontaine.jpg Lafontaine was the Party chair of the SPD"); 81 of the 3,751 wikinews atoms on the 17 Dec live
# Commons carry one, 62 at the very start, where in 3 it hid the dateline the ingester strips from every Wikinews
# body ("File:Ivory Billed Woodpecker.jpg Thursday, April 28, 2005 Wildlife scientists"). DOAJ (withoutDoubledFormulas,
# the same day): Springer Nature abstracts carry each formula twice, as its MathJax source and then its rendering
# ("$$\pi $$ π", "$$92.4\%$$ 92.4 %"); 7 of the 577 doaj atoms. sql/036 and sql/037 rewrite the stored ones; until they
# have run, and in any older snapshot, these keep a passage's text and a quote taken from it on the bytes the Commons
# will hold. The dateline strip runs on a Wikinews body only when a file name came out of it, as sql/036 does.
FILE_NAME_RE = re.compile(r"(?:^|(?<=\s))File:\s*[^|\[\]{}]{1,120}?\.(?:jpe?g|png|gif|svg|tiff?|webp|ogg|ogv|webm|pdf)(?=\s|$|[.,;:)])", re.I)
WIKINEWS_DATELINE_RE = re.compile(r"^(?:[A-Z][a-z]+day,\s*)?[A-Z][a-z]+\s+\d{1,2},\s+\d{4}\s*")
DOUBLED_FORMULA_RE = re.compile(r"\$\$[^$]{1,255}\$\$\s*")
# Wikipedia, Spanish Wikipedia and Wikinews (withoutSpacedPunctuation in text.ts, 27 December 2026): a space left in
# front of a comma, stop, semicolon or colon where the extract dropped a pronunciation, a footnote or a formula
# ("Rickshaw Man , also released as", "has won 162 seats . The DPA"); 93 of the 11,374 atoms of the three sources
# on that day's live Commons. A spaced ellipsis ("I wish . . .") stays. sql/044 rewrites the stored ones.
SPACED_PUNCTUATION_RE = re.compile(r"""([^\W_)"”'’\]]|[)"”'’\]]) ([,;:.])(?= |$)(?! \.)""")
WIKI_SOURCES = ("wikipedia", "wikipedia_es", "wikinews")


def without_spaced_punctuation(s):
    """The text without a space in front of its punctuation marks; a text without one comes back unchanged."""
    return SPACED_PUNCTUATION_RE.sub(r"\1\2", str(s or ""))


def without_file_names(s):
    """The text without the names of missing image files, whitespace collapsed; a text without one comes back unchanged."""
    return " ".join(FILE_NAME_RE.sub("", str(s or "")).split())


def without_doubled_formulas(s):
    """The text without the MathJax source of each rendered formula, whitespace collapsed; a text without one comes back unchanged."""
    return " ".join(DOUBLED_FORMULA_RE.sub("", str(s or "")).split())


# functions/olo-ingest/text.ts, withoutTexDashes (30 December 2026): the dashes TeX writes as hyphen pairs in an arXiv,
# OpenAlex or DOAJ text. "---" is the em dash of prose, a spaced hyphen in plain text; "--" between two numbers is a range
# ("1950--2003", "5.5M--1.01B": "to"); "--" between two words is the en dash of a pair of names or sides
# ("Karush--Kuhn--Tucker", "primal--dual": a hyphen) unless a function word stands on either side or a space on one, where
# the writer meant the em dash ("the model--and no knowledge", "symmetries --in terms of"). 448 of the 6,359 atoms of the
# three sources on that day's live Commons; sql/047 rewrites the stored ones. delatex applies it as these sources are read.
DASH_WORDS = frozenset("a an the and or but nor so yet to of in on at by for from with into onto as is are was were be been it its we our they their this that these those which who whose where when while if then than not no even such all each both only also via per one two over under about after before without within here there thus hence often rather especially including namely among between like unlike up out can may will do does did has have had should would could what how whether because since until though although despite instead indeed finally specifically e.g i.e".split())
RANGE_DASH_RE = re.compile(r"(\d[A-Za-z%]{0,2})--(?=\d)")
PAIR_DASH_RE = re.compile(r"([^\s-]+)--(?=([^\s-]+))")
_LEFT_WORD_RE = re.compile(r"[^\W\d_](?:[^\W\d_]|\.)*$")
_RIGHT_WORD_RE = re.compile(r"^[^\W\d_](?:[^\W\d_]|\.)*")
TEX_DASH_SOURCES = ("arxiv", "openalex", "doaj")


def without_tex_dashes(s):
    """The text with TeX's hyphen-pair dashes read as plain text, whitespace collapsed; a text without one comes back unchanged."""
    t = str(s or "")
    if "--" not in t:
        return t
    t = RANGE_DASH_RE.sub(r"\1 to ", re.sub(r"\s*---+\s*", " - ", t))

    def pair(m):
        left, right = m.group(1), m.group(2)
        l, r = _LEFT_WORD_RE.search(left), _RIGHT_WORD_RE.match(right)
        prose = (l and l.group(0).rstrip(".").lower() in DASH_WORDS) or (r and r.group(0).rstrip(".").lower() in DASH_WORDS)
        return left + (" - " if prose else "-")
    t = PAIR_DASH_RE.sub(pair, t)
    return re.sub(r" {2,}", " ", re.sub(r"\s*--+\s*", " - ", t)).strip()


# functions/olo-ingest/text.ts, ESCAPED_NEWLINE_RE (18 December 2026): OpenAlex sends some publishers' abstracts with
# their line breaks written out as backslash and n ("parts of \\nthe organisation"), 3 of the 1,258 openalex atoms;
# a backslash-n that starts a LaTeX command (\\nabla, \\neq, \\nu) is not one.
ESCAPED_NEWLINE_RE = re.compile(r"\\n(?![a-zA-Z])|\\n(?=[a-zA-Z])(?!(?:abla|eq|e|u|ot|otin|eg|i|mid|exists|cong|leq|geq|sim|parallel|subseteq|supseteq|onumber|otag|ewline|olimits)(?![a-zA-Z]))")


def without_escaped_newlines(s):
    """The text with its written-out line breaks turned into spaces, whitespace collapsed; a text without one comes back unchanged."""
    return " ".join(ESCAPED_NEWLINE_RE.sub(" ", str(s or "")).split())


# functions/olo-ingest/text.ts, ABSTRACT_LABEL_RE (25 December 2026): a doaj or openalex abstract's own heading fused to
# its first sentence ("Abstract The focal ratio...", "RESUMEN : En este..."), 133 of the 2,053 doaj and openalex atoms.
ABSTRACT_LABEL_RE = re.compile(r'^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])')


def without_abstract_label(s):
    """An abstract without the heading in front of it; a text without one comes back unchanged."""
    return ABSTRACT_LABEL_RE.sub("", str(s or ""), count=1)


# functions/olo-ingest/text.ts, withSentenceSpaces (25 December 2026): a paper abstract's section names and sentences run
# together ("an adjustment.ResultsFour independent cohorts"), 223 of the 8,705 pubmed, openalex, doaj and arxiv atoms.
# Two sentences without the space are one to sentences() and one to the model. The rules are explained in text.ts.
# Since 27 December 2026 the ingester applies it to every source (index.ts; sql/043 for what was stored): 66 data_gov,
# archive_org, wikinews, wikipedia and wikipedia_es atoms of that day had lost a paragraph break the same way. A stop
# before a capitalised site ending ("Silicon.Com") is left alone.
_UP = "A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ"
_LOW = "a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž"
GLUED_HEADING_RE = re.compile(rf"(^|[.!?)\]] ?)(Background(?:/Objectives?)?|Introduction|Objectives?|Aims?(?:/Objectives?)?|Purpose|Methods?|Methodology|Design|Results(?:/Findings)?|Findings|Discussion|Conclusions?|Interpretation|Significance|Data [Ss]ources|Data analysis|Review methods|Study sample|BACKGROUND|INTRODUCTION|OBJECTIVES?|AIMS?|PURPOSE|METHODS?|RESULTS|FINDINGS|DISCUSSION|CONCLUSIONS?|IMPORTANCE|SIGNIFICANCE|ABSTRACT)(?=[{_UP}][{_LOW}]|[AI] )")
GLUED_HEADING_CAPS_RE = re.compile(rf"(^|[.!?)\]] ?)(Background|Introduction|Objectives?|Aims?|Purpose|Methods?|Results|Findings|Discussion|Conclusions?)(?=[{_UP}]{{2,}}[ -])")
GLUED_SENTENCE_RE = re.compile(rf"""((?:^|[ (\["“])(?:[{_LOW}][{_LOW}{_UP}'’-]*[{_LOW}]{{2}}|[{_UP}][{_LOW}{_UP}'’-]{{4,}}[{_LOW}]{{2}}|[0-9]{{2,}})|[)\]%])([.?!])(?!(?:Com|Net|Org)(?![{_LOW}]))(?=[{_UP}][{_LOW}]+(?:[ ,:;'’/)-]|[.] |[.]?$)|[AIÀÉÓ] |[LDC]['’][{_UP}{_LOW}]|[{_UP}]{{4,}}[ :])""")
PAPER_SOURCES = ("pubmed", "openalex", "doaj", "arxiv")  # the sources the rule was first calibrated on

# The table of contents an uploader pastes into an Internet Archive description (withoutContentsList in text.ts): a run of
# CONTENTS_RUN_MIN entries, each a heading (a capital and up to 80 characters without a digit, a stop, a comma, a semicolon
# or a bracket, after an optional "Chapter 3" mark) followed, with or without leaders (dots, or the dashes and underscores
# of a typewritten contents page as OCR breaks them: "Recommendations----- --- --- ------ 1", read 2 January 2027), by a
# page mark (one to three digits, "1-1", a small roman numeral, or "A-1" as OCR reads it); or a "Contents" label followed
# within CONTENTS_LABEL_WITHIN characters by such a run or by such leaders, or by CONTENTS_LABEL_MIN_CHAPTERS chapter marks.
# The list is cut to the end of the body. Only archive_org: on the whole live Commons of 31 December 2026 (32,512 atoms)
# the pattern matched 16 archive_org descriptions, each read (8 keep a description, 8 become stubs), and one data_gov body that is the legend of a land-cover
# raster ("Barren Land 41 Deciduous Forest 42"), which stays by leaving the other sources out.
CONTENTS_HEAD = r"(?:(?:Chapter|CHAPTER|Part|PART|Section|SECTION|Appendix|APPENDIX|Table|TABLE)\s+[A-Z\d]{1,4}[.:]?\s+|(?<![\d-])\d{1,3}\.\s+)?[A-Z][^\d.,;:#()\[\]/\n]{1,80}?"
CONTENTS_PAGE = r"(?:\d{1,3}(?:\s?-\d{1,3})?|[ivxl]{1,6}|[A-Z]-[l1])"
CONTENTS_RUN_MIN = 5
CONTENTS_LEADERS = r"(?:[\s.]{1,120}|[\s.]{0,3}(?:[-_~][\s.]{0,3}){3,80})"  # spaces and dots, or three dashes or more as OCR breaks them; a single hyphen is a model number's
CONTENTS_RUN_RE = re.compile(r"(?:" + CONTENTS_HEAD + CONTENTS_LEADERS + CONTENTS_PAGE + r"(?:\s+|$)){" + str(CONTENTS_RUN_MIN) + r",}")
CONTENTS_HEADING_RE = re.compile(r"\b(?:Table of Contents|TABLE OF CONTENTS|Contents|CONTENTS)\b")
CONTENTS_CHAPTER_RE = re.compile(r"\b(?:Chapter|CHAPTER|Part|PART)\s+(?:\d{1,3}|[IVXL]{1,6})\b")
CONTENTS_LEADERS_RE = re.compile(r"(?:\.\s){4,}|\.{5,}|(?:[-_~]\s?){6,}")
CONTENTS_LABEL_WITHIN = 300
CONTENTS_LABEL_MIN_CHAPTERS = 3
CONTENTS_SOURCES = ("archive_org",)


def contents_list_start(body):
    """Where the table of contents starts in a body, or -1 when it has none (contentsListStart in text.ts)."""
    b = str(body or "")
    run = CONTENTS_RUN_RE.search(b)
    start = run.start() if run else -1
    for m in CONTENTS_HEADING_RE.finditer(b):
        if start >= 0 and m.start() > start:
            break
        near = b[m.start():m.start() + CONTENTS_LABEL_WITHIN]
        chapters = len(CONTENTS_CHAPTER_RE.findall(b[m.start():]))
        run_near = start >= 0 and start - m.start() <= CONTENTS_LABEL_WITHIN
        if run_near or CONTENTS_LEADERS_RE.search(near) or chapters >= CONTENTS_LABEL_MIN_CHAPTERS:
            start = m.start()
            break
    return start


def without_contents_list(body):
    """The body with its table of contents cut off; a body without one comes back unchanged."""
    b = str(body or "")
    start = contents_list_start(b)
    return b if start < 0 else b[:start].rstrip()


def with_sentence_spaces(s):
    """The abstract with a space where a section name or a sentence ran into the next one; a text without one comes back unchanged."""
    def spaced(m):
        return (m[1] + " " if m[1] and not m[1].endswith(" ") else m[1]) + m[2] + " "
    s = GLUED_HEADING_CAPS_RE.sub(spaced, GLUED_HEADING_RE.sub(spaced, str(s or "")))
    return GLUED_SENTENCE_RE.sub(r"\1\2 ", s)


def with_text_cleaned(a):
    """The atom with the ingester's clean() applied to its title, summary and content (without_invisibles, then
    whitespace collapsed), and the extract rule of its source (without_file_names for wikinews, with the dateline
    then stripped from a body the rule changed; without_doubled_formulas for doaj; without_escaped_newlines for
    openalex; without_tex_dashes on the title, summary and content of arxiv, openalex and doaj; without_spaced_punctuation for the three wiki sources; without_contents_list and then without_upload_credit on the summary and content of archive_org, the summary taken from the cut content when it was the content's first 600 characters, as the ingester takes it; then with_sentence_spaces on the summary and content of every source and without_abstract_label
    on those of doaj and openalex); the same dict when nothing changes."""
    source = a.get("source") or a.get("source_slug")
    out = None
    # the ingester cuts the contents list once, on the description, and takes the summary from what is left, so the
    # summary (the first 600 characters of the same description) is cut where the content is
    contents_start = contents_list_start(" ".join(without_invisibles(a.get("content") or "").split())) if source in CONTENTS_SOURCES and a.get("content") else -1
    archive_body = None
    for f in ("title", "content", "summary"):
        v = a.get(f)
        if v is None:
            continue
        c = " ".join(without_invisibles(v).split())
        if source == "wikinews":
            w = without_file_names(c)
            if w != c and f != "title":
                w = WIKINEWS_DATELINE_RE.sub("", w)
            c = w
        elif source == "doaj":
            c = without_doubled_formulas(c)
        if source in WIKI_SOURCES and f != "title":
            c = without_spaced_punctuation(c)
        elif source == "openalex":
            c = without_escaped_newlines(c)
        if source in TEX_DASH_SOURCES:
            c = without_tex_dashes(c)
        if source in CONTENTS_SOURCES and f != "title":
            if f == "summary" and archive_body is not None and v == (a.get("content") or "")[:600]:
                c = archive_body[:600].strip()
            else:
                c = without_upload_credit(c[:contents_start].rstrip() if contents_start >= 0 else without_contents_list(c))
                if f == "content":
                    archive_body = c
        if f != "title":
            c = with_sentence_spaces(c)
        if source in ("doaj", "openalex") and f != "title":
            c = without_abstract_label(c)
        if c != v:
            out = dict(a) if out is None else out
            out[f] = c
    return out if out is not None else a


# ---------------------------------------------------------------------------- rule-made name edits
# build_dataset.contradict() makes a "name" contradiction by swapping any capitalised word of the sentence for the
# title of a random other atom. Read on 2026-11-23 (v29's by_edit put name edits lowest, 0.889): 248 of the 336 name
# edits of the frozen first split, and 2,195 of the 2,923 in train, are not a name swap. The title put in is a paper
# or article title ("Utah Man pleads guilty in wife's death a decision model catch these risks at runtime?"), or the
# word taken out is a sentence opener ("However", "Improving") rather than a name. The claim that results is
# nonsense, not a contradiction of the passage, and a model that calls it not covered is not wrong. Only the clear
# cases are flagged; a type-mismatched but readable swap ("Nietzsche" -> "Corbin station") is left as it is.

NAME_EDIT_RE = re.compile(r"\(name (.+?) -> (.+)\)\.?\s*$")
# words that open sentences and are never names in this corpus
OPENERS = {"however", "when", "could", "would", "should", "while", "after", "before", "during", "there", "these", "those",
           "this", "that", "what", "which", "where", "with", "from", "into", "over", "under", "since", "although", "though",
           "because", "also", "many", "most", "some", "such", "each", "every", "both", "here", "they", "their", "then", "than",
           "thus", "hence", "finally", "first", "second", "third", "today", "yesterday", "recently", "previously", "currently",
           "overall", "instead", "additionally", "furthermore", "moreover", "meanwhile", "despite", "among", "between", "within",
           "without", "using", "based", "given", "following", "according", "unlike", "like", "only", "even", "about", "whether",
           "once", "until", "upon", "just", "results", "methods", "background", "objective", "objectives", "conclusions",
           "conclusion", "purpose", "aims", "introduction", "papers", "studies", "existing", "current", "recent", "large"}
# endings of ordinary English words that open sentences in abstracts ("Improving", "Generalized", "Dual", "Recently")
COMMON_ENDINGS = ("ing", "ed", "ly", "ive", "al", "ous", "tion", "tions", "ment", "ments", "ness", "ity", "ities", "ism", "isms")


def malformed_name_edit(rationale, passage_texts):
    """The reasons a rule-made name contradiction is not a name swap, or [] when it is one, or None when the
    rationale names no name edit. Reasons: "cut_title" (the title put in has an unclosed bracket: "Gaitana (singer"),
    "title_not_name" (it has five or more words, a colon, a question or exclamation mark, or ends with a full stop:
    a paper or article title, not a name), "not_a_name" (the word taken out is one word that opens a sentence of the
    passage and is a common opener or carries a common-word ending). Pure, deterministic, no word list on disk, so
    the cloud, the Mac and the tests agree."""
    m = NAME_EDIT_RE.search(rationale or "")
    if not m:
        return None
    old, new = m.group(1), m.group(2)
    reasons = []
    if new.count("(") != new.count(")"):
        reasons.append("cut_title")
    if len(new.split()) >= 5 or re.search(r"[:?!]", new) or new.rstrip().endswith("."):
        reasons.append("title_not_name")
    if " " not in old:
        opens = any(re.search(r"(?:^|[.!?]\s+)" + re.escape(old) + r"\b", t or "") for t in passage_texts)
        low = old.lower()
        if opens and (low in OPENERS or (len(low) > 5 and low.endswith(COMMON_ENDINGS))):
            reasons.append("not_a_name")
    return reasons
