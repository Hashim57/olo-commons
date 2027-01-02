// Text cleaning shared by the connectors. Pure functions, no I/O, so they can be
// unit tested with `deno test tests/` without starting the Edge Function.

// The HTML named entities that reach the ingester as text. DOAJ sends many abstracts with the publisher's
// HTML entities still in them ("&minus;2.41&plusmn;3.08", "0.5 &micro;g/(mL&middot;h)", "2.3&deg;C", "2&times;2",
// "An&eacute;l"), and until 14 December 2026 the table below knew thirteen names, so 8 of the 555 DOAJ atoms stored
// since 27 November carried them, on the page, in every answer that cited them and in Zeus's training text. The table
// now holds the Latin-1 letters, the Greek letters, the maths and typography entities and the spaces; a name it does
// not know still comes back unchanged, so nothing is invented.
const ENTITIES: Record<string, string> = {
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', ndash: '-', mdash: '-', hellip: '...', rsquo: "'", lsquo: "'", rdquo: '"', ldquo: '"',
  sbquo: "'", bdquo: '"', laquo: '«', raquo: '»', lsaquo: '‹', rsaquo: '›', prime: '′', Prime: '″', bull: '•', middot: '·', ensp: ' ', emsp: ' ', thinsp: ' ', zwnj: '', zwj: '', shy: '',
  copy: '©', reg: '®', trade: '™', sect: '§', para: '¶', dagger: '†', Dagger: '‡', permil: '‰', euro: '€', pound: '£', yen: '¥', cent: '¢', curren: '¤', iexcl: '¡', iquest: '¿', ordf: 'ª', ordm: 'º', brvbar: '¦', uml: '¨', macr: '¯', acute: '´', cedil: '¸', tilde: '˜', circ: 'ˆ',
  deg: '°', plusmn: '±', minus: '−', times: '×', divide: '÷', micro: 'µ', sup1: '¹', sup2: '²', sup3: '³', frac14: '¼', frac12: '½', frac34: '¾', not: '¬',
  le: '≤', ge: '≥', ne: '≠', equiv: '≡', asymp: '≈', sim: '∼', prop: '∝', infin: '∞', part: '∂', nabla: '∇', sum: '∑', prod: '∏', radic: '√', int: '∫', isin: '∈', notin: '∉', sub: '⊂', sup: '⊃', sube: '⊆', supe: '⊇', cap: '∩', cup: '∪', and: '∧', or: '∨', forall: '∀', exist: '∃', empty: '∅', ang: '∠', perp: '⊥', sdot: '⋅', lowast: '∗', oplus: '⊕', otimes: '⊗', larr: '←', rarr: '→', uarr: '↑', darr: '↓', harr: '↔', lArr: '⇐', rArr: '⇒', hArr: '⇔', loz: '◊', lceil: '⌈', rceil: '⌉', lfloor: '⌊', rfloor: '⌋', lang: '〈', rang: '〉', weierp: '℘', image: 'ℑ', real: 'ℜ', alefsym: 'ℵ', fnof: 'ƒ', oline: '‾', frasl: '⁄',
  Alpha: 'Α', Beta: 'Β', Gamma: 'Γ', Delta: 'Δ', Epsilon: 'Ε', Zeta: 'Ζ', Eta: 'Η', Theta: 'Θ', Iota: 'Ι', Kappa: 'Κ', Lambda: 'Λ', Mu: 'Μ', Nu: 'Ν', Xi: 'Ξ', Omicron: 'Ο', Pi: 'Π', Rho: 'Ρ', Sigma: 'Σ', Tau: 'Τ', Upsilon: 'Υ', Phi: 'Φ', Chi: 'Χ', Psi: 'Ψ', Omega: 'Ω',
  alpha: 'α', beta: 'β', gamma: 'γ', delta: 'δ', epsilon: 'ε', zeta: 'ζ', eta: 'η', theta: 'θ', iota: 'ι', kappa: 'κ', lambda: 'λ', mu: 'μ', nu: 'ν', xi: 'ξ', omicron: 'ο', pi: 'π', rho: 'ρ', sigmaf: 'ς', sigma: 'σ', tau: 'τ', upsilon: 'υ', phi: 'φ', chi: 'χ', psi: 'ψ', omega: 'ω', thetasym: 'ϑ', upsih: 'ϒ', piv: 'ϖ',
  Agrave: 'À', Aacute: 'Á', Acirc: 'Â', Atilde: 'Ã', Auml: 'Ä', Aring: 'Å', AElig: 'Æ', Ccedil: 'Ç', Egrave: 'È', Eacute: 'É', Ecirc: 'Ê', Euml: 'Ë', Igrave: 'Ì', Iacute: 'Í', Icirc: 'Î', Iuml: 'Ï', ETH: 'Ð', Ntilde: 'Ñ', Ograve: 'Ò', Oacute: 'Ó', Ocirc: 'Ô', Otilde: 'Õ', Ouml: 'Ö', Oslash: 'Ø', Ugrave: 'Ù', Uacute: 'Ú', Ucirc: 'Û', Uuml: 'Ü', Yacute: 'Ý', THORN: 'Þ', szlig: 'ß',
  agrave: 'à', aacute: 'á', acirc: 'â', atilde: 'ã', auml: 'ä', aring: 'å', aelig: 'æ', ccedil: 'ç', egrave: 'è', eacute: 'é', ecirc: 'ê', euml: 'ë', igrave: 'ì', iacute: 'í', icirc: 'î', iuml: 'ï', eth: 'ð', ntilde: 'ñ', ograve: 'ò', oacute: 'ó', ocirc: 'ô', otilde: 'õ', ouml: 'ö', oslash: 'ø', ugrave: 'ù', uacute: 'ú', ucirc: 'û', uuml: 'ü', yacute: 'ý', thorn: 'þ', yuml: 'ÿ', Yuml: 'Ÿ', OElig: 'Œ', oelig: 'œ', Scaron: 'Š', scaron: 'š',
};

// The C1 control characters (U+0080 to U+009F) are Windows-1252 bytes that reached a source as code points:
// on the Commons of 15 December 2026, data.gov descriptions read "\x91High\x92 accuracy" and "(1980\x962010)", a
// DOAJ abstract "each other\x92s roles" and a Gutenberg title "Un roman de coe\x9cur". Windows-1252 says which
// character each one is (the table below, with the quotes and dashes spelt as ENTITIES spells them); the five
// positions that table leaves undefined, and the C0 controls, become a space.
const CP1252: Record<number, string> = {
  0x80: '€', 0x82: "'", 0x83: 'ƒ', 0x84: '"', 0x85: '...', 0x86: '†', 0x87: '‡', 0x88: 'ˆ', 0x89: '‰', 0x8a: 'Š', 0x8b: '‹', 0x8c: 'Œ', 0x8e: 'Ž',
  0x91: "'", 0x92: "'", 0x93: '"', 0x94: '"', 0x95: '•', 0x96: '-', 0x97: '-', 0x98: '˜', 0x99: '™', 0x9a: 'š', 0x9b: '›', 0x9c: 'œ', 0x9e: 'ž', 0x9f: 'Ÿ',
};

/**
 * Characters that print nothing and break a word in two for the search index, the exact-quote check and the
 * reader: the soft hyphen ("environ\u00admentally", "bio\u00addiversity", "perí\u00adodo"), the zero-width space
 * ("Cyber \u200b\u200bBullying", "clini\u200bcaltr\u200bials.gov"), the direction marks and embeddings
 * ("Salamanca\u200e, España"; Arabic abstracts wrapped in \u202b...\u202c), the word joiner and the byte-order
 * mark. On the Commons of 15 December 2026, 75 atoms from ten sources carried one. These always go. The zero-width
 * joiner and non-joiner are different: Persian, Malayalam and Kannada write them between letters where they shape
 * the word (می\u200cشود), so they stay between two letters and go next to a space, a digit, ASCII punctuation (plus
 * the guillemets, the Arabic comma, semicolon and question mark, the curly quotes and the ellipsis) or the end of
 * the text ("\u200d he said"). That set is spelt out, not taken from a character class, so sql/032 reads it the
 * same whatever locale the database runs in (a Kannada virama is a mark, not punctuation, and the joiner after it
 * stays). Whitespace collapse runs after, so a stray mark between words leaves no double space.
 */
export const INVISIBLE_RE = /[\u00ad\u200b\u200e\u200f\u202a-\u202e\u2060-\u2064\u2066-\u2069\ufeff]/g;
const NON_LETTER = '\\s0-9!-/:-@\\x5b-\\x60{-~\u00ab\u00bb\u060c\u061b\u061f\u201c\u201d\u2018\u2019\u2026';
const JOINER_BEFORE_RE = new RegExp('(^|[' + NON_LETTER + '])[\\u200c\\u200d]+', 'g');
const JOINER_AFTER_RE = new RegExp('[\\u200c\\u200d]+(?=[' + NON_LETTER + ']|$)', 'g');
const CONTROL_RE = /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]/g;

/** The text without its invisible characters and with its Windows-1252 controls decoded; a clean text comes back unchanged. */
export function withoutInvisibles(s: unknown): string {
  return String(s ?? '')
    .replace(CONTROL_RE, (c) => CP1252[c.charCodeAt(0)] ?? ' ')
    .replace(INVISIBLE_RE, '')
    .replace(JOINER_BEFORE_RE, '$1')
    .replace(JOINER_AFTER_RE, '');
}

/**
 * Strip tags, decode the HTML entities (numeric, and the names in ENTITIES; Greek letters and the accented
 * Latin-1 letters are matched by exact case, "&Omega;" is not "&omega;"), take out the invisible characters and
 * decode the Windows-1252 controls (withoutInvisibles, after the entities so "&#173;" and "&#150;" are read too),
 * collapse whitespace. Never returns HTML.
 */
export function clean(s: unknown): string {
  return withoutInvisibles(String(s ?? '')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&#(\d+);/g, (_, n) => { const c = Number(n); return c > 31 && c < 0x10ffff ? String.fromCodePoint(c) : ' '; })
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => { const c = parseInt(h, 16); return c > 31 && c < 0x10ffff ? String.fromCodePoint(c) : ' '; })
    .replace(/&([a-zA-Z]+[0-9]*);/g, (m, name) => ENTITIES[name] ?? ENTITIES[name.toLowerCase()] ?? m))
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * A Wikinews extract keeps the footnote marks of its inline references as
 * plain text: "can be found here[1] (warning", "the United States [1], a
 * Colombian ally", "(EICTA, [1])", "under extreme stress.[1] They also say".
 * On the Commons of 14 December 2026, 52 of the 3,599 wikinews atoms carry
 * them (a two-digit mark at most; [1] in every one, [6] the highest). They
 * are read as words by the search index and quoted by Zeus as part of the
 * sentence. The mark goes, with the comma or space before it, so the
 * sentence reads as the writer wrote it. Wikinews only: "[8]-anuleno" in a
 * Spanish chemistry article and "[23]" in an arXiv abstract are not marks.
 */
export const FOOTNOTE_MARK_RE = /,?\s*\[\d{1,2}\]/g;

/** The text without Wikinews's footnote marks; a text without one comes back unchanged. */
export function withoutFootnoteMarks(s: unknown): string {
  return String(s ?? '').replace(FOOTNOTE_MARK_RE, '').replace(/\s+/g, ' ').trim();
}

/**
 * The maintenance tags editors leave inside a Wikipedia sentence. The REST
 * summary of English Wikipedia strips them; the Spanish one does not, and 16
 * of the 2,552 wikipedia_es atoms on the Commons of 14 December 2026 end a
 * sentence with "[cita requerida]" ("como drag queen.[cita requerida] Derya
 * Seyhan Arman es"). The English tags are listed too, in case the API changes.
 * The tag goes with the space before it; the punctuation stays where it was.
 */
export const MAINTENANCE_TAG_RE = /\s*\[(?:cita requerida|citation needed|aclaraci[oó]n requerida|clarification needed|verification needed|better source needed|sin fuente|fuente insuficiente|dead link|enlace roto|original research\?|according to whom\?|by whom\?|who\?|when\?|which\?|where\?|why\?|dubious(?: [^\]]{0,20})?|¿[^\]]{1,30}\?|nota \d{1,3}|n\.? ?\d{1,3})\]/gi;

/** The text without Wikipedia's inline maintenance tags; a text without one comes back unchanged. */
export function withoutMaintenanceTags(s: unknown): string {
  return String(s ?? '').replace(MAINTENANCE_TAG_RE, '').replace(/\s+/g, ' ').trim();
}

/**
 * A space left in front of a comma, a stop, a semicolon or a colon where the
 * extract dropped what stood there: a pronunciation or a name in another
 * script between the title and its comma ("Rickshaw Man , also released as",
 * "Eucharius Rösslin , a veces conocido como"), a footnote or a template at
 * the end of a sentence ("has won 162 seats . The DPA", "Population: 9,906 ;
 * 10,703 (2002 census)"), a formula ("for every , for large enough , any set").
 * On the whole Commons of 27 December 2026, 93 of the 11,374 wikipedia,
 * wikipedia_es and wikinews atoms carried one (111 places in their texts, every one read).
 * The space goes when a letter, a digit, a closing bracket or a closing quote
 * stands before it and a space or the end comes after the mark. A spaced
 * ellipsis ("I wish . . .", "to. . . Bush") is left as written: nothing in
 * front of its stops but another stop, or a stop next in line. Only these
 * three sources: in a library record or a data set description the same shape
 * has other causes and was not read.
 */
export const SPACED_PUNCTUATION_RE = /([\p{L}\p{N})"”'’\]]) ([,;:.])(?= |$)(?! \.)/gu;

/** The text without a space in front of its punctuation marks; a text without one comes back unchanged. */
export function withoutSpacedPunctuation(s: unknown): string {
  return String(s ?? '').replace(SPACED_PUNCTUATION_RE, '$1$2');
}

/**
 * A wiki link or template an editor left broken, which the Wikinews extract
 * keeps as written because the parser never recognised it: "{{w|Hakimullah
 * Mehsud]]", "{w|carbon monoxide}}", "[[w:Bucharest, Romania|Bucharest,
 * Romania]]", "{{w|BMW Sauber|Sauber}", "[[|Pakistani Talian|Taliban]]",
 * "[[Agence France-Presse|AFP] ]", "[US]]". On the Commons of 16 December
 * 2026, 10 of the 3,724 wikinews atoms carry one. The link becomes its label
 * (the last part between the bars), which is what the page shows and the
 * writer meant, and the brackets go.
 *
 * Two shapes, so that an ordinary bracket is left alone: a doubled opener or
 * a "w|" / "w:" prefix (BROKEN_LINK_RE), or a single opener with a doubled
 * closer (BROKEN_CLOSER_RE). "[they] would like" and "[1]" have neither. A
 * closer written with a space in it ("AFP] ]he") was the space after the
 * link, so it is put back after the label (BROKEN_LINK_SPACED_RE). A
 * template with parameters ("{{Map|lat=27.2|...}") keeps its "=" and is not
 * matched: it has no label to keep. Wikinews only: "[[144,12,12]]" in an
 * arXiv abstract is a code's parameters, and the braces of the LaTeX in
 * OpenAlex and DOAJ abstracts are not brackets.
 */
export const BROKEN_LINK_SPACED_RE = /(?:[{[]{2}\|?(?:w[|:])?|[{[]\|?w[|:])(?:[^{}[\]|=]{1,120}\|)*([^{}[\]|=]{1,120})[}\]] [}\]]/g;
export const BROKEN_LINK_RE = /(?:[{[]{2}\|?(?:w[|:])?|[{[]\|?w[|:])(?:[^{}[\]|=]{1,120}\|)*([^{}[\]|=]{1,120})[}\]]{1,2}/g;
export const BROKEN_CLOSER_RE = /[{[](?:[^{}[\]|=]{1,120}\|)*([^{}[\]|=]{1,120})[}\]]{2}/g;

/** The text with each broken wiki link replaced by its label; a text without one comes back unchanged. */
export function withoutBrokenWikiLinks(s: unknown): string {
  return String(s ?? '').replace(BROKEN_LINK_SPACED_RE, '$1 ').replace(BROKEN_LINK_RE, '$1').replace(BROKEN_CLOSER_RE, '$1').replace(/\s+/g, ' ').trim();
}

/**
 * The name of an image whose file no longer exists. When a Wikinews article
 * places a picture that has since been deleted from Wikimedia Commons, the
 * parser renders the link as the plain text "File:Name.jpg" and drops the
 * caption, and the extract keeps that text: "File:Oskar Lafontaine.jpg
 * Lafontaine was the Party chair of the SPD", "File:Ivory Billed
 * Woodpecker.jpg Thursday, April 28, 2005 Wildlife scientists confirmed".
 * On the Commons of 17 December 2026, 81 of the 3,751 wikinews atoms carry
 * one (62 at the very start of the text, where it also hid the dateline
 * from the strip that takes it off the body in 3 of them). The search index
 * reads the name as words, the page shows it and Zeus quotes it. The name
 * goes, from "File:" to the image extension, and the words around it close
 * up; a name may hold dots ("File:7.62x39 mm.jpg"), so the match runs to the
 * first extension that ends a word. Wikinews only: "file:" and "image:"
 * also open ordinary phrases in abstracts ("the committed image: every
 * conventional claim"), which have no extension after them and are not
 * matched, but the rule is kept to the source that has the problem.
 */
export const FILE_NAME_RE = /(?:^|(?<=\s))File:\s*[^|[\]{}]{1,120}?\.(?:jpe?g|png|gif|svg|tiff?|webp|ogg|ogv|webm|pdf)(?=\s|$|[.,;:)])/gi;

/** The text without the names of missing image files; a text without one comes back unchanged. */
export function withoutFileNames(s: unknown): string {
  return String(s ?? '').replace(FILE_NAME_RE, '').replace(/\s+/g, ' ').trim();
}

/**
 * A formula written twice. Springer Nature abstracts reach DOAJ with each
 * formula as its MathJax source followed by its rendering: "$$\pi $$ π",
 * "$$W^+W^-$$ W + W -", "$$92.4\%$$ 92.4 %", "$${\mathscr {O}}(10^{-12})$$
 * O(10-12)". On the Commons of 17 December 2026, 7 of the 577 doaj atoms
 * carry one (23 formulas), stored since 27 November; the search index reads
 * the backslashes and braces as part of the words, and a quote of the
 * sentence holds both copies. The source between the double dollars goes,
 * with the space after it, and the rendering, which is what the publisher's
 * page shows, stays. DOAJ only: a single dollar is currency in a Wikinews
 * article, and an arXiv abstract's maths goes through delatex instead.
 */
export const DOUBLED_FORMULA_RE = /\$\$[^$]{1,255}\$\$\s*/g;

/** The text without the MathJax source of each rendered formula; a text without one comes back unchanged. */
export function withoutDoubledFormulas(s: unknown): string {
  return String(s ?? '').replace(DOUBLED_FORMULA_RE, '').replace(/\s+/g, ' ').trim();
}

/**
 * Join a field that may be a string or a list of strings into one cleaned
 * string, dropping parts that repeat an earlier part. The Internet Archive
 * often returns the same description twice (Delpher newspaper records carry
 * it once per metadata copy), which doubled the text of most archive_org
 * atoms. A single string that is one block written twice in a row is
 * collapsed the same way. Each part loses the Archive's scan-quality notice
 * first (withoutScanNotice), and a part left without a word is dropped.
 */
export function joinParts(v: unknown): string {
  // A part with no word in it (the bare "31" or "39" the University of Toronto scans carry as their last part) says nothing.
  const parts = (Array.isArray(v) ? v : [v]).map(x => clean(withoutScanNotice(x))).filter(p => words(p).length > 0);
  const seen = new Set<string>();
  const kept: string[] = [];
  for (const p of parts) { const k = p.toLowerCase(); if (!seen.has(k)) { seen.add(k); kept.push(p); } }
  const s = kept.join(' ');
  const h = Math.floor((s.length - 1) / 2);
  if (s.length > 40 && s[h] === ' ' && s.slice(0, h) === s.slice(h + 1)) return s.slice(0, h);
  return s;
}

/**
 * The Internet Archive's scan-quality notice: "User reported error: book is
 * missing 79 pages", "User Reported Error: pages 382-383 missing". The
 * Archive's staff append it to a description part, after whatever the part
 * said, and it runs to the end of that part (sometimes the whole part, with
 * the missing pages listed one per line). It is about the scan, not the
 * work, so it is cut from each part before the parts are joined. Three of the
 * 39 archive_org atoms stored on 28 and 29 November 2026 carried one; two of
 * the four stored in all had nothing else in their body and were served as
 * verified.
 */
export const SCAN_NOTICE_RE = /\s*\buser[- ]reported errors?\s*:[\s\S]*$/i;

/** A description part with the Archive's scan-quality notice cut off; a part without one comes back unchanged. */
export function withoutScanNotice(part: unknown): string {
  return String(part ?? '').replace(SCAN_NOTICE_RE, '');
}

/** Words of two or more letters in any script, lower case; digits and punctuation are not words. */
export function words(s: unknown): string[] {
  return (String(s ?? '').toLowerCase().match(/[\p{L}\p{M}]{2,}/gu) || []);
}

/** How many distinct words a text has (the measure isStub uses). */
export function distinctWords(s: unknown): number {
  return new Set(words(s)).size;
}

export const STUB_MIN_DISTINCT = 6;     // fewer different words than this is a label, not a description
export const STUB_REPEAT_DISTINCT = 12; // below this many different words, a text made mostly of repeats is a stub...
export const STUB_REPEAT_RATIO = 0.4;   // ...when fewer than this share of its words are distinct
export const STUB_MIN_REST = 40;        // characters the body must still have once the title and the authors are taken out
export const STUB_LINK_REST = 160;      // characters a body holding a link, an email address or a domain must have once those are taken out

/** Links, email addresses and bare domains (example.org, www.example.org), the parts of a body that point elsewhere. */
export const LINK_RE = /https?:\/\/\S+|www\.\S+|[A-Za-z0-9_.+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+|\b[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*\.(?:com|org|net|info|ir|io|co|edu|gov|me|tk|ru|de|uk)\b(?:\/\S*)?/g;

/**
 * True when a body is a pointer, not a description: it holds a link, an email
 * address or a domain, and once those are taken out (and a text written twice
 * is read once) fewer than STUB_LINK_REST characters are left. Uploaders to
 * the Internet Archive often put a notice in the description field instead of
 * describing the item ("for details please visit example.org", the same
 * line with a contact email, "Raw Scan images of a Canister of the Sim
 * Collection: https://..."). On the 2026-11-05 snapshot 55 archive_org atoms
 * were of that kind (one notice was stored 21 times under different items),
 * some carried third-party email addresses, and no atom of any other source
 * matched the rule.
 */
export function isLinkNotice(body: unknown): boolean {
  const b = clean(body);
  if (!b.match(LINK_RE)) return false;
  let rest = b.replace(LINK_RE, ' ').replace(/\s+/g, ' ').trim();
  const h = Math.floor((rest.length - 1) / 2);
  if (rest.length > 20 && rest[h] === ' ' && rest.slice(0, h) === rest.slice(h + 1)) rest = rest.slice(0, h);
  return rest.length < STUB_LINK_REST;
}

export const RIGHTS_MAX_WORDS = 60; // a body with more words than this says something beyond its legal standing

/** The words of a sentence about an item's legal standing or the origin of its record, not about the item. */
// The French terms (25 December 2026): one openalex atom's whole abstract was the Numdam library's notice ("L'accès aux
// archives de la revue ... implique l'accord avec les conditions générales d'utilisation ... Toute utilisation commerciale
// ou impression systématique est constitutive d'une infraction pénale. Toute copie ... doit contenir la présente mention de
// copyright."), which says nothing about the paper; no other atom of the whole Commons matches the wider rule.
export const RIGHTS_RE = /\b(?:public domain|copyright(?:ed)?|all rights reserved|no known (?:copyright )?restrictions|metadata|crossref|source url|full record)\b|conditions générales d.utilisation|infraction pénale|tous droits réservés/i;

/**
 * True when a body is a rights notice, not a description: every sentence says
 * where the item stands legally or where its record came from, and there are
 * at most RIGHTS_MAX_WORDS words in all. The Internet Archive's journal scans
 * uploaded from CrossRef records carry one fixed description ("This paper is
 * in the public domain in USA. Metadata comes from the CrossRef API, see full
 * record in the source URL below."), which passes every other rule (19
 * distinct words, no link, no label) and says nothing about the paper. On the
 * 2026-11-11 snapshot 2 archive_org atoms were of that kind, both from the two
 * days since the connector started asking for licensed items only, and no
 * atom of any other source matched: a description that mentions copyright or
 * the public domain in passing has at least one other sentence, and a Wikidata
 * item ends with "Described in N Wikimedia projects".
 */
export function isRightsNotice(body: unknown): boolean {
  const b = oncely(clean(body));
  if (!b || words(b).length > RIGHTS_MAX_WORDS) return false;
  const sentences = b.split(/[.!?]\s+/).map(s => s.trim()).filter(Boolean);
  return sentences.length > 0 && sentences.every(s => RIGHTS_RE.test(s));
}

/** A notice that sends the reader to a library's terms of use ("conditions générales d'utilisation", "terms of use"). */
export const TERMS_OF_USE_RE = /conditions générales d.utilisation|\bterms (?:and conditions )?of use\b/i;

/**
 * True when a paper's abstract is a library's access notice and nothing else: a rights notice (isRightsNotice) that
 * points to terms of use. Narrower than isRightsNotice on purpose: a short real abstract can be one sentence about
 * metadata or copyright and read as a rights notice, while an abstract that is all legal standing and also points to
 * a library's terms of use is the notice itself. Used for doaj and openalex abstracts before "Published in ..." is
 * added to the content (with that sentence the body no longer reads as a notice, so isStub lets it through).
 */
export function isAccessNotice(abstract: unknown): boolean {
  return isRightsNotice(abstract) && TERMS_OF_USE_RE.test(String(abstract ?? ''));
}

/** An email address anywhere in a text (EMAIL_RE in zeus/quality.py). */
export const EMAIL_RE = /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/;

/**
 * True when a title, summary or content carries an email address. The Commons
 * stores no personal data (README, "Adding a source"), and an address in a
 * description is almost always a person's: the uploader's ("Anyone who can
 * identify the subject in this photograph is encouraged to contact me at
 * ...@example.com"), a book scanner's contact line, or a repository's take-down
 * notice stored in place of an abstract. On the 2026-11-12 snapshot 35 atoms
 * carried one (34 archive_org, 1 openalex), none of them a fact about the
 * item, and the "@" used as an alias mark in Indian court records ("RAM KUMAR @
 * RAMU") does not match. A short notice around a link or an
 * address is already a stub (isLinkNotice); this rule refuses the longer ones
 * too, whatever else they say, so no address is ever stored or served.
 */
export function hasEmailAddress(...parts: unknown[]): boolean {
  return parts.some(p => EMAIL_RE.test(clean(p)));
}

/** A court's name, or a judge's style, as a court order writes it ("HIGH COURT OF JUDICATURE AT PATNA", "COURT OF UTTARAKHAND AT NAINITAL", "SRI JUSTICE"). */
export const COURT_RE = /\b(?:high court|supreme court|court of judicature|district court|sessions? court|court of appeals?|tribunal|chief judicial magistrate|court of [a-z]+(?: and [a-z]+)? at [a-z]+|(?:mr\.?|mrs\.?|smt\.?|sri|dr\.?|the hon[’']?ble(?: mr\.?| mrs\.?| sri| dr\.?)?) justice)\b/i;

/** A case: the kind of filing ("Writ Petition", "Criminal Appeal", "Cr.Misc.") or a case number with its year ("No.27082 of 2005", "NO.3503/07", "No.66004-M of 2006"). */
export const CASE_RE = /\b(?:writ petition|criminal (?:appeal|revision|misc)|civil (?:appeal|writ|revision|misc)|special appeal|revision petition|misc\.? petition|cr\.? ?misc\.?|crl\.? ?m(?:isc)?\.?|w\.? ?p\.? ?(?:no|nos)|(?:no|nos)\.?\s*:?\s*\d+(?:[-/]\w+)?\s*(?:\/|of)\s*(?:19|20)?\d{2}(?:\d{2})?)\b/i;

/** The parties and the bench: "Versus", "Vs.", "Petitioner", "Respondent", "Appellant", "Hon'ble", "learned counsel", "S/o" and "W/o" (son of, wife of). */
export const PARTY_RE = /\b(?:versus|vs?\.)\s|\b(?:petitioner|respondent|appellant|applicant|accused|coram|between)s?\b|\bhon[’']?ble\b|\blearned counsel\b|\b[swdr]\/o\b/i;

/**
 * True when a text is a court record: it names a court (in the title or the
 * body), a case and the parties, all three. The Internet Archive mirrors the
 * Indian High Court judgments corpus (identifiers india.highcourt.judgement.*,
 * 78 atoms on the 2026-11-14 snapshot, 20 of them added on 13 November alone,
 * two thirds of what the source added behind the licence gate) as scanned
 * orders whose description is the OCR of the first page: "HIGH COURT OF
 * JUDICATURE AT PATNA Cr.Misc. No.25012 of 2008 AASHISH PRASAD SINHA Versus
 * THE STATE OF BIHAR ... This petitioner Aashish Prasad Sinha is a named
 * accused person in a case which has been registered under Section". The
 * Commons stores no personal data (README, "Adding a source"), and a court
 * order names private people as accused, petitioners and witnesses, with
 * their parentage and village; what it states is a ruling about them, not a
 * fact about the world a claim could be checked against. All three signs are
 * required because each alone is common in real text: on the snapshot the
 * rule refused 75 of the 78 orders (the other three are OCR too broken to
 * read, or list only the case numbers in the first 600 characters) and no
 * atom of any other source, and only five Wikinews and Wikipedia texts about
 * court cases carried two of the three signs.
 */
export function isCourtRecord(title: unknown, summary: unknown, content: unknown): boolean {
  const s = clean(summary), c = clean(content);
  const body = c.length >= s.length ? c : s;
  if (!body) return false;
  return COURT_RE.test(clean(title) + ' ' + body) && CASE_RE.test(body) && PARTY_RE.test(body);
}

export const CATALOGUE_MIN_LABELS = 3;    // a body with fewer "Label: value" fields than this is read as prose
export const CATALOGUE_MAX_WORDS_PER_LABEL = 5; // ...and one with more words than this per field is prose with headings (a structured abstract)

/** "Label: " fields: a capitalised word, up to three more words, a colon and a space ("Title: ", "Plaats van uitgave: ", "Gazette Type: "). */
export const LABEL_RE = /(?:^|\s)(?:[A-Z][\w'’.-]*(?: (?:[a-z]+|[A-Z][\w'’.-]*)){0,3}): (?=\S)/g;

/** A text written twice in a row ("X X"), read once; anything else unchanged. */
export function oncely(s: string): string {
  const h = Math.floor((s.length - 1) / 2);
  return s.length > 40 && s[h] === ' ' && s.slice(0, h) === s.slice(h + 1) ? s.slice(0, h) : s;
}

/**
 * True when a body is a catalogue record, not a description: a list of
 * "Label: value" fields with almost no words between the labels. The Internet
 * Archive holds library and government metadata records whose description
 * field is the record itself: Delpher newspaper issues ("Title: Algemeen
 * Handelsblad Datum: 22-05-1861 Editie: Dag Plaats van uitgave: Amsterdam
 * Uitgever: ... Nummer: 44") and Indian gazettes ("Gazette Type: Extraordinary
 * Date: 2022-05-26 Department: Home Election Department Subject: ..."). On the
 * 2026-11-07 snapshot 365 of the 999 archive_org atoms were of that kind, about
 * 14 more arriving a day, and no atom of any other source matched: a record
 * has at most 5 words per field (Delpher about 4.3), while the closest real
 * text, an abstract written as a list of citations, has 6.6, and a structured
 * abstract ("OBJECTIVE: ... METHODS: ...") has 19 or more. The claim such a
 * record would support ("the paper was published in Amsterdam") is in the
 * title and the date already; the body adds nothing a reader could check.
 */
export function isCatalogueRecord(body: unknown): boolean {
  const b = oncely(clean(body));
  const labels = (b.match(LABEL_RE) || []).length;
  if (labels < CATALOGUE_MIN_LABELS) return false;
  return words(b).length / labels <= CATALOGUE_MAX_WORDS_PER_LABEL;
}

export const SHELF_MIN_SEGMENTS = 5;          // a body divided into fewer parts than this is read as prose
export const SHELF_MAX_WORDS_PER_SEGMENT = 4; // ...and one with a part longer than this holds a sentence, not a shelf mark

/** Separators between the parts of a shelf mark or a path: a spaced dash of any length, a bar, a slash, a chevron or a double colon. */
export const SEGMENT_RE = /\s(?:[\u2013\u2014-]|\||\/|>|\u00bb|::)\s/;

/**
 * True when a body is a shelf mark, not a description: a path of short parts
 * joined by dashes, bars or slashes, such as the Karnataka State Archives
 * records on the Internet Archive ("Karnataka State Archives - Mysore -
 * Gazettes - Gazette-6 - HRS-Historical Record Section - R - 369 (ID 102517)",
 * written with spaced dashes). Each part is a name of at most four words and
 * there are at least five of them, so a sentence with one aside, or a dataset
 * publisher chain ("DOC/NOAA/NESDIS/NCEI > National Centers for Environmental
 * Information"), never qualifies. On the 2026-11-08 snapshot 76 archive_org
 * atoms were of that kind, about one more a day, and no atom of any other
 * source matched. Such a body says where a scan sits on a shelf, which the
 * title and the URL already say.
 */
export function isShelfMark(body: unknown): boolean {
  const segs = oncely(clean(body)).split(SEGMENT_RE).map(s => s.trim()).filter(Boolean);
  return segs.length >= SHELF_MIN_SEGMENTS && segs.every(s => words(s).length <= SHELF_MAX_WORDS_PER_SEGMENT);
}

/**
 * A library catalogue's physical description at the start of a body: pagination
 * with optional roman front matter and unnumbered groups ("ix, 203 pages",
 * "88 p.", "xlviii, 1021, [1] pages", "viii, 379 p., [5] leaves of plates",
 * "4 t. en 2 v.", "3 volumes in 6", "1 volume (unpaged)", "1 guide (191 p.)"),
 * illustration notes and the height in centimetres ("xv, 415 p. : ill. ; 24
 * cm"). Letters and digits are left for the rules that follow, so the pattern
 * cannot backtrack. The bracketed, Spanish and "in" forms were added on 16
 * December 2026 (11 archive_org atoms on that day's Commons started with one
 * the earlier pattern did not read, no atom of any other source).
 */
const PAGINATION_GROUP = String.raw`\[?(?:\d+|[xivlc]+)\]?`;
const PAGINATION_UNIT = String.raw`(?:p\.|pages?|v\.|t\.|volumes?|leaves|h\.|unnumbered (?:pages?|leaves))`;
const PAGINATION = String.raw`(?:${PAGINATION_GROUP}, )*${PAGINATION_GROUP} ${PAGINATION_UNIT}(?: of plates)?(?: (?:en|in) \d+(?: v\.)?)?`;
export const PHYSICAL_RE = new RegExp(String.raw`^(?:${PAGINATION}(?:, ${PAGINATION})*|volumes?|\d+ (?:volume|guide|portfolio) \((?:unpaged|\d+ p\.?)\))[^A-Za-z0-9]*(?:(?:ill\.?|illustrations|col\.|colou?r|maps?|ports?\.?|facsims?\.?|music|charts?|plates)[^A-Za-z0-9]*)*(?:\d+(?: x \d+)? cm\.?)?`, 'i');

/**
 * The catalogue's standard notes, which describe the book's apparatus and not
 * its subject: "Includes bibliographical references and index", "Includes
 * bibliographical references (p. lxxxii-lxxxvi) and indexes", "Includes
 * bibliographical references (v. 1, pages xv-xxiv; v. 3, p. xv-xix)",
 * "Includes bibliographical references in v. 2", "Bibliography: p. 174-175",
 * "Bibliography : p. [463]-467". Since 29 December 2026 the page reference
 * may be bracketed or roman and may list volumes, and the colon may be
 * spaced, as the Internet Archive's older MARC records write them.
 */
const PAGE_REF = String.raw`\[?(?:\d+|[xivlc]+)\]?(?: ?- ?\[?(?:\d+|[xivlc]+)\]?)?`;
export const CATALOGUE_NOTES_RE = new RegExp(String.raw`\bIncludes? (?:bibliographical references?|bibliography|bibliographies|index(?:es)?|discography|filmography)(?: \([^()]{0,80}\))?(?: and index(?:es)?)?(?: in v\. ?\d+)?\.?|\bBibliograph(?:y|ie|ia) ?: ?(?:p\.|pages?|S\.) ?${PAGE_REF}\.?`, 'gi');

/**
 * A cataloguer's citation of a part of the work, by the heading it has in the
 * book and the pages it fills: '"Index auctorum": v.[2], p. [xcii]-cv',
 * '"Noticia de la vida de Don Ramon Cabrera. Escrita por ... Don Juan de Dios
 * Gil de Lara": v. 1, p. [v]-xvi', '"List of fuller titles of books quoted in
 * the glossary": pages xxvii-xlvii', '"Roster of the Sherman brigade": p.
 * 933-1104'. The heading names a section, not what it says, so the note is
 * taken out before the body is measured (withoutCopyNotes). A quotation that
 * is followed by anything other than a volume and page reference is left
 * alone.
 */
export const PART_NOTE_RE = new RegExp(String.raw`"[^"]{3,200}" ?(?:\([^()]{0,40}\))? ?: ?(?:v\. ?\[?\d+\]?,? ?)?(?:p\.|pages?|S\.|l\.) ?${PAGE_REF}\.?`, 'g');

/**
 * The pagination note of a work in volumes: "Paged continuously", "Paged
 * continuously, incl. plates", "Paged continuously: 2 p. l., 102 p.; 2 p. l.,
 * [103]-214 p.; 2 p. l., [215]-442 p., 1 l". The tail is read only while it
 * is pagination (digits, brackets, "p.", "l.", "v.", "leaves", "pages").
 */
export const PAGED_NOTE_RE = /\bPaged continuously\b(?:,? incl\. plates)?(?: ?: ?(?:[\d\[\],.;\- ]|p\. l\.|p\.|l\b|v\.|leaves|pages?)+)?/g;

/**
 * A body with its physical description and catalogue notes taken out, so that
 * what is left is what the record says about the book itself; a body with no
 * physical description comes back unchanged. The Internet Archive's scanned
 * library books carry the MARC physical description as their description
 * ("ix, 203 pages : 24 cm Includes bibliographical references and index"),
 * which passes every other rule (six distinct words, no label, no link) and
 * says nothing a reader could check. On the 2026-11-08 snapshot 50 archive_org
 * atoms were only that, 32 more had a real summary after it (kept), and no
 * atom of any other source started with one.
 */
export function withoutPhysicalDescription(body: string): string {
  const m = body.match(PHYSICAL_RE);
  if (!m || !m[0].trim()) return body;
  return body.slice(m[0].length).replace(CATALOGUE_NOTES_RE, ' ').replace(/\s+/g, ' ').trim();
}

/**
 * A sentence that credits whoever made or uploaded the digital copy, or points
 * the reader to another page for the description: "Book digitized by Google
 * from the library of Harvard University and uploaded to the Internet Archive
 * by user tpb.", "Uploaded by Public.Resource.Org. Please see our page on the
 * California Building Standards Commission for more information on these
 * documents.", "This best novel is uploaded by Shaaheen Institute.", "Digital
 * copy created and uploaded by Gerard Arthus". It says who scanned the item,
 * nothing about the work, and the Archive's bulk uploaders write it as the
 * whole description, after the title. The sentence must start with the credit
 * (an optional subject such as "This book is", then the verb and "by"), at the
 * start of the body or after a sentence end, so a description that mentions a
 * scan in passing ("the plates were digitised by hand in 1990, and ...") is
 * left alone; the pointer must name a page or site. A dot inside a name
 * ("Public.Resource.Org") does not end the sentence. On the 2026-12-06 snapshot
 * (19,792 atoms) the rule turned 18 archive_org atoms into stubs and no atom
 * of any other source: 14 were the title and the Public.Resource.Org line (one
 * for each volume of the California Code of Regulations stored since 27
 * November, served as verified), 2 the Google credit alone, 2 an uploader's
 * name and a file name.
 *
 * Since 1 January 2027 the rule also reads the credit the military libraries
 * write after a quoted extract of the manual, with the library's address
 * after it and no stop before the address: '... nonnuclear warfare."
 * Digitized by the Combined Arms Research Library Digital Library, US Army
 * Combined Arms Center. http://cgsc.cdmhost.com/cdm/', '... accessory
 * equipment." Digitized by AHEC (U.S. Army Heritage Collections)
 * http://www.carlisle.army.mil/ahec/', "Digitized by http://www.afhso.af.mil/",
 * "Digitized from the microfilm by http://www.fultonhistory.com.",
 * "Originally digitized by unwcc.org". The sentence end before the credit may
 * be followed by a closing quotation mark; "originally" may come before the
 * verb and "from the microfilm" after it; a single capital letter's stop
 * ("U.S.") does not end the credit; and the credit ends at a sentence end, at
 * the end of the body, or at an address, which goes with it. Over the whole
 * live Commons of 1 January 2027 (32,965 atoms) the wider rule cuts a credit
 * from 57 archive_org bodies (35 of them it did not read before, each read:
 * army, air force and navy manuals, war crimes records, a flight nurses'
 * history and two newspaper runs) and from no
 * atom of any other source. The stored archive_org description goes through
 * it since the same day (archiveCandidates, sources.ts), so the credit is
 * not served as part of the passage; before that the rule was read in the
 * stub measure only.
 */
export const UPLOAD_CREDIT_RE = /(?:^|(?<=[.!?]\s)|(?<=[.!?]["\u201d']\s))(?:(?:this |the )?(?:best |digital )?(?:book|item|text|volume|novel|file|copy|scan|pdf)s?\s+(?:was\s+|is\s+|has been\s+|were\s+|are\s+)?)?(?:originally\s+)?(?:created and uploaded|digiti[sz]ed(?: from (?:the )?(?:original|microfilm|microfiche|print)s?(?: copy| edition)?)?|scanned|uploaded|contributed|archived)\s+by\s+(?:[^.!?\s]|\s(?!https?:\/\/)|(?<=\b[A-Z])\.|[.!?](?!\s|$))*(?:[.!?](?=\s|$)|(?=\s*https?:\/\/)|$)(?:\s*https?:\/\/[^\s]+)?|(?:^|(?<=[.!?]\s))please (?:see|visit) (?:our|the|this) (?:page|website|site|homepage)\b[^.!?]*(?:[.!?](?=\s|$)|$)/gi;

/** A body with its upload credits and "please see our page" pointers taken out; a body without one comes back unchanged. */
export function withoutUploadCredit(body: string): string {
  UPLOAD_CREDIT_RE.lastIndex = 0;
  if (!UPLOAD_CREDIT_RE.test(body)) return body;
  UPLOAD_CREDIT_RE.lastIndex = 0;
  return body.replace(UPLOAD_CREDIT_RE, ' ').replace(/\s+/g, ' ').trim();
}

export const FILE_MAX_WORDS_PER_TAG = 6; // a part between commas longer than this is a phrase, not a collection tag

/**
 * A quoted run of at least three characters standing on its own: opened at the start or after a space, a comma or a
 * bracket, closed before the end or a space, a comma or a stop, so an apostrophe inside a word ("Women's") opens nothing.
 */
export const QUOTED_RE = /(?:^|(?<=[\s,;:(]))(?:'[^']{3,}?'|"[^"]{3,}?"|‘[^’]{3,}?’|“[^”]{3,}?”)(?=$|[\s,;:.)])/g;

/** The field name the Indian digitisation projects write before the quoted file name. */
export const FILENAME_RE = /\bfile ?name\s*:/i;

/** A sentence end: a stop, a question mark or an exclamation mark followed by a space or the end. */
export const SENTENCE_END_RE = /[.!?](?:\s|$)/;

/**
 * True when a body is a file record, not a description: the item's file name
 * or title in quotation marks, with nothing around it but the names of the
 * collections it belongs to. The scanning projects of Indian libraries upload
 * to the Internet Archive with such descriptions ("SPS, SPS-Srinagar,
 * Funded-By-IKS-MoE,IKS-SPS Filename: 'Bharatiya Sangeet Ka Itihas Dr.Thakur
 * Jayadeva Singh Kolkata - Sangeet Research Academy'", "'Shola E Khamosh By
 * Kalidas Gupta Raza Urdu Poetry Bombay 1965 - Subh E Ummid Publications',
 * Nazki Collection"). They pass the licence gate (CC0) and every other rule:
 * enough distinct words, no label, no link, no shelf-mark separators, and the
 * quoted name is longer than the title, so the rest is long enough. The rule:
 * at least one quoted run with no sentence inside it; outside the quotes no
 * sentence end and, between commas, parts of at most FILE_MAX_WORDS_PER_TAG
 * words; and either the quotes hold half the body or a "Filename:" field names
 * them. On the 2026-11-15 snapshot 8 archive_org atoms were of that kind, 6 of
 * them stored since 11 November (about a third of what the source added), and
 * no atom of any other source matched. Such a body repeats the title and says
 * which shelf the scan came from, which the URL already says.
 */
export function isFileRecord(body: unknown): boolean {
  const b = oncely(clean(body));
  if (!b) return false;
  const quoted = b.match(QUOTED_RE) || [];
  if (!quoted.length) return false;
  if (quoted.some(q => SENTENCE_END_RE.test(q.slice(1, -1)))) return false;
  const rest = b.replace(QUOTED_RE, ' ').split(FILENAME_RE).join(' ');
  if (SENTENCE_END_RE.test(rest)) return false;
  const tags = rest.split(/[,;]/).map(s => s.trim()).filter(Boolean);
  if (tags.some(t => words(t).length > FILE_MAX_WORDS_PER_TAG)) return false;
  const quotedLength = quoted.reduce((n, q) => n + q.length, 0);
  return quotedLength * 2 >= b.length || FILENAME_RE.test(b);
}

/** A body that ends in one quoted run, with nothing or a part closed by a comma, a colon or a stop in front of it. Subexpression 1 is that part, 2 to 5 the quoted run. */
export const QUOTED_END_RE = /^(.*[,:;.])?\s*(?:'([^"“”]{3,})'|"([^"“”]{3,})"|‘([^‘’]{3,})’|“([^“”]{3,})”)\s*[.,]?$/;
export const QUOTED_TITLE_MIN_WORDS = 3;      // a shorter title is quoted in ordinary prose
export const QUOTED_TITLE_MIN_SHARE = 0.8;    // of the title's words found in the quoted run
export const QUOTED_TITLE_MAX_EXTRA = 4;      // words of the quoted run that are not in the title: a publisher, ".pdf"
export const QUOTED_TITLE_MAX_BEFORE = 12;    // words in front of it: the name of a collection, who digitised it

/**
 * True when a body is the item's own title in quotation marks, with at most the name of a collection in front of it.
 * isFileRecord reads a stop inside the quotes as a sentence and a collection name over six words as a phrase, so the
 * same projects' records passed it whenever the title held an abbreviation ("'Ujjwal Nilamani of Rupa Goswami by Pt.
 * Durga Prasad Sharma - Chaukhamba Sanskrit Pratishthan Delhi'") or the collection a long name ("Rare Books at Panini
 * Kanya Maha Vidyalaya Varanasi, 'Raja Nighantu By Indra Dev Tripathi 1982 Benaras - Krishnadas Academy'"). Knowing the
 * title settles both: on the live Commons of 26 December 2026 (30,131 atoms) 30 archive_org atoms are of this kind and
 * no atom of any other source, and the quoted run holds at least 82 percent of the title's words and at most one
 * more. The nearest real descriptions (the San Diego directories, which quote their own title pages) hold 71 percent
 * and add 13 words or more.
 */
export function isQuotedTitle(title: unknown, body: unknown): boolean {
  const tokens = (s: string) => s.toLowerCase().match(/[\p{L}\p{N}]+/gu) || [];
  const m = oncely(clean(body)).match(QUOTED_END_RE);
  if (!m) return false;
  const inside = tokens(m[2] ?? m[3] ?? m[4] ?? m[5]), named = new Set(tokens(clean(title)));
  if (named.size < QUOTED_TITLE_MIN_WORDS || tokens(m[1] ?? '').length > QUOTED_TITLE_MAX_BEFORE) return false;
  const has = new Set(inside);
  return [...named].filter(w => has.has(w)).length >= named.size * QUOTED_TITLE_MIN_SHARE && inside.filter(w => !named.has(w)).length <= QUOTED_TITLE_MAX_EXTRA;
}

/** A measurement with a unit followed by the side it measures: 'Dimensions are: 8 1/2" width by 11" height', "148.0 millimeters width", "220 millimeters diameter". */
export const DIMENSIONS_RE = /\bdimensions?\b(?:[^.;]|\.\d){0,80}\b(?:width|height|length|diameter|thickness)\b|\d\s*(?:"|''|”|inch(?:es)?|in\.|millimet(?:er|re)s?|mm|cm)\s*(?:in\s+)?(?:width|height|length|diameter|thickness)\b/i;

/** The weight of an object: "weight 1.9 grams", "weighs 32.3 grams", "weight 1,443.0 grams" (a decimal point does not end the clause). */
export const WEIGHT_RE = /\b(?:weight|weighs|weighing)\b(?:[^.;]|\.\d){0,40}\b(?:grams?|g|ounces?|oz|kilograms?|kg|pounds?|lbs?)\b/i;

/** The copyright status of a scanned American item: "No copyright notice evident", "No copyright notice or registration on file", "Public Domain under Rule 5 of the United States Copyright Statutes". */
export const COPYRIGHT_STATUS_RE = /\bno copyright (?:notice|registration)(?: or (?:notice|registration))?\b[^.;,]{0,20}\b(?:evident|found|filed|on file|appears|appeared|located)\b|\brule 5 of the (?:united states|u\.?s\.?) copyright\b/i;

/** An uploader placing their own work in the public domain: "This work was created by Jane Doe and is in the Public Domain", "Uploaded by Jane Doe and released under the Creative Commons License in the Public Domain", "Released into the Public Domain by Jane Doe". */
export const DEDICATION_RE = /\b(?:created|digiti[sz]ed|scanned|written|photographed|uploaded|e[- ]?text created) by [A-Z][\w.'’-]+(?: [A-Z][\w.'’-]+){1,3}\b[^.]{0,40}\b(?:and (?:is|are|was|released|placed|dedicated)|released)\b[^.]{0,60}\bpublic domain\b|\breleased (?:into|to|in) the public domain by [A-Z][\w.'’-]+(?: [A-Z][\w.'’-]+){1,3}\b/i;

/** The digitiser's credit on a scan: "Etext created by Jane Doe", "E-text created by Jane Doe". */
export const ETEXT_CREDIT_RE = /\be[- ]?text created by [A-Z]/i;

/**
 * True when a body is an item record, not a description: it describes a
 * scanned object as an object. One uploader to the Internet Archive puts his
 * own papers and belongings online under CC0 or a public domain mark, each
 * described by what it is, its dimensions and weight, its copyright status
 * and his dedication: "This is a Baptismal Certificate issued in the
 * Immaculate Conception Church, Astoria, New York, Form No. 314, dated 5
 * October, 1952, for ... No copyright notice evident, Public Domain under Rule
 * 5 of the United States Copyright Statutes", "Gaylord Library Card number
 * 55; 13 August 1982. Dimensions: 2 7/8" width by 4 7/8" height; weight 1.9
 * grams. E text created by ...", "This is a Poem written by ...; 19 February
 * 2000. This work was created by ... and is in the Public Domain under the
 * Creative Commons License". They pass the licence gate and every other rule
 * (a real sentence, enough distinct words, no label, no link, no quotes). On
 * the 2026-11-16 snapshot 57 archive_org atoms were of that kind, 54 of them
 * stored since 10 November (about seven a day, a quarter to a third of what
 * the source added), and no atom of any other source matched. Among them are a
 * baptismal certificate, a home inspection report with a street address, class
 * rosters and teaching records, which name private people (the Commons stores
 * no personal data), and the rest state the size and weight of a hubcap, an
 * ashtray or a warranty card, which no claim is checked against. The rule:
 * the copyright-status boilerplate, or the dedication, or the digitiser's
 * credit, or a dimensions clause together with a weight; a dimensions clause
 * alone is kept, because a paper measures proteins in nanometres and a news
 * story gives a display's size in inches.
 */
export function isItemRecord(body: unknown): boolean {
  const b = oncely(clean(body));
  if (!b) return false;
  return COPYRIGHT_STATUS_RE.test(b) || DEDICATION_RE.test(b) || ETEXT_CREDIT_RE.test(b) || (DIMENSIONS_RE.test(b) && WEIGHT_RE.test(b));
}

export const LIBRARY_MIN_HEADERS = 3;  // a body with fewer upper-case field headers than this is read as prose
export const LIBRARY_HEADER_WITHIN = 120; // ...and the first header must come this early (right after the title), or the capitals are prose

/** The field headers of a Library of Congress item page as a mirror copies them, in capitals, each followed by its value. */
export const LIBRARY_HEADER_RE = /(?:^|\s)(MEDIUM|CREATED \/ PUBLISHED|CONTRIBUTOR NAMES|SUBJECTS|NOTES|FORMAT|SOURCE|REPOSITORY|REPRODUCTION NUMBER|CALL NUMBER|DIGITAL ID|LCCN|CREDIT|RIGHTS|PROVENANCE|PART OF)(?=\s)/g;

/** The French library's shelf-mark field and the pointer to the union catalogue (Sudoc), neither of which prose contains. */
export const LIBRARY_SHELF_FIELD_RE = /\bCote du document\s*:|\bNotice (?:dans le )?Sudoc\b/;

/** The "More details" button of the Sevilla catalogue page, copied into the description (first, or after the issue's month: "Año 1960. Abril Más detalles PUBLICACIÓN ..."). */
export const LIBRARY_DETAILS_RE = /(?:^|\s)Más detalles\b/;

/** The fields of that catalogue page: shelf mark, physical description, classification, publication, the catalogue's name. */
export const LIBRARY_FAMA_FIELD_RE = /\b(?:SIGNATURA|DESCR\. FÍSICA|CLASIFICAC\.|PUBLICACIÓN)\s|\bCatálogo Fama\b/g;

export const LIBRARY_FAMA_MIN_FIELDS = 2; // a body with this many distinct Fama fields is the catalogue page even without its "Más detalles" button

/**
 * True when a body is a mirrored library record, not a description: the
 * fields of a Library of Congress item page copied into the Internet Archive's
 * description field with their headers in capitals, "L'Elegante valse
 * brillante MEDIUM 1 score CREATED / PUBLISHED 1843 SOURCE http://www.loc.gov/
 * item/2023798348/ Digital id: ['M1.A12 I'] CREDIT (Library of Congress) ...
 * RIGHTS The Library of Congress Music for the Nation: American Sheet Music,
 * ca. 1820-1860 collection is in the public domain ... PROVENANCE (this copy)
 * Mirrored from loc.gov with no processing." One mirror began uploading the
 * collection (some 60,000 pieces of sheet music) on 22 November 2026 and the
 * random walk stored 4 in two days. The headers carry no colon, so the
 * catalogue rule does not see them; the rights paragraph is long, so the
 * rights rule does not either; and the loc.gov link leaves more than enough
 * text behind for the pointer rule. What the record says beyond the title
 * (one score, a year) is in the title and the date already, and the rest is
 * the collection's licence and the mirror's own provenance. The rule: at least
 * LIBRARY_MIN_HEADERS distinct headers, the first within LIBRARY_HEADER_WITHIN
 * characters of the start, and a rights sentence (RIGHTS_RE) somewhere, since
 * every such record carries one. On the live Commons of 23 November 2026
 * (14,517 atoms) exactly the 4 records matched; no other atom of any source
 * has even two of these headers, and prose written in capitals would need
 * three of them in its first line and a rights sentence as well.
 *
 * Two European libraries copy their own catalogue pages the same way, with the
 * fields in their own language, and the narrower Archive search of 26 November
 * 2026 (ARCHIVE_EXCLUDED_COLLECTIONS in sources.ts) makes their scans about a
 * sixth of what the source offers. The Bibliothèque Sainte-Geneviève writes
 * the shelf mark and the union catalogue pointer ("440 p. ; In-8 Cote du
 * document : 8 SC SUP 57 (3) NOR Notice dans le Sudoc Autres documents liés :
 * ..."), and the Biblioteca de la Universidad de Sevilla copies its Fama
 * catalogue page from the "Más detalles" button on ("Más detalles PUBLICACIÓN
 * Madrid : Viuda de Hernando, 1892 DESCR. FÍSICA 424 p. ; 19 cm ... SIGNATURA
 * B Res.140146 Catálogo Fama"). The rule: a "Cote du document :" field or a
 * Sudoc notice anywhere in the body, or a body that opens with "Más detalles"
 * and names a Fama field (SIGNATURA, DESCR. FÍSICA, CLASIFICAC. or the
 * catalogue itself). On the live Commons of 26 November 2026 (15,820 atoms)
 * exactly the 5 archive_org records matched and no atom of any other source.
 *
 * The same library's newspaper issues (Sevilla's hemeroteca) copy the page
 * after the issue's month, so "Más detalles" is not the first word ("Año 1960.
 * Abril Más detalles PUBLICACIÓN Sevilla : ..."), and some copy it without
 * the button at all ("Año 1923. Abril PUBLICACIÓN Madrid : El liberal,
 * 1854-1939? DESCR. FÍSICA v. ; 48 cm Frequency Diario ..."). Since 14
 * December 2026 the button counts anywhere in the body, and a body with
 * LIBRARY_FAMA_MIN_FIELDS distinct Fama fields (PUBLICACIÓN and DESCR. FÍSICA,
 * say) is the page even without it; the field names are capitals followed by a
 * space, which prose does not write. On the live Commons of 14 December 2026
 * (23,994 atoms) that refuses 11 more archive_org atoms, all newspaper issues
 * from Sevilla's hemeroteca stored since 28 November (6 of them "El Liberal"),
 * and no atom of any other source.
 */
export function isLibraryRecord(body: unknown): boolean {
  const b = oncely(clean(body));
  if (!b) return false;
  const fama = new Set((b.match(LIBRARY_FAMA_FIELD_RE) || []).map(f => f.trim()));
  if (LIBRARY_SHELF_FIELD_RE.test(b) || (LIBRARY_DETAILS_RE.test(b) && fama.size > 0) || fama.size >= LIBRARY_FAMA_MIN_FIELDS) return true;
  const found = new Set<string>(); let first = -1;
  for (const m of b.matchAll(LIBRARY_HEADER_RE)) { found.add(m[1]); if (first < 0) first = m.index! + m[0].length - m[1].length; }
  if (found.size < LIBRARY_MIN_HEADERS || first > LIBRARY_HEADER_WITHIN) return false;
  return b.split(/[.!?]\s+/).some(s => RIGHTS_RE.test(s));
}

/**
 * The end of a clause in a catalogue note: a stop, a question mark or an
 * exclamation mark before a space, unless the stop closes one of the
 * abbreviations catalogues write ("v.", "p.", "t.p.", "cf.", "etc.", "ed.",
 * "pt.", a single letter, an initial), or a spaced double dash, the MARC
 * separator between contents and notes.
 */
export const NOTE_CLAUSE_END_RE = /(?<!\b(?:[A-Za-z]|p|pp|v|vol|vols|no|nos|ed|eds|cf|etc|pt|pts|t\.p|t\.-p|ill|col|ca|fl|jr|sr|st|mr|mrs|dr|rev|illus|facsim|port|ports))[.!?](?=\s)|\s--\s/i;
/** The same, capturing, so that String.split keeps the separators between the clauses. */
export const NOTE_CLAUSE_SPLIT_RE = new RegExp(`(${NOTE_CLAUSE_END_RE.source})`, 'i');

/**
 * A cataloguer's note about the copy in hand, where its title was read from,
 * or how its record was made, as library catalogues write them (MARC 500
 * notes): "Title from cover", "Title from spine and first page of text",
 * "Imprint varies", "Sub-title varies: ...", "Mode of access: Internet", "Vol.
 * 2 has title: ...", "Vol. 2 has special t.p.", "Bookplate of ...", "Signed on
 * flyleaf: ...", "VUL copy lacks title page", "Of this book 358 copies have
 * been printed", "cf. Pref.", "Gift of ..." at the start of a clause, the
 * boilerplate on a scan's condition ("Items with physical damage"), the
 * collation formula of an early printed book ("Signatures: pi⁴ a-y⁸ z¹⁰
 * A-E⁸ F⁴.", "Segn.: [pi]² a² B-2E¹² 2F¹⁰", since 29 December 2026, when the
 * bracketed volume number of "Vol. [2] has title: ..." was added too), and a
 * clause that is only the word "Microfiche" or "Microfilm" (MICROFORM_RE).
 * The phrases here are formulaic: prose about a subject does not say "Mode of
 * access" or "copy lacks", so they count anywhere in a clause, and
 * withoutCopyNotes cuts from the phrase to the end of its clause, nothing
 * before it. The "varies" notes and the gift note, which prose can use, count
 * only when they open the clause (VARIES_NOTE_RE, GIFT_NOTE_RE).
 */
export const COPY_NOTE_RE = /\btitle (?:from|taken from|supplied from|devised from) (?:the )?(?:cover|spine|caption|colophon|container|label|half[- ]title|t\.-?p\.|title page|title screen|first page|header|running title|wrapper|jacket|verso)|\bmode of access\s*:|\bbookplate of\b|\bsigned on (?:the )?(?:fly-?leaf|title page|t\.-?p\.|cover|verso)|\b(?:copy|copies) (?:lacks?|wanting|imperfect|has|have) (?:[\w'’-]+ )?(?:t\.-?p\.|title page|title-page|pages?|leaves|plates?|cover|wrappers?|errata|ms\.|manuscript|bookplate|signature|stamp|label|advertisements?)|\bimperfect copy\b|\bof this (?:book|edition|work|volume|number) \d[\d,]* copies\b|\b(?:vols?|v)\. ?\[?\d+\]?(?:-\[?\d+\]?)? (?:has|have|with) (?:(?:a )?special |(?:a )?separate |(?:a )?added |an? )?(?:t\.-?p\.|title page|title|imprint)|\b(?:special|added|separate|engraved) t\.-?p\.|\bcf\. pref\.?|\berrata slip\b|\badvertisements? on (?:p\.|pages?|endpapers|cover)|\bitems? with physical damage\b|\breproduction of (?:the )?original\b|\bphotocopy\. [A-Z]|\bno\. \d+ of (?:an edition of )?\d+ copies\b|\b(?:signatures|segn\.|collation) ?: /i;

/**
 * A note that is the whole clause, read only at its start: the catalogue's
 * "varies" notes ("Title varies: some vols. called Ensian", "Imprint varies",
 * "Sub-title varies: ...") and a gift note ("Gift of Rev. C.W. Sullivan,
 * '34."). Prose says "the title varies between editions" and "the gift of a
 * telescope" in the middle of a sentence, so there they are left alone; the
 * capital G keeps "gift of prophecy" at the start of a sentence too.
 */
export const VARIES_NOTE_RE = /^\s*(?:sub-?title|imprint|title|publisher|editors?|frequency|place of publication|numbering|spine title|cover title|caption title|running title|added t\.-?p\.|pagination|size) varies\b/i;
export const GIFT_NOTE_RE = /^\s*Gift of [A-Z]/;

/** A clause that is only the medium of a reproduction. */
export const MICROFORM_RE = /^\s*micro(?:fiche|film|form)s?\.?\s*$/i;

/**
 * A body with its cataloguer's notes taken out, so that what is left is what
 * the record says about the work; a body without one comes back unchanged.
 * Each clause (NOTE_CLAUSE_END_RE) is cut from its first note phrase to its
 * end, and the catalogue's standard notes about the apparatus
 * (CATALOGUE_NOTES_RE: "Includes index", "Includes bibliographical
 * references"), its citations of parts of the work (PART_NOTE_RE: '"Index
 * auctorum": v.[2], p. [xcii]-cv') and its pagination note (PAGED_NOTE_RE:
 * "Paged continuously") go too. On the live Commons of 29 December 2026
 * (31,559 atoms) the three notes added that day, with the collation formula
 * and the bracketed volume number in COPY_NOTE_RE, make 7 more archive_org
 * atoms stubs, each read, touch 97 archive_org bodies in all and no atom of
 * any other source. The Internet Archive's scanned library books carry
 * these notes as their description when the catalogue record had no summary.
 * On the live Commons of 14 December 2026 (23,994 atoms) the rule refuses 8
 * archive_org atoms and no atom of any other source: 4 of them stored since
 * 13 December (a journal whose body was "Title from cover Imprint varies
 * Supplements accompany most vols", a lexicon whose body was "Vol. 2 has
 * title: ... Advertisement of v. 2 signed: H. W. Torrey", a book of lectures
 * whose body named the private people who had owned it: "Bookplate of ...
 * Signed on flyleaf: ..., Toronto, 1885. Gift of Rev. ..."), and a book with
 * a real summary before or after its notes keeps it.
 */
export function withoutCopyNotes(body: string): string {
  // The separators are kept (the capturing group), so a body without a note comes back unchanged.
  const parts = body.split(NOTE_CLAUSE_SPLIT_RE);
  let cut = false;
  for (let i = 0; i < parts.length; i += 2) {
    const c = parts[i];
    if (MICROFORM_RE.test(c) || VARIES_NOTE_RE.test(c) || GIFT_NOTE_RE.test(c)) { parts[i] = ''; cut = true; continue; }
    const m = COPY_NOTE_RE.exec(c);
    if (m) { parts[i] = c.slice(0, m.index); cut = true; }
  }
  CATALOGUE_NOTES_RE.lastIndex = 0; PART_NOTE_RE.lastIndex = 0; PAGED_NOTE_RE.lastIndex = 0;
  if (!cut && !CATALOGUE_NOTES_RE.test(body) && !PART_NOTE_RE.test(body) && !PAGED_NOTE_RE.test(body)) return body;
  return parts.join('').replace(CATALOGUE_NOTES_RE, ' ').replace(PART_NOTE_RE, ' ').replace(PAGED_NOTE_RE, ' ').replace(/\s+/g, ' ').trim();
}

/**
 * True when a body is a Government Publishing Office hearing record, not a
 * description: the fields of a govinfo.gov page for a congressional hearing
 * copied into the Internet Archive's description, "Government Publishing
 * Office U.S. Congress Senate Committee on Judiciary CONFIRMATION HEARINGS ON
 * FEDERAL APPOINTMENTS Date(s) Held: 2002-05-09, 2002-05-23 107th Congress,
 * 2nd Session GPO Document Source: CHRG-107shrg86939 Superintendents of
 * Documents ID: Y 4.J 89/2 Related Items:", sometimes with the witnesses'
 * names and affiliations between the ID and "Related Items:" and the bills
 * after it. Every field is in the title, the date or the identifier already,
 * and what is left names people without saying anything about the hearing;
 * the catalogue rule does not see it because the committee, the title and the
 * witness list put many words between the few labels. The rule asks for both
 * signs: the body starts with the publisher's name and carries the "GPO
 * Document Source:" field. On the live Commons of 15 December 2026 (24,636
 * atoms) that is exactly the 13 archive_org records stored since 27 November
 * (3 of them served as verified) and no atom of any other source.
 */
export const HEARING_RECORD_START_RE = /^Government Publishing Office\b/;
export const HEARING_RECORD_FIELD_RE = /\bGPO Document Source: /;

export function isHearingRecord(body: unknown): boolean {
  const b = clean(body);
  return HEARING_RECORD_START_RE.test(b) && HEARING_RECORD_FIELD_RE.test(b);
}

/**
 * A catalogue's contents note for a work in volumes, stored as the whole
 * description: "v. 1. A-Hezekiah -- v. 2. Hi-Rossini -- v. 3. Rossmann-Zwyssig
 * -- v. 4. Supplement", "Contiene: Vol.1: T. I (1847. XI, 310 p.) -- T. II
 * (1847. 312 p.) -- Vol.2: T. III (1848. VIII, 9-306 p.)", "T.1. Das badische
 * Oberland.--T.2. Das badische Unterland". It says how the set is divided,
 * which the catalogue page says, and nothing about the work. The rule: once
 * the physical description, the catalogue notes and one leading label
 * ("Contiene:") are taken off, the body is two or more parts separated by
 * the MARC double dash, and every part starts with a volume mark (v., vol.,
 * t., pt., Bd., no., a number or a roman numeral, a stop or colon after it,
 * or a bracket; or an appendix, supplement, index or atlas named as a part).
 * A note that mentions volumes in a sentence ("Vol. 3
 * accompanied by an Appendix Reissued in 1903 as ..."), a list divided by
 * semicolons ("Vols. I-III edited by C.E. Doble; vols. IV-V, by D.W.
 * Rannie") and an imprint that varies by volume ("v. 2-7, Birmingham, E.
 * Arber") are kept. On the Commons of 16 December 2026 (25,400 atoms) the
 * rule matches 5 archive_org atoms and no atom of any other source.
 */
export const VOLUME_MARK_RE = /^(?:(?:v|vols?|t|pt|bd|no)\.? ?(?:\d+|[IVXLC]+)(?:-(?:\d+|[IVXLC]+))?(?:, pt\.? ?\d+)?(?:[.:]|(?= \())|(?:appendix|supplement|index|atlas)(?: to (?:v|vol|volume)\.? ?\d+)?[.:])/i;
export const VOLUME_SEPARATOR_RE = /\s*--\s*/;
export const CONTENTS_LABEL_RE = /^[A-Za-z]+(?: [a-z]+){0,2}: /;

export function isVolumeList(body: unknown): boolean {
  const b = clean(body);
  const m = b.match(PHYSICAL_RE);
  let rest = m && m[0].trim() ? b.slice(m[0].length) : b;
  rest = clean(rest.replace(CATALOGUE_NOTES_RE, ' ')).replace(/^[^A-Za-z0-9[]+/, '').replace(CONTENTS_LABEL_RE, '');
  const parts = rest.split(VOLUME_SEPARATOR_RE).map(p => p.trim()).filter(Boolean);
  return parts.length >= 2 && parts.every(p => VOLUME_MARK_RE.test(p));
}

/**
 * The notes a library catalogue writes about a serial (a periodical, an
 * annual, a set of minutes), as the Internet Archive copies them into a
 * scan's description: how the record was made ("Description based on: Vol.
 * 1, no. 3 (Jan. 1889)", "Latest issue consulted: 2012", "SERBIB/SERLOC
 * merged record", "ACQN: aq 94012243"), the title's history ("Vols. for
 * 1904- have title: ...", "Issued also in French under title: ...", "Merged
 * with: The law journal; to form: New law journal", "Continued by: ...",
 * "ISSN 0707-9338"), and who issued it ("Editors: 1860-1878, A. Petermann",
 * "Published: Berlin : Georg Reimer, 1902-", "Issued by: Presbyterian
 * Orphans' Home"). Unlike the copy notes (withoutCopyNotes) these run into
 * one another without a stop, so a clause cannot be cut; the body is read as
 * a whole instead. A strong marker is written only by a cataloguer and one is
 * enough; a weak marker could open a sentence of prose ("Editors:", "Merged
 * with", "Some issues", "Absorbed"), so SERIAL_MIN_WEAK different ones are
 * needed. The markers are read with their capitals, as the notes begin, and
 * each counts once however often it appears. On the live Commons of 28
 * December 2026 (31,076 atoms) 82 archive_org atoms are of this kind, read
 * one by one, about two more arriving a day, and no atom of any other source
 * matches; "he continues: ..." in a Wikinews report and "published: Rome :
 * Lazzarini, 1803" written twice in a real description were the two near
 * misses the capitals and the count-once rule keep out.
 */
export const SERIAL_STRONG_RES: RegExp[] = [
  /\b(?:SERBIB|PREMARC)\/SERLOC merged record\b/,
  /\bLatest issue consulted\b/,
  /\bDescription based on\b/,
  /\bACQN: /,
  /\bIssued also in [A-Z][a-z]+(?: and [A-Z][a-z]+)? under title\b/,
  /\bVols?\. for \d/,
  /\bISSN \d{4}-\d{3}[\dX]\b/,
  /\bFormed by the union of\b/,
  /\bContinued by: /,
];
export const SERIAL_WEAK_RES: RegExp[] = [
  /\bEditors?: [A-Z\d]/,
  /\bPublished(?: by)?: [A-Z]/,
  /\bIssued by: [A-Z]/,
  /\b(?:Imprint|Title|Sub-?title) varies\b/,
  /\bSome (?:issues|vols?\.|numbers) /,
  /\bEach (?:vol\.|volume|issue|no\.) (?:issued|has) /,
  /\bTitle from (?:cover|caption|masthead)\b/,
  /\bIssues? for \d/,
  /\bMode of access: /,
  /\bSupersedes\b/,
  /\bAbsorbed\b/,
  /\b(?:Suspended publication|Publication suspended)\b/,
  /\bIssued (?:jointly )?with: ?[A-Z]/,
  /\bIndexed (?:in|by): /,
  /\bto form(?: its)?:? [A-Z]/,
  /\bMerged with\b/,
  /\bSupplements accompany\b/,
  /\bHas supplements\b/,
  /\bContinues: /,
];
export const SERIAL_MIN_WEAK = 2;

/** True when a body is a catalogue's record of a serial, not a description of what it says. */
export function isSerialRecord(body: unknown): boolean {
  const b = clean(body);
  if (!b) return false;
  if (SERIAL_STRONG_RES.some(r => r.test(b))) return true;
  return SERIAL_WEAK_RES.filter(r => r.test(b)).length >= SERIAL_MIN_WEAK;
}

/**
 * The table of contents an uploader pastes into an Internet Archive item's
 * description, cut off from where it starts to the end of the body; a body
 * without one comes back unchanged. The list is the chapter headings of a
 * book with the page each starts on ("Preface xiii Summary of Change xv
 * Chapter 1 FULL-SPECTRUM OPERATIONS 1-1 Section I. TYPES AND COMBINATIONS
 * OF ARMY OPERATIONS 1-1", "How you fit in 1 Instruments and equipment 9
 * Pictorial drawings 30 Mathematics 56", "CHAPTER I. Facilities of the
 * Medical Department of the Navy . . . . . . 1"), or a "Contents" label with
 * the chapters named after it ("Table of Contents Author's Preface ... PART
 * I--OUR MENTAL MACHINERY Chapter 1: Thinking About Thinking; Chapter 2:
 * ..."). It names the parts of the book, which the scan's own pages do, and
 * says nothing about the book a reader could check; served as a passage it
 * puts "Pearl Harbor 63 The Solomons Campaign 66" beside a question about
 * naval medicine. The rule: an entry is a heading (CONTENTS_HEAD_RE: a
 * capital letter and up to 80 characters without a digit, a stop, a comma, a
 * semicolon or a bracket, after an optional "Chapter 3", "Appendix A" or "4."
 * mark)
 * followed, with or without leaders (dots, or the dashes and underscores a
 * typewritten contents page is ruled with and OCR breaks into pieces:
 * "Recommendations----- --- --- ------ 1", "Brevet Medal __ _______ ____ 6",
 * read 2 January 2027 in a navy awards manual), by a page mark
 * (CONTENTS_PAGE_RE: one to three digits, "1-1", a small roman numeral or
 * "A-1" as OCR reads it); CONTENTS_RUN_MIN entries in a row (CONTENTS_RUN_RE)
 * are the list, and a "Contents" label (CONTENTS_HEADING_RE) followed by such
 * a run within CONTENTS_LABEL_WITHIN characters, by the leaders of a contents
 * page within the same distance (CONTENTS_LEADERS_RE: "TABLES .. .. .. . . ...
 * . . . .. . CHAPTER I.", where a semicolon in a heading breaks the run, or
 * "Section Page 1. General Instructions Concerning Decorations, Medals,
 * Badges, Ribbons and Devices----------- ------", where the commas do), or by
 * CONTENTS_LABEL_MIN_CHAPTERS chapter marks (CONTENTS_CHAPTER_RE), begins it. A page mark of four digits is
 * never read, since "Jerry Thomas 1866 La Véritable Manière de faire le Punch
 * 1867" is a list of books with their years, and a year is what a list of
 * works carries. The cut runs to the end of the body: in every case read the
 * list was the last thing in the description, followed at most by a scanner's
 * credit. Only archive_org bodies go through it (archiveCandidates,
 * sources.ts): read over the whole live Commons of 31 December 2026 (32,512
 * atoms) the pattern matches 16 archive_org descriptions, each read (army
 * field manuals and training circulars, navy training courses, a country
 * study, two Borden Institute medical textbooks, a radiology textbook, a CIA
 * monograph, a naval medical history), and one data_gov dataset whose body
 * lists the classes of a land-cover raster with their codes ("Barren Land 41
 * Deciduous Forest 42 Evergreen Forest 43"), which is a legend and is kept by
 * leaving the other sources out. Of the 16, eight keep a description once the
 * list is gone (a publisher's blurb, a paragraph on a manual series, "This
 * manual was written for men in the Navy ...", a series name with its date),
 * and eight were only their title, number and date before the list, or
 * nothing at all, and fall to the stub rule (isStub); the TypeScript and the
 * Python mirror (zeus/quality.py) agree on every one.
 */
export const CONTENTS_HEAD_RE_SRC = '(?:(?:Chapter|CHAPTER|Part|PART|Section|SECTION|Appendix|APPENDIX|Table|TABLE)\\s+[A-Z\\d]{1,4}[.:]?\\s+|(?<![\\d-])\\d{1,3}\\.\\s+)?[A-Z][^\\d.,;:#()\\[\\]/\\n]{1,80}?';
export const CONTENTS_PAGE_RE_SRC = '(?:\\d{1,3}(?:\\s?-\\d{1,3})?|[ivxl]{1,6}|[A-Z]-[l1])';
export const CONTENTS_RUN_MIN = 5;
/** The leaders between a heading and its page mark: spaces and dots, or at least three dashes, underscores or tildes with the spaces OCR leaves between them (a single hyphen is a model number's, "Weapon carrier WC-51"). */
export const CONTENTS_LEADERS_SRC = '(?:[\\s.]{1,120}|[\\s.]{0,3}(?:[-_~][\\s.]{0,3}){3,80})';
export const CONTENTS_RUN_RE = new RegExp(`(?:${CONTENTS_HEAD_RE_SRC}${CONTENTS_LEADERS_SRC}${CONTENTS_PAGE_RE_SRC}(?:\\s+|$)){${CONTENTS_RUN_MIN},}`);
export const CONTENTS_HEADING_RE = /\b(?:Table of Contents|TABLE OF CONTENTS|Contents|CONTENTS)\b/g;
export const CONTENTS_CHAPTER_RE = /\b(?:Chapter|CHAPTER|Part|PART)\s+(?:\d{1,3}|[IVXL]{1,6})\b/g;
export const CONTENTS_LEADERS_RE = /(?:\.\s){4,}|\.{5,}|(?:[-_~]\s?){6,}/;
export const CONTENTS_LABEL_WITHIN = 300;
export const CONTENTS_LABEL_MIN_CHAPTERS = 3;

/** Where the table of contents starts in a body, or -1 when it has none. */
export function contentsListStart(body: string): number {
  const b = String(body ?? '');
  const run = CONTENTS_RUN_RE.exec(b);
  let start = run ? run.index : -1;
  CONTENTS_HEADING_RE.lastIndex = 0;
  for (let m = CONTENTS_HEADING_RE.exec(b); m; m = CONTENTS_HEADING_RE.exec(b)) {
    if (start >= 0 && m.index > start) break;
    const near = b.slice(m.index, m.index + CONTENTS_LABEL_WITHIN);
    CONTENTS_CHAPTER_RE.lastIndex = 0;
    const chapters = (b.slice(m.index).match(CONTENTS_CHAPTER_RE) || []).length;
    const runNear = start >= 0 && start - m.index <= CONTENTS_LABEL_WITHIN;
    if (runNear || CONTENTS_LEADERS_RE.test(near) || chapters >= CONTENTS_LABEL_MIN_CHAPTERS) { start = m.index; break; }
  }
  return start;
}

/** The body with its table of contents cut off; a body without one comes back unchanged. */
export function withoutContentsList(body: unknown): string {
  const b = String(body ?? '');
  const start = contentsListStart(b);
  return start < 0 ? b : b.slice(0, start).replace(/\s+$/, '');
}

/**
 * True when an atom would carry no knowledge: its body is a label, one word
 * or one line repeated, a notice that points elsewhere (isLinkNotice), a
 * catalogue record (isCatalogueRecord), a shelf mark (isShelfMark), a rights
 * notice (isRightsNotice), a file record (isFileRecord), an item record
 * (isItemRecord), a mirrored library record (isLibraryRecord), a hearing record (isHearingRecord), a contents note for a work in volumes (isVolumeList), a catalogue's record of a serial (isSerialRecord), or says nothing beyond the title, the authors, a
 * physical description (withoutPhysicalDescription) and the cataloguer's notes on the copy (withoutCopyNotes).
 * The Internet Archive search returns many uploads whose description is the
 * identifier, a file name or a word typed twice ("new book new book", "fhfh
 * fhfh", "P P"); a third of the archive_org atoms in the Commons on 2026-11-03
 * (330 of 892 in the snapshot) were of that kind, because a length check alone
 * is passed by anything repeated often enough. The measure is taken on the
 * longer of summary and content, never on their concatenation (the summary
 * is usually the start of the content, which would read as a repeat), and it
 * is calibrated on the snapshot so that every atom of every other source
 * passes (Wikidata's one-line items included). Every connector's candidates
 * go through it, so a tag dump or a template from any source is skipped too.
 */
export function isStub(title: unknown, summary: unknown, content: unknown, authors?: unknown): boolean {
  const s = clean(summary), c = clean(content);
  const body = c.length >= s.length ? c : s;
  if (!body) return true;
  const w = words(body), distinct = new Set(w).size;
  if (distinct < STUB_MIN_DISTINCT) return true;
  if (distinct < STUB_REPEAT_DISTINCT && distinct / w.length < STUB_REPEAT_RATIO) return true;
  if (isLinkNotice(body)) return true;
  if (isCatalogueRecord(body)) return true;
  if (isShelfMark(body)) return true;
  if (isRightsNotice(body)) return true;
  if (isFileRecord(body)) return true;
  if (isQuotedTitle(title, body)) return true;
  if (isItemRecord(body)) return true;
  if (isLibraryRecord(body)) return true;
  if (isHearingRecord(body)) return true;
  if (isVolumeList(body)) return true;
  if (isSerialRecord(body)) return true;
  // What the body says once the physical description, the cataloguer's notes, the title, the authors and the upload credits are taken out of it.
  let rest = ' ' + withoutCopyNotes(withoutPhysicalDescription(body)).toLowerCase() + ' ';
  const names = [title, ...(Array.isArray(authors) ? authors : [])].map(x => clean(x).toLowerCase()).filter(x => x.length >= 3);
  for (const n of names) rest = rest.split(n).join(' ');
  return withoutUploadCredit(rest.replace(/\s+/g, ' ').trim()).length < STUB_MIN_REST;
}

/**
 * OpenAlex rebuilds an abstract from its inverted index, and some publishers' abstracts reach it with the line
 * breaks of the source written out as the two characters backslash and n ("parts of \nthe organisation, such as
 * the British \nGeological Survey"), 3 of the 1,258 openalex atoms on the Commons of 18 December 2026. Read as
 * LaTeX, "\nthe" would be an unknown command and keep its letters, so these are turned into spaces first. A
 * backslash-n that starts a LaTeX command (\nabla, \neq, \nu, \not, \notin, \neg, \ni, \nmid) is left for delatex.
 */
export const ESCAPED_NEWLINE_RE = /\\n(?![a-zA-Z])|\\n(?=[a-zA-Z])(?!(?:abla|eq|e|u|ot|otin|eg|i|mid|exists|cong|leq|geq|sim|parallel|subseteq|supseteq|onumber|otag|ewline|olimits)(?![a-zA-Z]))/g;

/** The text with its written-out line breaks ("\n") turned into spaces; a text without them comes back unchanged. */
export function withoutEscapedNewlines(s: unknown): string {
  return String(s ?? '').replace(ESCAPED_NEWLINE_RE, ' ');
}

/**
 * A paper abstract's own heading, fused to its first sentence: "Abstract The focal ratio degradation...", "RESUMEN : En
 * este artículo...", "Summary: Pancreatic cancer...". 133 of the 2,053 doaj and openalex atoms on the Commons of
 * 25 December 2026 opened with one (86 doaj, 47 openalex), and a claim checked against such a passage quotes the heading
 * as if it were part of the first sentence. Only at the very start, and only before a capital, a digit or an opening
 * bracket or quote, so a sentence that begins "Abstract algebra" or "Summary statistics" is left as it is. A structured
 * abstract's own section names ("Background", "METHODS:") are not headings of the whole text and stay.
 */
export const ABSTRACT_LABEL_RE = /^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])/;

/** An abstract without the heading in front of it; a text without one comes back unchanged. */
export function withoutAbstractLabel(s: unknown): string {
  return String(s ?? '').replace(ABSTRACT_LABEL_RE, '');
}

/**
 * Section names and sentences run together in a paper's abstract. Publishers send abstracts whose sections were separate
 * paragraphs, and the break between them is gone when the markup goes: "...an adjustment.ResultsFour independent cohorts",
 * "BackgroundDementia is", "...are discussed.The analysis". 223 of the 8,705 pubmed, openalex, doaj and arxiv atoms on the
 * Commons of 25 December 2026 carried one or more. Without the space neither Zeus nor olo-answer finds the end of the
 * sentence, so two sentences are read, checked and quoted as one. Two rules, each only ever adding a space:
 * GLUED_HEADING_RE, a section name at the start of the text or of a sentence with the next word fused to it; and
 * GLUED_SENTENCE_RE, a stop between a word and a capitalised word. The second wants a real word before the stop (three small
 * letters at its end and none of the dots, slashes or colons of an address before it, seven letters when it starts with a
 * capital), a number of two digits or more, or a closing bracket, and an ordinary capitalised word after it that is not
 * itself followed by a fused stop, so "Clinical.Trials.gov", "Character.AI", "p.F99S", "10.1002/14651858.CD003316",
 * "St.Petersburg" and "mg.L-1" stay as they are. The letters are written out, so TypeScript, Python and Postgres read
 * the same (zeus/quality.py, sql/041).
 *
 * Every source since 27 December 2026 (index.ts applies it to each candidate's summary and content, sql/043 to what
 * was stored): the same break is lost in a data.gov description ("coordinate system.The specifications"), an Internet
 * Archive description, a Wikinews article and a Wikipedia extract ("en 2005.Según el Índice"). Read over the whole
 * Commons of that day, 68 atoms outside the paper sources carried one and every added space was right but two, both a
 * site name with its ending capitalised ("Silicon.Com", "GoldenPalace.Com"), so a stop before "Com", "Net" or "Org"
 * standing as a whole word is left alone (the suffix guard in GLUED_SENTENCE_RE).
 */
const UP = 'A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ';
const LOW = 'a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž';
export const GLUED_HEADING_RE = new RegExp(`(^|[.!?)\\]] ?)(Background(?:/Objectives?)?|Introduction|Objectives?|Aims?(?:/Objectives?)?|Purpose|Methods?|Methodology|Design|Results(?:/Findings)?|Findings|Discussion|Conclusions?|Interpretation|Significance|Data [Ss]ources|Data analysis|Review methods|Study sample|BACKGROUND|INTRODUCTION|OBJECTIVES?|AIMS?|PURPOSE|METHODS?|RESULTS|FINDINGS|DISCUSSION|CONCLUSIONS?|IMPORTANCE|SIGNIFICANCE|ABSTRACT)(?=[${UP}][${LOW}]|[AI] )`, 'g');
export const GLUED_HEADING_CAPS_RE = new RegExp(`(^|[.!?)\\]] ?)(Background|Introduction|Objectives?|Aims?|Purpose|Methods?|Results|Findings|Discussion|Conclusions?)(?=[${UP}]{2,}[ -])`, 'g');
export const GLUED_SENTENCE_RE = new RegExp(`((?:^|[ (\\["“])(?:[${LOW}][${LOW}${UP}'’-]*[${LOW}]{2}|[${UP}][${LOW}${UP}'’-]{4,}[${LOW}]{2}|[0-9]{2,})|[)\\]%])([.?!])(?!(?:Com|Net|Org)(?![${LOW}]))(?=[${UP}][${LOW}]+(?:[ ,:;'’/)-]|[.] |[.]?$)|[AIÀÉÓ] |[LDC]['’][${UP}${LOW}]|[${UP}]{4,}[ :])`, 'g');

/** The abstract with a space where a section name or a sentence ran into the next one; a text without one comes back unchanged. */
export function withSentenceSpaces(s: unknown): string {
  const spaced = (_: string, before: string, name: string) => (before && !before.endsWith(' ') ? before + ' ' : before) + name + ' ';
  return String(s ?? '').replace(GLUED_HEADING_RE, spaced).replace(GLUED_HEADING_CAPS_RE, spaced).replace(GLUED_SENTENCE_RE, '$1$2 ');
}

// LaTeX commands that are safe to replace by a plain-text spelling. Anything
// not listed is kept as its name without the backslash (\alpha -> alpha), which
// reads better in a summary than a stray backslash and still carries meaning;
// a space is put on either side of the name where it would otherwise fuse with
// a letter or a digit (s\sum_x -> s sum_x, \alpha\beta -> alpha beta), because
// LaTeX ends a command at the first non-letter and the plain text has no
// backslash left to show where one word ends.
// Why the delimiters, sizes and bare font commands (18 December 2026): the
// whole live Commons held 45 arXiv abstracts where a command the table did
// not know had fused with its argument or its neighbour, "langle k^2rangle",
// "f(x)lvert xranglelangle xrvert", "mathcal O(M)", "widetilde O(n^1/4)",
// "mathsfTPR_mc", "lfloorαNrfloor", "tfrac12", "ppropto e^-U",
// "P leftrightarrow Q", "an varepsilon-fraction", "by~citepguan2025monitoring".
const COMMANDS: Record<string, string> = {
  times: ' x ', cdot: ' . ', pm: ' +/- ', mp: ' -/+ ', leq: ' <= ', le: ' <= ', geq: ' >= ', ge: ' >= ', neq: ' != ', ne: ' != ',
  leqslant: ' <= ', geqslant: ' >= ', ll: ' << ', gg: ' >> ', lesssim: ' <~ ', gtrsim: ' >~ ', propto: ' proportional to ',
  approx: ' ~ ', sim: ' ~ ', simeq: ' ~ ', equiv: ' == ', to: ' -> ', rightarrow: ' -> ', leftarrow: ' <- ', Rightarrow: ' => ', mapsto: ' -> ',
  longrightarrow: ' -> ', Longrightarrow: ' => ', leftrightarrow: ' <-> ', Leftrightarrow: ' <=> ', iff: ' <=> ', implies: ' => ',
  infty: 'infinity', ldots: '...', cdots: '...', dots: '...', percent: '%', degree: ' degrees', circ: ' degrees', ell: 'l', prime: "'",
  // delimiters: the brackets they stand for
  langle: '\u27e8', rangle: '\u27e9', lvert: '|', rvert: '|', vert: '|', lVert: '\u2016', rVert: '\u2016', Vert: '\u2016',
  lfloor: '\u230a', rfloor: '\u230b', lceil: '\u2308', rceil: '\u2309', lbrace: '{', rbrace: '}', mid: ' | ', setminus: ' minus ',
  // sizes, which only tell the typesetter how tall a bracket is
  left: '', right: '', big: '', Big: '', bigg: '', Bigg: '', bigl: '', bigr: '', Bigl: '', Bigr: '', biggl: '', biggr: '', Biggl: '', Biggr: '',
  bigm: '', Bigm: '', biggm: '', Biggm: '',
  // fonts and decorations written without braces round a one-letter argument (\mathcal O, \widetilde O, \mathrm J)
  mathcal: '', mathbb: '', mathrm: '', mathbf: '', mathit: '', mathsf: '', mathtt: '', mathfrak: '', mathscr: '', boldsymbol: '', bm: '',
  hat: '', widehat: '', tilde: '', widetilde: '', bar: '', vec: '', dot: '', ddot: '', overline: '', underline: '', text: '', textit: '', textbf: '', textrm: '',
  textsc: '', texttt: '', emph: '', mbox: '', operatorname: '', ensuremath: '', rm: '', bf: '', it: '', sf: '', tt: '', cal: '',
  displaystyle: '', textstyle: '', scriptstyle: '', scriptscriptstyle: '', limits: '', nolimits: '', nonumber: '', notag: '',
  // variant Greek letters spell like the plain ones
  varepsilon: 'epsilon', varphi: 'phi', vartheta: 'theta', varrho: 'rho', varsigma: 'sigma', varpi: 'pi', varkappa: 'kappa',
  quad: ' ', qquad: ' ', ' ': ' ', ',': ' ', ';': ' ', ':': ' ', '!': '', '|': '\u2016', '&': '&', '%': '%', '$': '$', '#': '#', '_': '_', '{': '{', '}': '}', '\\': ' ',
};

// LaTeX accents -> the combining mark that, composed with the letter (NFC), gives the accented letter: \"o -> ö,
// \'{e} -> é, \c{c} -> ç, \v s -> š, \"\i -> ï. Why: on 11 December 2026 arXiv stored "Schr\"odinger" in a title and
// "M\'esz\'aros" in an abstract, because an accent is a backslash and a punctuation mark, which the command rule
// (a backslash and letters) never matched, so the backslash stayed in the text people read and search.
const ACCENTS: Record<string, string> = {
  '"': '̈', "'": '́', '`': '̀', '^': '̂', '~': '̃', '=': '̄', '.': '̇',
  u: '̆', v: '̌', H: '̋', c: '̧', k: '̨', r: '̊', d: '̣', b: '̱',
};
// A punctuation accent takes the next letter, braced or not; a letter accent needs braces or a space after it
// (\v{s} or \v s), or it would be the start of a word (\vec). \i and \j are the dotless letters an accent sits on; the
// space that ends an unbraced \i (na\"\i ve) is part of the command, not of the word.
const ACCENT_MARK = /\\(["'`^~=.])\s*(?:\{\s*(?:\\([ij])|([A-Za-z]))\s*\}|\\([ij]) ?|([A-Za-z]))/g;
const ACCENT_LETTER = /\\([uvHckrdb])(?:\s*\{\s*(?:\\([ij])|([A-Za-z]))\s*\}|\s+([A-Za-z]))/g;
const accented = (mark: string, letter: string) => (letter + ACCENTS[mark]).normalize('NFC');
// Letters LaTeX spells as commands.
const LETTERS: Record<string, string> = { ss: 'ß', o: 'ø', O: 'Ø', ae: 'æ', AE: 'Æ', oe: 'œ', OE: 'Œ', aa: 'å', AA: 'Å', l: 'ł', L: 'Ł', i: 'ı', j: 'ȷ' };

// Commands whose single argument should be kept as plain text and the wrapper dropped.
const UNWRAP = /\\(?:text|textit|textbf|textrm|textsc|texttt|emph|mathrm|mathbf|mathit|mathcal|mathbb|mathsf|mathtt|mathfrak|mathscr|boldsymbol|bm|hat|widehat|tilde|widetilde|bar|vec|dot|ddot|overline|underline|mbox|operatorname|ensuremath|url)\s*\{([^{}]*)\}/g;
// Commands whose argument is a key for the typesetter, not a word for the reader: a citation key, a label, a
// cross-reference ("by~\citep{guan2025monitoring}", "see~\eqref{eq:main}"). The whole command goes, with its
// optional argument.
const DROP = /\\(?:cite[a-zA-Z]*|label|ref|eqref|autoref|cref|Cref|pageref|footnotemark|index|vspace|hspace|hphantom|vphantom|phantom)\*?\s*(?:\[[^\]]*\]\s*)?\{[^{}]*\}/g;
// A tie (~) is LaTeX's unbreakable space when it joins two words or a word and a command ("Figure~1", "by~\cite").
const TIE = /(?<=[\p{L}\p{N}.,)\]])~(?=[\p{L}\p{N}(\\])/gu;
// Opening delimiters, which like a size or a bare font command take the space after them with them.
const OPENING = new Set(['langle', 'lvert', 'lVert', 'lfloor', 'lceil', 'lbrace']);
// Letters and digits, before or after which a bare command name would fuse into one word.
const WORDY = /[\p{L}\p{N}]/u;
// TeX writes its dashes as hyphens: "---" is the em dash of prose and "--" the en dash, which joins two names or two
// sides ("Karush--Kuhn--Tucker", "primal--dual", "Myers--Briggs") or two ends of a range ("1950--2003", "5.5M--1.01B").
// In plain text the en dash of a pair is a hyphen and the em dash a spaced hyphen. Writers also put "--" where they
// mean the em dash ("the model--and no knowledge of secret keys or model weights--to produce text"); a function word
// on either side of it tells that case from a pair, and a pair of content words that was meant as prose
// ("policy--unifying") keeps a hyphen, which still reads. 1,225 places in 448 of the 6,359 arXiv, OpenAlex and DOAJ atoms of 30 December 2026.
const DASH_WORDS = new Set(['a', 'an', 'the', 'and', 'or', 'but', 'nor', 'so', 'yet', 'to', 'of', 'in', 'on', 'at', 'by', 'for', 'from', 'with', 'into', 'onto', 'as', 'is', 'are', 'was', 'were', 'be', 'been', 'it', 'its', 'we', 'our', 'they', 'their', 'this', 'that', 'these', 'those', 'which', 'who', 'whose', 'where', 'when', 'while', 'if', 'then', 'than', 'not', 'no', 'even', 'such', 'all', 'each', 'both', 'only', 'also', 'via', 'per', 'one', 'two', 'over', 'under', 'about', 'after', 'before', 'without', 'within', 'here', 'there', 'thus', 'hence', 'often', 'rather', 'especially', 'including', 'namely', 'among', 'between', 'like', 'unlike', 'up', 'out', 'can', 'may', 'will', 'do', 'does', 'did', 'has', 'have', 'had', 'should', 'would', 'could', 'what', 'how', 'whether', 'because', 'since', 'until', 'though', 'although', 'despite', 'instead', 'indeed', 'finally', 'specifically', 'e.g', 'i.e']);
const RANGE_DASH_RE = /(?<=\d[A-Za-z%]{0,2})--(?=\d)/g;
const PAIR_DASH_RE = /([^\s-]+)--(?=([^\s-]+))/g;

/** TeX's dashes read as plain text, whitespace collapsed; a text without a double hyphen comes back unchanged. */
export function withoutTexDashes(s: unknown): string {
  let t = String(s ?? '');
  if (!t.includes('--')) return t;
  t = t.replace(/\s*---+\s*/g, ' - ').replace(RANGE_DASH_RE, ' to ');
  t = t.replace(PAIR_DASH_RE, (_, left: string, right: string) => {
    const l = left.match(/\p{L}[\p{L}.]*$/u), r = right.match(/^\p{L}[\p{L}.]*/u);
    const prose = (l && DASH_WORDS.has(l[0].replace(/\.$/, '').toLowerCase())) || (r && DASH_WORDS.has(r[0].replace(/\.$/, '').toLowerCase()));
    return left + (prose ? ' - ' : '-');
  });
  // what is left has a space on at least one side ("mobility-- is", "symmetries --in"): the em dash of prose again
  return t.replace(/\s*--+\s*/g, ' - ').replace(/ {2,}/g, ' ').trim();
}

/**
 * Turn the LaTeX found in arXiv titles and abstracts into readable plain text:
 * `$O(n \log n)$` -> `O(n log n)`, `\textit{in vivo}` -> `in vivo`,
 * `10^{-3}` -> `10^-3`, `\frac{a}{b}` -> `a/b`, `\alpha` -> `alpha`.
 * Idempotent: text with no LaTeX comes back unchanged apart from whitespace.
 */
export function delatex(s: unknown): string {
  let t = String(s ?? '');
  if (!/[\\$^_{}]|--/.test(t)) return t;
  // display and inline maths delimiters: keep the contents
  t = t.replace(/\\\[|\\\]|\\\(|\\\)/g, ' ');
  // dollar signs come in pairs around maths; an odd one is probably currency, leave it. Inside maths a tilde is a
  // space ("0.2~\leqslant~d"), not the "about" of prose ("~5 km"), so it becomes one there and nowhere else.
  if (((t.match(/\$/g) || []).length % 2) === 0) t = t.replace(/\$\$?([^$]*)\$\$?/g, (_, inner) => inner.replace(/(^|[^\\])~/g, '$1 '));
  // the tie between two words is a space; the dashes TeX writes as hyphen pairs are read above (withoutTexDashes)
  t = withoutTexDashes(t.replace(TIE, ' '));
  // accents: \"o -> ö, \'{e} -> é, \c{c} -> ç, \v s -> š, \"\i -> ï
  t = t.replace(ACCENT_MARK, (_, mark, di, braced, dotless, bare) => accented(mark, di || dotless || braced || bare));
  t = t.replace(ACCENT_LETTER, (_, mark, di, braced, spaced) => accented(mark, di || braced || spaced));
  t = t.replace(/\\begin\{[a-z*]+\}|\\end\{[a-z*]+\}/g, ' ');
  // citation keys, labels and cross-references carry nothing for the reader
  t = t.replace(DROP, '');
  // \frac{a}{b} -> a/b (one level; nested fractions fall through to brace removal); \frac12 and \tfrac ab -> 1/2, a/b
  t = t.replace(/\\(?:frac|dfrac|tfrac)\s*\{([^{}]*)\}\s*\{([^{}]*)\}/g, '$1/$2');
  t = t.replace(/\\(?:frac|dfrac|tfrac)\s*([0-9A-Za-z])\s*([0-9A-Za-z])(?![A-Za-z])/g, '$1/$2');
  t = t.replace(/\\sqrt\s*\{([^{}]*)\}/g, 'sqrt($1)');
  // unwrap formatting commands, repeated so nested ones unwrap too
  // the braces stay until the end, so an unwrapped word cannot fuse with a command before it (\subset\mathrm{int}X)
  for (let i = 0; i < 3; i++) t = t.replace(UNWRAP, '{$1}');
  // superscripts and subscripts: 10^{-3} -> 10^-3, x_{i} -> x_i, ^\circ -> degrees
  t = t.replace(/\^\\circ/g, ' degrees').replace(/([\^_])\{([^{}]*)\}/g, '$1$2');
  // \left. and \right. are an invisible bracket and its dot, which would otherwise end a sentence
  t = t.replace(/\\(?:left|right)\s*\./g, '');
  // named commands, letters and symbols. LaTeX ends a command at the first non-letter and swallows the spaces after
  // it, so an opening delimiter, a size or a bare font command takes the space after it with it ("\langle k" -> "⟨k",
  // "\mathcal O" -> "O"); a closing delimiter or a symbol keeps the text's own space; a name that stays a word keeps the text's own space and gets one where it would otherwise
  // fuse with a letter or a digit ("s\sum_x" -> "s sum_x", "\alpha\beta" -> "alpha beta"); a letter command is part
  // of its word ("Stra\ss e" -> "Straße").
  t = t.replace(/\\([a-zA-Z]+)(\s*)|\\([ ,;:!&%$#_{}|\\])/g, (m, name, ws, sym, at: number, whole: string) => {
    if (sym !== undefined) return COMMANDS[sym];
    if (name in LETTERS) return LETTERS[name] + ws;
    const out = name in COMMANDS ? COMMANDS[name] : name;
    if (!out || OPENING.has(name)) return out;
    if (!WORDY.test(out[out.length - 1])) return out + ws;
    const before = WORDY.test(out[0]) && at > 0 && (/[\p{L}\p{N})\]}]/u.test(whole[at - 1]) || whole.slice(Math.max(0, at - 2), at) === '}{') ? ' ' : '';
    const next = whole[at + m.length];
    // a command or a group right after it may print nothing round a word (\mathbb R, \mathrm{int}), so a backslash or
    // an opening brace next counts as a letter here
    return before + out + (ws || (next !== undefined && (WORDY.test(next) || next === '\\' || next === '{') ? ' ' : ''));
  });
  // what is left of the grouping braces carries no meaning in plain text
  t = t.replace(/[{}]/g, '');
  return t.replace(/\s+/g, ' ').trim();
}
