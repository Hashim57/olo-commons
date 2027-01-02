// deno test tests/
import { assert, assertEquals } from './_assert.ts';
import { clean, delatex, distinctWords, hasEmailAddress, isAccessNotice, isCatalogueRecord, isCourtRecord, isFileRecord, isHearingRecord, isItemRecord, isQuotedTitle, isSerialRecord, isVolumeList, contentsListStart, withoutContentsList, isLibraryRecord, isLinkNotice, isRightsNotice, isShelfMark, isStub, joinParts, oncely, SCAN_NOTICE_RE, UPLOAD_CREDIT_RE, withoutCopyNotes, withoutFootnoteMarks, withoutInvisibles, withoutMaintenanceTags, withoutSpacedPunctuation, withoutTexDashes, withoutBrokenWikiLinks, withoutAbstractLabel, withoutDoubledFormulas, withoutEscapedNewlines, withoutFileNames, withoutPhysicalDescription, withoutScanNotice, withoutUploadCredit, words, withSentenceSpaces } from '../functions/olo-ingest/text.ts';

Deno.test('clean strips tags, decodes entities and collapses whitespace', () => {
  assertEquals(clean('<p>Tom &amp; Jerry</p>\n\n  <b>run</b>'), 'Tom & Jerry run');
  assertEquals(clean('a &lt;b&gt; &quot;c&quot; &#39;d&#39; caf&#233; caf&#xe9; &nbsp;f'), 'a <b> "c" \'d\' caf\u00e9 caf\u00e9 f');
  assertEquals(clean(null), '');
  assertEquals(clean(undefined), '');
  assertEquals(clean(42), '42');
  assertEquals(clean('&unknown; stays'), '&unknown; stays');
});

Deno.test('clean decodes the entities DOAJ abstracts arrive with: maths, Greek, accents, spaces', () => {
  // the eight DOAJ atoms stored between 27 November and 1 December 2026 with entities still in them, in short
  assertEquals(clean('(&minus;2.41&plusmn;3.08 vs 1.66&plusmn;2.11 pg/mL)'), '(−2.41±3.08 vs 1.66±2.11 pg/mL)');
  assertEquals(clean('0.5 &micro;g/(mL&middot;h)'), '0.5 µg/(mL·h)');
  assertEquals(clean('increased by 2.3&deg;C'), 'increased by 2.3°C');
  assertEquals(clean('a 2&times;2 crossover design'), 'a 2×2 crossover design');
  assertEquals(clean('tumor necrosis factor &alpha; and (&Omega; = 8.6)'), 'tumor necrosis factor α and (Ω = 8.6)');
  assertEquals(clean('An&eacute;l Petzer, Sk&aring;ne, Schr&ouml;dinger'), 'Anél Petzer, Skåne, Schrödinger');
  // the case of the name tells the letter apart; an unknown case falls back to the lower-case name
  assertEquals(clean('&Delta;G and &delta;13C'), 'ΔG and δ13C');
  assertEquals(clean('&EACUTE;'), 'é');
  // spaces and invisible joiners become a space or nothing, never a stray character
  assertEquals(clean('aged &ge;&thinsp;18&thinsp;years'), 'aged ≥ 18 years');
  assertEquals(clean('zero&zwnj;width and soft&shy;hyphen'), 'zerowidth and softhyphen');
  assertEquals(clean('&frac12; cup, &sup2;, p &le; 0.05, &rarr; done'), '½ cup, ², p ≤ 0.05, → done');
  // a bare word with a semicolon is not an entity, and a name the table does not know stays as it came
  assertEquals(clean('ratio and; sum; &nosuch; x'), 'ratio and; sum; &nosuch; x');
});

Deno.test('clean takes out the invisible characters that split words and decodes Windows-1252 controls', () => {
  // the atoms found on the Commons of 15 December 2026, in short (75 atoms from ten sources)
  assertEquals(clean('an environ\u00admentally safe way'), 'an environmentally safe way');
  assertEquals(clean('Nicotinamide phosphoribosyl\u00adtransferase'), 'Nicotinamide phosphoribosyltransferase');
  assertEquals(clean('called Cyber \u200b\u200bBullying.'), 'called Cyber Bullying.');
  assertEquals(clean('https://www.clini\u200bcaltr\u200bials.gov; Unique'), 'https://www.clinicaltrials.gov; Unique');
  assertEquals(clean('provincia de Salamanca\u200e, España'), 'provincia de Salamanca, España');
  assertEquals(clean('\u202bالعدد\u202c 14 \u202bاملجلد\u202c'), 'العدد 14 املجلد');
  assertEquals(clean('notated as \u2060F/C\u2060.'), 'notated as F/C.');
  assertEquals(clean('\ufeffA title'), 'A title');
  // the numeric entities of the same characters are read first, so they go too
  assertEquals(clean('soft&#173;hyphen and zero&#x200b;width'), 'softhyphen and zerowidth');
  // joiners stay between two letters (Persian, Malayalam, Kannada shape words with them) and go anywhere else
  assertEquals(clean('پرداخته می\u200cشود. برای'), 'پرداخته می\u200cشود. برای');
  assertEquals(clean('ന\u200dറ\u200dറ എന്ന'), 'ന\u200dറ\u200dറ എന്ന');
  assertEquals(clean('Czech language: \u200d he said, warning'), 'Czech language: he said, warning');
  // a Kannada virama is a mark, not punctuation, so the non-joiner after it stays (archive_org, 15 December 2026)
  assertEquals(clean('ಸೈನ್ಸ್\u200cಗೆ ಆಭಾರಿ'), 'ಸೈನ್ಸ್\u200cಗೆ ಆಭಾರಿ');
  assertEquals(clean('\u00abMot\u200c\u00bb and \u201cword\u200d\u201d'), '\u00abMot\u00bb and \u201cword\u201d');
  assertEquals(clean('Subject: Géog.\u200b & Hist. nat.\u200b.'), 'Subject: Géog. & Hist. nat..');
  assertEquals(clean('\u200cstart and end\u200d'), 'start and end');
  assertEquals(clean('14\u200c15'), '1415');
  // Windows-1252 bytes stored as code points: quotes, dashes, the ellipsis and the ligature
  assertEquals(clean('with \x91High\x92 accuracy'), "with 'High' accuracy");
  assertEquals(clean('manuscript \x93Quantifying the rate\x94 submitted'), 'manuscript "Quantifying the rate" submitted');
  assertEquals(clean('Average (1980\x962010) annual'), 'Average (1980-2010) annual');
  assertEquals(clean('Un roman de c\x9cur par Marat'), 'Un roman de cœur par Marat');
  assertEquals(clean('and so on\x85 the end'), 'and so on... the end');
  assertEquals(clean('each other&#146;s roles'), "each other's roles");
  // an undefined position and a C0 control become a space, never a character that was not there
  assertEquals(clean('a\x81b and c\x01d'), 'a b and c d');
  // the replacement character is a sign of a text already damaged at the source; it stays
  assertEquals(clean('a�b'), 'a�b');
  // text with none of them comes back unchanged
  assertEquals(clean('Coral reefs recover after bleaching.'), 'Coral reefs recover after bleaching.');
  assertEquals(withoutInvisibles('Coral reefs recover after bleaching.'), 'Coral reefs recover after bleaching.');
});

Deno.test('clean never lets a tag through', () => {
  const out = clean('<script>alert(1)</script><img src=x onerror=alert(1)>text');
  assertEquals(/<[^>]+>/.test(out), false);
  assertEquals(out, 'alert(1) text');
});

Deno.test('delatex leaves plain text alone', () => {
  assertEquals(delatex('Coral reefs recover after bleaching.'), 'Coral reefs recover after bleaching.');
  assertEquals(delatex('Costs rose to $5 million.'), 'Costs rose to $5 million.');
  assertEquals(delatex(null), '');
});

Deno.test('delatex removes maths delimiters and keeps the contents', () => {
  assertEquals(delatex('runs in $O(n \\log n)$ time'), 'runs in O(n log n) time');
  assertEquals(delatex('where $$x = y$$ holds'), 'where x = y holds');
  assertEquals(delatex('and \\(a + b\\) and \\[c\\]'), 'and a + b and c');
});

Deno.test('delatex unwraps formatting commands and fractions', () => {
  assertEquals(delatex('measured \\textit{in vivo} and \\textbf{in vitro}'), 'measured in vivo and in vitro');
  assertEquals(delatex('$\\mathrm{CO}_2$ at $\\frac{1}{2}$ pressure'), 'CO_2 at 1/2 pressure');
  assertEquals(delatex('$\\sqrt{2}$ and $10^{-3}$ and $x_{i}$'), 'sqrt(2) and 10^-3 and x_i');
  assertEquals(delatex('\\emph{\\textbf{nested}} words'), 'nested words');
});

Deno.test('delatex turns LaTeX accents into the accented letters', () => {
  // The two shapes arXiv stored on 11 December 2026: a punctuation accent on a bare letter, with and without braces.
  assertEquals(delatex('Simulation-Free Schr\\"odinger Bridges'), 'Simulation-Free Schrödinger Bridges');
  assertEquals(delatex("Maros--M\\'esz\\'aros problems"), 'Maros-Mészáros problems');
  assertEquals(delatex("Poincar\\'{e} and Erd\\H{o}s and Schr\\\"{o}dinger"), 'Poincaré and Erdős and Schrödinger');
  assertEquals(delatex('Fran\\c{c}ois, \\v{S}koda, \\v s, \\u{a}, \\~n, \\`a, \\^o, \\=a, \\.z, \\k{e}, \\r{a}'), 'François, Škoda, š, ă, ñ, à, ô, ā, ż, ę, å');
  // The dotless i takes the accent; the letter commands spell their letters.
  assertEquals(delatex('na\\"\\i ve, na\\"{\\i}ve, \\ss, \\o, \\O, \\ae, \\oe, \\aa, \\l, \\i'), 'naïve, naïve, ß, ø, Ø, æ, œ, å, ł, ı');
  // Not accents: a vector, an omega, an apostrophe in prose, and text with no backslash at all.
  assertEquals(delatex('$\\vec{x}$ and $\\omega$ and $\\overline{v}$'), 'x and omega and v');
  assertEquals(delatex("the model's \"quoted\" claim"), "the model's \"quoted\" claim");
  // Idempotent on its own output.
  assertEquals(delatex('Schrödinger'), 'Schrödinger');
});

Deno.test('delatex reads a tilde inside maths as a space and leaves the about-tilde of prose alone', () => {
  // The shape a Springer abstract carried into DOAJ on 11 December 2026.
  assertEquals(delatex('range $$0.2~\\leqslant ~d_\\text {CoB}~\\leqslant ~1.4$$ nm'), 'range 0.2 <= d_CoB <= 1.4 nm');
  assertEquals(delatex('about ~5 km from $x$'), 'about ~5 km from x');
});

Deno.test('delatex spells symbols and keeps unknown command names', () => {
  assertEquals(delatex('$\\alpha \\approx 0.5$ and $T \\to \\infty$'), 'alpha ~ 0.5 and T -> infinity');
  assertEquals(delatex('$a \\leq b$, $c \\neq d$, $5 \\times 10^{6}$'), 'a <= b, c != d, 5 x 10^6');
  assertEquals(delatex('at $90^\\circ$'), 'at 90 degrees');
  assertEquals(delatex('\\begin{equation} E = mc^2 \\end{equation}'), 'E = mc^2');
  assertEquals(delatex('50\\% of \\$3 \\& more'), '50% of $3 & more');
});

Deno.test('delatex spells the delimiters, drops the sizes and spaces a bare command off its neighbours', () => {
  // The shapes the live Commons held on 18 December 2026, once the backslashes had gone: "langle k^2rangle",
  // "f(x)lvert xranglelangle xrvert", "lfloorαNrfloor", "lceill/krceil", "ssum_x", "P leftrightarrow Q".
  assertEquals(delatex('similar to $\\langle k^2\\rangle/\\langle k\\rangle$ in networks'), 'similar to ⟨k^2⟩/⟨k⟩ in networks');
  assertEquals(delatex('$H(s) = -(1-s)\\sum_{i=1}^n X_i + s\\sum_x f(x)\\lvert x\\rangle\\langle x\\rvert$'), 'H(s) = -(1-s) sum_i=1^n X_i + s sum_x f(x)|x⟩⟨x|');
  assertEquals(delatex('at most $\\lfloor \\alpha N\\rfloor/N$ and $\\lceil l/k\\rceil$ and $\\lVert x\\rVert$'), 'at most ⌊alpha N⌋/N and ⌈l/k⌉ and ‖x‖');
  assertEquals(delatex('$\\left(\\frac{a}{b}\\right)^2$, $\\bigl((\\log n)^{\\varrho+1}/n\\bigr)$, $\\left. f \\right|_{x=0}$'), '(a/b)^2, ((log n)^rho+1/n), f |_x=0');
  assertEquals(delatex('$P \\leftrightarrow Q$ and $\\pi_i \\propto w_i^\\gamma$ and $\\delta \\lesssim \\epsilon$'), 'P <-> Q and pi_i proportional to w_i^gamma and delta <~ epsilon');
  assertEquals(delatex('$\\alpha\\beta$ and $2\\pi r$ and $x\\in S$'), 'alpha beta and 2 pi r and x in S');
  // A name before a command that prints nothing keeps its space (arXiv eb1ae269 on 20 December 2026).
  assertEquals(delatex('a bounded convex open set $\\Omega\\subset\\mathbb R^N$, $N\\ge2$'), 'a bounded convex open set Omega subset R^N, N >= 2');
  assertEquals(delatex('each compact $K\\subset\\mathrm{int}X$ and $\\|v\\|_\\Sigma$ and $\\|\\nabla f(x)\\|$'), 'each compact K subset intX and ‖v‖_Sigma and ‖nabla f(x)‖');
});

Deno.test('delatex reads a bare font command, a variant Greek letter, a braceless fraction and a tie', () => {
  // "mathcal O(M)", "widetilde O(n^1/4)", "mathrmd_TV", "mathsfTPR_mc", "an varepsilon-fraction", "tfrac12",
  // "by~citepguan2025monitoring" on the Commons of 18 December 2026.
  assertEquals(delatex('cost $\\mathcal O(M)$ and $\\widetilde O(n^{1/4})$ samples'), 'cost O(M) and O(n^1/4) samples');
  assertEquals(delatex('with $\\mathrm d_{TV}(P,Q) \\ge \\varepsilon$ and $\\mathsf{TPR}_{mc}$'), 'with d_TV(P,Q) >= epsilon and TPR_mc');
  assertEquals(delatex('from $0, 1, \\tfrac12, \\tfrac13, \\ldots$ and $\\frac ab$'), 'from 0, 1, 1/2, 1/3, ... and a/b');
  assertEquals(delatex('proposed by~\\citep{guan2025monitoring}, see~\\eqref{eq:main} and Figure~1'), 'proposed by , see and Figure 1');
  assertEquals(delatex('in the $1.45--2.42$ range, with i.i.d.\\ weights'), 'in the 1.45 to 2.42 range, with i.i.d. weights');
  // A tilde that means "about" is left as written.
  assertEquals(delatex('about ~5 km from $x$'), 'about ~5 km from x');
});

Deno.test('withoutTexDashes reads the dashes TeX writes as hyphen pairs (arXiv, OpenAlex and DOAJ, 30 December 2026)', () => {
  // the en dash of a pair of names or sides is a hyphen; the em dash of prose, written "---" or as a "--" with a
  // function word beside it or a space on one side, is a spaced hyphen; a range of numbers reads "to"
  assertEquals(withoutTexDashes('Karush--Kuhn--Tucker (KKT) point'), 'Karush-Kuhn-Tucker (KKT) point');
  assertEquals(withoutTexDashes('a computable primal--dual residual and the Cramér--von Mises criterion'), 'a computable primal-dual residual and the Cramér-von Mises criterion');
  assertEquals(withoutTexDashes('the G--Equivariant Gromov--Wasserstein distance on Lorenz--96 with C_2--actions'), 'the G-Equivariant Gromov-Wasserstein distance on Lorenz-96 with C_2-actions');
  assertEquals(withoutTexDashes('both existing baselines---symmetric LFHT and closeness testing---require more samples'), 'both existing baselines - symmetric LFHT and closeness testing - require more samples');
  assertEquals(withoutTexDashes('Employee voice -- the discretionary expression of ideas -- creates value'), 'Employee voice - the discretionary expression of ideas - creates value');
  assertEquals(withoutTexDashes('access to the model--and no knowledge of secret keys or model weights--to produce text'), 'access to the model - and no knowledge of secret keys or model weights - to produce text');
  assertEquals(withoutTexDashes('a high-stakes commercial setting--e.g., whether to describe it'), 'a high-stakes commercial setting - e.g., whether to describe it');
  assertEquals(withoutTexDashes('total LDH and LDH5--the worse the parameters; graph symmetries --in terms of its automorphism group-- make it'), 'total LDH and LDH5 - the worse the parameters; graph symmetries - in terms of its automorphism group - make it');
  assertEquals(withoutTexDashes('the Life Span Study (1950--2003) of encoders of 5.5M--1.01B parameters, 94--98% coverage, 4.91x--13.68x faster'), 'the Life Span Study (1950 to 2003) of encoders of 5.5M to 1.01B parameters, 94 to 98% coverage, 4.91x to 13.68x faster');
  // no double hyphen, nothing changes; a single hyphen is never touched
  for (const t of ['Simulation-Free Schrödinger Bridges', 'a state-of-the-art encoder-decoder', '']) assertEquals(withoutTexDashes(t), t);
  assertEquals(withoutTexDashes(null), '');
  // delatex applies it, also to a text with no other LaTeX in it
  assertEquals(delatex('Hamilton--Jacobi--Bellman Equations for Controlled Stochastic Systems'), 'Hamilton-Jacobi-Bellman Equations for Controlled Stochastic Systems');
});

Deno.test('withoutEscapedNewlines turns a written-out line break into a space and leaves a LaTeX command alone', () => {
  assertEquals(withoutEscapedNewlines('parts of \\nthe organisation, such as the British \\nGeological Survey'), 'parts of  the organisation, such as the British  Geological Survey');
  assertEquals(withoutEscapedNewlines('a \\nabla f and $x \\neq y$ and $\\nu$'), 'a \\nabla f and $x \\neq y$ and $\\nu$');
  assertEquals(withoutEscapedNewlines('no break here'), 'no break here');
  assertEquals(clean(delatex(withoutEscapedNewlines('BGS\u2019s forerunner, a \\nbranch of the Ordnance \\nSurvey'))), 'BGS\u2019s forerunner, a branch of the Ordnance Survey');
});

Deno.test('delatex then clean gives a readable arXiv title', () => {
  const raw = 'A $\\mathcal{O}(1)$ Bound for\n  $\\ell_1$-Regularised &amp; Sparse Models';
  assertEquals(clean(delatex(raw)), 'A O(1) Bound for l_1-Regularised & Sparse Models');
});

Deno.test('joinParts drops repeated parts and collapses a string written twice', () => {
  const rec = 'Title: Rotterdamse courant Datum: 15-05-1802 Editie: Dag Plaats van uitgave: Rotterdam Nummer: 58';
  assertEquals(joinParts([rec, rec]), rec);
  assertEquals(joinParts(rec + ' ' + rec), rec);
  assertEquals(joinParts(['Part one.', 'Part two.']), 'Part one. Part two.');
  assertEquals(joinParts(['Same.', '<b>same.</b>', 'Other.']), 'Same. Other.');
  assertEquals(joinParts('Short ok. Short ok.'), 'Short ok. Short ok.');
  assertEquals(joinParts(undefined), '');
});

Deno.test('joinParts cuts the Archive scan-quality notice from each part and drops a part with no word in it', () => {
  // The description arrays of three University of Toronto scans, read from archive.org/metadata on 29 November 2026.
  const hymnal = ['User reported error: book is missing 79 pages', 'Includes indexes', 'Contains: No. 562, "O God of earth and altar", by G. K. Chesterton', '31'];
  assertEquals(joinParts(hymnal), 'Includes indexes Contains: No. 562, "O God of earth and altar", by G. K. Chesterton');
  const garner = ['Includes bibliographical references.\n\nUser Reported Error: pages 382-383 missing', 'Imprint varies: v. 2-7, Birmingham, E. Arber. --v. 8, Westminster, A. Constable', '39'];
  assertEquals(joinParts(garner), 'Includes bibliographical references. Imprint varies: v. 2-7, Birmingham, E. Arber. --v. 8, Westminster, A. Constable');
  const lee = ['User Reported Error: Book is missing the following pages:<br />\n1. The facing pair of pages 94 and 95.<br />\n2. The facing pair of pages 280 and 281 (at the end of Book IV, Chapter XIV).<br />', '"Based on a series of six lectures ... delivered before the University of Oxford during the summer term of 1909."', '39'];
  assertEquals(joinParts(lee), '"Based on a series of six lectures ... delivered before the University of Oxford during the summer term of 1909."');
  // A part that is only the notice, or only a number, leaves nothing; the essay collection stored as verified on 28 November 2026 was exactly that.
  assertEquals(joinParts(['User reported error: This book has at least 40 missing pages, a lot of pages have been scanned twice.', '31']), '');
  // The words "error" and "reported" in a description are not the notice.
  const prose = 'The first edition reported an error in table 3, corrected here; users reported it within a week.';
  assertEquals(withoutScanNotice(prose), prose);
  assertEquals(SCAN_NOTICE_RE.test(prose), false);
  assertEquals(withoutScanNotice(undefined), '');
  assertEquals(joinParts(['Vol. 2', '1901']), 'Vol. 2', 'a part with a word stays, a bare year goes');
});

/* ---------- isStub: the quality gate every candidate passes before it is embedded ---------- */

Deno.test('isStub: one word or one line repeated is a stub, as are a label and an empty body', () => {
  // real archive_org descriptions from the 2026-11-03 snapshot
  for (const [t, s] of [['New Book', 'new book new book'], ['adult1010', 'adult1010 adult1010'], ['patronyt', 'P P'], ['allianz-travelss', 'fhfh fhfh'], ['0925', 'm m'], ['The Apple Store', ':) :)'],
    ['Hazrat Ummul Baneen', 'Author: Sayyid Saeed Akhtar Rizvi Author: Sayyid Saeed Akhtar Rizvi']]) {
    assert(isStub(t, s, s), `${t}: ${s}`);
  }
  assert(isStub('Art and Heart', 'Art and Heart. Subjects: Poetry', 'Subjects: Poetry'));
  assert(isStub('Anything', '', ''));
  assert(isStub('Anything', undefined, null));
  // a long text made of one tag repeated is still a stub, however long
  assert(isStub('Tags', 'radio drama season picks '.repeat(12), 'radio drama season picks '.repeat(12)));
});

Deno.test('isStub: a body that only repeats the title and the author is a stub', () => {
  assert(isStub('Hydropower Engineering Module 5 CE IIT Kharagpur', 'Hydropower Engineering Module 5 CE IIT Kharagpur', 'Hydropower Engineering Module 5 CE IIT Kharagpur', ['IIT Kharagpur']));
  assert(isStub('A Short Title', 'A Short Title by Jane Q. Writer', 'A Short Title by Jane Q. Writer', ['Jane Q. Writer']));
});

/* ---------- withoutUploadCredit: an upload credit or a pointer to another page is not a description ---------- */

Deno.test('isStub: a body that is the title and an upload credit is a stub', () => {
  // archive_org atoms stored between 26 October and 6 December 2026, read through the public REST API on 6 December.
  const ccr = 'California Code of Regulations, (Vol. 20), Title 15, Crime Prevention and Corrections';
  const pro = ccr + ' Uploaded by Public.Resource.Org. Please see our page on the California Building Standards Commission for more information on these documents.';
  assert(isStub(ccr, pro.slice(0, 600), pro), 'the Public.Resource.Org line (14 volumes, one served as verified)');
  const google = 'Book digitized by Google from the library of Harvard University and uploaded to the Internet Archive by user tpb.';
  assert(isStub('Su i principii direttivi di un nuovo Codice di procedura penale', google, google), 'the Google credit alone');
  const jaal = 'This best novel is uploaded by Shaaheen Institute . All Right Reserved.';
  assert(isStub('Jaal Ka Muqabla', jaal, jaal), 'an uploader and a rights line');
  const tantric = "Collection of Tantric Works. Uploaded by Yogendra Sharma, 'Baglamukhi Rahasyam 1st Edition 1964 - Pitambara Peeth'";
  assert(isStub('Baglamukhi Rahasyam 1st Edition 1964 Pitambara Peeth', tantric, tantric), 'a collection name, an uploader and the file name');
  // The credit is cut from the measure only, not from the text: a real description with a credit after it is kept.
  const gimbels = 'Gimbels, letter dated 26 November, 1958, to a customer about the delivery of a winter coat ordered from the catalogue, with the store manager\'s apology for the delay and a credit note for the postage. Digital copy created and uploaded by Gerard Arthus.';
  assert(!isStub('Gimbels Letter 26 November 1958', gimbels, gimbels), 'a description followed by a credit');
  assertEquals(withoutUploadCredit(gimbels), gimbels.replace(' Digital copy created and uploaded by Gerard Arthus.', ''));
  // The pointer sentence goes on its own; the credit after the title is mid-sentence, and it is isStub that takes the title out first.
  assertEquals(withoutUploadCredit(pro), ccr + ' Uploaded by Public.Resource.Org.');
  assertEquals(withoutUploadCredit('Uploaded by Public.Resource.Org. Please see our page on the California Building Standards Commission for more information on these documents.'), '');
});

Deno.test('withoutUploadCredit leaves a description that mentions a scan or a contributor in passing', () => {
  // data_gov, arxiv, openalex, wikinews and gutenberg texts the rule must not touch (none of the 19,213 atoms of other sources on the 2026-12-06 snapshot matched).
  for (const prose of [
    'The plates were digitised by hand in 1990, and the text was checked against the first edition.',
    'Games uploaded by human players of all levels are won 11-20% of the time at the same difficulty.',
    'The rise was contributed by the response of autotrophic respiration, which was closely correlated with the increase in belowground NPP.',
    'Please see the Data Set Revisions section of this document for detailed information.',
    'For the full schedule please visit our website at the address below.',
  ]) {
    assertEquals(withoutUploadCredit(prose), prose, prose);
    assertEquals(UPLOAD_CREDIT_RE.test(prose), false, prose);
    UPLOAD_CREDIT_RE.lastIndex = 0;
  }
  assertEquals(withoutUploadCredit(''), '');
});

Deno.test('withoutUploadCredit: a credit after a quoted extract, with the library address after it, goes with the address', () => {
  // archive_org atoms on the live Commons of 1 January 2027, read through the public REST API that day (57 bodies carried one; these are the shapes).
  const carl = 'FM 23-71 Rifle Marksmanship 1964-07-31 "This manual provides guidance for developing the rifle marksmanship proficiency of the individual soldier and is applicable to both nuclear and nonnuclear warfare." Digitized by the Combined Arms Research Library Digital Library, US Army Combined Arms Center http://cgsc.cdmhost.com/cdm/';
  assertEquals(withoutUploadCredit(carl), carl.slice(0, carl.indexOf(' Digitized')), 'a closing quotation mark after the sentence end, no stop before the address');
  const carl2 = carl.replace('Center http', 'Center. http');
  assertEquals(withoutUploadCredit(carl2), carl.slice(0, carl.indexOf(' Digitized')), 'the address after the stop goes with the credit');
  const ahec = 'TM 9-1305-200 Small-Arms Ammunition 1961 "The information is required for the identification, operation, use, and care of the howitzer, carriage, ammunition, and accessory equipment." Digitized by AHEC (U.S. Army Heritage Collections) http://www.carlisle.army.mil/ahec/';
  assertEquals(withoutUploadCredit(ahec), ahec.slice(0, ahec.indexOf(' Digitized')), 'a single capital letter\'s stop ("U.S.") does not end the credit');
  const notes = ahec + ' Supersedes FM 5-15, 26 F \'65 Superseded by FM 5-15, 27 Je \'72 Paperbound';
  assertEquals(withoutUploadCredit(notes), ahec.slice(0, ahec.indexOf(' Digitized')) + ' Supersedes FM 5-15, 26 F \'65 Superseded by FM 5-15, 27 Je \'72 Paperbound', 'what follows the address is kept');
  assertEquals(withoutUploadCredit('TM 1-205 Air Navigation 1940-09-24 "This manual covers aeronautics for the flying personnel connected with aviation." Digitized by http://www.afhso.af.mil/'), 'TM 1-205 Air Navigation 1940-09-24 "This manual covers aeronautics for the flying personnel connected with aviation."', 'the credited party is an address');
  assertEquals(withoutUploadCredit('Many issues are present, although there may be some that are missing. Published in Fulton, New York. Digitized from the microfilm by http://www.fultonhistory.com.'), 'Many issues are present, although there may be some that are missing. Published in Fulton, New York.');
  assertEquals(withoutUploadCredit('Records of United States military commissions for investigating and prosecuting Axis war crimes. Reel 93 is missing. Originally digitized by unwcc.org'), 'Records of United States military commissions for investigating and prosecuting Axis war crimes. Reel 93 is missing.');
  assertEquals(withoutUploadCredit('Washington: Government Printing Office, 1947. Digitized by Google Books Cover title'), 'Washington: Government Printing Office, 1947.', 'a catalogue note with no stop between runs into the credit and goes with it');
  // a credit mentioned in prose, or a scan that is the subject of the sentence, is left alone (wikinews, gutenberg and arxiv atoms of the same day)
  for (const prose of [
    "The images have been digitized by the library's Digital Imaging Unit with assistance from outside contractors, according to a press release issued by the library.",
    'After the author\'s death in 1925, the 1913 edition entered the public domain and was digitized by volunteers, becoming freely available online.',
    'Both websites run on videos uploaded by their users, and do not condone the uploading of copyrighted material.',
    'See http://example.org/manual for the full text. The appendix was added in 1950.',
  ]) {
    assertEquals(withoutUploadCredit(prose), prose, prose);
  }
});

Deno.test('isStub: real atoms of every source pass, Wikidata one-liners included', () => {
  assert(!isStub('Ehnen', 'Ehnen: town.', 'Ehnen. town. Described in 10 Wikimedia projects.'));
  assert(!isStub('Magnus Wikman', 'Magnus Wikman: association football player.', 'Magnus Wikman. association football player. Described in 5 Wikimedia projects.'));
  const abs = 'Project Gutenberg is a volunteer effort to digitize and archive cultural works, as well as to encourage the creation and distribution of eBooks. It was founded in 1971 by American writer Michael S. Hart and is the oldest digital library.';
  assert(!isStub('Project Gutenberg', abs.slice(0, 120), abs));
  // the summary being the start of the content does not read as a repeat
  assert(!isStub('A paper', 'We study coral reef recovery after bleaching.', 'We study coral reef recovery after bleaching. Reefs with high herbivore cover recovered faster across 40 sites over six years.'));
  assert(!isStub('Mason\'s retreat', '', 'After many years in England an impoverished, upper-class American family return to an inherited estate on Chesapeake Bay.'));
  // a short Gutenberg record with real subjects
  assert(!isStub('Pride and Prejudice', 'Pride and Prejudice. Subjects: Courtship; England; Sisters; Social classes; Young women; Love stories', 'Subjects: Courtship -- Fiction; England -- Fiction; Sisters -- Fiction; Social classes -- Fiction; Young women -- Fiction; Love stories'));
});

Deno.test('words and distinctWords count letters in any script and ignore digits', () => {
  assertEquals(words('Hello, hello! 2026 x über Über'), ['hello', 'hello', 'über', 'über']);
  assertEquals(distinctWords('Hello, hello! 2026 x über Über'), 2);
  assertEquals(distinctWords('سيد سيد سيد'), 1);
  assertEquals(distinctWords(''), 0);
});

/* ---------- isLinkNotice: a description that only says where to look ---------- */

Deno.test('isLinkNotice: uploader notices from the 2026-11-05 snapshot are stubs', () => {
  // archive_org descriptions stored under many different items (contact addresses replaced by example.org)
  const notices = [
    'لمزيد من التفاصيل يرجى زيارة example.org لمزيد من التفاصيل يرجى زيارة example.org',
    'للاطلاع علی بیانات الکتاب يرجى زيارة example.org للمراسلة: contact@example.org للاطلاع علی بیانات الکتاب يرجى زيارة example.org للمراسلة: contact@example.org',
    'Raw Scan images of a Canister of the Sim Collection: https://archive.org/details/SerialsOnMicrofilmCollection Archival backup. See Sim collection: https://archive.org/details/sim_microfilm All the issues from this canister',
    'Archived blog snapshot from Wedzat (https://www.wedzat.com). Archived blog snapshot from Wedzat (https://www.wedzat.com).',
    'Backup of http://www.islc.net/~ccronan/ from 4 March 2019 Backup of http://www.islc.net/~ccronan/ from 4 March 2019',
  ];
  for (const n of notices) {
    assert(isLinkNotice(n), n);
    assert(isStub('ktp2019-item', n, n), n);
  }
});

Deno.test('isLinkNotice: a real description that cites a link is kept, and so is text with no link', () => {
  const abstract = 'We release a benchmark of 12,000 annotated claims drawn from news and encyclopaedia text, with labels for support, contradiction and missing evidence, and we report baselines from three model families. Code and data are available at https://github.com/example/claims.';
  assertEquals(isLinkNotice(abstract), false);
  assertEquals(isStub('A claim benchmark', abstract, abstract), false);
  assertEquals(isLinkNotice('Elementary algebra encompasses the basic concepts of algebra, such as variables and terms, and U.S. schools teach it.'), false);
  assertEquals(isLinkNotice(''), false);
  // numbers with a dot are not domains
  assertEquals(isLinkNotice('Dose 2.5 mg, version 1.2.3, p. 4.'), false);
});

/* ---------- isRightsNotice: a description that only says where the item stands legally ---------- */

Deno.test('isRightsNotice: the CrossRef upload notice from the 2026-11-11 snapshot is a stub', () => {
  const notice = 'This paper is in the public domain in USA. Metadata comes from the CrossRef API, see full record in the source URL below.';
  assert(isRightsNotice(notice));
  assert(isRightsNotice(notice + ' ' + notice), 'written twice');
  assert(isStub('Our Astronomical Column', notice, notice));
  assert(isStub('Notes', notice, notice));
  // other wordings of the same kind
  assert(isRightsNotice('No known copyright restrictions.'));
  assert(isRightsNotice('Public Domain Mark 1.0. Metadata from the publisher.'));
});

Deno.test('isRightsNotice: a description that mentions rights in passing is kept', () => {
  // the item is described and its standing is one sentence of several
  assertEquals(isRightsNotice('Attente de Dieu by XXe century french philosopher and mystic Simone Weil. It\'s public domain.'), false);
  assertEquals(isRightsNotice('Bank Note Reporter by Krause Publications Inc. This is an in-copyright publication. "Snippet" results will appear in the Newman Portal search results.'), false);
  // an abstract about copyright is about its subject, and longer than a notice
  const abstract = 'With the rapid adoption of large language models in text generation, it has become difficult to trace generated content and assert copyright. We study watermarking schemes that survive paraphrase, measuring detection rates on three model families across news, fiction and code, and we show that metadata alone cannot establish provenance once the text has been edited. ' +
    'Our results suggest that copyright holders need a combination of watermarks and public registries, and we release the evaluation suite under a public domain dedication so that others can extend it.';
  assertEquals(isRightsNotice(abstract), false);
  // a Wikidata item ends with the project count, which is not a rights sentence
  assertEquals(isRightsNotice('Public Domain Day. annual observance on 1 January. Described in 8 Wikimedia projects.'), false);
  assertEquals(isRightsNotice(''), false);
});

/* ---------- isFileRecord: a quoted file name and the collections it sits in ---------- */

Deno.test('isFileRecord: the Indian digitisation records from the 2026-11-15 snapshot are stubs', () => {
  const records: [string, string][] = [
    ['Bharatiya Sangeet Ka Itihas Dr. Thakur Jayadeva Singh Kolkata', "SPS, SPS-Srinagar, Funded-By-IKS-MoE,IKS-SPS Filename: 'Bharatiya Sangeet Ka Itihas Dr.Thakur Jayadeva Singh Kolkata - Sangeet Research Academy'"],
    ['Miscellaneous Unknown Unknown Tamil', "Muthulakshmi Research Academy Scans,Funded-By-IKS-MoE,IKS-MUTHU, Filename: 'Miscellaneous-Unknown-Unknown-Tamil'"],
    ['Upanishad Rahasya Ya Gita Ki Samagra Vyakhya ( Box 22 ) Anandomayi', "Sri Sri Anandamayee Ashram Varanasi Collection Filename: 'Upanishad Rahasya ya Gita ki Samagra Vyakhya ( Box 22 ) - Anandomayi'"],
    ['Shola E Khamosh By Kalidas Gupta Raza Urdu Poetry Bombay 1965', "'Shola E Khamosh By Kalidas Gupta Raza Urdu Poetry Bombay 1965 - Subh E Ummid Publications', Nazki Collection"],
    ['Mugdhabodhawithcommentary Sivanarayansiromani 1913 Bibliotheca Indica', "Bibliotheca Indica Series, Asiatic Society of Bengal, 'Mugdhabodhawithcommentary-Sivanarayansiromani1913 Bibliotheca Indica - the Asiatic Society Calcutta'"],
    ['Shash Kalima Ma Namaz Arabic And Urdu Islam Lithograph Missing Pages Srinagar', "'Shash Kalima Ma Namaz Arabic and Urdu Islam Lithograph Missing Pages Srinagar - Ghulam Muhammad Nur Muhammad', Aalami-Urdu-ConferenceAalami-Urdu-Conference, BVB-Lucknow-Donations, BVB"],
    // a template that never rendered
    ['Der Tropenpflanzer', "${res.getProperty('main.meta.description')}"],
  ];
  for (const [title, body] of records) {
    assert(isFileRecord(body), body);
    assert(isFileRecord(body + ' ' + body), 'written twice: ' + body);
    assert(isStub(title, body, body), body);
  }
  // double and typographic quotation marks count as well
  assert(isFileRecord('Nazki Collection, "Shola E Khamosh By Kalidas Gupta Raza Urdu Poetry Bombay 1965 - Subh E Ummid Publications"'));
  assert(isFileRecord('Nazki Collection, “Shola E Khamosh By Kalidas Gupta Raza Urdu Poetry Bombay 1965”'));
});

Deno.test('isFileRecord: a description that quotes something is kept', () => {
  // a machine-written book summary opens with the title in quotation marks and goes on to say what the book is
  assertEquals(isFileRecord('"Northanger Abbey" by Jane Austen is a coming-of-age novel and satire of Gothic fiction completed in 1799 and published posthumously in 1817.'), false);
  // the quoted run is a sentence, and the rest is one too
  assertEquals(isFileRecord('15 pages : 21 cm "The circus is in town. Come and see!"--Back cover'), false);
  assertEquals(isFileRecord('The minister said the plan was "a first step", and the opposition called it "too little, too late".'), false);
  // an apostrophe inside a word opens no quotation
  assertEquals(isFileRecord("Women's rights advocate and Georgetown University Law Center graduate Sandra Fluke was a featured speaker Wednesday at the 2012 Democratic National Convention in Charlotte, North Carolina, the speech was broadcast on the network's news channel"), false);
  // a quoted title with a real note after it: the note is a phrase of more than six words
  assertEquals(isFileRecord("'Annual report of the Mysore railways 1903', scanned from the copy held by the state archive at Bangalore"), false);
  // no quotation marks at all
  assertEquals(isFileRecord('Karnataka State Archives - Mysore - Gazettes - Gazette-6 - HRS-Historical Record Section - R - 369 (ID 102517)'), false);
  assertEquals(isFileRecord('Ochyrotica. genus of insects. Described in 8 Wikimedia projects.'), false);
  assertEquals(isFileRecord(''), false);
});

/* ---------- isItemRecord: a scanned object described as an object ---------- */

Deno.test('isItemRecord: the personal item records from the 2026-11-16 snapshot are stubs', () => {
  // the uploader's name is replaced by a placeholder here; the rule reads the shape of the sentence, not the name
  const records: [string, string][] = [
    // dimensions and the copyright status
    ['gaylord_library_card_number_55', 'Gaylord Library Card number 55; 13 August 1982. Dimensions: 2 7/8" width by 4 7/8" height; weight 1.9 grams. E text created by Jane Doe. Hi-resolution TIFF files are archived and can be downloaded.'],
    ['Baptism_Certificate_Immaculate_Conception_Church', 'This is a Baptismal Certificate issued in the Immaculate Conception Church, Astoria, New York, Form No. 314, dated 5 October, 1952, for Jane Doe; printed by F. J. Remey Co., New York. No copyright notice evident, Public Domain under Rule 5 of the United States Copyright Statutes.'],
    ['Homart_303_220_Sears_Humidifier_', 'Homart Furnace Humidifier; Published by Sears, Roebuck and Company, Chicago, Illinois; in 1950; Part Number 85-099; Model Number 303.220. Dimensions are: 8 1/2" width by 11" height, 4 pages. No copyright notice evident.'],
    ['olympus_model_OM_10_camera_', 'Olympus Model OM-10 Camera and owner\'s manual; published June 1979, by Olympus. There is no copyright registration or notice filed for this item; the digital work was created by Jane Doe and is in the Public Domain under the Creative Commons License.'],
    // the dedication alone
    ['Thoughts_Of_You', "This is a Poem written by Jane Doe; 19 February 2000. 'Thoughts of You'. The hand written document is included. This work was created by Jane Doe and is in the Public Domain under the Creative Commons License."],
    ['ISE_100_Prospectus', "This is a prospectus for a course ISE100 'Computer and Information Technology Fundamentals' held for National College, South Bend, Indiana. 19 December 2011. Created by Jane Doe and released under the Creative Commons License in the Public Domain."],
    ['ISE100_Course_Objectives', 'These are the Course Objectives and Outline for Week 8; for the course ISE100 offered at National College, South Bend, Indiana. Released into the Public Domain by Jane Doe under the Creative Commons License.'],
    ['What_Is_Medical_Informatics_', 'What is Medical Informatics; by Dr. John Roe. Used for MP520 Computer Systems in Medicine for Radiological Technologies University, South Bend, Indiana Campus. Uploaded by Jane Doe and released into the Public Domain.'],
    // the digitiser's credit alone
    ['IREX_Addendum_', 'This is an Addendum to an exchange program Proposal filed under the International Research and Exchanges Board (IREX), 2121 K Street, NW; Suite 700, Washington, D.C. 20037; 26 June 2002. Public Domain as government document. Etext created by Jane Doe.'],
    // dimensions with a weight, no copyright words at all
    ['ceramic_pitcher_03_wash_basin_green_white', 'Ceramic Pitcher 03 and wash-basin; 1920. Dimensions are: Pitcher height 305.0 millimeters by maximum width by base width 110.0 millimeters by width 110.0 millimeters; and weight 1,443.0 grams; Bowl dimensions are: top 405.0 millimeters diameter by base 175.0 millimeters diameter by 115.0 millimeters height.'],
    ['hand_fan_01_japanese_silk_1890', 'Japanese Hand Fan made of silk. Dimension of fan: 220 millimeters diameter by 2.0 millimeters rim thickness, 110.0 handle length by 9.0 millimeters thickness, and 23.1 grams total weight. No copyright notice or registration on file.'],
    ['CASE Original Purchaser Warranty Card', 'CASE Original Purchaser Warranty Card New Case Machines, 9-55671, Form 2107-Rev. 1, November 1963. J. I. CASE Company, Racine, Wisconsin. Dimensions are: 89.0 millimeters width by 120.0 millimeters height, and weight 3.1 grams; 1 page.'],
  ];
  for (const [title, body] of records) {
    assert(isItemRecord(body), body);
    assert(isItemRecord(body + ' ' + body), 'written twice: ' + body);
    assert(isStub(title, body, body), body);
  }
});

Deno.test('isItemRecord: a measurement, a weight or the public domain in a real text is kept', () => {
  // a dimensions clause alone: a news story gives a display's size, a paper measures proteins
  assertEquals(isItemRecord('Roll up displays for use in hand-held gadgets will be available for mass production by March 2007 according to Philips. The first screens are 5 inches wide and 0.1 mm thick, a 5 inch width that fits a pocket.'), false);
  assertEquals(isItemRecord('We relate the stability of a protein to its length: a chain of 300 residues spans about 10 nm length when folded, and the dimension of the folded state sets the width of the funnel.'), false);
  // a weight alone
  assertEquals(isItemRecord('A 68-year-old man was seen at the hospital because of an increasing body weight loss of 12 kg, unquenchable thirst and back pain.'), false);
  // the public domain mentioned in passing, and a work that entered it by age rather than by dedication
  assertEquals(isItemRecord('Public Domain Day is an annual observance on 1 January of the day when copyrights expire and works enter the public domain. Described in 8 Wikimedia projects.'), false);
  assertEquals(isItemRecord('The novel was published in 1817 and has been in the public domain for more than a century; this edition was scanned by the Boston Public Library from its own copy.'), false);
  // a copyright notice discussed, not declared absent
  assertEquals(isItemRecord('Under the 1909 Act a work published without a copyright notice fell into the public domain; the 1989 amendments made the notice optional.'), false);
  // a Wikidata item and an empty body
  assertEquals(isItemRecord('Ochyrotica. genus of insects. Described in 8 Wikimedia projects.'), false);
  assertEquals(isItemRecord(''), false);
});

/* ---------- isCatalogueRecord: a description that is a metadata record ---------- */

Deno.test('isCatalogueRecord: Delpher and gazette records from the 2026-11-07 snapshot are stubs', () => {
  const records = [
    // Delpher newspaper issues, the description once and (as the Archive returns it) twice
    'Title: Algemeen Handelsblad Datum: 22-05-1861 Editie: Dag Plaats van uitgave: Amsterdam Uitgever: P. den Hengst en Zoon [etc.] Verspreidingsgebied: Landelijk Nummer: 120',
    "Title: De 's Gravenhaagsche nieuwsbode Datum: 06-02-1859 Editie: Dag Plaats van uitgave: 's Gravenhage Uitgever: J.A. de la Vieter Verspreidingsgebied: Regionaal/lokaal Nummer: 220 Title: De 's Gravenhaagsche nieuwsbode Datum: 06-02-1859 Editie: Dag Plaats van uitgave: 's Gravenhage Uitgever: J.A. de la Vieter Verspreidingsgebied: Regionaal/lokaal Nummer: 220",
    'Title: Journal de la province de Limbourg Datum: 09-10-1824 Editie: Dag Plaats van uitgave: Maastricht Uitgever: L.Th. N\u0133pels Verspreidingsgebied: Regionaal/lokaal Nummer: 238',
    // Indian gazettes
    'Gazette Type: Extraordinary Date: 2022-05-26 Department: Home Election Department Subject: designates the officer, Gazette Source: URL',
    'Gazette Type: Daily Date: 2022-04-20 Department: Gazette contains multiple Departments/Organizations Subject: Gazette contains multiple Subjects Gazette Source: URL',
    'Gazette Type: Extra Ordinary Gazette Number: 611 Date: 2024-10-01 Gazette Type: Extra Ordinary Gazette Number: 611 Date: 2024-10-01',
  ];
  for (const r of records) {
    assert(isCatalogueRecord(r), r);
    assert(isStub('Algemeen Handelsblad 22-05-1861', r, r), r);
  }
});

Deno.test('isCatalogueRecord: prose with headings and real atoms of every source pass', () => {
  // a structured abstract has labels but many words between them
  const abstract = 'OBJECTIVE: To estimate the effectiveness of neuromuscular training and training load management interventions in preventing injuries in youth football. METHODS: We searched five databases to March 2025 for randomised trials. RESULTS: Twelve trials with 9,412 players were included; training programmes reduced injury incidence by a third. CONCLUSIONS: Neuromuscular training prevents injuries in youth football.';
  assertEquals(isCatalogueRecord(abstract), false);
  assertEquals(isStub('Injury prevention in youth football', abstract.slice(0, 200), abstract), false);
  // an abstract written as a list of citations (openalex, 6.6 words per label) is kept
  assertEquals(isCatalogueRecord('Bezugnehmend auf: Arnold Schering: Bach und das Symbol, insbesondere die Symbolik seines Kanons. BJ 1925, S. 40-63 Darauf bezugnehmend: Arnold Schering: Bach und das Symbol. 3. Studie: Psychologische Grundlegung des Symbolbegriffs aus Christian Wolffs Psychologia empirica. BJ 1937, S. 83-95'), false);
  // one or two labels are a normal way to start a description
  assertEquals(isCatalogueRecord('Dataset published by Wake County. Wake County farmers market locations, hours, and descriptions. Source: county GIS. Updated: weekly.'), false);
  assertEquals(isCatalogueRecord('Ehnen: town. Described in 10 Wikimedia projects.'), false);
  assertEquals(isCatalogueRecord(''), false);
  // a time of day is not a label
  assertEquals(isCatalogueRecord('At 10:20 AM, the Prime Minister revealed his cabinet; at 11:05 the list was published and at 12:30 the first ministers were sworn in by the King.'), false);
});

Deno.test('oncely reads a text written twice once and leaves anything else alone', () => {
  const once = 'Title: Arnhemsche courant Datum: 10-12-1814 Editie: Dag Nummer: 147';
  assertEquals(oncely(once + ' ' + once), once);
  assertEquals(oncely(once), once);
  assertEquals(oncely('a a'), 'a a');
  assertEquals(oncely('short short'), 'short short');
});

/* ---------- isShelfMark: a description that is a path of short names ---------- */

Deno.test('isShelfMark: Karnataka State Archives records from the 2026-11-08 snapshot are stubs', () => {
  const dash = ' \u2013 ';
  const records = [
    ['Karnataka State Archives', 'Mysore', 'Gazettes', 'Gazette-6', 'HRS-Historical Record Section', 'R', '369 (ID 102517)'].join(dash),
    ['Karnataka State Archives', 'Mysore', 'Gazettes', 'Gazette-6', 'HRS-Historical Record Section', 'L B P', '14486 (ID 103498)'].join(dash),
    ['Karnataka State Archives', 'Mysore', 'Gazettes', 'Gazette-6', 'HRS-Historical Record Section', 'FRENCH ROCKS', '1903 (ID 102866)'].join(dash),
    // the same path with a plain hyphen, a bar or a slash between the parts, and written twice
    ['Karnataka State Archives', 'Mysore', 'Gazettes', 'Gazette-6', 'HRS-Historical Record Section', 'DC', '1903 (ID 101348)'].join(' - '),
    ['State Archives', 'Region', 'Series 4', 'Box 12', 'Folder 3', 'Item 7'].join(' | '),
    ['State Archives', 'Region', 'Series 4', 'Box 12', 'Folder 3'].join(' / '),
  ];
  for (const r of records) {
    assert(isShelfMark(r), r);
    assert(isShelfMark(r + ' ' + r), r);
    assert(isStub('76_PART_2_4_OCT_DEC_1903_118.pdf', r, r), r);
  }
});

Deno.test('isShelfMark: sentences with asides, publisher chains and real atoms of every source pass', () => {
  // a dataset publisher chain has two parts, one of them long
  assertEquals(isShelfMark('Dataset published by DOC/NOAA/NESDIS/NCEI > National Centers for Environmental Information, NESDIS, NOAA, U.S. Department of Commerce. Daily summaries of temperature and precipitation from 1,200 stations.'), false);
  // a sentence with spaced dashes as asides has long parts
  assertEquals(isShelfMark('The study - the first of its kind in Europe - followed 3,000 children for a decade and found that reading aloud at home - even ten minutes a day - raised vocabulary scores.'), false);
  // fewer than five short parts is a title line, not a shelf mark
  assertEquals(isShelfMark('Annual report - 1903 - Mysore - Railways'), false);
  // Gutenberg subject lists use double hyphens without spaces around the words, and are kept by isStub anyway
  assertEquals(isStub('Pride and Prejudice', 'Pride and Prejudice. Subjects: Courtship; England; Sisters; Social classes; Young women; Love stories', 'Subjects: Courtship -- Fiction; England -- Fiction; Sisters -- Fiction; Social classes -- Fiction; Young women -- Fiction; Love stories'), false);
  assertEquals(isShelfMark(''), false);
});

/* ---------- withoutPhysicalDescription: a library record that only measures the book ---------- */

Deno.test('withoutPhysicalDescription: a body that is only pagination, size and notes is a stub', () => {
  const records = [
    'ix, 203 pages : 24 cm Includes bibliographical references and index',
    '121 pages ; 24 cm Includes bibliographical references (pages 112 -115) and index',
    'xii, 386 p. : 23 cm Includes indexes Bibliography: p. 347-375',
    'ix, 245 p. 21 cm Includes bibliographies',
    '1 guide (191 p.) : 23 cm',
    '1 volume (unpaged) : 24 cm Includes bibliography',
    '287 pages, 16 unnumbered pages of plates : 24 cm',
    '101 pages ; 12 x 16 cm',
    'xv, 415 p. : ill. ; 24 cm Includes index',
    'v, 268 pages : 24 cm English or French Includes bibliographies',
  ];
  for (const r of records) {
    assert(withoutPhysicalDescription(r).length < 40, `${r} -> ${withoutPhysicalDescription(r)}`);
    assert(isStub('Some scanned book', r, r), r);
  }
  assertEquals(withoutPhysicalDescription('ix, 203 pages : 24 cm Includes bibliographical references and index'), '');
});

Deno.test('withoutPhysicalDescription reads the bracketed, Spanish and "in" paginations the Archive sends', () => {
  // the 11 shapes on the Commons of 16 December 2026 that the earlier pattern did not read
  assertEquals(withoutPhysicalDescription('xlviii, 1021, [1] pages ; 23 cm "List of fuller titles of books quoted in the glossary": pages xxvii-xlvii'), '"List of fuller titles of books quoted in the glossary": pages xxvii-xlvii');
  assertEquals(withoutPhysicalDescription('viii, 379 p., [5] leaves of plates : From ms. 119 D 44 in the Earl of Macclesfield\'s library'), 'From ms. 119 D 44 in the Earl of Macclesfield\'s library');
  assertEquals(withoutPhysicalDescription('4 t. en 2 v. ; 27 cm Contiene: Vol.1: T. I (1847. XI, 310 p.)'), 'Contiene: Vol.1: T. I (1847. XI, 310 p.)');
  assertEquals(withoutPhysicalDescription('3 volumes in 6 : 28 cm Augusta Co. originally included all of West Virginia'), 'Augusta Co. originally included all of West Virginia');
  assertEquals(withoutPhysicalDescription('2 volumes in 1. 23 cm "Prolégomènes de la version du Talmud": v. 1, p. [1]-232'), '"Prolégomènes de la version du Talmud": v. 1, p. [1]-232');
  assertEquals(withoutPhysicalDescription('[28] p. : 23 cm Ridder Joris wil Kleine Ridder leren zwaardvechten.'), 'Ridder Joris wil Kleine Ridder leren zwaardvechten.');
  assertEquals(withoutPhysicalDescription('348 pages, 1 unnumbered page : 22 cm 500 recipes, those appearing in the 1988 edition'), '500 recipes, those appearing in the 1988 edition');
  // the rest is only measured, never stored, so the bracket the pattern eats after the plates does not matter
  assertEquals(withoutPhysicalDescription('[6], cxx, 867, [1], 15, [1] pages, 3 unnumbered leaves of plates ([16] pages at end advertisements) : 27 cm Includes index'), '16] pages at end advertisements) : 27 cm');
  // a body that does not start with a pagination comes back as it was
  assertEquals(withoutPhysicalDescription('Two volumes of letters, the first written in 1847.'), 'Two volumes of letters, the first written in 1847.');
});

Deno.test('isVolumeList: a contents note for a work in volumes, stored as the whole description, is a stub', () => {
  // the five on the Commons of 16 December 2026, all archive_org
  const lists = [
    'v. 1. A-Hezekiah -- v. 2. Hi-Rossini -- v. 3. Rossmann-Zwyssig -- v. 4. Supplement Special edition Issued in 13 parts, 1908-16',
    '4 t. en 2 v. ; 27 cm Contiene: Vol.1: T. I (1847. XI, 310 p.) -- T. II (1847. 312 p., [2] h. lám. pleg.) -- Vol.2: T. III (1848. VIII, 9-306 p.) -- T. IV (1848. 390 p.)',
    'Includes indexes. v. 1. General introduction. Alphonsus. A looking glasse. Orlando Furioso. Notes to plays -- v. 2. Frier Bacon and frier bongay. James the fourth. The pinner of Wakefield',
    '4 volumes in 5 : 24 cm + Vol. 1. History and climatology -- v. 2. Population and mortality -- v. 4, pt. 1. Social and judicial statistics -- v. 4, pt. 2. Schools, universities -- Appendix to volume 1. Organization, census acts and regulations',
    'Vol. 2., "Mit Beiträgen von ... Ferdinand Haug." T.1. Das badische Oberland.--T.2. Das badische Unterland',
  ];
  for (const body of lists) {
    assertEquals(isVolumeList(body), true, body);
    assertEquals(isStub('Catalogue of the collection', body.slice(0, 300), body), true, body);
  }
  // a note that mentions volumes in a sentence, a list divided by semicolons and an imprint that varies by volume are kept
  assertEquals(isVolumeList('Vol. 3 accompanied by an Appendix Reissued in 1903 as Inscriptiones Graecae, consilio et auctoritate Academiae Litterarum Regiae Borussicae editae; v. 1 and v. 4, pt. 1 of the Corpus inscriptionum Atticarum became v. 1 of the Inscriptiones Graecae'), false);
  assertEquals(isVolumeList('Vols. I-III edited by C.E. Doble; vols. IV-V, by D.W. Rannie; vols. VI-VIII edited under the superintendence of the committee of the Oxford historical society'), false);
  assertEquals(isVolumeList('Includes bibliographical references Imprint varies: v. 2-7, Birmingham, E. Arber. --v. 8, Westminster, A. Constable Reproductions of original title-pages'), false);
  assertEquals(isVolumeList('A projected fourth volume, which was to contain the Cyropaedia, has apparently not been published. v. 1. Hellenica -- v. 2. Hellenica books III-VII'), false);
  assertEquals(isVolumeList('v. 1. A-Hezekiah'), false);
  assertEquals(isVolumeList(''), false);
  assertEquals(isVolumeList(null), false);
});

/* ---------- isSerialRecord: a library catalogue's notes on a periodical, run together without a stop, are not a description ---------- */

Deno.test('isSerialRecord: the Internet Archive serial records stored up to 28 December 2026 are stubs', () => {
  // read one by one on the live Commons of that day: 82 archive_org atoms, 78 of them passing every older rule
  const records: [string, string][] = [
    ['Journals of the House of Commons of Canada', 'Issued also in French under title: Journaux de la Chambre des communes du Canada. ISSN 0707-9338 Merged with its Journaux de la Chambre des communes du Canada, ISSN 0707-9338; to form its Journals. ISSN 0707-9311 v. ; 27 cm Includes index Issued also in French under title: Journaux de la Chambre des communes du Canada. ISSN 0707-9338 Merged with its Journaux de la Chambre des communes du Canada, ISSN 0707-9338; to form its Journals. ISSN 0707-9311'],
    ['Journal of the Gypsy Lore Society', 'Description based on: Vol. 1, no. 3 (Jan. 1889); title from cover Published: Cheverly, Md. : The Society, Feb. 1991- MLA international bibliography of books and articles on the modern languages and literatures (Complete edition) Vols. 1 (1888)-3 (1892), in new ser. v. 6; ser. 5, v. 1 (1991)-9 (1999), in ser. 5, v. 9, no. 2'],
    ["Woman's who's who of America", '"A biographical dictionary of contemporary women of the United States and Canada." Vols. for 1914/15- edited by John William Leonard SERBIB/SERLOC merged record'],
    ['Mittheilungen des Seminars für Orientalische Sprachen', 'Vols. for 1904- have title: Mitteilungen des Seminars für Orientalische Sprachen an der Königlichen Friedrich-Wilhelms-Universität zu Berlin Published: Berlin : Commissionsverlag von Georg Reimer, 1902- Editor: E. Sachau Each vol. issued in 3 parts: 1. Abt., Ostasiatische Studien; 2. Abt., Westasiatische Studien; 3. Abt., Afrikanische Studien Ostasiatische Studien, Jahrg. 1 (1898)-42 (1939) (Includes also index to Abt. 1 of the journal under its later titles), issued as: Han-pao Tung-Ya shu-chi mu-lu ; 15 Mode of access: Internet'],
    ['Cartoons magazine', 'Description based on: Vol. 6, no. 4 (Oct. 1914); title from cover Latest issue consulted: Vol. 13, no. 6 (June 1918)'],
    ['The Law times', 'Index to legal periodicals Each issue has consecutive numbering in addition to volume numbering Merged with: The law journal; to form: New law journal Mode of access: Internet'],
    ['Aviation and aeronautical engineering', 'Vol. 9, no. 6 carries misprinted date of Oct. 1, 1920 also Merged with: Aircraft journal to form: Aviation and aircraft journal Mode of access: Internet'],
    ["T. P.'s weekly", "Editors: Nov. 1902-June 1914, T. P. O'Connor.-July 1914-April 1916, Holbrook Jackson Mode of access: Internet"],
    ['The Municipal year book and public services directory', 'Published by: Municipal Publications, -1987; Municipal Journal Ltd., 1988-1995; Newman Books, 1996-2000 Issues for 1988-2012 in 2 vols. each Supplements accompany some issues Latest issue consulted: 2012 SERBIB/SERLOC merged record ACQN: aq 94016227; includes separate updates'],
    ['Journal of the American Medical Association', 'Includes proceedings of the association, papers read at the annual sessions, and lists of current medical literature Chemical abstracts Vols. 1-24, 1883-95. 1 v.; Vols. 114-122, 1940-43. 1 v.; Vols. 123-130, 1943-46. 1 v Supersedes the Association\'s Transactions SERBIB/SERLOC merged record'],
    ['Proceedings of the California Academy of Sciences', 'Latest issue consulted: Vol. 51, no. 4 (July 20, 1999) Chemical abstracts Vol. 1, no. 1 is dated 1907; the general t.p. of the volume has imprint date 1912 Formed by the union of: Proceedings of the California Academy of Sciences. 3d ser., Botany; Proceedings of the California Academy of Sciences. 3d ser., Geology'],
    ["Handbuch für das Deutsche Reich", 'Issues for 1874-94 have no vol. numbering but constitute v. 1-19 Issued 1874-1918 by the agency under earlier names: 1874- Reichskanzler-Amt; 18 -1918, Reichsamt des Innern Superseded in 1953 by Handbuch für die Bundesrepublik Deutschland Supplements accompany some issues L. C. set incomplete: 1877 and 1880 wanting PREMARC/SERLOC merged record'],
  ];
  for (const [title, body] of records) {
    assert(isSerialRecord(body), body);
    assert(isStub(title, body.slice(0, 600), body), body);
  }
});

Deno.test('isSerialRecord: prose that uses one of the phrases, with its capitals or without, is kept', () => {
  for (const prose of [
    // the two near misses on the live Commons of 28 December 2026: a quoted speaker, and an imprint named twice in a real description
    'Australia: James Gosling, the creator of the Java programming language, said last week that he believes Microsoft is wrong in its decision to support C and C++ in the common language runtime. He continues: "The problem is that you have to give up the safety guarantees of the language to do it."',
    'The Life of S. Veronica Giuliani was written by Felippo Maria Salvatori and published: Rome : Lazzarini, 1803. The translation of the Spiritual life of the Blessed Battista Varani is from the French version published: Clermont-Ferrand, 1840. It is founded upon the collection of her revelations, written at the command of her confessors.',
    // one weak marker alone, in a magazine that describes itself
    'The Small Air Forces Observer is a quarterly publication chronicling the people, aircraft, operations, and markings of the not-so-large air forces around the world and throughout history. Each issue contains 36 advertisement-free pages of text, photos, and drawings. Journal was published from 1977 to 2018.',
    // the words of the markers in ordinary sentences
    'The two banks merged with their rivals in 1998 to form the largest lender in the country, and some issues of the merger, such as the fate of the smaller branches, were not settled for years. The description based on the annual report counts 412 branches absorbed into the new network.',
    'Between the first and the fifth edition the title varies, but the argument of the book does not: Smith held that the division of labour, not the stock of gold, is what makes a nation rich.',
  ]) {
    assertEquals(isSerialRecord(prose), false, prose);
    assertEquals(isStub('A title', prose, prose), false, prose);
  }
  // a description with a real summary after a single strong marker is still refused: the marker is written only by a cataloguer
  assert(isSerialRecord('Latest issue consulted: 175th (2005) Statistical reports and directories issued as part of the Annual report on a CD-ROM'));
  assertEquals(isSerialRecord(''), false);
  assertEquals(isSerialRecord(null), false);
});

Deno.test('withoutPhysicalDescription: a record with a real summary after the measurements is kept', () => {
  const amish = '282 pages ; 22 cm An Amish man leaves his community and family to escape parental abuse but he also leaves behind the woman he planned to marry.';
  assertEquals(withoutPhysicalDescription(amish), 'An Amish man leaves his community and family to escape parental abuse but he also leaves behind the woman he planned to marry.');
  assertEquals(isStub('Lavina', amish, amish), false);
  const words = '36 p. : 25 cm Includes index High-powered words -- Wavelength -- Sometimes slippery welcome -- A word for every season.';
  assert(withoutPhysicalDescription(words).startsWith('High-powered words'));
  assertEquals(isStub('High-powered words', words, words), false);
  // a body with no physical description comes back unchanged
  const abs = 'We study coral reef recovery after bleaching. Reefs with high herbivore cover recovered faster across 40 sites over six years.';
  assertEquals(withoutPhysicalDescription(abs), abs);
  // a sentence that happens to start with a number is not a physical description
  assertEquals(withoutPhysicalDescription('12 people were injured when a bus left the road near Tromso on Tuesday.'), '12 people were injured when a bus left the road near Tromso on Tuesday.');
  assertEquals(withoutPhysicalDescription(''), '');
});

Deno.test('hasEmailAddress: descriptions from the 2026-11-12 snapshot that carry an address are refused', () => {
  const postcard = 'This photograph Post Card is of an unknown subject, Paris Number 531/32; 01 January 1907; French Postcard. Anyone who can identify the subject in this photograph is encouraged to contact me at someone@example.com, or comment below.';
  assert(hasEmailAddress('photograph_unknown_post_card_205', postcard.slice(0, 600), postcard));
  const takedown = 'While the the University exercises care and attention in making items available there are rare occasions when an item has been uploaded in error or has been deemed to be commercially or otherwise sensitive.If you believe that this is the case for this document, please contact repository@lists.example.ac.uk providing details and we will remove access to the work immediately and investigate.';
  assert(hasEmailAddress("Martial's Poetics of Plagiarism", takedown, takedown));
  assert(hasEmailAddress('uploader2002@example.net', 'A scanned book with a long enough description to pass every other rule in the gate.', ''), 'an address as the title');
  assert(hasEmailAddress('Scan', 'For details please visit example.org or write to scanner@example.org for the rest of the series of this author.', undefined));
});

Deno.test('hasEmailAddress: an @ that is not an address, and real atoms of every source, pass', () => {
  assert(!hasEmailAddress('Patna High Court - BRHC010098522005', 'Criminal Appeal No.36530 of 2008 RAM KUMAR @ RAMU @ R. KUMAR, Son of Late Shyam Kumar, Versus The State.', ''), 'the alias mark in Indian court records');
  assert(!hasEmailAddress('Pass@1 on code', 'Reinforcement learning with verifiable rewards given many tries: it raises pass@1 while the base model overtakes it at pass@256.', ''));
  assert(!hasEmailAddress('Heise', 'When the news was reported @ heise online, FTP requests to the mirror rose tenfold.', ''));
  assert(!hasEmailAddress('Project Gutenberg', 'Project Gutenberg is a volunteer effort to digitize and archive cultural works. It was founded in 1971 by American writer Michael S. Hart.', ''));
  assert(!hasEmailAddress('Ehnen', 'Ehnen: town.', 'Ehnen. town. Described in 10 Wikimedia projects.'));
  assert(!hasEmailAddress(undefined, null, ''));
});

Deno.test('isCourtRecord: court orders from the 2026-11-14 snapshot (a court, a case and the parties) are refused', () => {
  const patna = 'HIGH COURT OF JUDICATURE AT PATNA Cr.Misc. No.25012 of 2008 A. P. SINHA Versus THE STATE OF BIHAR ----------- 2 28.08.2008 Heard learned counsel for the petitioner and State. This petitioner is a named accused person in a case which has been registered under Section Mirrored from https://github.com/vanga/indian-high-court-judgments';
  assert(isCourtRecord('Patna High Court - BRHC010028812008 (2008-08-28)', patna.slice(0, 600), patna));
  const jaipur = 'COURT OF JUDICATURE FOR RAJASTHAN BENCH AT JAIPUR S.B. Civil Writ Petition No.3503/07 G. Toshniwal & Anr. Vs. Chief Judicial Magistrate & Anr. Date of order: 5.10.2007 HON\'BLE MR. JUSTICE M. RAFIQ Mr. Sandeep Mehta, for the petitioners.';
  assert(isCourtRecord('High Court Of Rajasthan - RJHC020123982007 (2007-10-05)', jaipur, jaipur), 'the case number written with a slash and a two-digit year');
  const chandigarh = 'COURT OF PUNJAB AND HARYANA AT CHANDIGARH Crl.Misc. No.66004-M of 2006 Date of Decision:- 20.02.2007 R. Singh ....Petitioner(s) through Ms. S. Trikha, Advocate vs. State of Haryana & ors. ....Respondent(s)';
  assert(isCourtRecord('High Court of Punjab and Haryana - PHHC010359472006 (2007-02-20)', chandigarh, chandigarh), 'a court named as "COURT OF X AND Y AT Z"');
  const telangana = 'SRI JUSTICE G. RAGHURAM W.P.No. 17830 of 2007 23-08-2007 Between: P. S. Reddy Petitioner And The District Collector, East Godavari District and two others Respondents';
  assert(isCourtRecord('High Court for State of Telangana - HBHC010268642007 (2007-08-23)', telangana, telangana), 'the court only in the title, the bench and the parties in the body');
  const nainital = 'COURT OF UTTARAKHAND AT NAINITAL Writ Petition No. 18(S/S)2007 L. Ram S/o R. Swaroop Barber vide no. 9322622, Central Industrial Security Force (CISF) Unit BHEL, Ranipur, R/o quarter no. A/189 C';
  assert(isCourtRecord('High Court of Uttarakhand - UKHC010031592007 (2007-04-25)', nainital, nainital), 'parentage and residence marks (S/o, R/o) are the parties');
});

Deno.test('isCourtRecord: texts about courts and cases from every other source pass (one or two of the three signs is not a record)', () => {
  // Wikipedia: a court case article names a court and parties but no case number
  const adams = "2022 Florida court case on transgender students' rights to access bathrooms. Adams ex rel. Kasper v. School Board of St. Johns County, Florida is a court case from the United States Court of Appeals for the Eleventh Circuit.";
  assert(!isCourtRecord('Adams ex rel. Kasper v. School Board of St. Johns County, Florida', adams, adams));
  // Wikinews: a court and a ruling, no case number, no parties styled as such
  const monkeys = 'The Delhi High Court expressed its displeasure to the civic authorities on their continued failure to resolve the problem of marauding monkeys in the court premises, and gave the Municipal Corporation of Delhi four weeks to act.';
  assert(!isCourtRecord('Errant monkeys draw the ire of Delhi court', monkeys, monkeys));
  const souter = 'In the town of Weare, New Hampshire, a movement is under way to force Supreme Court Justice David Souter to sell his home for "public benefit," an expansion of the eminent domain ruling he joined on June 23, 2005.';
  assert(!isCourtRecord('House of Supreme Court Justice threatened', souter, souter));
  // arXiv and PubMed: numbers with years and the word "between" are not a case
  const abs = 'We study 1,240 trials registered between 2005 and 2019 (No. 12 of 2019 in our numbering) and find that the applicant institutions reported outcomes in 61 percent of cases.';
  assert(!isCourtRecord('Reporting of trial outcomes', abs, abs));
  // a book about the law
  const book = 'A history of the Supreme Court of the United States from its founding to the present day, with chapters on each Chief Justice and the cases that defined the institution.';
  assert(!isCourtRecord('The Supreme Court: a history', book, book));
  assert(!isCourtRecord('Ehnen', 'Ehnen: town.', 'Ehnen. town. Described in 10 Wikimedia projects.'));
  assert(!isCourtRecord(undefined, null, ''));
});

/* ---------- isLibraryRecord: a Library of Congress item page copied by a mirror ---------- */

const LOC_RECORD = "L'Elegante valse brillante MEDIUM 1 score CREATED / PUBLISHED 1843 SOURCE http://www.loc.gov/item/2023798348/ Digital id: ['M1.A12 I'] CREDIT (Library of Congress) Credit Line: Music Division, Library of Congress. RIGHTS The Library of Congress Music for the Nation: American Sheet Music, ca. 1820-1860 collection is in the public domain and is free to use and reuse. No known copyright restrictions. Public domain: copyright not renewed or term expired (works published before 1930; 17 U.S.C. sec. 304/302 schedule). No endorsement of this mirror by the Library of Congress is implied. PROVENANCE (this copy) Mirrored from loc.gov with no processing. Mirrored to archive.org by the Hessel Digital Library (HDL) for preservation access.";

Deno.test('isLibraryRecord: the mirrored Library of Congress records stored on 22 and 23 November 2026 are stubs', () => {
  const records: [string, string][] = [
    ["L'Elegante valse brillante (1843, Library of Congress)", LOC_RECORD],
    ['Fort Wayne quick step (1841, Library of Congress)', "Fort Wayne quick step MEDIUM 1 score CREATED / PUBLISHED 1841 SOURCE http://www.loc.gov/item/2023797954/ Digital id: ['M1.A12 I'] CREDIT (Library of Congress) Credit Line: Music Division, Library of Congress. RIGHTS The Library of Congress Music for the Nation: American Sheet Music, ca. 1820-1860 collection is in the public domain and is free to use and reuse. No known copyright restrictions. PROVENANCE (this copy) Mirrored from loc.gov with no processing."],
    // the same page copied with other fields, no link and the summary cut at 600 characters
    ['Ne pleurez pas (1836, Library of Congress)', 'Ne pleurez pas MEDIUM 1 score CREATED / PUBLISHED 1836 CONTRIBUTOR NAMES Grobe, Charles. REPRODUCTION NUMBER http://hdl.loc.gov/loc.music/sm1836.123 CALL NUMBER M1.A12 V RIGHTS The collection is in the public domain and is free to use and reuse. No known copyright restrictions. Public domain: copyright not renewed or term'],
  ];
  for (const [title, body] of records) {
    assert(isLibraryRecord(body), body);
    assert(isLibraryRecord(body + ' ' + body), 'written twice: ' + body);
    assert(isStub(title, body.slice(0, 600), body), body);
  }
});

Deno.test('isLibraryRecord: the Sainte-Geneviève and Sevilla catalogue pages stored on 25 and 26 November 2026 are stubs', () => {
  const records: [string, string][] = [
    ['Œuvres de don Barthélemi de las Casas, évêque de Chiapa', 'Cote du document : DELTA 53987 FA 2 tomes ([8]-CX-409-[1] ; [6]-503-[1] p.) : ill. ; in-8. Notice Sudoc'],
    ['Epistler, befattende adskillige historiske, politiske, metaphysiske', '440 p. ; In-8 Cote du document : 8 SC SUP 57 (3) NOR Notice dans le Sudoc Autres documents liés : 8 SC SUP 57 (1) NOR 8 SC SUP 57 (2) NOR 8 SC SUP 57 (4) NOR'],
    ['Relaciones y cartas de Cristóbal Colón', 'Más detalles PUBLICACIÓN Madrid : Viuda de Hernando, 1892 DESCR. FÍSICA 424 p. ; 19 cm COLECCIÓN Biblioteca clásica ; 164 Biblioteca clásica (Librería Vda. de Hernando y Cia.) ; 164 Subject Colón, Cristóbal, 1451?-1506 -- Correspondencia CLASIF. ABREV. 929 A/Z CLASIFICAC. 929 Colón, C. SIGNATURA B Res.140146 Catálogo Fama'],
    ['El libro Negro ó la Magia : Las ciencias ocultas, la alquimia y astrología', 'Más detalles Materia Magia Astrología Ocultismo Editor Barcelona: Manuel Sauri,ed. Fecha de publicación 1886 Formato 201 p., 160 p. ; 16 cm Fuente Catálogo de la biblioteca Identificador OCLC : (OCoLC)930842527 Procedencia Guichot y Sierra, Alejandro Lugar de Impresión España Barcelona Otro tít. El talismán de los sueños y visiones nocturnas, Revelaciones: su interpretación estractada de las obras antiguas y modernas, que tratan de la filosofía y de las ciencias ocultas ; con varios ejemplos, sacados de los magos, de la historia y de los oraculos de Oriente SIGNATURA A Guichot 0879 Catálogo Fama'],
  ];
  for (const [title, body] of records) {
    assert(isLibraryRecord(body), body);
    assert(isLibraryRecord(body + ' ' + body), 'written twice: ' + body);
    assert(isStub(title, body.slice(0, 600), body), body);
  }
});

Deno.test('isLibraryRecord: French and Spanish prose about a library, a shelf mark or a signature is kept', () => {
  // a sentence about the shelf mark, without the field
  assertEquals(isLibraryRecord('La cote du document indique la place du livre sur le rayon ; le Sudoc est le catalogue collectif des bibliothèques universitaires françaises, créé en 2000.'), false);
  // "Más detalles" later in the text, and a Spanish text that opens with it but names no Fama field
  assertEquals(isLibraryRecord('El tratado de 1892 reúne las cartas de Colón a los Reyes Católicos. Más detalles sobre la edición figuran en el prólogo de Fernández de Navarrete.'), false);
  assertEquals(isLibraryRecord('Más detalles sobre la guerra de 1898 se encuentran en los diarios de la época, que describen el bloqueo del puerto de Santiago de Cuba y la rendición de la ciudad en julio.'), false);
  // a legal text with a signature clause, in capitals as a form prints it
  assertEquals(isLibraryRecord('El contrato se firma por duplicado. SIGNATURA del arrendador y del arrendatario al pie de cada página, según el artículo 1255 del Código Civil.'), false);
  assertEquals(isLibraryRecord('Tractatus de mercatura. treatise on commercial law. Described in 2 Wikimedia projects.'), false);
});

Deno.test('isLibraryRecord: the Sevilla newspaper issues stored from 9 to 14 December 2026, with the button after the month or missing, are stubs', () => {
  const records: [string, string][] = [
    ['Sevilla : diario de la tarde', 'Año 1960. Abril Más detalles PUBLICACIÓN Sevilla : [Delegación Nacional de Prensa y Propaganda], 1942-1976 DESCR. FÍSICA 11502 n. ; 57 cm Frequency Diario DESCRIPC. Comenzó el 16 marzo 1942 ; -año 35, n. 11502 (25 jun. 1976) NOTA Descripción basada en: n. 1 (16 marzo 1942)'],
    ['El Liberal', 'Año 1923. Abril PUBLICACIÓN Madrid : El liberal, 1854-1939? DESCR. FÍSICA v. ; 48 cm Frequency Diario DESCRIPC. N. 1 (30 mayo 1879)-(1939) NOTA Descripción basada en: n. 1871 (1884) Fondos (1902-1906, 1910-1916, 1918-1919, 1921-1939)'],
    ['El Noticiero sevillano : diario independiente de noticias, avisos y reclamos', 'Año 1922. PUBLICACIÓN Sevilla : Imp. de "El Noticiero Sevillano", 1893-1933 DESCR. FÍSICA v. ; 54 cm Frequency Diario DESCRIPC. Año 1, nº.1 (25 mar. 1893) - (12 feb. 1933) NOTA Fundador y propietario Francisco Peris Mencheta'],
  ];
  for (const [title, body] of records) {
    assert(isLibraryRecord(body), body);
    assert(isStub(title, body.slice(0, 600), body), body);
  }
  // one field alone, in a text that is not the page: the word in capitals as a heading
  assertEquals(isLibraryRecord('PUBLICACIÓN de los resultados del censo de 1900. El Instituto Geográfico y Estadístico publicó los cuadros por provincias en 1902, con la población de hecho y de derecho de cada municipio.'), false);
});

/* ---------- withoutCopyNotes: a cataloguer's note on the copy, the title source or the record is not a description ---------- */

Deno.test('withoutCopyNotes: the Internet Archive library scans stored from 19 November to 14 December 2026 whose body is only such notes are stubs', () => {
  const records: [string, string][] = [
    ['Internationales Archiv für Ethnographie', 'Title from cover Imprint varies Supplements accompany most vols'],
    ['Lectures on the present position of Catholics in England : addressed to the Brothers of the Oratory', "Bookplate of H.F. Mackintosh. Signed on flyleaf: H.F. McIntosh, Toronto, 1885. Gift of Rev. C.W. Sullivan, '34."],
    ['A history of the New York stage from the first performance in 1732 to 1901 [microform]', 'Of this book 358 copies have been printed from type, of which 53 are on Japan paper and 305 on deckle-edge paper, no. 296 Microfiche'],
    ['Die Bauhütte; Organ für die Gesamt-Interessen der Freimaurerei', 'Sub-title varies: Illustrirte Freimaurerzeitung, 1858. Zeitung für Freimaurer, 1859-1890 Mode of access: Internet'],
    ['A new and copious lexicon of the Latin language;', "Vol. 2 has title: An English-Latin lexicon, prepared to accompany Leverett's Latin-English lexicon Advertisement of v. 2 signed: H. W. Torrey"],
    ['The Athenaeum', 'Title from cover Issue for July 30, 1828 has title: The Athenaeum and London literary chronicle SERBIB/SERLOC merged record'],
    ['Michiganensian', 'Title varies: some vols. called Ensian Subtitle varies Merger of: Castalian, Palladium, and Res gestae Mode of access: Internet'],
    ['Wochenschrift für klassiche Philologie', 'Title from caption Merged with: Berliner philologische Wochenshrift, to form: Philologische Wochenschrift (Leipzig, Germany) SERBIB/SERLOC merged record'],
    ['The gentleman\'s magazine and historical chronicle', 'volumes : 22 cm Title from title page for vol Imprint varies Vols. 53-103 are each in two parts and are later counted'],
  ];
  for (const [title, body] of records) {
    assert(isStub(title, body.slice(0, 600), body), body);
    assert(withoutCopyNotes(body).length < body.length, body);
  }
  assertEquals(withoutCopyNotes('Sub-title varies: Illustrirte Freimaurerzeitung, 1858. Zeitung für Freimaurer, 1859-1890 Mode of access: Internet'), '. Zeitung für Freimaurer, 1859-1890');
  assertEquals(withoutCopyNotes("Bookplate of H.F. Mackintosh. Signed on flyleaf: H.F. McIntosh, Toronto, 1885. Gift of Rev. C.W. Sullivan, '34."), '. .');
});

Deno.test('withoutCopyNotes: a book with a summary after its notes keeps the summary, and a text about a title, a gift or a microfilm is left alone', () => {
  // the note is cut, the sentences before it stay, and the atom is kept
  const irish = 'The translation by Best appeared in the United Irishman. cf. Pref Includes index "Additional notes" (p. [225]-230) contain references to recent publication Mode of access: Internet';
  assertEquals(withoutCopyNotes(irish), 'The translation by Best appeared in the United Irishman.');
  assertEquals(isStub('The Irish mythological cycle and Celtic mythology', irish, irish), false);
  const pali = 'Vol. 2 has special t.p.: A Pāli glossary including the words of the Pāli reader and of the Dhammapada ... Copenhagen, Gyldendalske boghandel, Nordisk forlag; [etc., etc.] 1907 Special t.-p. duplicated, dated 1904-05 pt. I. Text and notes.--pt. II. Glossary Mode of access: Internet';
  assertEquals(isStub('A Pāli reader : with notes and glossary', pali, pali), false);
  const summary = 'Title from cover. A survey of the trade routes of the Sahara between 1500 and 1800, with chapters on the salt caravans of Taoudenni, the gold of the Akan forest and the markets of Timbuktu, drawn from Arabic chronicles and Portuguese reports.';
  assertEquals(withoutCopyNotes(summary), summary.slice('Title from cover'.length).replace(/^\.\s*/, '. ').trim());
  assertEquals(isStub('Trade routes of the Sahara', summary, summary), false);
  // prose that uses the phrases in passing: the clause is cut, the rest is long enough, and nothing before the phrase goes
  for (const prose of [
    'Between the first and the fifth edition the title varies, but the argument of the book does not: Smith held that the division of labour, not the stock of gold, is what makes a nation rich, and he traced it through pin-making, farming and foreign trade.',
    'She described the gift of a telescope from her uncle as the start of her career in astronomy, and spent the next forty years cataloguing double stars from an observatory in the garden of her house in Bath.',
    'The newspaper survives only on microfilm at the state library; its reports of the 1906 earthquake, written within hours of the shock, describe the fires that destroyed the business district and the camps in the parks.',
    'Gift of prophecy is the subject of the third chapter, which reads the Hebrew prophets against the oracles of Delphi and asks what the two traditions made of a message that arrives unasked.',
  ]) {
    assertEquals(withoutCopyNotes(prose), prose);
    assertEquals(isStub('A book', prose, prose), false, prose);
  }
  // a formulaic phrase in prose cuts its own clause and nothing before it; without its colon it is prose
  assertEquals(withoutCopyNotes('The Wikidata item was created in 2012. Mode of access: Internet, and its label changed twice.'), 'The Wikidata item was created in 2012.');
  assertEquals(withoutCopyNotes('The item was created in 2012. Mode of access was never a property of the item.'), 'The item was created in 2012. Mode of access was never a property of the item.');
  // a body with no note comes back byte for byte, separators included
  for (const same of ['Good Bad Ugly. film. Described in 8 Wikimedia projects.', 'Subjects: Birds -- Juvenile literature', 'Collection of Tantric Works. Uploaded by Yogendra Sharma.', '']) assertEquals(withoutCopyNotes(same), same);
  // the one-word clauses and the gift note need their shape: a sentence that starts "gift of" in lower case is prose, and "varies" mid-clause too
  assertEquals(withoutCopyNotes('gift of tongues is the name of the chapter.'), 'gift of tongues is the name of the chapter.');
  assertEquals(withoutCopyNotes('In the later printings the imprint varies.'), 'In the later printings the imprint varies.');
  assertEquals(withoutCopyNotes('Imprint varies. A history of the press in Leipzig from 1700, with the names of its printers.'), '. A history of the press in Leipzig from 1700, with the names of its printers.');
  assertEquals(withoutCopyNotes('Microfilm.'), '');
});

Deno.test('withoutCopyNotes: a citation of a part of the work, a pagination note, a collation formula and a bracketed volume number are notes (the archive_org atoms of 29 December 2026)', () => {
  // the five atoms of the live Commons of 29 December 2026 (31,559 atoms) that became stubs that day, each read
  const records: [string, string][] = [
    ['Inscriptiones Hispaniae latinae', 'Vol. [2] has title: Inscriptionum Hispaniae latinarum supplementum, edidit Aemilius Hübner Paged continuously "Index auctorum": v.[2], p. [xcii]-cv "Viae publicae": v.[1], p. 42-45 "Instrumentum domesticum": v. [1], p. 46'],
    ['Diccionario de etimologias de la lengua castellana', '2 volumes 22 cm "Noticia de la vida de Don Ramon Cabrera. Escrita por ... Don Juan de Dios Gil de Lara": v. 1, p. [v]-xvi'],
    ['Hobson-Jobson : a glossary of colloquial Anglo-Indian words and phrases', 'xlviii, 1021, [1] pages ; 23 cm "List of fuller titles of books quoted in the glossary": pages xxvii-xlvii Print reproduction'],
    ['The critical and miscellaneous prose works of John Dryden', '"Some account of the life and writings of John Dryden" : v. 1, p. [1] -549 Letter of presentation tipped in, v. 1'],
    ['A law-dictionary and glossary...', 'Printed in two columns Signatures: pi² A-4M² 4N²( -4N2) Digitized at Georgetown University Law Library.'],
  ];
  for (const [title, body] of records) assert(isStub(title, body.slice(0, 600), body), body);
  assertEquals(withoutCopyNotes('Paged continuously "Index auctorum": v.[2], p. [xcii]-cv "Viae publicae": v.[1], p. 42-45'), '');
  assertEquals(withoutCopyNotes('Paged continuously: 2 p. l., 102 p.; 2 p. l., [103]-214 p.; 2 p. l., [215]-442 p., 1 l I. Einleitung.--II. Lexikon.'), 'I. Einleitung.--II. Lexikon.');
  // the wider apparatus notes
  assertEquals(withoutCopyNotes('Bibliography : p. [463]-467 Includes index'), '');
  assertEquals(withoutCopyNotes('Includes bibliographical references (p. lxxxii-lxxxvi) and indexes'), '');
  assertEquals(withoutCopyNotes('Includes bibliographical references (v. 1, pages xv-xxiv; v. 3, p. xv-xix) "Supplement": v. 3, p. 619-624'), '');
  assertEquals(withoutCopyNotes('Includes bibliographical references in v. 2.'), '');
  // a book with a summary beside such notes keeps it (live archive_org atoms of the same day)
  const nightingale = '175 p. 21 cm A biography of the aristocratic woman who defied social convention in order to establish nursing as a respectable career for women and bring about great reforms in hospital conditions and nursing care Bibliography: p. 174-175';
  assertEquals(isStub('Florence Nightingale; nurse to the world', nightingale, nightingale), false);
  const sherman = 'With 368 illustrations. Composed of the 64th and 65th Ohio infantry, the 6th battery, and McLaughlin\'s squadron of cavalry."Roster of the Sherman brigade": p. 933-1104. From the Brittle Books digitization program at the Ohio State University Libraries.';
  assertEquals(isStub('Story of the Sherman brigade', sherman, sherman), false);
  const songs = 'List of 1350 songs, arranged alphabetically by first line Each title is followed by a note, giving author of words, and composer or composers, when known, together with bibliographical details "Verzeichnis der Wort- und Tondichter": p. [283]-322';
  assertEquals(isStub('Unsere volkstümlichen Lieder', songs, songs), false);
  assert(withoutCopyNotes(songs).startsWith('List of 1350 songs'));
  // a quotation followed by anything but a volume and page reference is prose, and so is a petition's count of signatures
  for (const same of [
    'The preface opens with the words "History is philosophy teaching by examples": a claim the author then tests on the Punic wars.',
    'The report notes: "In 1911 the harvest failed": p. 3 of the appendix explains why the figure was revised.'.replace(': p. 3 of', ' and page three of'),
    'The petition gathered 1,200 signatures in a week; its text asked the council to keep the library open on Sundays.',
  ]) assertEquals(withoutCopyNotes(same), same);
});

Deno.test('isLibraryRecord: capitals, a rights sentence or the Library of Congress in a real text are kept', () => {
  // two headers only, and prose about a library
  assertEquals(isLibraryRecord('The Library of Congress holds the largest collection of sheet music in the world. SOURCE materials and NOTES from the Music Division are open to researchers, and most pieces published before 1930 are in the public domain.'), false);
  // three of the words in capitals, but late in the text and with no rights sentence
  assertEquals(isLibraryRecord('The committee read the report in full before voting. Its chapters were headed MEDIUM, FORMAT and SOURCE, and each ran to several pages of findings about how newspapers describe their suppliers.'), false);
  // a headline in capitals that happens to use two of the words, with a rights sentence
  assertEquals(isLibraryRecord('CREDIT RIGHTS ROW ENDS IN COURT. The newspaper settled the dispute over the photographs, which the court said were in the public domain since the photographer died in 1890.'), false);
  // a catalogue record with colons stays with the catalogue rule, a Wikidata item and an empty body
  assertEquals(isLibraryRecord('Title: Algemeen Handelsblad Datum: 22-05-1861 Editie: Dag Plaats van uitgave: Amsterdam Uitgever: P. den Hengst en Zoon Nummer: 120'), false);
  assertEquals(isLibraryRecord('Library of Congress. national library of the United States. Described in 90 Wikimedia projects.'), false);
  assertEquals(isLibraryRecord(''), false);
  // the real record, with its headers written in lower case as a person would, is prose and is kept
  assertEquals(isLibraryRecord(LOC_RECORD.replace(/MEDIUM|CREATED \/ PUBLISHED|SOURCE|CREDIT|RIGHTS|PROVENANCE/g, m => m.toLowerCase())), false);
});

Deno.test('withoutFootnoteMarks takes the reference marks out of a Wikinews extract, with the comma or space before them', () => {
  // the shapes on the Commons of 14 December 2026: glued to a word, after a space, after a comma, in brackets, at the end
  assertEquals(withoutFootnoteMarks('A video of the scene can be found here[1] (warning: contains mature content).'), 'A video of the scene can be found here (warning: contains mature content).');
  assertEquals(withoutFootnoteMarks('by the government of Colombia and by the United States [1], a Colombian ally in the fight'), 'by the government of Colombia and by the United States, a Colombian ally in the fight');
  assertEquals(withoutFootnoteMarks('many young animals dying and under extreme stress.[1] They also say the animals'), 'many young animals dying and under extreme stress. They also say the animals');
  assertEquals(withoutFootnoteMarks('increase the occupation of land in Brazil. [1]'), 'increase the occupation of land in Brazil.');
  assertEquals(withoutFootnoteMarks('Technology Industry Association (EICTA, [1]). The directive'), 'Technology Industry Association (EICTA). The directive');
  assertEquals(withoutFootnoteMarks('organized by Helexpo[1], 71st International Fair[2], which will take place'), 'organized by Helexpo, 71st International Fair, which will take place');
  // three digits, a letter, an editorial insertion and a citation range are not marks
  assertEquals(withoutFootnoteMarks('Flight [123] and section [a] and "[they] would like" and [5, 7]'), 'Flight [123] and section [a] and "[they] would like" and [5, 7]');
  assertEquals(withoutFootnoteMarks('no mark here'), 'no mark here');
  assertEquals(withoutFootnoteMarks(null), '');
});

Deno.test('withoutMaintenanceTags takes the inline editor tags out of a Wikipedia extract and keeps the punctuation', () => {
  assertEquals(withoutMaintenanceTags('en obras de teatro y medios de comunicación como drag queen.[cita requerida] Derya Seyhan Arman es una'), 'en obras de teatro y medios de comunicación como drag queen. Derya Seyhan Arman es una');
  assertEquals(withoutMaintenanceTags('A finales de abril de 2017,[cita requerida] permanecían en servicio'), 'A finales de abril de 2017, permanecían en servicio');
  assertEquals(withoutMaintenanceTags('se la conoce como fruta abrillantada.[cita requerida]'), 'se la conoce como fruta abrillantada.');
  assertEquals(withoutMaintenanceTags('fue fundada en 1820[¿cuándo?] por un grupo[¿quién?] de colonos.[aclaración requerida]'), 'fue fundada en 1820 por un grupo de colonos.');
  assertEquals(withoutMaintenanceTags('The bridge was rebuilt in 1950.[citation needed] Some say[who?] it was later.[dubious - discuss]'), 'The bridge was rebuilt in 1950. Some say it was later.');
  assertEquals(withoutMaintenanceTags('El valor es 3,5[nota 1] según el censo[n. 2].'), 'El valor es 3,5 según el censo.');
  // a chemistry name, an editorial insertion in a quote and a plain bracketed word stay
  assertEquals(withoutMaintenanceTags('También se conoce como [8]-anuleno. "Stop posing for the Japanese [who] are in violation" [sic]'), 'También se conoce como [8]-anuleno. "Stop posing for the Japanese [who] are in violation" [sic]');
  assertEquals(withoutMaintenanceTags(null), '');
});

Deno.test('withoutSpacedPunctuation closes the gap an extract left in front of a mark, and leaves a spaced ellipsis', () => {
  // 93 wikipedia, wikipedia_es and wikinews atoms on the live Commons of 27 December 2026 (111 places in their texts, each read)
  assertEquals(withoutSpacedPunctuation('Rickshaw Man , also released as Muhomatsu, the Rickshaw Man'), 'Rickshaw Man, also released as Muhomatsu, the Rickshaw Man');
  assertEquals(withoutSpacedPunctuation('Eucharius Rösslin , a veces conocido como Eucharius Rhodion fue un médico'), 'Eucharius Rösslin, a veces conocido como Eucharius Rhodion fue un médico');
  assertEquals(withoutSpacedPunctuation('Munnetra Kazagham (DMK) has won 162 seats . The DPA have won'), 'Munnetra Kazagham (DMK) has won 162 seats. The DPA have won');
  assertEquals(withoutSpacedPunctuation('Population: 9,906 ; 10,703 (2002 census); 13,053 (1989 Soviet census).'), 'Population: 9,906; 10,703 (2002 census); 13,053 (1989 Soviet census).');
  assertEquals(withoutSpacedPunctuation('the corners theorem states that for every , for large enough , any set of points'), 'the corners theorem states that for every, for large enough, any set of points');
  assertEquals(withoutSpacedPunctuation('the four singles "Soba ni Iru ne" , "Nando mo" and "Daikkirai Demo Arigatou" . The DVD'), 'the four singles "Soba ni Iru ne", "Nando mo" and "Daikkirai Demo Arigatou". The DVD');
  assertEquals(withoutSpacedPunctuation('Carlos Abicalil (PT) , member of the delegation'), 'Carlos Abicalil (PT), member of the delegation');
  assertEquals(withoutSpacedPunctuation('The new Secretary of States are : Helena Guergis'), 'The new Secretary of States are: Helena Guergis');
  assertEquals(withoutSpacedPunctuation('Current population: 1,368 .'), 'Current population: 1,368.');
  // a spaced ellipsis, a stop after a stop and a space before an opening quote stay as written
  for (const t of ["thinking about it and going, 'Gee, I wish . . .' About 600 people", 'Haggard "talks to. . . Bush or his advisers every Monday"', 'I do not want to be... . I will try to be fair', 'Abdulla Kurd, , was a Kurdish Islamist', '']) assertEquals(withoutSpacedPunctuation(t), t);
  assertEquals(withoutSpacedPunctuation(null), '');
});

Deno.test('withoutBrokenWikiLinks turns the wiki links an editor left broken into their labels, Wikinews only', () => {
  // the ten atoms on the Commons of 16 December 2026: a template or link with the wrong opener, closer or both
  assertEquals(withoutBrokenWikiLinks('Pakistani Taliban leader {{w|Hakimullah Mehsud]] was believed to have control'), 'Pakistani Taliban leader Hakimullah Mehsud was believed to have control');
  assertEquals(withoutBrokenWikiLinks('already stated that {w|carbon monoxide}} levels in the air'), 'already stated that carbon monoxide levels in the air');
  assertEquals(withoutBrokenWikiLinks('[[w:Bucharest, Romania|Bucharest, Romania]] The Romanian Finance Minister'), 'Bucharest, Romania The Romanian Finance Minister');
  assertEquals(withoutBrokenWikiLinks('degree from the {{w|University of Southern California|University of Southern California]] in 1968'), 'degree from the University of Southern California in 1968');
  assertEquals(withoutBrokenWikiLinks("Kamui Kobayashi's {{w|BMW Sauber|Sauber}. Rubens"), "Kamui Kobayashi's Sauber. Rubens");
  assertEquals(withoutBrokenWikiLinks('in the apartment in {[w|Tbilisi}} and in their laboratories'), 'in the apartment in Tbilisi and in their laboratories');
  assertEquals(withoutBrokenWikiLinks('attacks against the [[|Pakistani Talian|Taliban]] in the nearby Swat valley'), 'attacks against the Taliban in the nearby Swat valley');
  assertEquals(withoutBrokenWikiLinks('facing their {{w|Merseyside} rivals and cup holders'), 'facing their Merseyside rivals and cup holders');
  // a closer written with a space in it was the space after the link
  assertEquals(withoutBrokenWikiLinks('told [[Agence France-Presse|AFP] ]he expected a possible vaccine'), 'told AFP he expected a possible vaccine');
  // a single opener needs a doubled closer
  assertEquals(withoutBrokenWikiLinks('This is the first [US]] "sample return" mission since Apollo'), 'This is the first US "sample return" mission since Apollo');
  // an editorial insertion, a footnote mark, a bare bracket and a template with parameters are left alone
  assertEquals(withoutBrokenWikiLinks('"Stop posing for the Japanese [who] are in violation" [sic] here[1] and a [ stray bracket'), '"Stop posing for the Japanese [who] are in violation" [sic] here[1] and a [ stray bracket');
  assertEquals(withoutBrokenWikiLinks('Its current location is {{Map|lat=27.2|lat2=N|long=85.8|long2=W], about 210 miles south'), 'Its current location is {{Map|lat=27.2|lat2=N|long=85.8|long2=W], about 210 miles south');
  // Wikinews only, because these are not links: a code's parameters in an arXiv abstract and the braces of LaTeX
  assertEquals(withoutBrokenWikiLinks('the [[144,12,12]] bivariate-bicycle code'), 'the 144,12,12 bivariate-bicycle code');
  assertEquals(withoutBrokenWikiLinks(null), '');
});

Deno.test('isHearingRecord: the Government Publishing Office hearing pages copied to the Internet Archive are stubs', () => {
  // three of the 13 on the live Commons of 15 December 2026, with the witnesses' names left out
  const records = [
    'Government Publishing Office U.S. Congress Senate Committee on Judiciary CONFIRMATION HEARINGS ON FEDERAL APPOINTMENTS Date(s) Held: 2002-05-09, 2002-05-23, 2002-06-13, 2002-06-27, 2002-07-23 107th Congress, 2nd Session GPO Document Source: CHRG-107shrg86939 Superintendents of Documents ID: Y 4.J 89/2 Related Items:',
    'Government Publishing Office U.S. Congress House of Representatives Committee on Science, Space, and Technology MIDNIGHT REGULATIONS: EXAMINING EXECUTIVE BRANCH OVERREACH Date(s) Held: 2016-02-10 114th Congress, 2nd Session GPO Document Source: CHRG-114hhrg20850 Superintendents of Documents ID: Y 4.SCI 2 Witnesses: Ms. Jane Doe, President, Alliance to Save Energy Mr. John Doe, Director of Regulator Policy, American Action Forum Related Items: Congressional Serial No. 114-60',
    'Government Publishing Office U.S. Congress Senate Committee on Judiciary CONFIRMATION HEARINGS ON FEDERAL APPOINTMENTS Date(s) Held: 2010-01-20 111th Congress, 2nd Session GPO Document Source: CHRG-111shrg65688 Superintendents of Documents ID: Y 4.J 89/2 Related Items: U.S. Code: 18 U.S.C. 3553',
  ];
  for (const body of records) {
    assertEquals(isHearingRecord(body), true, body);
    assertEquals(isStub('CONFIRMATION HEARINGS ON FEDERAL APPOINTMENTS', body.slice(0, 300), body), true, body);
  }
  // both signs are needed: prose that names the publisher, and a bibliography line with the field, are kept
  assertEquals(isHearingRecord('Government Publishing Office is the federal agency that prints the Congressional Record. Its predecessor, the Government Printing Office, was created in 1860, and it has published the laws, hearings and reports of Congress since 1861.'), false);
  assertEquals(isHearingRecord('The transcript was cited by the court. GPO Document Source: CHRG-112shrg66052 is the identifier on govinfo.gov, where the full text of the hearing is open to anyone.'), false);
  assertEquals(isHearingRecord(''), false);
  assertEquals(isHearingRecord(null), false);
});

Deno.test('withoutFileNames takes the name of a missing image file out of a Wikinews extract, Wikinews only', () => {
  // at the start of the text, where 62 of the 81 atoms on the Commons of 17 December 2026 have it
  assertEquals(withoutFileNames('File:Oskar Lafontaine.jpg Lafontaine was the Party chair of the SPD.'), 'Lafontaine was the Party chair of the SPD.');
  assertEquals(withoutFileNames('File:Illustrazione globicefalo.JPG Six whales have died'), 'Six whales have died');
  assertEquals(withoutFileNames('File:Liberal Party of Australia.png An Australian Electoral Commission report'), 'An Australian Electoral Commission report');
  assertEquals(withoutFileNames('File:Kahramanmaraş Turkey Provinces locator.gif On Wednesday, Muhsin'), 'On Wednesday, Muhsin');
  // in front of the dateline, which the body strip then sees
  assertEquals(withoutFileNames('File:Ivory Billed Woodpecker.jpg Thursday, April 28, 2005 Wildlife scientists confirmed'), 'Thursday, April 28, 2005 Wildlife scientists confirmed');
  // between two sentences, and at the end
  assertEquals(withoutFileNames('to achieve a deal between the two sides. File:2007 and 2008 Violence in Kenya.jpg President Kibaki has named'), 'to achieve a deal between the two sides. President Kibaki has named');
  assertEquals(withoutFileNames('five years in prison and one was acquitted. File:TrialSaddam.jpg'), 'five years in prison and one was acquitted.');
  // a name with a dot in it runs to the extension, and two names in one text both go
  assertEquals(withoutFileNames('File:7.62x39 mm.jpg The rifle fires File:AK-47 type II Part DM-ST-89-01131.jpg ammunition'), 'The rifle fires ammunition');
  // not a file name: a phrase that opens with the word, a name without an extension, a word that only contains it
  assertEquals(withoutFileNames('The committed image: every conventional claim stays true. Profile:John Smith spoke. File: none.'), 'The committed image: every conventional claim stays true. Profile:John Smith spoke. File: none.');
  assertEquals(withoutFileNames('no name here'), 'no name here');
  assertEquals(withoutFileNames(null), '');
});

Deno.test('withoutDoubledFormulas keeps the rendering of a Springer formula and drops its MathJax source, DOAJ only', () => {
  // the shapes on the Commons of 17 December 2026
  assertEquals(withoutDoubledFormulas('reaches its maximum at phase $$\\pi $$ π . The results show'), 'reaches its maximum at phase π . The results show');
  assertEquals(withoutDoubledFormulas('cross sections of $$W^+W^-$$ W + W - pair production'), 'cross sections of W + W - pair production');
  assertEquals(withoutDoubledFormulas('an $$F_1$$ F 1 score of $$92.4\\%$$ 92.4 % on SMAP'), 'an F 1 score of 92.4 % on SMAP');
  assertEquals(withoutDoubledFormulas('in the accuracy of $${\\mathscr {O}}(10^{-12})$$ O(10-12) , whereas'), 'in the accuracy of O(10-12) , whereas');
  assertEquals(withoutDoubledFormulas('with Pt/Co $$_{68}$$ 68 B $$_{32}$$ 32 /Pt ferromagnetic barriers'), 'with Pt/Co 68 B 32 /Pt ferromagnetic barriers');
  // a single dollar is money, and a text without a formula comes back unchanged
  assertEquals(withoutDoubledFormulas('repurchase $20 billion of its own stock by August 17'), 'repurchase $20 billion of its own stock by August 17');
  assertEquals(withoutDoubledFormulas('no formula here'), 'no formula here');
  assertEquals(withoutDoubledFormulas(null), '');
});


Deno.test('withoutAbstractLabel cuts an abstract\'s own heading and leaves a sentence that starts with the same word', () => {
  // Shapes the live Commons held on 25 December 2026 (133 doaj and openalex atoms).
  assertEquals(withoutAbstractLabel('Abstract The focal ratio degradation (FRD) of optical fibers is a major source'), 'The focal ratio degradation (FRD) of optical fibers is a major source');
  assertEquals(withoutAbstractLabel('ABSTRACT: In this study, we constructed'), 'In this study, we constructed');
  assertEquals(withoutAbstractLabel('Abstract. Bamrungpanichtavorn T, Ungwiwatkul S'), 'Bamrungpanichtavorn T, Ungwiwatkul S');
  assertEquals(withoutAbstractLabel('RESUMEN : En este artículo se aborda'), 'En este artículo se aborda');
  assertEquals(withoutAbstractLabel('Résumé Si la nomination de d’Aguesseau'), 'Si la nomination de d’Aguesseau');
  assertEquals(withoutAbstractLabel('Abstract C21H27NO4, triclinic'), 'C21H27NO4, triclinic');
  assertEquals(withoutAbstractLabel('Abstract Background Gestational diabetes (GDM) is'), 'Background Gestational diabetes (GDM) is');
  // Not a heading: a real sentence, a word in the middle, a lower-case continuation.
  assertEquals(withoutAbstractLabel('Abstract algebra studies groups, rings and fields.'), 'Abstract algebra studies groups, rings and fields.');
  assertEquals(withoutAbstractLabel('Summary statistics are reported for each site.'), 'Summary statistics are reported for each site.');
  assertEquals(withoutAbstractLabel('We give an Abstract The rest'), 'We give an Abstract The rest');
  assertEquals(withoutAbstractLabel('Resumo: o presente estudo'), 'Resumo: o presente estudo');
  assertEquals(withoutAbstractLabel(''), '');
  // Once only: what is left is not cut again.
  assertEquals(withoutAbstractLabel(withoutAbstractLabel('Abstract Background Fatigue is common')), 'Background Fatigue is common');
});

Deno.test('isRightsNotice reads the Numdam library\'s French notice as a notice', () => {
  // openalex 2bd7c5ca on the Commons of 25 December 2026: the whole abstract was this notice.
  assert(isRightsNotice("L'accès aux archives de la revue « Rendiconti del Seminario Matematico della Università di Padova » (http://rendiconti.math.unipd.it/)implique l'accord avec les conditions générales d'utilisation (http://www.numdam.org/conditions).Toute utilisation commerciale ou impression systématique est constitutive d'une infraction pénale. Toute copie ou impression de ce fichier doit contenir la présente mention de copyright."));
  // A French abstract that mentions the general conditions in passing has other sentences and is not a notice.
  assert(!isRightsNotice("Nous étudions la cohomologie de C^n privé de l'origine. Les conditions générales d'utilisation de la base sont rappelées en annexe. Le résultat principal est un théorème d'annulation."));
});

Deno.test('isAccessNotice needs the terms-of-use pointer, so a short abstract about metadata is not refused', () => {
  const metadata = 'Without a DOI or a landing page, the work keeps a stable address on OpenAlex itself, which is enough to cite it and to find it again when the next run re-reads its metadata.';
  assert(isRightsNotice(metadata));
  assert(!isAccessNotice(metadata));
  assert(isAccessNotice("L'acc\u00e8s aux archives de la revue implique l'accord avec les conditions g\u00e9n\u00e9rales d'utilisation (http://www.numdam.org/conditions). Toute copie de ce fichier doit contenir la pr\u00e9sente mention de copyright."));
});

Deno.test('withSentenceSpaces parts the sections and sentences of an abstract that ran together', () => {
  // Shapes the live Commons held on 25 December 2026 (223 pubmed, openalex, doaj and arxiv atoms).
  assertEquals(withSentenceSpaces('the Hartung-Knapp-Sidik-Jonkman adjustment.ResultsFour independent cohorts'), 'the Hartung-Knapp-Sidik-Jonkman adjustment. Results Four independent cohorts');
  assertEquals(withSentenceSpaces('BackgroundDementia is common.'), 'Background Dementia is common.');
  assertEquals(withSentenceSpaces('mechanisms of action.MethodsESCC cell lines'), 'mechanisms of action. Methods ESCC cell lines');
  assertEquals(withSentenceSpaces('from 1 to 5 September 2025.ResultsEleven studies'), 'from 1 to 5 September 2025. Results Eleven studies');
  assertEquals(withSentenceSpaces('for carbon cycling.IMPORTANCEThe Arctic Ocean'), 'for carbon cycling. IMPORTANCE The Arctic Ocean');
  assertEquals(withSentenceSpaces('Overall survival rose. AimTo compare'), 'Overall survival rose. Aim To compare');
  assertEquals(withSentenceSpaces('exponential geodesics.A central result (p = 0.033).These results'), 'exponential geodesics. A central result (p = 0.033). These results');
  assertEquals(withSentenceSpaces("des règles européennes.L'Europe de la Convention"), "des règles européennes. L'Europe de la Convention");
  assertEquals(withSentenceSpaces('Sport- und Bewegungsangeboten.Vor dem Hintergrund'), 'Sport- und Bewegungsangeboten. Vor dem Hintergrund');
  assertEquals(withSentenceSpaces('Çalışmada kullanılmıştır.Veriler görüşme'), 'Çalışmada kullanılmıştır. Veriler görüşme');
  // Not a sentence end: addresses, names, mutations, DOIs, units, and a word that only starts like a section name.
  for (const t of ['Registered at Clinical.Trials.gov NCT03173144', 'tools such as Character.AI and Presentations.AI, Canva', 'the variants p.F99S and p.R425X', 'doi 10.1002/14651858.CD003316 in full',
    'a 2500 mg.L-1 solution', 'held in St.Petersburg in 2011', 'see https://example.org/results.Final for data', 'METHODOLOGY A community study', 'Methodological limits. Resultsets differ', 'Designers agree. Aims are clear.',
    'Results: Four cohorts. Methods We searched', '']) assertEquals(withSentenceSpaces(t), t);
  // Every source since 27 December 2026 (66 atoms outside the paper sources on the live Commons of that day).
  assertEquals(withSentenceSpaces('the UTM projection and coordinate system.The specifications for the horizontal control'), 'the UTM projection and coordinate system. The specifications for the horizontal control');
  assertEquals(withSentenceSpaces('a unique identifier attribute.Data Development:The centerline'), 'a unique identifier attribute. Data Development:The centerline');
  assertEquals(withSentenceSpaces('erupciones en 1904, en 1920 y en 2005.Según el Índice de explosividad'), 'erupciones en 1904, en 1920 y en 2005. Según el Índice de explosividad');
  assertEquals(withSentenceSpaces('with English translation on opposite pages.The folklorist in Macedonia.'), 'with English translation on opposite pages. The folklorist in Macedonia.');
  // A site name with its ending capitalised is not two sentences.
  for (const t of ['In a report by Silicon.Com, Yahoo! spokeswoman Joanna said', 'sold his kidney stone to GoldenPalace.Com for an original price', 'uploaded by Public.Resource.Org. Please see our terms', 'a Profi.Net.Ua Group department']) assertEquals(withSentenceSpaces(t), t);
  assertEquals(withSentenceSpaces('seen across the Commons.Netting was used'), 'seen across the Commons. Netting was used');
  // Only spaces are added, and a second pass adds none.
  const once = withSentenceSpaces('BackgroundCare is late.MethodsWe asked 40 people.ResultsMost agreed.');
  assertEquals(once, 'Background Care is late. Methods We asked 40 people. Results Most agreed.');
  assertEquals(withSentenceSpaces(once), once);
});

/* ---------- isQuotedTitle: the item's own title in quotation marks ---------- */

Deno.test('isQuotedTitle: the titles with abbreviations and the long collection names from the live Commons of 26 December 2026 are stubs', () => {
  const records: [string, string][] = [
    ['Ujjwal Nilamani Of Rupa Goswami By Pt. Durga Prasad Sharma Chaukhamba Sanskrit Pratishthan Delhi', "'Ujjwal Nilamani of Rupa Goswami by Pt. Durga Prasad Sharma - Chaukhamba Sanskrit Pratishthan Delhi'"],
    ['Raja Nighantu By Indra Dev Tripathi 1982 Benaras Krishnadas Academy', "Rare Books at Panini Kanya Maha Vidyalaya Varanasi, 'Raja Nighantu By Indra Dev Tripathi 1982 Benaras - Krishnadas Academy '"],
    ['Shrimad Bhagavata Mahapurana English Of C. L. Goswami, M. A Shastri Part 2 Gita Press Gorakhpur', "'Shrimad Bhagavata Mahapurana English of C.L. Goswami, M.A Shastri Part 2 - Gita Press Gorakhpur.pdf'"],
    ['Mahanirvana Tantram Pt. Baldeo Prasad Mishra', "Collection of Tantric Works. Uploaded by Yogendra Sharma, 'Mahanirvana Tantram - Pt. Baldeo Prasad Mishra'"],
    // the field name glued to the collection, and a title whose words were split differently
    ['Srinagar Heritage Treasure By A. S. Qureshi Urdu', "Literature of Jammu-Kashmir via Kashmir TreasuresFilename: 'Srinagar Heritage Treasure By A. S. Qureshi Urdu'"],
    ['Aapastamba Purva Prayog Ratnavali H Series No. 585 Thanjavur Sarasvati Mahal Series', "The Thanjavur Maharaja Serfojis Sarasvati Mahal Library Publications, 'Aapastamba Purva Prayog RatnavaliH Series No. 585 - Thanjavur Sarasvati Mahal Series'"],
  ];
  for (const [title, body] of records) {
    assert(!isFileRecord(body), 'the older rule already had it: ' + body);
    assert(isQuotedTitle(title, body), body);
    assert(isQuotedTitle(title, body + ' ' + body), 'written twice: ' + body);
    assert(isStub(title, body, body), body);
  }
});

Deno.test('isQuotedTitle: a description that ends in a quotation is kept', () => {
  const kept: [string, string][] = [
    // quotes the directory's own title page: most of the title is there, and so is what the book holds
    ['San Diego City and County Directory - 1912', 'Directory of San Diego local residents and businesses containing, "An alphabetical list of business firms and private citizens of San Diego City, Coronado, National City and all other towns and postoffices throughout the county"'],
    ['DWeb Meetup June 2021 Latest in the DWeb', 'Video recording of the June 2021 DWeb Meetup, "Latest in the DWeb Ecosystem"'],
    // the whole description in quotation marks, title and all
    ['Foot Marches Field Manual', '"Foot Marches, a field manual, is a guide to commanders and staffs in the procedures of marching on foot."'],
    // a phrase runs into the quoted title: prose, not a shelf
    ['Three O\'Clock in the Morning', 'Paul Whiteman recorded the waltz "Three O\'Clock in the Morning"'],
    // a one-word title
    ['Karoshi', 'A Japanese term for death from overwork, "karoshi"'],
    ['Women in Parliament', "Women's groups and the parties' own members discuss quotas"],
    ['', ''],
  ];
  for (const [title, body] of kept) assertEquals(isQuotedTitle(title, body), false, body);
});

/* ---------- withoutContentsList: a table of contents pasted into an Internet Archive description is cut off ---------- */

Deno.test('withoutContentsList: the contents lists on the live Commons of 31 December 2026 are cut, and what is left decides', () => {
  // read one by one: 16 archive_org atoms, each a chapter list with page numbers or a "Contents" label with its chapters
  const cases: [string, string, string, boolean][] = [
    // title, body, what is left, whether the atom is then a stub
    ['Draftsman 2, NAVPERS 10473',
      'This manual was written for men in the Navy and Naval Reserve who are studying for advancement to Draftsman 2. The qualifications for advancement are listed in appendix II. How you fit in 1 Instruments and equipment 9 Pictorial drawings 30 Mathematics 56 Machine parts 99 Development of surfaces 138 Heating, ventilating, and air conditioning 170 Aeronautical drafting 199 Electrical and electronic drawings 241 Appendix I. Answers to quizzes 530 II. Qualifications for advancement in rating 544 Index 573',
      'This manual was written for men in the Navy and Naval Reserve who are studying for advancement to Draftsman 2. The qualifications for advancement are listed in appendix II.', false],
    ['FM 30-102 Opposing Forces: Europe',
      'FM 30-102 Opposing Forces: Europe . 1977-11-18 Introduction i Chapter 1 Personnel and Weapons 1-1 Chapter 2 Basic Tactical Doctrine 2-1 Chapter 3 The Motorized Rifle Company 3-1 Chapter 4 The Tank Company 4-1 Chapter 5 The Motorized Rifle Battalion 5-1 Appendix A Organization, Personnel Weapons and Equipment Charts A-l Appendix B Order of Battle Holdings B-l Digitized by Google Books.',
      'FM 30-102 Opposing Forces: Europe . 1977-11-18', true],
    ['FM 3-55.93 Long Range Unit Surveillance Operations',
      'US Army Field Manual # FM 3-55.93 Long Range Unit Surveillance Operations 2009-06-23. Preface xiii Summary of Change xv Chapter 1 FULL-SPECTRUM OPERATIONS 1 -1 Section I. TYPES AND COMBINATIONS OF ARMY OPERATIONS 1-1 Four Types of Army Operations 1-1 Intelligence 1-2 Section II. INFANTRY RECONNAISSANCE AND SURVEILLANCE UNITS 1-2 Characteristics 1-2',
      'US Army Field Manual # FM 3-55.93 Long Range Unit Surveillance Operations 2009-06-23.', true],
    ['PAM 550-81 North Korea A Country Study, 5th Edition',
      'DA PAM 550-81 North Korea: A Country Study . 2008 ISBN 978-0-8444-1188-0 Contents Foreword iii Acknowledgments v Preface xiii Table A. Chronology of Important Events xv Table B. Metric Conversion Coefficients and Factors xix Country Profile xxi Introduction xxix Chapter 1. Historical Setting 1 Bruce Cumings THE ORIGINS OF THE KOREAN NATION 4 THE THREE KINGDOMS PERIOD 6 Paekche 6 Koguryo 7 Silla 9',
      'DA PAM 550-81 North Korea: A Country Study . 2008 ISBN 978-0-8444-1188-0', false],
    ['Psychology of Intelligence Analysis',
      "Center for the Study of Intelligence, Central Intelligence Agency 1999 Table of Contents Author's Preface Foreword by Douglas MacEachin Introduction by Jack Davis PART I--OUR MENTAL MACHINERY Chapter 1: Thinking About Thinking; Chapter 2: Perception: Why Can't We See What Is There to Be Seen?; Chapter 3: Memory: How Do We Remember What We Know? PART II--TOOLS FOR THINKING Chapter 4: Strategies for Analytical Judgment PART IV--CONCLUSIONS Chapter 14: Improving Intelligence Analysis",
      'Center for the Study of Intelligence, Central Intelligence Agency 1999', false],
    ['THE HISTORY OF THE MEDICAL DEPARTMENT OF THE UNITED STATES NAVY IN WORLD WAR II Volume 1',
      'Navmed P-5031 Table of Contents FOREWORD PREFACE ILLUSTRATIONS TABLES .. .. .. . . ... . . . .. . CHAPTER I. Facilities of the Medical Department of the Navy . . . . . . 1 Continental and Extracontinental Hospitals . . . . . . . . . . . . . . . 1 Development of Mobile and Base Hospitals . . .. . . . . . . . . . . . . 17 Special Augmented Hospitals . . . . . . . . . . . . . . . . . . . 37 Medical Facilities; European, Atlantic and African Theaters . . . . 37 Submarine Medicine . .. . . . . . . . . . . . . . . . . . . 42',
      'Navmed P-5031', true],
    ['Electronics Technician 3 Navy Training Course (NAVPERS 10188-B)',
      'CONTENTS 1. Advancement 1 2. Electronics Safety Precautions 9 3. Component and Equipment Nomenclature and Designations 17 4. Technical Publications and Records 33 5. Electronic Installations 43 6. Use of Test Equipment 98 7. Use of Test Equipment 128 Digitized by www.dtic.mil',
      '', true],
    ['Fundamentals of Electronics, Volume 1b: Basic Electricity, Alternating Current',
      'This book is part of a nine-volume set. The chapters in this second book about Alternating Current are: 8. Alternating Current...143 9. Inductance...163 10. Capacitance...195 11. Series Circuits and Resonance...221 12. Parallel Circuits and Resonance...269 13. AC Network Analysis...303 14. Measuring Devices...319',
      'This book is part of a nine-volume set. The chapters in this second book about Alternating Current are:', false],
    ['Antennas and radio propagation',
      'TM 11-666 Antennas And Radio Propagation 1953-02-09 ELECTRONIC FUNDAMENTALS SERIES The manuals on electronic fundamentals form a progressive series of educational texts which present the theory and application of electronics for the military services. See SR 310-20-4 for published, available manuals in this series. CONTENTS CHAPTER 1. INTRODUCTION Section I. The electromagnetic wave II. Wave propagation III. Summary and review questions CHAPTER 2. MODES OF PROPAGATION Section I. Ground-wave propagation II. The ionosphere CHAPTER 3. HALF-WAVE AND QUARTER-WAVE ANTENNAS INDEX Digitized by NJ7P',
      'TM 11-666 Antennas And Radio Propagation 1953-02-09 ELECTRONIC FUNDAMENTALS SERIES The manuals on electronic fundamentals form a progressive series of educational texts which present the theory and application of electronics for the military services. See SR 310-20-4 for published, available manuals in this series.', false],
  ];
  for (const [title, body, left, stub] of cases) {
    assertEquals(withoutContentsList(body), left, title);
    const summary = left.slice(0, 600);
    assertEquals(isStub(title, summary, left), stub, title);
  }
  // the publisher's blurb before a numbered chapter list is kept, the list from its "Table of Contents" label on goes
  const blurb = 'Chapman and Nakielny\u2019s Aids to Radiological Differential Diagnosis has become a classic resource for trainees and practitioners worldwide. Key Features Lists of differential diagnoses. Notes on radiological apperances.';
  assertEquals(withoutContentsList(blurb + ' Table of Contents Part 1: 1 Bones. 2 Spine. 3 Joints. 4 Respiratory tract. 5Cardiovascular system. 6 Abdomen and gastrointestinal tract. 7 Gallbladder, liver, spleen and pancreas. 8 Adrenals, urinary tract and testes. 9 Soft tissues. 10 Breast disease and mammography. 11 Face and neck. 12 Skull and brain. 13 Gynaecology and obstetrics. 14 Paediatrics. 15 Evaluating statistics. Part 2: Alphabetical list of conditions.'), blurb);
});

Deno.test('withoutContentsList: a date before a numbered entry stays whole, and prose with numbers, years or a "Contents" word is kept', () => {
  // "2004-07." is a date, not the mark "07." of a seventh entry
  assertEquals(withoutContentsList('U.S. Army Training Circular # TC 9-64 Communications-Electronics Fundamentals: Wave Propagation, Transmission Lines, and Antennas. 2004-07. Preface ix Chapter 1 WAVE PROPAGATION 1-1 Learning Objectives 1-1 What is Propagation? 1-2 Principles of Wave Motion 1 -2 Sound Waves 1-15 Lightwaves 1-23 Summary 1-39'),
    'U.S. Army Training Circular # TC 9-64 Communications-Electronics Fundamentals: Wave Propagation, Transmission Lines, and Antennas. 2004-07.');
  for (const prose of [
    // a list of books with their years (archive_org, kept)
    "Bar-Tender's Guide price $2.00 by Jerry Thomas 1866 La V\u00e9ritable Mani\u00e8re de faire le Punch 1867 Six Hundred Receipts by John Marquart 1868 The complete Practical Distiller 1869 Cooling Cups and Dainty Drinks by William Terrington 1870",
    // the word in prose, with nothing listed after it
    'This is an early version of "The Bartholomew Plan". It includes an errata slip pasted to the page before the Table of Contents, and the maps are bound at the back.',
    // a ranking of five players (wikinews) and a legend of land-cover classes (data_gov) would be read as a run by the
    // pattern alone; they are kept because only archive_org bodies go through the rule, and four entries are too few
    'After the first round the top 5 was. 1 Stephen J. Gordon 2 Luke McShane 3 Nigel Short 4 Sarunas Sulskis 5 Simon K Williams',
    // a Wikidata line with numbers and a sentence of prose with a chapter named
    'Verkhny Vylyb. human settlement in Udorsky District, Komi Republic, Russia. Instance of hamlet; country Russia; located in Glotovo; population 59 in 2010 and 38 in 2021; coordinates 63.4894 N, 49.4553 E.',
    'In Chapter 3 the author turns to the Tank Company, and Part 2 of the book, some 200 pages, is given over to the order of battle of each front in 1944.',
  ]) {
    assertEquals(withoutContentsList(prose), prose, prose);
    assertEquals(contentsListStart(prose), -1, prose);
  }
  assertEquals(withoutContentsList(''), '');
  assertEquals(withoutContentsList(null), '');
});

Deno.test('withoutContentsList: a contents page ruled with dashes and underscores is cut, and a single hyphen in a model number is not a leader', () => {
  // a navy awards manual stored 2 January 2027: the list follows a "CONTENTS" label, its leaders are dashes and
  // underscores broken by OCR, and the rule of 31 December, which knew dot leaders only, began the cut 1,100 characters late
  const intro = 'NAVPERS 15,790 The primary purpose of decorations, medals, commendations and citations, either individual or by units, is to recognize and reward acts or services of distinction which were above and beyond that normally expected and which distinguished the individual or unit among those performing similar acts or services.';
  const list = ' CONTENTS Section Page 1. General Instructions Concerning Decorations, Medals, Badges, Ribbons and Devices----------- --------------------------- 1 (1) The primary purpose of decorations, medals, commendations and citations --------------------- 1 (2) Recommendations----- --- --- ---------------------- ----------- 1 (3) Time Limits ------------ --- ------- - - -------------- - --------- 1 (4) Delegation of Authority ___ _ ----- ---------------------------- 1 (5) Posthumous Awards-------- -------- - ------------- ----------- 1 (6) Presentation of Decorations----------------------------------- 1 (7) Replacement of Medals---------- - - -------- ------- - - - - - ------- 1 2. Precedence of Decorations. Medals, Badges and Ribbons_______ _____ _____ 2 3. Table of Regulations Concerning Decorations and Ribbons- ~----- -------- 3 4. Medal of Honor----- - ----------------- ---5 5. Medal of Honor ( 1917-18)--------- - ---------------------------- 5 6. Medal of Honor Roll__________________ ___ ____ ___ 6 7. Brevet Medal __ _______ ____ 6';
  assertEquals(withoutContentsList(intro + list), intro);
  assertEquals(contentsListStart(intro + list), intro.length + 1);
  // a truck manual's list of models (archive_org, kept): each hyphen is a model number's, not a leader
  const models = 'The following models of vehicles are covered by this manual: Weapon carrier WC-51 Weapon carrier with winch WC-52 Carryall WC-53 Ambulance WC-54 Command WC-56 Command with winch WC-57 Radio WC-58 Telephone installation WC-59';
  assertEquals(withoutContentsList(models), models);
  assertEquals(contentsListStart(models), -1);
});
