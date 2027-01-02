"""zeus/quality.py mirrors isStub (functions/olo-ingest/text.ts) and wikidataHousekeeping (sources.ts);
these are the same examples tests/text_test.ts and tests/sources_test.ts use, so the two ports stay in step."""
import os, sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import quality  # noqa: E402

ABS = ("Project Gutenberg is a volunteer effort to digitize and archive cultural works, as well as to encourage the creation "
       "and distribution of eBooks. It was founded in 1971 by American writer Michael S. Hart and is the oldest digital library.")


def test_one_word_or_one_line_repeated_is_a_stub():
    for t, s in [("New Book", "new book new book"), ("adult1010", "adult1010 adult1010"), ("patronyt", "P P"), ("allianz-travelss", "fhfh fhfh"),
                 ("0925", "m m"), ("The Apple Store", ":) :)"), ("Hazrat Ummul Baneen", "Author: Sayyid Saeed Akhtar Rizvi Author: Sayyid Saeed Akhtar Rizvi")]:
        assert quality.is_stub(t, s, s), (t, s)
    assert quality.is_stub("Art and Heart", "Art and Heart. Subjects: Poetry", "Subjects: Poetry")
    assert quality.is_stub("Anything", "", "")
    assert quality.is_stub("Anything", None, None)
    assert quality.is_stub("Tags", "radio drama season picks " * 12, "radio drama season picks " * 12)


def test_a_body_that_only_repeats_the_title_and_author_is_a_stub():
    t = "Hydropower Engineering Module 5 CE IIT Kharagpur"
    assert quality.is_stub(t, t, t, ["IIT Kharagpur"])
    assert quality.is_stub("A Short Title", "A Short Title by Jane Q. Writer", "A Short Title by Jane Q. Writer", ["Jane Q. Writer"])


def test_real_atoms_of_every_source_pass():
    assert not quality.is_stub("Ehnen", "Ehnen: town.", "Ehnen. town. Described in 10 Wikimedia projects.")
    assert not quality.is_stub("Magnus Wikman", "Magnus Wikman: association football player.", "Magnus Wikman. association football player. Described in 5 Wikimedia projects.")
    assert not quality.is_stub("Project Gutenberg", ABS[:120], ABS)
    assert not quality.is_stub("A paper", "We study coral reef recovery after bleaching.",
                               "We study coral reef recovery after bleaching. Reefs with high herbivore cover recovered faster across 40 sites over six years.")
    assert not quality.is_stub("Mason's retreat", "", "After many years in England an impoverished, upper-class American family return to an inherited estate on Chesapeake Bay.")


def test_wikidata_housekeeping():
    assert quality.wikidata_housekeeping("Category:Buildings in Trapani", "Wikimedia category")
    assert quality.wikidata_housekeeping("Kelen", "Wikimedia disambiguation page")
    assert quality.wikidata_housekeeping("Template:Taxonomy/Trissexodon", "taxonomy template")
    assert quality.wikidata_housekeeping("List of sovereign states", "Wikimedia list article")
    assert quality.wikidata_housekeeping("Portal:Science", "Wikimedia portal")
    assert quality.wikidata_housekeeping("Smith", "Wikimedia human name disambiguation page")
    assert not quality.wikidata_housekeeping("Trapani", "city in Sicily, Italy")
    assert not quality.wikidata_housekeeping("Categorical imperative", "central concept in Kantian ethics")
    assert not quality.wikidata_housekeeping("Wikipedia", "free multilingual online encyclopedia")
    assert not quality.wikidata_housekeeping("Template Gothic", "typeface designed in 2001")


def test_wikidata_description_is_what_follows_the_label():
    a = {"title": "Kelen", "summary": "Kelen: Wikimedia disambiguation page."}
    assert quality.wikidata_description(a) == "Wikimedia disambiguation page"
    b = {"title": "A: B", "summary": "A: B: a thing with a colon in its name."}
    assert quality.wikidata_description(b) == "a thing with a colon in its name"



def test_wikidata_description_reads_every_form_the_text_has_had():
    title = "Mercury"
    live = {"title": title, "summary": "Mercury: Wikimedia disambiguation page."}
    joined = {"title": title, "summary": "Mercury: Wikimedia disambiguation page. Mercury. Wikimedia disambiguation page. Described in 41 Wikimedia projects."}
    content_only = {"title": title, "summary": "Mercury. Wikimedia disambiguation page. Described in 41 Wikimedia projects."}
    for a in (live, joined, content_only):
        assert quality.wikidata_description(a) == "Wikimedia disambiguation page"
        assert quality.wikidata_housekeeping(a["title"], quality.wikidata_description(a))
    # a description that must match to its end (PAGE_KIND_RE's "taxonomy template$") is found in the snapshot forms too
    t = {"title": "Taxonomy/Aves", "summary": "Taxonomy/Aves. taxonomy template. Described in 5 Wikimedia projects."}
    assert quality.wikidata_description(t) == "taxonomy template"
    assert quality.wikidata_housekeeping(t["title"], quality.wikidata_description(t))
    # a real thing stays a real thing in every form
    for s in ("Kachari Kingdom: kingdom in medieval Assam, Northeast India.",
              "Kachari Kingdom. kingdom in medieval Assam, Northeast India. Described in 13 Wikimedia projects."):
        k = {"title": "Kachari Kingdom", "summary": s}
        assert quality.wikidata_description(k) == "kingdom in medieval Assam, Northeast India"
        assert not quality.wikidata_housekeeping(k["title"], quality.wikidata_description(k))

def test_usable_atoms_drops_duplicates_stubs_and_housekeeping_once_each_and_keeps_order():
    good = {"id": "g1", "title": "Project Gutenberg", "summary": ABS[:120], "content": ABS, "source": "wikipedia"}
    stub = {"id": "s1", "title": "New Book", "summary": "new book new book", "content": "new book new book", "source": "archive_org"}
    cat = {"id": "c1", "title": "Category:Births in Ivrea", "summary": "Category:Births in Ivrea: Wikimedia category.",
           "content": "Category:Births in Ivrea. Wikimedia category. Described in 4 Wikimedia projects.", "source": "wikidata"}
    town = {"id": "t1", "title": "Ehnen", "summary": "Ehnen: town.", "content": "Ehnen. town. Described in 10 Wikimedia projects.", "source": "wikidata"}
    kept, counts = quality.usable_atoms([good, stub, dict(good), cat, town, dict(stub)])
    assert [a["id"] for a in kept] == ["g1", "t1"]
    assert counts == {"duplicate": 2, "stub": 1, "email": 0, "court_record": 0, "housekeeping": 1, "stub_by_rule": {"label": 1}, "text_cleaned": 0}
    # a non-wikidata atom is never judged by the wikidata rule
    wiki_cat = dict(cat, id="w1", source="wikipedia", summary="Category:Births in Ivrea is a category page on Wikipedia that groups the people born in Ivrea, in Piedmont.",
                    content="Category:Births in Ivrea is a category page on Wikipedia that groups the people born in Ivrea, in Piedmont. It has existed since 2006.")
    kept2, counts2 = quality.usable_atoms([wiki_cat])
    assert len(kept2) == 1 and counts2["housekeeping"] == 0


# Same examples as tests/text_test.ts (isLinkNotice); contact addresses replaced by example.org.
NOTICES = [
    "لمزيد من التفاصيل يرجى زيارة example.org لمزيد من التفاصيل يرجى زيارة example.org",
    "للاطلاع علی بیانات الکتاب يرجى زيارة example.org للمراسلة: contact@example.org للاطلاع علی بیانات الکتاب يرجى زيارة example.org للمراسلة: contact@example.org",
    "Raw Scan images of a Canister of the Sim Collection: https://archive.org/details/SerialsOnMicrofilmCollection Archival backup. See Sim collection: https://archive.org/details/sim_microfilm All the issues from this canister",
    "Archived blog snapshot from Wedzat (https://www.wedzat.com). Archived blog snapshot from Wedzat (https://www.wedzat.com).",
    "Backup of http://www.islc.net/~ccronan/ from 4 March 2019 Backup of http://www.islc.net/~ccronan/ from 4 March 2019",
]


def test_uploader_notices_are_stubs():
    for n in NOTICES:
        assert quality.is_link_notice(n), n
        assert quality.is_stub("ktp2019-item", n, n), n


def test_a_description_that_cites_a_link_is_kept_and_text_without_a_link_is_not_a_notice():
    abstract = ("We release a benchmark of 12,000 annotated claims drawn from news and encyclopaedia text, with labels for "
                "support, contradiction and missing evidence, and we report baselines from three model families. Code and "
                "data are available at https://github.com/example/claims.")
    assert not quality.is_link_notice(abstract)
    assert not quality.is_stub("A claim benchmark", abstract, abstract)
    assert not quality.is_link_notice("Elementary algebra encompasses the basic concepts of algebra, such as variables and terms, and U.S. schools teach it.")
    assert not quality.is_link_notice("")
    assert not quality.is_link_notice("Dose 2.5 mg, version 1.2.3, p. 4.")


DELPHER = ("Title: De 's Gravenhaagsche nieuwsbode Datum: 06-02-1859 Editie: Dag Plaats van uitgave: 's Gravenhage Uitgever: "
           "J.A. de la Vieter Verspreidingsgebied: Regionaal/lokaal Nummer: 220")


def test_catalogue_records_are_stubs():
    records = [
        "Title: Algemeen Handelsblad Datum: 22-05-1861 Editie: Dag Plaats van uitgave: Amsterdam Uitgever: P. den Hengst en Zoon [etc.] Verspreidingsgebied: Landelijk Nummer: 120",
        DELPHER + " " + DELPHER,
        "Title: Journal de la province de Limbourg Datum: 09-10-1824 Editie: Dag Plaats van uitgave: Maastricht Uitgever: L.Th. N\u0133pels Verspreidingsgebied: Regionaal/lokaal Nummer: 238",
        "Gazette Type: Extraordinary Date: 2022-05-26 Department: Home Election Department Subject: designates the officer, Gazette Source: URL",
        "Gazette Type: Daily Date: 2022-04-20 Department: Gazette contains multiple Departments/Organizations Subject: Gazette contains multiple Subjects Gazette Source: URL",
        "Gazette Type: Extra Ordinary Gazette Number: 611 Date: 2024-10-01 Gazette Type: Extra Ordinary Gazette Number: 611 Date: 2024-10-01",
    ]
    for r in records:
        assert quality.is_catalogue_record(r), r
        assert quality.is_stub("Algemeen Handelsblad 22-05-1861", r, r), r


def test_prose_with_headings_and_real_atoms_pass_the_catalogue_rule():
    abstract = ("OBJECTIVE: To estimate the effectiveness of neuromuscular training and training load management interventions in "
                "preventing injuries in youth football. METHODS: We searched five databases to March 2025 for randomised trials. "
                "RESULTS: Twelve trials with 9,412 players were included; training programmes reduced injury incidence by a third. "
                "CONCLUSIONS: Neuromuscular training prevents injuries in youth football.")
    assert not quality.is_catalogue_record(abstract)
    assert not quality.is_stub("Injury prevention in youth football", abstract[:200], abstract)
    assert not quality.is_catalogue_record("Bezugnehmend auf: Arnold Schering: Bach und das Symbol, insbesondere die Symbolik seines Kanons. BJ 1925, S. 40-63 "
                                           "Darauf bezugnehmend: Arnold Schering: Bach und das Symbol. 3. Studie: Psychologische Grundlegung des "
                                           "Symbolbegriffs aus Christian Wolffs Psychologia empirica. BJ 1937, S. 83-95")
    assert not quality.is_catalogue_record("Dataset published by Wake County. Wake County farmers market locations, hours, and descriptions. Source: county GIS. Updated: weekly.")
    assert not quality.is_catalogue_record("Ehnen: town. Described in 10 Wikimedia projects.")
    assert not quality.is_catalogue_record("")
    assert not quality.is_catalogue_record("At 10:20 AM, the Prime Minister revealed his cabinet; at 11:05 the list was published and at 12:30 the first ministers were sworn in by the King.")


def test_oncely_reads_a_doubled_text_once():
    once = "Title: Arnhemsche courant Datum: 10-12-1814 Editie: Dag Nummer: 147"
    assert quality.oncely(once + " " + once) == once
    assert quality.oncely(once) == once
    assert quality.oncely("short short") == "short short"


def test_shelf_marks_are_stubs():
    dash = " \u2013 "
    parts = ["Karnataka State Archives", "Mysore", "Gazettes", "Gazette-6", "HRS-Historical Record Section", "R", "369 (ID 102517)"]
    for sep in (dash, " - ", " | ", " / "):
        r = sep.join(parts)
        assert quality.is_shelf_mark(r), r
        assert quality.is_shelf_mark(r + " " + r), r
        assert quality.is_stub("76_PART_2_4_OCT_DEC_1903_118.pdf", r, r), r


def test_sentences_with_asides_and_publisher_chains_pass_the_shelf_rule():
    assert not quality.is_shelf_mark("Dataset published by DOC/NOAA/NESDIS/NCEI > National Centers for Environmental Information, NESDIS, NOAA, "
                                     "U.S. Department of Commerce. Daily summaries of temperature and precipitation from 1,200 stations.")
    assert not quality.is_shelf_mark("The study - the first of its kind in Europe - followed 3,000 children for a decade and found that reading "
                                     "aloud at home - even ten minutes a day - raised vocabulary scores.")
    assert not quality.is_shelf_mark("Annual report - 1903 - Mysore - Railways")
    assert not quality.is_shelf_mark("")


def test_physical_descriptions_alone_are_stubs():
    records = [
        "ix, 203 pages : 24 cm Includes bibliographical references and index",
        "121 pages ; 24 cm Includes bibliographical references (pages 112 -115) and index",
        "xii, 386 p. : 23 cm Includes indexes Bibliography: p. 347-375",
        "1 guide (191 p.) : 23 cm",
        "1 volume (unpaged) : 24 cm Includes bibliography",
        "287 pages, 16 unnumbered pages of plates : 24 cm",
        "xv, 415 p. : ill. ; 24 cm Includes index",
        "v, 268 pages : 24 cm English or French Includes bibliographies",
    ]
    for r in records:
        assert len(quality.without_physical_description(r)) < 40, r
        assert quality.is_stub("Some scanned book", r, r), r
    assert quality.without_physical_description("ix, 203 pages : 24 cm Includes bibliographical references and index") == ""


def test_records_with_a_summary_after_the_measurements_are_kept():
    amish = ("282 pages ; 22 cm An Amish man leaves his community and family to escape parental abuse but he also leaves "
             "behind the woman he planned to marry.")
    assert quality.without_physical_description(amish) == amish[len("282 pages ; 22 cm "):]
    assert not quality.is_stub("Lavina", amish, amish)
    abstract = "We study coral reef recovery after bleaching. Reefs with high herbivore cover recovered faster across 40 sites over six years."
    assert quality.without_physical_description(abstract) == abstract
    news = "12 people were injured when a bus left the road near Tromso on Tuesday."
    assert quality.without_physical_description(news) == news
    assert quality.without_physical_description("") == ""


CROSSREF = "This paper is in the public domain in USA. Metadata comes from the CrossRef API, see full record in the source URL below."


def test_rights_notices_are_stubs():
    # the same examples as tests/text_test.ts, so the ingester and the training filter stay in step
    assert quality.is_rights_notice(CROSSREF)
    assert quality.is_rights_notice(CROSSREF + " " + CROSSREF)
    assert quality.is_stub("Notes", CROSSREF, CROSSREF)
    assert quality.is_rights_notice("No known copyright restrictions.")
    assert quality.is_rights_notice("Public Domain Mark 1.0. Metadata from the publisher.")


def test_descriptions_that_mention_rights_in_passing_pass_the_rights_rule():
    assert not quality.is_rights_notice("Attente de Dieu by XXe century french philosopher and mystic Simone Weil. It's public domain.")
    assert not quality.is_rights_notice('Bank Note Reporter by Krause Publications Inc. This is an in-copyright publication. "Snippet" results will appear in the Newman Portal search results.')
    abstract = ("With the rapid adoption of large language models in text generation, it has become difficult to trace generated content and assert copyright. "
                "We study watermarking schemes that survive paraphrase, measuring detection rates on three model families across news, fiction and code, "
                "and we show that metadata alone cannot establish provenance once the text has been edited. Our results suggest that copyright holders "
                "need a combination of watermarks and public registries, and we release the evaluation suite under a public domain dedication so that others can extend it.")
    assert not quality.is_rights_notice(abstract)
    assert not quality.is_rights_notice("Public Domain Day. annual observance on 1 January. Described in 8 Wikimedia projects.")
    assert not quality.is_rights_notice("")
    assert not quality.is_stub("Public Domain Day", "Public Domain Day. annual observance on 1 January.", "Public Domain Day. annual observance on 1 January. Described in 8 Wikimedia projects.")


FILE_RECORDS = [
    ("Bharatiya Sangeet Ka Itihas Dr. Thakur Jayadeva Singh Kolkata", "SPS, SPS-Srinagar, Funded-By-IKS-MoE,IKS-SPS Filename: 'Bharatiya Sangeet Ka Itihas Dr.Thakur Jayadeva Singh Kolkata - Sangeet Research Academy'"),
    ("Miscellaneous Unknown Unknown Tamil", "Muthulakshmi Research Academy Scans,Funded-By-IKS-MoE,IKS-MUTHU, Filename: 'Miscellaneous-Unknown-Unknown-Tamil'"),
    ("Upanishad Rahasya Ya Gita Ki Samagra Vyakhya ( Box 22 ) Anandomayi", "Sri Sri Anandamayee Ashram Varanasi Collection Filename: 'Upanishad Rahasya ya Gita ki Samagra Vyakhya ( Box 22 ) - Anandomayi'"),
    ("Shola E Khamosh By Kalidas Gupta Raza Urdu Poetry Bombay 1965", "'Shola E Khamosh By Kalidas Gupta Raza Urdu Poetry Bombay 1965 - Subh E Ummid Publications', Nazki Collection"),
    ("Mugdhabodhawithcommentary Sivanarayansiromani 1913 Bibliotheca Indica", "Bibliotheca Indica Series, Asiatic Society of Bengal, 'Mugdhabodhawithcommentary-Sivanarayansiromani1913 Bibliotheca Indica - the Asiatic Society Calcutta'"),
    ("Shash Kalima Ma Namaz Arabic And Urdu Islam Lithograph Missing Pages Srinagar", "'Shash Kalima Ma Namaz Arabic and Urdu Islam Lithograph Missing Pages Srinagar - Ghulam Muhammad Nur Muhammad', Aalami-Urdu-ConferenceAalami-Urdu-Conference, BVB-Lucknow-Donations, BVB"),
    ("Der Tropenpflanzer", "${res.getProperty('main.meta.description')}"),
]


def test_file_records_are_stubs():
    # the same examples as tests/text_test.ts (the 2026-11-15 snapshot), so the ingester and the training filter stay in step
    for title, body in FILE_RECORDS:
        assert quality.is_file_record(body), body
        assert quality.is_file_record(body + " " + body), body
        assert quality.is_stub(title, body, body), body
        # the first rule in the ingester's order is named: the template has too few distinct words to get this far
        assert quality.stub_reason(title, body, body) == ("label" if body.startswith("$") else "file_record"), body
    assert quality.is_file_record('Nazki Collection, "Shola E Khamosh By Kalidas Gupta Raza Urdu Poetry Bombay 1965 - Subh E Ummid Publications"')
    assert quality.is_file_record("Nazki Collection, \u201cShola E Khamosh By Kalidas Gupta Raza Urdu Poetry Bombay 1965\u201d")


ITEM_RECORDS = [
    # the same examples as tests/text_test.ts (the 2026-11-16 snapshot), the uploader's name replaced by a placeholder
    ("gaylord_library_card_number_55", 'Gaylord Library Card number 55; 13 August 1982. Dimensions: 2 7/8" width by 4 7/8" height; weight 1.9 grams. E text created by Jane Doe. Hi-resolution TIFF files are archived and can be downloaded.'),
    ("Baptism_Certificate_Immaculate_Conception_Church", "This is a Baptismal Certificate issued in the Immaculate Conception Church, Astoria, New York, Form No. 314, dated 5 October, 1952, for Jane Doe; printed by F. J. Remey Co., New York. No copyright notice evident, Public Domain under Rule 5 of the United States Copyright Statutes."),
    ("Homart_303_220_Sears_Humidifier_", 'Homart Furnace Humidifier; Published by Sears, Roebuck and Company, Chicago, Illinois; in 1950; Part Number 85-099; Model Number 303.220. Dimensions are: 8 1/2" width by 11" height, 4 pages. No copyright notice evident.'),
    ("olympus_model_OM_10_camera_", "Olympus Model OM-10 Camera and owner's manual; published June 1979, by Olympus. There is no copyright registration or notice filed for this item; the digital work was created by Jane Doe and is in the Public Domain under the Creative Commons License."),
    ("Thoughts_Of_You", "This is a Poem written by Jane Doe; 19 February 2000. 'Thoughts of You'. The hand written document is included. This work was created by Jane Doe and is in the Public Domain under the Creative Commons License."),
    ("ISE_100_Prospectus", "This is a prospectus for a course ISE100 'Computer and Information Technology Fundamentals' held for National College, South Bend, Indiana. 19 December 2011. Created by Jane Doe and released under the Creative Commons License in the Public Domain."),
    ("ISE100_Course_Objectives", "These are the Course Objectives and Outline for Week 8; for the course ISE100 offered at National College, South Bend, Indiana. Released into the Public Domain by Jane Doe under the Creative Commons License."),
    ("What_Is_Medical_Informatics_", "What is Medical Informatics; by Dr. John Roe. Used for MP520 Computer Systems in Medicine for Radiological Technologies University, South Bend, Indiana Campus. Uploaded by Jane Doe and released into the Public Domain."),
    ("IREX_Addendum_", "This is an Addendum to an exchange program Proposal filed under the International Research and Exchanges Board (IREX), 2121 K Street, NW; Suite 700, Washington, D.C. 20037; 26 June 2002. Public Domain as government document. Etext created by Jane Doe."),
    ("ceramic_pitcher_03_wash_basin_green_white", "Ceramic Pitcher 03 and wash-basin; 1920. Dimensions are: Pitcher height 305.0 millimeters by maximum width by base width 110.0 millimeters by width 110.0 millimeters; and weight 1,443.0 grams; Bowl dimensions are: top 405.0 millimeters diameter by base 175.0 millimeters diameter by 115.0 millimeters height."),
    ("hand_fan_01_japanese_silk_1890", "Japanese Hand Fan made of silk. Dimension of fan: 220 millimeters diameter by 2.0 millimeters rim thickness, 110.0 handle length by 9.0 millimeters thickness, and 23.1 grams total weight. No copyright notice or registration on file."),
    ("CASE Original Purchaser Warranty Card", "CASE Original Purchaser Warranty Card New Case Machines, 9-55671, Form 2107-Rev. 1, November 1963. J. I. CASE Company, Racine, Wisconsin. Dimensions are: 89.0 millimeters width by 120.0 millimeters height, and weight 3.1 grams; 1 page."),
]


def test_item_records_are_stubs():
    for title, body in ITEM_RECORDS:
        assert quality.is_item_record(body), body
        assert quality.is_item_record(body + " " + body), body
        assert quality.is_stub(title, body, body), body
        assert quality.stub_reason(title, body, body) == "item_record", body


def test_measurements_and_the_public_domain_in_real_text_pass_the_item_record_rule():
    # a dimensions clause alone, a weight alone
    assert not quality.is_item_record("Roll up displays for use in hand-held gadgets will be available for mass production by March 2007 according to Philips. The first screens are 5 inches wide and 0.1 mm thick, a 5 inch width that fits a pocket.")
    assert not quality.is_item_record("We relate the stability of a protein to its length: a chain of 300 residues spans about 10 nm length when folded, and the dimension of the folded state sets the width of the funnel.")
    assert not quality.is_item_record("A 68-year-old man was seen at the hospital because of an increasing body weight loss of 12 kg, unquenchable thirst and back pain.")
    # the public domain mentioned in passing, a work that entered it by age, a copyright notice discussed
    assert not quality.is_item_record("Public Domain Day is an annual observance on 1 January of the day when copyrights expire and works enter the public domain. Described in 8 Wikimedia projects.")
    assert not quality.is_item_record("The novel was published in 1817 and has been in the public domain for more than a century; this edition was scanned by the Boston Public Library from its own copy.")
    assert not quality.is_item_record("Under the 1909 Act a work published without a copyright notice fell into the public domain; the 1989 amendments made the notice optional.")
    assert not quality.is_item_record("Ochyrotica. genus of insects. Described in 8 Wikimedia projects.")
    assert not quality.is_item_record("")
    assert quality.stub_reason("Public Domain Day", "Public Domain Day. annual observance on 1 January. Described in 8 Wikimedia projects.", "") is None


def test_descriptions_that_quote_something_pass_the_file_record_rule():
    assert not quality.is_file_record('"Northanger Abbey" by Jane Austen is a coming-of-age novel and satire of Gothic fiction completed in 1799 and published posthumously in 1817.')
    assert not quality.is_file_record('15 pages : 21 cm "The circus is in town. Come and see!"--Back cover')
    assert not quality.is_file_record('The minister said the plan was "a first step", and the opposition called it "too little, too late".')
    assert not quality.is_file_record("Women's rights advocate and Georgetown University Law Center graduate Sandra Fluke was a featured speaker Wednesday at the 2012 Democratic National Convention in Charlotte, North Carolina, the speech was broadcast on the network's news channel")
    assert not quality.is_file_record("'Annual report of the Mysore railways 1903', scanned from the copy held by the state archive at Bangalore")
    assert not quality.is_file_record("Karnataka State Archives - Mysore - Gazettes - Gazette-6 - HRS-Historical Record Section - R - 369 (ID 102517)")
    assert not quality.is_file_record("Ochyrotica. genus of insects. Described in 8 Wikimedia projects.")
    assert not quality.is_file_record("")


def test_stub_reason_names_the_first_rule_that_fires_in_the_ingester_order():
    shelf = " - ".join(["Karnataka State Archives", "Mysore", "Gazettes", "Gazette-6", "HRS-Historical Record Section", "R", "369 (ID 102517)"])
    cases = [
        ("Anything", "", "", "empty"),
        ("patronyt", "P P", "P P", "label"),
        ("New Book", "new book new book new book new book", "new book new book new book new book", "label"),
        ("Tags", "radio drama season picks and more music " * 6, "radio drama season picks and more music " * 6, "repeat"),
        ("ktp2019-item", NOTICES[0], NOTICES[0], "link_notice"),
        ("Algemeen Handelsblad", DELPHER, DELPHER, "catalogue_record"),
        ("76_PART_2_4_OCT_DEC_1903_118.pdf", shelf, shelf, "shelf_mark"),
        ("Our Astronomical Column", CROSSREF, CROSSREF, "rights_notice"),
        ("Some scanned book", "ix, 203 pages : 24 cm Includes bibliographical references and index", "ix, 203 pages : 24 cm Includes bibliographical references and index", "no_rest"),
        ("Hydropower Engineering Module Five Lecture Notes", "Hydropower Engineering Module Five Lecture Notes by IIT Kharagpur", "Hydropower Engineering Module Five Lecture Notes by IIT Kharagpur", "no_rest"),
    ]
    for title, summary, content, rule in cases:
        assert quality.stub_reason(title, summary, content) == rule, (summary, rule)
        assert rule in quality.STUB_RULES
        assert quality.is_stub(title, summary, content)
    assert quality.stub_reason("Project Gutenberg", ABS[:120], ABS) is None
    assert not quality.is_stub("Project Gutenberg", ABS[:120], ABS)


def test_usable_atoms_counts_stubs_by_rule():
    shelf = " - ".join(["Karnataka State Archives", "Mysore", "Gazettes", "Gazette-6", "HRS-Historical Record Section", "R", "369 (ID 102517)"])
    atoms = [
        {"id": "a", "title": "Project Gutenberg", "summary": ABS[:120], "content": ABS, "source": "wikipedia"},
        {"id": "b", "title": "x", "summary": shelf, "content": shelf, "source": "archive_org"},
        {"id": "c", "title": "y", "summary": shelf, "content": shelf, "source": "archive_org"},
        {"id": "d", "title": "z", "summary": DELPHER, "content": DELPHER, "source": "archive_org"},
    ]
    kept, counts = quality.usable_atoms(atoms)
    assert [x["id"] for x in kept] == ["a"]
    assert counts["stub"] == 3
    assert counts["stub_by_rule"] == {"shelf_mark": 2, "catalogue_record": 1}


def test_atoms_with_an_email_address_are_refused_and_counted_apart():
    postcard = ("This photograph Post Card is of an unknown subject, Paris Number 531/32; 01 January 1907; French Postcard. "
                "Anyone who can identify the subject in this photograph is encouraged to contact me at someone@example.com, or comment below.")
    court = "Criminal Appeal No.36530 of 2008 RAM KUMAR @ RAMU @ R. KUMAR, Son of Late Shyam Kumar, Versus The State."
    assert quality.has_email_address("photograph_unknown_post_card_205", postcard, postcard)
    assert quality.has_email_address("uploader2002@example.net", "A scanned book with a long enough description to pass every other rule.", "")
    assert not quality.has_email_address("Patna High Court", court, court)
    assert not quality.has_email_address("Pass@1", "it raises pass@1 while the base model overtakes it at pass@256", None)
    assert not quality.has_email_address("Project Gutenberg", ABS, ABS)
    atoms = [
        {"id": "a", "title": "Project Gutenberg", "summary": ABS[:120], "content": ABS, "source": "wikipedia"},
        {"id": "b", "title": "photograph_unknown_post_card_205", "summary": postcard[:600], "content": postcard, "source": "archive_org"},
        {"id": "c", "title": "Patna High Court", "summary": court, "content": court, "source": "archive_org"},
    ]
    kept, counts = quality.usable_atoms(atoms)
    assert [x["id"] for x in kept] == ["a"]
    assert counts["email"] == 1 and counts["court_record"] == 1 and counts["stub"] == 0


def test_court_records_are_refused_and_counted_apart():
    patna = ("HIGH COURT OF JUDICATURE AT PATNA Cr.Misc. No.25012 of 2008 A. P. SINHA Versus THE STATE OF BIHAR ----------- 2 28.08.2008 "
             "Heard learned counsel for the petitioner and State. This petitioner is a named accused person in a case which has been registered under Section")
    assert quality.is_court_record("Patna High Court - BRHC010028812008 (2008-08-28)", patna[:600], patna)
    jaipur = ("COURT OF JUDICATURE FOR RAJASTHAN BENCH AT JAIPUR S.B. Civil Writ Petition No.3503/07 G. Toshniwal & Anr. Vs. Chief Judicial Magistrate & Anr. "
              "Date of order: 5.10.2007 HON'BLE MR. JUSTICE M. RAFIQ Mr. Sandeep Mehta, for the petitioners.")
    assert quality.is_court_record("High Court Of Rajasthan - RJHC020123982007 (2007-10-05)", jaipur, jaipur)
    telangana = "SRI JUSTICE G. RAGHURAM W.P.No. 17830 of 2007 23-08-2007 Between: P. S. Reddy Petitioner And The District Collector, East Godavari District and two others Respondents"
    assert quality.is_court_record("High Court for State of Telangana - HBHC010268642007 (2007-08-23)", telangana, telangana)
    nainital = "COURT OF UTTARAKHAND AT NAINITAL Writ Petition No. 18(S/S)2007 L. Ram S/o R. Swaroop Barber vide no. 9322622, Central Industrial Security Force (CISF) Unit BHEL, Ranipur, R/o quarter no. A/189 C"
    assert quality.is_court_record("High Court of Uttarakhand - UKHC010031592007 (2007-04-25)", nainital, nainital)
    # one or two of the three signs is not a record: Wikipedia and Wikinews texts about courts, an abstract, a book
    adams = ("2022 Florida court case on transgender students' rights to access bathrooms. Adams ex rel. Kasper v. School Board of St. Johns County, Florida "
             "is a court case from the United States Court of Appeals for the Eleventh Circuit.")
    assert not quality.is_court_record("Adams ex rel. Kasper v. School Board of St. Johns County, Florida", adams, adams)
    monkeys = "The Delhi High Court expressed its displeasure to the civic authorities on their continued failure to resolve the problem of marauding monkeys in the court premises."
    assert not quality.is_court_record("Errant monkeys draw the ire of Delhi court", monkeys, monkeys)
    souter = 'In the town of Weare, New Hampshire, a movement is under way to force Supreme Court Justice David Souter to sell his home for "public benefit," an expansion of the eminent domain ruling he joined.'
    assert not quality.is_court_record("House of Supreme Court Justice threatened", souter, souter)
    abstract = "We study 1,240 trials registered between 2005 and 2019 (No. 12 of 2019 in our numbering) and find that the applicant institutions reported outcomes in 61 percent of cases."
    assert not quality.is_court_record("Reporting of trial outcomes", abstract, abstract)
    book = "A history of the Supreme Court of the United States from its founding to the present day, with chapters on each Chief Justice and the cases that defined the institution."
    assert not quality.is_court_record("The Supreme Court: a history", book, book)
    assert not quality.is_court_record("Project Gutenberg", ABS, ABS)
    assert not quality.is_court_record(None, None, "")
    atoms = [
        {"id": "a", "title": "Project Gutenberg", "summary": ABS[:120], "content": ABS, "source": "wikipedia"},
        {"id": "b", "title": "Patna High Court - BRHC010028812008 (2008-08-28)", "summary": patna[:600], "content": patna, "source": "archive_org"},
        {"id": "c", "title": "The Supreme Court: a history", "summary": book, "content": book, "source": "archive_org"},
    ]
    kept, counts = quality.usable_atoms(atoms)
    assert [x["id"] for x in kept] == ["a", "c"]
    assert counts["court_record"] == 1 and counts["email"] == 0 and counts["stub"] == 0


def test_a_rule_made_name_edit_that_is_no_name_swap_is_flagged():
    f = quality.malformed_name_edit
    # the title of an article or paper put in where a name was
    assert f("The passage gives a different value (name Clark -> Utah Man pleads guilty in wife's death).", ["Judge Clark ruled."]) == ["title_not_name"]
    assert f("(name Masked -> Integrated Sensing and Communication via Channel Knowledge Maps).", ["Masked models."]) == ["title_not_name", "not_a_name"]
    assert "title_not_name" in f("(name Seven -> Microplastics: a review).", ["x"])
    # a title cut inside its bracket
    assert f("(name Rathcoole -> Gaitana (singer).", ["The depot in Rathcoole."]) == ["cut_title"]
    # a sentence opener taken out, not a name
    assert f("(name However -> Chara Sands).", ["It grew. However, it stalled."]) == ["not_a_name"]
    assert f("(name Improving -> Garoden).", ["Improving the throughput is central."]) == ["not_a_name"]
    # a readable swap of one name for another stays, even across types, and so does an opener that is a name
    assert f("(name Germany -> Chara Sands).", ["Italian Embassy, Berlin: mission of Italy to Germany."]) == []
    assert f("(name Nietzsche -> Corbin station).", ["Nietzsche launches a fierce attack."]) == []
    assert f("(name Khan Foundation -> Indian Ocean Earthquake).", ["Aga Khan Foundation said."]) == []
    # not a name edit at all
    assert f("The passage gives a different value (year 1971 -> 1978).", ["x"]) is None
    assert f("", []) is None

LOC_RECORD = ("L'Elegante valse brillante MEDIUM 1 score CREATED / PUBLISHED 1843 SOURCE http://www.loc.gov/item/2023798348/ "
              "Digital id: ['M1.A12 I'] CREDIT (Library of Congress) Credit Line: Music Division, Library of Congress. RIGHTS The "
              "Library of Congress Music for the Nation: American Sheet Music, ca. 1820-1860 collection is in the public domain and "
              "is free to use and reuse. No known copyright restrictions. Public domain: copyright not renewed or term expired (works "
              "published before 1930; 17 U.S.C. sec. 304/302 schedule). No endorsement of this mirror by the Library of Congress is "
              "implied. PROVENANCE (this copy) Mirrored from loc.gov with no processing. Mirrored to archive.org by the Hessel Digital "
              "Library (HDL) for preservation access.")

LIBRARY_RECORDS = [
    ("L'Elegante valse brillante (1843, Library of Congress)", LOC_RECORD),
    ("Fort Wayne quick step (1841, Library of Congress)", "Fort Wayne quick step MEDIUM 1 score CREATED / PUBLISHED 1841 SOURCE http://www.loc.gov/item/2023797954/ Digital id: ['M1.A12 I'] CREDIT (Library of Congress) Credit Line: Music Division, Library of Congress. RIGHTS The Library of Congress Music for the Nation: American Sheet Music, ca. 1820-1860 collection is in the public domain and is free to use and reuse. No known copyright restrictions. PROVENANCE (this copy) Mirrored from loc.gov with no processing."),
    ("Ne pleurez pas (1836, Library of Congress)", "Ne pleurez pas MEDIUM 1 score CREATED / PUBLISHED 1836 CONTRIBUTOR NAMES Grobe, Charles. REPRODUCTION NUMBER http://hdl.loc.gov/loc.music/sm1836.123 CALL NUMBER M1.A12 V RIGHTS The collection is in the public domain and is free to use and reuse. No known copyright restrictions. Public domain: copyright not renewed or term"),
]


def test_library_records_are_stubs():
    for title, body in LIBRARY_RECORDS:
        assert quality.is_library_record(body), body
        assert quality.is_library_record(body + " " + body), body
        assert quality.is_stub(title, body[:600], body), body
        assert quality.stub_reason(title, body[:600], body) == "library_record", body


def test_capitals_and_rights_sentences_in_real_text_pass_the_library_record_rule():
    # two headers only, prose about a library
    assert not quality.is_library_record("The Library of Congress holds the largest collection of sheet music in the world. SOURCE materials and NOTES from the Music Division are open to researchers, and most pieces published before 1930 are in the public domain.")
    # three of the words in capitals, late in the text, no rights sentence
    assert not quality.is_library_record("The committee read the report in full before voting. Its chapters were headed MEDIUM, FORMAT and SOURCE, and each ran to several pages of findings about how newspapers describe their suppliers.")
    # a headline with two of the words and a rights sentence
    assert not quality.is_library_record("CREDIT RIGHTS ROW ENDS IN COURT. The newspaper settled the dispute over the photographs, which the court said were in the public domain since the photographer died in 1890.")
    # a catalogue record with colons, a Wikidata item, an empty body
    assert not quality.is_library_record("Title: Algemeen Handelsblad Datum: 22-05-1861 Editie: Dag Plaats van uitgave: Amsterdam Uitgever: P. den Hengst en Zoon Nummer: 120")
    assert not quality.is_library_record("Library of Congress. national library of the United States. Described in 90 Wikimedia projects.")
    assert not quality.is_library_record("")
    # the real record with its headers in lower case is prose
    import re
    assert not quality.is_library_record(re.sub(r"MEDIUM|CREATED / PUBLISHED|SOURCE|CREDIT|RIGHTS|PROVENANCE", lambda m: m.group(0).lower(), LOC_RECORD))


EUROPEAN_CATALOGUE_RECORDS = [
    ("\u0152uvres de don Barth\u00e9lemi de las Casas, \u00e9v\u00eaque de Chiapa", "Cote du document : DELTA 53987 FA 2 tomes ([8]-CX-409-[1] ; [6]-503-[1] p.) : ill. ; in-8. Notice Sudoc"),
    ("Epistler, befattende adskillige historiske, politiske, metaphysiske", "440 p. ; In-8 Cote du document : 8 SC SUP 57 (3) NOR Notice dans le Sudoc Autres documents li\u00e9s : 8 SC SUP 57 (1) NOR 8 SC SUP 57 (2) NOR 8 SC SUP 57 (4) NOR"),
    ("Relaciones y cartas de Crist\u00f3bal Col\u00f3n", "M\u00e1s detalles PUBLICACI\u00d3N Madrid : Viuda de Hernando, 1892 DESCR. F\u00cdSICA 424 p. ; 19 cm COLECCI\u00d3N Biblioteca cl\u00e1sica ; 164 Biblioteca cl\u00e1sica (Librer\u00eda Vda. de Hernando y Cia.) ; 164 Subject Col\u00f3n, Crist\u00f3bal, 1451?-1506 -- Correspondencia CLASIF. ABREV. 929 A/Z CLASIFICAC. 929 Col\u00f3n, C. SIGNATURA B Res.140146 Cat\u00e1logo Fama"),
]


def test_european_library_catalogue_pages_are_library_records_as_in_text_ts():
    for title, body in EUROPEAN_CATALOGUE_RECORDS:
        assert quality.is_library_record(body), body
        assert quality.is_library_record(body + " " + body), body
        assert quality.is_stub(title, body[:600], body), body


SEVILLA_NEWSPAPER_PAGES = [
    ("Sevilla : diario de la tarde", "A\u00f1o 1960. Abril M\u00e1s detalles PUBLICACI\u00d3N Sevilla : [Delegaci\u00f3n Nacional de Prensa y Propaganda], 1942-1976 DESCR. F\u00cdSICA 11502 n. ; 57 cm Frequency Diario DESCRIPC. Comenz\u00f3 el 16 marzo 1942 ; -a\u00f1o 35, n. 11502 (25 jun. 1976) NOTA Descripci\u00f3n basada en: n. 1 (16 marzo 1942)"),
    ("El Liberal", "A\u00f1o 1923. Abril PUBLICACI\u00d3N Madrid : El liberal, 1854-1939? DESCR. F\u00cdSICA v. ; 48 cm Frequency Diario DESCRIPC. N. 1 (30 mayo 1879)-(1939) NOTA Descripci\u00f3n basada en: n. 1871 (1884) Fondos (1902-1906, 1910-1916, 1918-1919, 1921-1939)"),
    ("El Noticiero sevillano : diario independiente de noticias, avisos y reclamos", "A\u00f1o 1922. PUBLICACI\u00d3N Sevilla : Imp. de \"El Noticiero Sevillano\", 1893-1933 DESCR. F\u00cdSICA v. ; 54 cm Frequency Diario DESCRIPC. A\u00f1o 1, n\u00ba.1 (25 mar. 1893) - (12 feb. 1933) NOTA Fundador y propietario Francisco Peris Mencheta"),
]


def test_sevilla_newspaper_issues_with_the_button_after_the_month_or_missing_are_library_records_as_in_text_ts():
    for title, body in SEVILLA_NEWSPAPER_PAGES:
        assert quality.is_library_record(body), body
        assert quality.stub_reason(title, body[:600], body) == "library_record", body
    # one field alone, as a heading in capitals, is not the page
    assert not quality.is_library_record("PUBLICACI\u00d3N de los resultados del censo de 1900. El Instituto Geogr\u00e1fico y Estad\u00edstico public\u00f3 los cuadros por provincias en 1902, con la poblaci\u00f3n de hecho y de derecho de cada municipio.")


COPY_NOTE_RECORDS = [
    ("Internationales Archiv f\u00fcr Ethnographie", "Title from cover Imprint varies Supplements accompany most vols"),
    ("Lectures on the present position of Catholics in England : addressed to the Brothers of the Oratory", "Bookplate of H.F. Mackintosh. Signed on flyleaf: H.F. McIntosh, Toronto, 1885. Gift of Rev. C.W. Sullivan, '34."),
    ("A history of the New York stage from the first performance in 1732 to 1901 [microform]", "Of this book 358 copies have been printed from type, of which 53 are on Japan paper and 305 on deckle-edge paper, no. 296 Microfiche"),
    ("Die Bauh\u00fctte; Organ f\u00fcr die Gesamt-Interessen der Freimaurerei", "Sub-title varies: Illustrirte Freimaurerzeitung, 1858. Zeitung f\u00fcr Freimaurer, 1859-1890 Mode of access: Internet"),
    ("A new and copious lexicon of the Latin language;", "Vol. 2 has title: An English-Latin lexicon, prepared to accompany Leverett's Latin-English lexicon Advertisement of v. 2 signed: H. W. Torrey"),
    ("The Athenaeum", "Title from cover Issue for July 30, 1828 has title: The Athenaeum and London literary chronicle SERBIB/SERLOC merged record"),
    ("Michiganensian", "Title varies: some vols. called Ensian Subtitle varies Merger of: Castalian, Palladium, and Res gestae Mode of access: Internet"),
    ("Wochenschrift f\u00fcr klassiche Philologie", "Title from caption Merged with: Berliner philologische Wochenshrift, to form: Philologische Wochenschrift (Leipzig, Germany) SERBIB/SERLOC merged record"),
    ("The gentleman's magazine and historical chronicle", "volumes : 22 cm Title from title page for vol Imprint varies Vols. 53-103 are each in two parts and are later counted"),
]


def test_copy_notes_alone_are_stubs_as_in_text_ts():
    for title, body in COPY_NOTE_RECORDS:
        # since 28 December 2026 the serial record rule reads some of these first; the verdict is the same
        assert quality.stub_reason(title, body[:600], body) in ("no_rest", "serial_record"), body
        assert len(quality.without_copy_notes(body)) < len(body), body
    assert quality.without_copy_notes("Sub-title varies: Illustrirte Freimaurerzeitung, 1858. Zeitung f\u00fcr Freimaurer, 1859-1890 Mode of access: Internet") == ". Zeitung f\u00fcr Freimaurer, 1859-1890"
    assert quality.without_copy_notes("Bookplate of H.F. Mackintosh. Signed on flyleaf: H.F. McIntosh, Toronto, 1885. Gift of Rev. C.W. Sullivan, '34.") == ". ."


PART_NOTE_RECORDS = [
    # the five archive_org atoms of the live Commons of 29 December 2026 (31,559 atoms) that became stubs that day, each read
    ("Inscriptiones Hispaniae latinae", "Vol. [2] has title: Inscriptionum Hispaniae latinarum supplementum, edidit Aemilius H\u00fcbner Paged continuously \"Index auctorum\": v.[2], p. [xcii]-cv \"Viae publicae\": v.[1], p. 42-45 \"Instrumentum domesticum\": v. [1], p. 46"),
    ("Diccionario de etimologias de la lengua castellana", "2 volumes 22 cm \"Noticia de la vida de Don Ramon Cabrera. Escrita por ... Don Juan de Dios Gil de Lara\": v. 1, p. [v]-xvi"),
    ("Hobson-Jobson : a glossary of colloquial Anglo-Indian words and phrases", "xlviii, 1021, [1] pages ; 23 cm \"List of fuller titles of books quoted in the glossary\": pages xxvii-xlvii Print reproduction"),
    ("The critical and miscellaneous prose works of John Dryden", "\"Some account of the life and writings of John Dryden\" : v. 1, p. [1] -549 Letter of presentation tipped in, v. 1"),
    ("A law-dictionary and glossary...", "Printed in two columns Signatures: pi\u00b2 A-4M\u00b2 4N\u00b2( -4N2) Digitized at Georgetown University Law Library."),
]


def test_part_notes_pagination_notes_and_collation_are_notes_as_in_text_ts():
    for title, body in PART_NOTE_RECORDS:
        assert quality.stub_reason(title, body[:600], body) == "no_rest", body
    assert quality.without_copy_notes("Paged continuously \"Index auctorum\": v.[2], p. [xcii]-cv \"Viae publicae\": v.[1], p. 42-45") == ""
    assert quality.without_copy_notes("Paged continuously: 2 p. l., 102 p.; 2 p. l., [103]-214 p.; 2 p. l., [215]-442 p., 1 l I. Einleitung.--II. Lexikon.") == "I. Einleitung.--II. Lexikon."
    assert quality.without_copy_notes("Bibliography : p. [463]-467 Includes index") == ""
    assert quality.without_copy_notes("Includes bibliographical references (p. lxxxii-lxxxvi) and indexes") == ""
    assert quality.without_copy_notes("Includes bibliographical references (v. 1, pages xv-xxiv; v. 3, p. xv-xix) \"Supplement\": v. 3, p. 619-624") == ""
    assert quality.without_copy_notes("Includes bibliographical references in v. 2.") == ""
    nightingale = "175 p. 21 cm A biography of the aristocratic woman who defied social convention in order to establish nursing as a respectable career for women and bring about great reforms in hospital conditions and nursing care Bibliography: p. 174-175"
    assert quality.stub_reason("Florence Nightingale; nurse to the world", nightingale, nightingale) is None
    sherman = "With 368 illustrations. Composed of the 64th and 65th Ohio infantry, the 6th battery, and McLaughlin's squadron of cavalry.\"Roster of the Sherman brigade\": p. 933-1104. From the Brittle Books digitization program at the Ohio State University Libraries."
    assert quality.stub_reason("Story of the Sherman brigade", sherman, sherman) is None
    songs = "List of 1350 songs, arranged alphabetically by first line Each title is followed by a note, giving author of words, and composer or composers, when known, together with bibliographical details \"Verzeichnis der Wort- und Tondichter\": p. [283]-322"
    assert quality.stub_reason("Unsere volkst\u00fcmlichen Lieder", songs, songs) is None
    assert quality.without_copy_notes(songs).startswith("List of 1350 songs")
    for same in [
        "The preface opens with the words \"History is philosophy teaching by examples\": a claim the author then tests on the Punic wars.",
        "The petition gathered 1,200 signatures in a week; its text asked the council to keep the library open on Sundays.",
    ]:
        assert quality.without_copy_notes(same) == same


def test_a_summary_beside_the_notes_is_kept_and_prose_using_the_phrases_is_left_alone():
    irish = "The translation by Best appeared in the United Irishman. cf. Pref Includes index \"Additional notes\" (p. [225]-230) contain references to recent publication Mode of access: Internet"
    assert quality.without_copy_notes(irish) == "The translation by Best appeared in the United Irishman."
    assert quality.stub_reason("The Irish mythological cycle and Celtic mythology", irish, irish) is None
    pali = "Vol. 2 has special t.p.: A P\u0101li glossary including the words of the P\u0101li reader and of the Dhammapada ... Copenhagen, Gyldendalske boghandel, Nordisk forlag; [etc., etc.] 1907 Special t.-p. duplicated, dated 1904-05 pt. I. Text and notes.--pt. II. Glossary Mode of access: Internet"
    assert quality.stub_reason("A P\u0101li reader : with notes and glossary", pali, pali) is None
    for prose in [
        "Between the first and the fifth edition the title varies, but the argument of the book does not: Smith held that the division of labour, not the stock of gold, is what makes a nation rich, and he traced it through pin-making, farming and foreign trade.",
        "She described the gift of a telescope from her uncle as the start of her career in astronomy, and spent the next forty years cataloguing double stars from an observatory in the garden of her house in Bath.",
        "The newspaper survives only on microfilm at the state library; its reports of the 1906 earthquake, written within hours of the shock, describe the fires that destroyed the business district and the camps in the parks.",
        "Gift of prophecy is the subject of the third chapter, which reads the Hebrew prophets against the oracles of Delphi and asks what the two traditions made of a message that arrives unasked.",
    ]:
        assert quality.without_copy_notes(prose) == prose
        assert quality.stub_reason("A book", prose, prose) is None
    assert quality.without_copy_notes("The Wikidata item was created in 2012. Mode of access: Internet, and its label changed twice.") == "The Wikidata item was created in 2012."
    assert quality.without_copy_notes("The item was created in 2012. Mode of access was never a property of the item.") == "The item was created in 2012. Mode of access was never a property of the item."
    # a body with no note comes back byte for byte, separators included
    for same in ["Good Bad Ugly. film. Described in 8 Wikimedia projects.", "Subjects: Birds -- Juvenile literature", "Collection of Tantric Works. Uploaded by Yogendra Sharma.", ""]:
        assert quality.without_copy_notes(same) == same
    assert quality.without_copy_notes("gift of tongues is the name of the chapter.") == "gift of tongues is the name of the chapter."
    assert quality.without_copy_notes("In the later printings the imprint varies.") == "In the later printings the imprint varies."
    assert quality.without_copy_notes("Imprint varies. A history of the press in Leipzig from 1700, with the names of its printers.") == ". A history of the press in Leipzig from 1700, with the names of its printers."
    assert quality.without_copy_notes("Microfilm.") == ""


def test_french_and_spanish_prose_about_shelf_marks_passes_the_library_record_rule():
    # the same sentences tests/text_test.ts keeps
    assert not quality.is_library_record("La cote du document indique la place du livre sur le rayon ; le Sudoc est le catalogue collectif des biblioth\u00e8ques universitaires fran\u00e7aises, cr\u00e9\u00e9 en 2000.")
    assert not quality.is_library_record("El tratado de 1892 re\u00fane las cartas de Col\u00f3n a los Reyes Cat\u00f3licos. M\u00e1s detalles sobre la edici\u00f3n figuran en el pr\u00f3logo de Fern\u00e1ndez de Navarrete.")
    assert not quality.is_library_record("M\u00e1s detalles sobre la guerra de 1898 se encuentran en los diarios de la \u00e9poca, que describen el bloqueo del puerto de Santiago de Cuba y la rendici\u00f3n de la ciudad en julio.")
    assert not quality.is_library_record("El contrato se firma por duplicado. SIGNATURA del arrendador y del arrendatario al pie de cada p\u00e1gina, seg\u00fan el art\u00edculo 1255 del C\u00f3digo Civil.")


def test_a_wikidata_atom_with_a_facts_sentence_is_knowledge_not_a_record():
    # the shape the connector writes since 2026-11-23: description, then "property value" clauses joined by semicolons
    title = "Yuri Zheleznov"
    summary = "Yuri Zheleznov: Russian footballer. Instance of human; country of citizenship Russia; date of birth 15 November 2002; place of birth Saransk; occupation association football player; member of sports team FC Ural Yekaterinburg."
    content = summary.replace(": ", ". ", 1)[:-1] + ". Described in 4 Wikimedia projects."
    assert quality.stub_reason(title, summary, content) is None
    assert not quality.is_catalogue_record(summary)
    a = {"title": title, "summary": summary, "source": "wikidata"}
    assert quality.wikidata_description(a).startswith("Russian footballer")
    assert not quality.wikidata_housekeeping(title, quality.wikidata_description(a))
    # a housekeeping item is still read as one from the start of its description
    assert quality.wikidata_housekeeping("Category:Rivers", quality.wikidata_description({"title": "Category:Rivers", "summary": "Category:Rivers: Wikimedia category."}))


HEARING_RECORDS = [
    ("CONFIRMATION HEARINGS ON FEDERAL APPOINTMENTS", "Government Publishing Office U.S. Congress Senate Committee on Judiciary CONFIRMATION HEARINGS ON FEDERAL APPOINTMENTS Date(s) Held: 2002-05-09, 2002-05-23, 2002-06-13, 2002-06-27, 2002-07-23 107th Congress, 2nd Session GPO Document Source: CHRG-107shrg86939 Superintendents of Documents ID: Y 4.J 89/2 Related Items:"),
    ("MIDNIGHT REGULATIONS: EXAMINING EXECUTIVE BRANCH OVERREACH", "Government Publishing Office U.S. Congress House of Representatives Committee on Science, Space, and Technology MIDNIGHT REGULATIONS: EXAMINING EXECUTIVE BRANCH OVERREACH Date(s) Held: 2016-02-10 114th Congress, 2nd Session GPO Document Source: CHRG-114hhrg20850 Superintendents of Documents ID: Y 4.SCI 2 Witnesses: Ms. Jane Doe, President, Alliance to Save Energy Mr. John Doe, Director of Regulator Policy, American Action Forum Related Items: Congressional Serial No. 114-60"),
]


def test_hearing_records_are_stubs():
    for title, body in HEARING_RECORDS:
        assert quality.is_hearing_record(body), body
        assert quality.is_stub(title, body[:300], body), body
        assert quality.stub_reason(title, body[:300], body) == "hearing_record", body


def test_prose_about_the_publisher_and_a_citation_with_the_field_pass_the_hearing_record_rule():
    assert not quality.is_hearing_record("Government Publishing Office is the federal agency that prints the Congressional Record. Its predecessor, the Government Printing Office, was created in 1860, and it has published the laws, hearings and reports of Congress since 1861.")
    assert not quality.is_hearing_record("The transcript was cited by the court. GPO Document Source: CHRG-112shrg66052 is the identifier on govinfo.gov, where the full text of the hearing is open to anyone.")
    assert not quality.is_hearing_record("")


def test_without_invisibles_mirrors_clean():
    # the same cases as tests/text_test.ts ("clean takes out the invisible characters ...")
    w = quality.without_invisibles
    assert w("an environ\u00admentally safe way") == "an environmentally safe way"
    assert w("called Cyber \u200b\u200bBullying.") == "called Cyber Bullying."
    assert w("https://www.clini\u200bcaltr\u200bials.gov; Unique") == "https://www.clinicaltrials.gov; Unique"
    assert w("provincia de Salamanca\u200e, Espa\u00f1a") == "provincia de Salamanca, Espa\u00f1a"
    assert w("\u202b\u0627\u0644\u0639\u062f\u062f\u202c 14") == "\u0627\u0644\u0639\u062f\u062f 14"
    assert w("notated as \u2060F/C\u2060.") == "notated as F/C."
    assert w("\ufeffA title") == "A title"
    # joiners stay between two letters and go anywhere else; a Kannada virama is a mark, not punctuation
    assert w("\u0645\u06cc\u200c\u0634\u0648\u062f. \u0628") == "\u0645\u06cc\u200c\u0634\u0648\u062f. \u0628"
    assert w("\u0cb8\u0ccd\u200c\u0c97\u0cc6") == "\u0cb8\u0ccd\u200c\u0c97\u0cc6"
    assert w("Czech language: \u200d he said") == "Czech language:  he said"
    assert w("\u200cstart and end\u200d") == "start and end"
    assert w("14\u200c15") == "1415"
    assert w("\u00abMot\u200c\u00bb and \u201cword\u200d\u201d") == "\u00abMot\u00bb and \u201cword\u201d"
    # Windows-1252 bytes stored as code points
    assert w("with \x91High\x92 accuracy") == "with 'High' accuracy"
    assert w("manuscript \x93Quantifying\x94 submitted") == 'manuscript "Quantifying" submitted'
    assert w("Average (1980\x962010) annual") == "Average (1980-2010) annual"
    assert w("Un roman de c\x9cur") == "Un roman de c\u0153ur"
    assert w("and so on\x85 the end") == "and so on... the end"
    assert w("a\x81b and c\x01d") == "a b and c d"
    assert w("a\ufffdb") == "a\ufffdb"
    assert w("Coral reefs recover after bleaching.") == "Coral reefs recover after bleaching."
    assert w(None) == ""


def test_usable_atoms_cleans_the_text_before_the_rules_read_it():
    a = {"id": "x1", "source": "wikinews", "title": "A title", "summary": "an environ\u00admentally safe way to dispose of the waste", "content": ABS + " environ\u00admentally"}
    b = {"id": "x2", "source": "wikinews", "title": "B", "summary": ABS, "content": ABS}
    kept, counts = quality.usable_atoms([a, b])
    assert counts["text_cleaned"] == 1
    assert kept[0]["summary"] == "an environmentally safe way to dispose of the waste"
    assert kept[0]["content"].endswith(" environmentally")
    assert kept[1] is b
    assert quality.with_text_cleaned(b) is b


def test_without_file_names_mirrors_the_wikinews_rule():
    # the same cases as tests/text_test.ts ("withoutFileNames takes the name of a missing image file ...")
    w = quality.without_file_names
    assert w("File:Oskar Lafontaine.jpg Lafontaine was the Party chair of the SPD.") == "Lafontaine was the Party chair of the SPD."
    assert w("File:Illustrazione globicefalo.JPG Six whales have died") == "Six whales have died"
    assert w("File:Kahramanmara\u015f Turkey Provinces locator.gif On Wednesday, Muhsin") == "On Wednesday, Muhsin"
    assert w("to achieve a deal between the two sides. File:2007 and 2008 Violence in Kenya.jpg President Kibaki has named") == "to achieve a deal between the two sides. President Kibaki has named"
    assert w("five years in prison and one was acquitted. File:TrialSaddam.jpg") == "five years in prison and one was acquitted."
    assert w("File:7.62x39 mm.jpg The rifle fires File:AK-47 type II Part DM-ST-89-01131.jpg ammunition") == "The rifle fires ammunition"
    assert w("The committed image: every conventional claim stays true. Profile:John Smith spoke. File: none.") == "The committed image: every conventional claim stays true. Profile:John Smith spoke. File: none."
    assert w("no name here") == "no name here"
    assert w(None) == ""


def test_without_spaced_punctuation_mirrors_the_wiki_rule():
    # the same cases as tests/text_test.ts ("withoutSpacedPunctuation closes the gap ...")
    w = quality.without_spaced_punctuation
    assert w("Rickshaw Man , also released as Muhomatsu") == "Rickshaw Man, also released as Muhomatsu"
    assert w("Eucharius R\u00f6sslin , a veces conocido como") == "Eucharius R\u00f6sslin, a veces conocido como"
    assert w("has won 162 seats . The DPA have won") == "has won 162 seats. The DPA have won"
    assert w("Population: 9,906 ; 10,703 (2002 census)") == "Population: 9,906; 10,703 (2002 census)"
    assert w('"Nando mo" and "Daikkirai Demo Arigatou" . The DVD') == '"Nando mo" and "Daikkirai Demo Arigatou". The DVD'
    assert w("Carlos Abicalil (PT) , member") == "Carlos Abicalil (PT), member"
    assert w("Current population: 1,368 .") == "Current population: 1,368."
    for t in ("'Gee, I wish . . .' About 600 people", '"talks to. . . Bush or his advisers"', "to be... . I will", "Abdulla Kurd, , was", ""):
        assert w(t) == t
    assert w(None) == ""
    # the three wiki sources only, never the title
    a = {"source": "wikipedia_es", "title": "Nagoya , Meidai", "summary": "La Universidad de Nagoya , abreviado Meidai , es una", "content": "x"}
    got = quality.with_text_cleaned(a)
    assert got["summary"] == "La Universidad de Nagoya, abreviado Meidai, es una" and got["title"] == "Nagoya , Meidai"
    b = {"source": "archive_org", "title": "T", "content": "v. ; 27 cm Comprend un index"}
    assert quality.with_text_cleaned(b) is b


def test_without_doubled_formulas_mirrors_the_doaj_rule():
    # the same cases as tests/text_test.ts ("withoutDoubledFormulas keeps the rendering ...")
    w = quality.without_doubled_formulas
    assert w("reaches its maximum at phase $$\\pi $$ \u03c0 . The results show") == "reaches its maximum at phase \u03c0 . The results show"
    assert w("cross sections of $$W^+W^-$$ W + W - pair production") == "cross sections of W + W - pair production"
    assert w("an $$F_1$$ F 1 score of $$92.4\\%$$ 92.4 % on SMAP") == "an F 1 score of 92.4 % on SMAP"
    assert w("in the accuracy of $${\\mathscr {O}}(10^{-12})$$ O(10-12) , whereas") == "in the accuracy of O(10-12) , whereas"
    assert w("repurchase $20 billion of its own stock by August 17") == "repurchase $20 billion of its own stock by August 17"
    assert w("no formula here") == "no formula here"
    assert w(None) == ""


def test_with_text_cleaned_applies_each_extract_rule_to_its_own_source_only():
    body = "File:Ivory Billed Woodpecker.jpg Thursday, April 28, 2005 Wildlife scientists confirmed on Thursday that " + ABS
    wn = {"id": "w1", "source": "wikinews", "title": "Woodpecker File:Bird.jpg found", "summary": body[:600], "content": body}
    c = quality.with_text_cleaned(wn)
    # the name goes from the title too, and the dateline the name hid comes off the body, as sql/036 does
    assert c["title"] == "Woodpecker found"
    assert c["content"].startswith("Wildlife scientists confirmed on Thursday that ")
    assert c["summary"].startswith("Wildlife scientists confirmed")
    # a Wikinews body that begins with a dateline but held no file name is left as it is
    wn2 = {"id": "w2", "source": "wikinews", "title": "T", "summary": "Thursday, April 28, 2005 " + ABS, "content": "Thursday, April 28, 2005 " + ABS}
    assert quality.with_text_cleaned(wn2) is wn2
    # the same text from another source is not touched; the formula rule runs on doaj only
    other = {"id": "o1", "source": "wikipedia", "title": "Woodpecker File:Bird.jpg found", "summary": body[:600], "content": body}
    assert quality.with_text_cleaned(other) is other
    doaj = {"id": "d1", "source": "doaj", "title": "T", "summary": "at phase $$\\pi $$ \u03c0 . " + ABS, "content": "at phase $$\\pi $$ \u03c0 . " + ABS}
    assert quality.with_text_cleaned(doaj)["content"] == "at phase \u03c0 . " + ABS
    arxiv = {"id": "x1", "source": "arxiv", "title": "T", "summary": "at phase $$\\pi $$ \u03c0 . " + ABS, "content": "at phase $$\\pi $$ \u03c0 . " + ABS}
    assert quality.with_text_cleaned(arxiv) is arxiv


VOLUME_LISTS = [
    # the five on the live Commons of 16 December 2026, all archive_org (the same cases as tests/text_test.ts)
    "v. 1. A-Hezekiah -- v. 2. Hi-Rossini -- v. 3. Rossmann-Zwyssig -- v. 4. Supplement Special edition Issued in 13 parts, 1908-16",
    "4 t. en 2 v. ; 27 cm Contiene: Vol.1: T. I (1847. XI, 310 p.) -- T. II (1847. 312 p., [2] h. l\u00e1m. pleg.) -- Vol.2: T. III (1848. VIII, 9-306 p.) -- T. IV (1848. 390 p.)",
    "Includes indexes. v. 1. General introduction. Alphonsus. A looking glasse. Orlando Furioso. Notes to plays -- v. 2. Frier Bacon and frier bongay. James the fourth. The pinner of Wakefield",
    "4 volumes in 5 : 24 cm + Vol. 1. History and climatology -- v. 2. Population and mortality -- v. 4, pt. 1. Social and judicial statistics -- v. 4, pt. 2. Schools, universities -- Appendix to volume 1. Organization, census acts and regulations",
    "Vol. 2., \"Mit Beitr\u00e4gen von ... Ferdinand Haug.\" T.1. Das badische Oberland.--T.2. Das badische Unterland",
]


def test_volume_lists_are_stubs():
    for body in VOLUME_LISTS:
        assert quality.is_volume_list(body), body
        assert quality.stub_reason("Catalogue of the collection", body[:300], body) == "volume_list", body


def test_notes_that_mention_volumes_in_a_sentence_pass_the_volume_list_rule():
    assert not quality.is_volume_list("Vol. 3 accompanied by an Appendix Reissued in 1903 as Inscriptiones Graecae, consilio et auctoritate Academiae Litterarum Regiae Borussicae editae; v. 1 and v. 4, pt. 1 of the Corpus inscriptionum Atticarum became v. 1 of the Inscriptiones Graecae")
    assert not quality.is_volume_list("Vols. I-III edited by C.E. Doble; vols. IV-V, by D.W. Rannie; vols. VI-VIII edited under the superintendence of the committee of the Oxford historical society")
    assert not quality.is_volume_list("Includes bibliographical references Imprint varies: v. 2-7, Birmingham, E. Arber. --v. 8, Westminster, A. Constable Reproductions of original title-pages")
    assert not quality.is_volume_list("A projected fourth volume, which was to contain the Cyropaedia, has apparently not been published. v. 1. Hellenica -- v. 2. Hellenica books III-VII")
    assert not quality.is_volume_list("v. 1. A-Hezekiah")
    assert not quality.is_volume_list("")


# The Internet Archive serial records on the live Commons of 28 December 2026 (82 archive_org atoms, 78 passing every older rule).
SERIAL_RECORDS = [
    "Issued also in French under title: Journaux de la Chambre des communes du Canada. ISSN 0707-9338 Merged with its Journaux de la Chambre des communes du Canada, ISSN 0707-9338; to form its Journals. ISSN 0707-9311 v. ; 27 cm Includes index",
    "Description based on: Vol. 1, no. 3 (Jan. 1889); title from cover Published: Cheverly, Md. : The Society, Feb. 1991- MLA international bibliography of books and articles on the modern languages and literatures (Complete edition)",
    "\"A biographical dictionary of contemporary women of the United States and Canada.\" Vols. for 1914/15- edited by John William Leonard SERBIB/SERLOC merged record",
    "Vols. for 1904- have title: Mitteilungen des Seminars für Orientalische Sprachen an der Königlichen Friedrich-Wilhelms-Universität zu Berlin Published: Berlin : Commissionsverlag von Georg Reimer, 1902- Editor: E. Sachau Each vol. issued in 3 parts: 1. Abt., Ostasiatische Studien; 2. Abt., Westasiatische Studien Mode of access: Internet",
    "Description based on: Vol. 6, no. 4 (Oct. 1914); title from cover Latest issue consulted: Vol. 13, no. 6 (June 1918)",
    "Index to legal periodicals Each issue has consecutive numbering in addition to volume numbering Merged with: The law journal; to form: New law journal Mode of access: Internet",
    "Editors: Nov. 1902-June 1914, T. P. O'Connor.-July 1914-April 1916, Holbrook Jackson Mode of access: Internet",
    "Published by: Municipal Publications, -1987; Municipal Journal Ltd., 1988-1995; Newman Books, 1996-2000 Issues for 1988-2012 in 2 vols. each Supplements accompany some issues Latest issue consulted: 2012 SERBIB/SERLOC merged record ACQN: aq 94016227; includes separate updates",
    "Issues for 1874-94 have no vol. numbering but constitute v. 1-19 Issued 1874-1918 by the agency under earlier names: 1874- Reichskanzler-Amt; 18 -1918, Reichsamt des Innern Superseded in 1953 by Handbuch für die Bundesrepublik Deutschland Supplements accompany some issues PREMARC/SERLOC merged record",
]


def test_serial_records_are_stubs():
    for body in SERIAL_RECORDS:
        assert quality.is_serial_record(body), body
        assert quality.stub_reason("Journal of a society", body[:300], body) == "serial_record", body


def test_prose_that_uses_a_serial_phrase_passes_the_serial_record_rule():
    # the two near misses on the live Commons of 28 December 2026: a quoted speaker, and an imprint named twice in a real description
    for body in [
        "Australia: James Gosling, the creator of the Java programming language, said last week that he believes Microsoft is wrong. He continues: \"The problem is that you have to give up the safety guarantees of the language to do it.\"",
        "The Life of S. Veronica Giuliani was written by Felippo Maria Salvatori and published: Rome : Lazzarini, 1803. The translation of the Spiritual life of the Blessed Battista Varani is from the French version published: Clermont-Ferrand, 1840. It is founded upon the collection of her revelations.",
        "The Small Air Forces Observer is a quarterly publication chronicling the people, aircraft, operations, and markings of the not-so-large air forces around the world. Each issue contains 36 advertisement-free pages of text, photos, and drawings. Journal was published from 1977 to 2018.",
        "The two banks merged with their rivals in 1998 to form the largest lender in the country, and some issues of the merger were not settled for years. The description based on the annual report counts 412 branches absorbed into the new network.",
    ]:
        assert not quality.is_serial_record(body), body
        assert quality.stub_reason("A title", body, body) is None, body
    assert not quality.is_serial_record("")
    assert not quality.is_serial_record(None)


def test_physical_description_reads_bracketed_spanish_and_in_paginations():
    # the same cases as tests/text_test.ts
    w = quality.without_physical_description
    assert w('xlviii, 1021, [1] pages ; 23 cm "List of fuller titles of books quoted in the glossary": pages xxvii-xlvii') == '"List of fuller titles of books quoted in the glossary": pages xxvii-xlvii'
    assert w("viii, 379 p., [5] leaves of plates : From ms. 119 D 44 in the Earl of Macclesfield's library") == "From ms. 119 D 44 in the Earl of Macclesfield's library"
    assert w("4 t. en 2 v. ; 27 cm Contiene: Vol.1: T. I (1847. XI, 310 p.)") == "Contiene: Vol.1: T. I (1847. XI, 310 p.)"
    assert w("3 volumes in 6 : 28 cm Augusta Co. originally included all of West Virginia") == "Augusta Co. originally included all of West Virginia"
    assert w("[28] p. : 23 cm Ridder Joris wil Kleine Ridder leren zwaardvechten.") == "Ridder Joris wil Kleine Ridder leren zwaardvechten."
    assert w("348 pages, 1 unnumbered page : 22 cm 500 recipes, those appearing in the 1988 edition") == "500 recipes, those appearing in the 1988 edition"
    assert w("Two volumes of letters, the first written in 1847.") == "Two volumes of letters, the first written in 1847."


def test_upload_credits_mirror_the_ingester():
    # the same cases as tests/text_test.ts ("isStub: a body that is the title and an upload credit is a stub")
    ccr = "California Code of Regulations, (Vol. 20), Title 15, Crime Prevention and Corrections"
    pro = ccr + " Uploaded by Public.Resource.Org. Please see our page on the California Building Standards Commission for more information on these documents."
    assert quality.stub_reason(ccr, pro[:600], pro, ["State of California"]) == "no_rest"
    google = "Book digitized by Google from the library of Harvard University and uploaded to the Internet Archive by user tpb."
    assert quality.stub_reason("Su i principii direttivi di un nuovo Codice di procedura penale", google, google) == "no_rest"
    tantric = "Collection of Tantric Works. Uploaded by Yogendra Sharma, 'Baglamukhi Rahasyam 1st Edition 1964 - Pitambara Peeth'"
    assert quality.stub_reason("Baglamukhi Rahasyam 1st Edition 1964 Pitambara Peeth", tantric, tantric, ["Yogendra Sharma"]) == "quoted_title"  # "no_rest" before that rule, 26 December 2026
    # a real description with a credit after it is kept, and the credit alone is what the rule takes out
    gimbels = "Gimbels, letter dated 26 November, 1958, to a customer about the delivery of a winter coat ordered from the catalogue, with the store manager's apology for the delay and a credit note for the postage. Digital copy created and uploaded by Gerard Arthus."
    assert quality.stub_reason("Gimbels Letter 26 November 1958", gimbels, gimbels) is None
    assert quality.without_upload_credit(gimbels) == gimbels.replace(" Digital copy created and uploaded by Gerard Arthus.", "")
    for prose in [
        "The plates were digitised by hand in 1990, and the text was checked against the first edition.",
        "Games uploaded by human players of all levels are won 11-20% of the time at the same difficulty.",
        "Please see the Data Set Revisions section of this document for detailed information.",
    ]:
        assert quality.without_upload_credit(prose) == prose
    assert quality.without_upload_credit("") == ""


def test_without_escaped_newlines_mirrors_the_openalex_rule():
    # The shape the live Commons held on 18 December 2026 (openalex W1593370041), and LaTeX commands left alone.
    w = quality.without_escaped_newlines
    assert w("parts of \\nthe organisation, such as the British \\nGeological Survey") == "parts of the organisation, such as the British Geological Survey"
    assert w("a \\nabla f and $x \\neq y$ and $\\nu$") == "a \\nabla f and $x \\neq y$ and $\\nu$"
    assert w("no break here") == "no break here"
    a = {"source": "openalex", "title": "NERC at forty", "content": "a \\nbranch of the Ordnance \\nSurvey"}
    assert quality.with_text_cleaned(a)["content"] == "a branch of the Ordnance Survey"
    # Other sources keep their text: only OpenAlex sends the written-out breaks.
    b = {"source": "arxiv", "title": "T", "content": "a \\nbranch"}
    assert quality.with_text_cleaned(b) is b


def test_without_abstract_label_mirrors_the_ingester():
    # Shapes the live Commons held on 25 December 2026 (133 doaj and openalex atoms), and sentences that are not headings.
    w = quality.without_abstract_label
    assert w("Abstract The focal ratio degradation") == "The focal ratio degradation"
    assert w("RESUMEN : En este artículo") == "En este artículo"
    assert w("Résumé Si la nomination") == "Si la nomination"
    assert w("Abstract algebra studies groups.") == "Abstract algebra studies groups."
    assert w("Summary statistics are reported.") == "Summary statistics are reported."
    assert w("Resumo: o presente estudo") == "Resumo: o presente estudo"
    a = {"source": "doaj", "title": "Abstract Algebra Today", "summary": "Abstract The study", "content": "ABSTRACT: The study. Published in X."}
    got = quality.with_text_cleaned(a)
    assert got["summary"] == "The study" and got["content"] == "The study. Published in X." and got["title"] == "Abstract Algebra Today"
    b = {"source": "wikipedia", "title": "Motion lines", "content": "Abstract line added to convey movement."}
    assert quality.with_text_cleaned(b) is b


def test_with_sentence_spaces_mirrors_the_ingester():
    # The same shapes as tests/text_test.ts (223 paper atoms on the live Commons of 25 December 2026).
    w = quality.with_sentence_spaces
    assert w("Sidik-Jonkman adjustment.ResultsFour independent cohorts") == "Sidik-Jonkman adjustment. Results Four independent cohorts"
    assert w("mechanisms of action.MethodsESCC cell lines") == "mechanisms of action. Methods ESCC cell lines"
    assert w("BackgroundDementia is common.") == "Background Dementia is common."
    assert w("des règles européennes.L'Europe de la Convention") == "des règles européennes. L'Europe de la Convention"
    assert w("a central result (p = 0.033).These results") == "a central result (p = 0.033). These results"
    for t in ("Clinical.Trials.gov NCT03173144", "Character.AI and Presentations.AI, Canva", "p.F99S", "10.1002/14651858.CD003316 in", "2500 mg.L-1", "St.Petersburg in", "https://example.org/results.Final for", "METHODOLOGY A community study"):
        assert w(t) == t
    a = {"source": "pubmed", "title": "T.Results", "summary": "It ended.ResultsFour", "content": None}
    got = quality.with_text_cleaned(a)
    assert got["summary"] == "It ended. Results Four" and got["title"] == "T.Results"
    # spaces first, then the heading: a fused heading only shows once it is apart
    assert quality.with_text_cleaned({"source": "doaj", "title": "T", "content": "ABSTRACTNormalization is"})["content"] == "Normalization is"
    # every source since 27 December 2026 (66 data_gov, archive_org, wikinews and Wikipedia atoms had lost a paragraph break)
    b = {"source": "wikinews", "title": "T.Results", "content": "It ended.Results came"}
    assert quality.with_text_cleaned(b) == {"source": "wikinews", "title": "T.Results", "content": "It ended. Results came"}
    d = {"source": "data_gov", "title": "T", "summary": "Dataset. The UTM coordinate system.The specifications", "content": "fine already."}
    assert quality.with_text_cleaned(d)["summary"] == "Dataset. The UTM coordinate system. The specifications"
    # a site name with its ending capitalised is not two sentences
    for t in ("In a report by Silicon.Com, Yahoo! said", "to GoldenPalace.Com for an original price", "by Public.Resource.Org. Please see"):
        assert w(t) == t
    assert w("seen across the Commons.Netting was used") == "seen across the Commons. Netting was used"
    c = {"source": "wikinews", "title": "T", "content": "In a report by Silicon.Com, Yahoo! said so."}
    assert quality.with_text_cleaned(c) is c


def test_an_item_title_in_quotation_marks_is_a_stub():
    """isQuotedTitle in text.ts: the file records whose title holds an abbreviation or whose collection has a long name."""
    records = [
        ("Ujjwal Nilamani Of Rupa Goswami By Pt. Durga Prasad Sharma Chaukhamba Sanskrit Pratishthan Delhi",
         "'Ujjwal Nilamani of Rupa Goswami by Pt. Durga Prasad Sharma - Chaukhamba Sanskrit Pratishthan Delhi'"),
        ("Raja Nighantu By Indra Dev Tripathi 1982 Benaras Krishnadas Academy",
         "Rare Books at Panini Kanya Maha Vidyalaya Varanasi, 'Raja Nighantu By Indra Dev Tripathi 1982 Benaras - Krishnadas Academy '"),
    ]
    for title, body in records:
        assert not quality.is_file_record(body), body
        assert quality.stub_reason(title, body, body) == "quoted_title", body
    kept = [
        ("San Diego City and County Directory - 1912",
         'Directory of San Diego local residents and businesses containing, "An alphabetical list of business firms and private citizens of San Diego City, Coronado, National City and all other towns and postoffices throughout the county"'),
        ("Three O'Clock in the Morning", 'Paul Whiteman recorded the waltz "Three O\'Clock in the Morning"'),
        ("Karoshi", 'A Japanese term for death from overwork, "karoshi"'),
    ]
    for title, body in kept:
        assert not quality.is_quoted_title(title, body), body
    assert "quoted_title" in quality.STUB_RULES


def test_without_tex_dashes_mirrors_the_ingester():
    # the same cases as tests/text_test.ts ("withoutTexDashes reads the dashes TeX writes as hyphen pairs")
    w = quality.without_tex_dashes
    assert w("Karush--Kuhn--Tucker (KKT) point") == "Karush-Kuhn-Tucker (KKT) point"
    assert w("a computable primal--dual residual and the Cramér--von Mises criterion") == "a computable primal-dual residual and the Cramér-von Mises criterion"
    assert w("the G--Equivariant Gromov--Wasserstein distance on Lorenz--96 with C_2--actions") == "the G-Equivariant Gromov-Wasserstein distance on Lorenz-96 with C_2-actions"
    assert w("both existing baselines---symmetric LFHT and closeness testing---require more samples") == "both existing baselines - symmetric LFHT and closeness testing - require more samples"
    assert w("Employee voice -- the discretionary expression of ideas -- creates value") == "Employee voice - the discretionary expression of ideas - creates value"
    assert w("access to the model--and no knowledge of secret keys or model weights--to produce text") == "access to the model - and no knowledge of secret keys or model weights - to produce text"
    assert w("a high-stakes commercial setting--e.g., whether to describe it") == "a high-stakes commercial setting - e.g., whether to describe it"
    assert w("total LDH and LDH5--the worse the parameters; graph symmetries --in terms of its automorphism group-- make it") == "total LDH and LDH5 - the worse the parameters; graph symmetries - in terms of its automorphism group - make it"
    assert w("the Life Span Study (1950--2003) of encoders of 5.5M--1.01B parameters, 94--98% coverage, 4.91x--13.68x faster") == "the Life Span Study (1950 to 2003) of encoders of 5.5M to 1.01B parameters, 94 to 98% coverage, 4.91x to 13.68x faster"
    for t in ("Simulation-Free Schrödinger Bridges", "a state-of-the-art encoder-decoder", ""):
        assert w(t) == t
    assert w(None) == ""
    # applied to the three paper sources that go through delatex, title included, and to no other source
    a = {"source": "arxiv", "title": "Hamilton--Jacobi--Bellman Equations", "summary": "We study primal--dual methods---and their limits.", "content": None}
    got = quality.with_text_cleaned(a)
    assert got["title"] == "Hamilton-Jacobi-Bellman Equations" and got["summary"] == "We study primal-dual methods - and their limits."
    g = {"source": "gutenberg", "title": "Pride and Prejudice", "content": "Subjects: Courtship -- Fiction; England -- Fiction"}
    assert quality.with_text_cleaned(g) is g


# The tables of contents pasted into Internet Archive descriptions on the live Commons of 31 December 2026 (16 archive_org
# atoms; the same cases as tests/text_test.ts, so the two mirrors are checked against the same text).
CONTENTS_LISTS = [
    # title, body, what is left, the stub rule that then fires or None
    ("Draftsman 2, NAVPERS 10473",
     "This manual was written for men in the Navy and Naval Reserve who are studying for advancement to Draftsman 2. The qualifications for advancement are listed in appendix II. How you fit in 1 Instruments and equipment 9 Pictorial drawings 30 Mathematics 56 Machine parts 99 Development of surfaces 138 Heating, ventilating, and air conditioning 170 Aeronautical drafting 199 Electrical and electronic drawings 241 Appendix I. Answers to quizzes 530 II. Qualifications for advancement in rating 544 Index 573",
     "This manual was written for men in the Navy and Naval Reserve who are studying for advancement to Draftsman 2. The qualifications for advancement are listed in appendix II.", None),
    ("FM 30-102 Opposing Forces: Europe",
     "FM 30-102 Opposing Forces: Europe . 1977-11-18 Introduction i Chapter 1 Personnel and Weapons 1-1 Chapter 2 Basic Tactical Doctrine 2-1 Chapter 3 The Motorized Rifle Company 3-1 Chapter 4 The Tank Company 4-1 Chapter 5 The Motorized Rifle Battalion 5-1 Appendix A Organization, Personnel Weapons and Equipment Charts A-l Appendix B Order of Battle Holdings B-l Digitized by Google Books.",
     "FM 30-102 Opposing Forces: Europe . 1977-11-18", "label"),
    ("FM 3-55.93 Long Range Unit Surveillance Operations",
     "US Army Field Manual # FM 3-55.93 Long Range Unit Surveillance Operations 2009-06-23. Preface xiii Summary of Change xv Chapter 1 FULL-SPECTRUM OPERATIONS 1 -1 Section I. TYPES AND COMBINATIONS OF ARMY OPERATIONS 1-1 Four Types of Army Operations 1-1 Intelligence 1-2 Section II. INFANTRY RECONNAISSANCE AND SURVEILLANCE UNITS 1-2 Characteristics 1-2",
     "US Army Field Manual # FM 3-55.93 Long Range Unit Surveillance Operations 2009-06-23.", "no_rest"),
    ("Psychology of Intelligence Analysis",
     "Center for the Study of Intelligence, Central Intelligence Agency 1999 Table of Contents Author's Preface Foreword by Douglas MacEachin Introduction by Jack Davis PART I--OUR MENTAL MACHINERY Chapter 1: Thinking About Thinking; Chapter 2: Perception: Why Can't We See What Is There to Be Seen?; Chapter 3: Memory: How Do We Remember What We Know? PART II--TOOLS FOR THINKING Chapter 4: Strategies for Analytical Judgment PART IV--CONCLUSIONS Chapter 14: Improving Intelligence Analysis",
     "Center for the Study of Intelligence, Central Intelligence Agency 1999", None),
    ("THE HISTORY OF THE MEDICAL DEPARTMENT OF THE UNITED STATES NAVY IN WORLD WAR II Volume 1",
     "Navmed P-5031 Table of Contents FOREWORD PREFACE ILLUSTRATIONS TABLES .. .. .. . . ... . . . .. . CHAPTER I. Facilities of the Medical Department of the Navy . . . . . . 1 Continental and Extracontinental Hospitals . . . . . . . . . . . . . . . 1 Development of Mobile and Base Hospitals . . .. . . . . . . . . . . . . 17 Special Augmented Hospitals . . . . . . . . . . . . . . . . . . . 37 Medical Facilities; European, Atlantic and African Theaters . . . . 37 Submarine Medicine . .. . . . . . . . . . . . . . . . . . . 42",
     "Navmed P-5031", "label"),
    ("Electronics Technician 3 Navy Training Course (NAVPERS 10188-B)",
     "CONTENTS 1. Advancement 1 2. Electronics Safety Precautions 9 3. Component and Equipment Nomenclature and Designations 17 4. Technical Publications and Records 33 5. Electronic Installations 43 6. Use of Test Equipment 98 7. Use of Test Equipment 128 Digitized by www.dtic.mil",
     "", "empty"),
    ("Fundamentals of Electronics, Volume 1b: Basic Electricity, Alternating Current",
     "This book is part of a nine-volume set. The chapters in this second book about Alternating Current are: 8. Alternating Current...143 9. Inductance...163 10. Capacitance...195 11. Series Circuits and Resonance...221 12. Parallel Circuits and Resonance...269 13. AC Network Analysis...303 14. Measuring Devices...319",
     "This book is part of a nine-volume set. The chapters in this second book about Alternating Current are:", None),
]


def test_contents_lists_are_cut_and_what_is_left_decides():
    for title, body, left, rule in CONTENTS_LISTS:
        assert quality.without_contents_list(body) == left, title
        a = {"id": "a1", "source": "archive_org", "title": title, "summary": body[:600], "content": body}
        c = quality.with_text_cleaned(a)
        assert c["content"] == left, title
        assert c["summary"] == left[:600], title
        assert quality.stub_reason(c["title"], c["summary"], c["content"]) == rule, title
    # the summary is cut where the content is, even when its 600 characters alone hold too few entries to be a run
    title, body, left, rule = CONTENTS_LISTS[5]
    a = {"id": "a2", "source": "archive_org", "title": title, "summary": body[:60], "content": body}
    assert quality.with_text_cleaned(a)["summary"] == ""


def test_contents_list_rule_keeps_dates_prose_and_other_sources():
    # "2004-07." is a date, not the mark "07." of a seventh entry
    body = "U.S. Army Training Circular # TC 9-64 Communications-Electronics Fundamentals: Wave Propagation, Transmission Lines, and Antennas. 2004-07. Preface ix Chapter 1 WAVE PROPAGATION 1-1 Learning Objectives 1-1 What is Propagation? 1-2 Principles of Wave Motion 1 -2 Sound Waves 1-15 Lightwaves 1-23 Summary 1-39"
    assert quality.without_contents_list(body) == "U.S. Army Training Circular # TC 9-64 Communications-Electronics Fundamentals: Wave Propagation, Transmission Lines, and Antennas. 2004-07."
    for prose in [
        "Bar-Tender's Guide price $2.00 by Jerry Thomas 1866 La V\u00e9ritable Mani\u00e8re de faire le Punch 1867 Six Hundred Receipts by John Marquart 1868 The complete Practical Distiller 1869 Cooling Cups and Dainty Drinks by William Terrington 1870",
        'This is an early version of "The Bartholomew Plan". It includes an errata slip pasted to the page before the Table of Contents, and the maps are bound at the back.',
        "After the first round the top 5 was. 1 Stephen J. Gordon 2 Luke McShane 3 Nigel Short 4 Sarunas Sulskis 5 Simon K Williams",
        "In Chapter 3 the author turns to the Tank Company, and Part 2 of the book, some 200 pages, is given over to the order of battle of each front in 1944.",
    ]:
        assert quality.contents_list_start(prose) == -1, prose
        assert quality.without_contents_list(prose) == prose
    # the legend of a land-cover raster reads as a run, and is kept because the rule runs on archive_org only
    legend = "This level 1 layer contains seventeen classes: Value Land Cover 0 Unknown 11 Open Water 12 Perennial Snow 21 Developed 22 Barren Land 31 Deciduous Forest 41 Evergreen Forest 42 Mixed Forest 43 Herbaceous 71 Hay 81 Cultivated Crops 82 Woody Wetlands 90"
    assert quality.contents_list_start(legend) >= 0
    dg = {"id": "d1", "source": "data_gov", "title": "Bighorn Canyon", "summary": legend[:600], "content": legend}
    assert quality.with_text_cleaned(dg) is dg
    assert quality.without_contents_list("") == ""
    assert quality.without_contents_list(None) == ""


def test_contents_list_ruled_with_dashes_is_cut_and_a_model_number_is_not_a_leader():
    # a navy awards manual stored 2 January 2027: dash and underscore leaders broken by OCR after a "CONTENTS" label
    intro = "NAVPERS 15,790 The primary purpose of decorations, medals, commendations and citations, either individual or by units, is to recognize and reward acts or services of distinction which were above and beyond that normally expected and which distinguished the individual or unit among those performing similar acts or services."
    lst = " CONTENTS Section Page 1. General Instructions Concerning Decorations, Medals, Badges, Ribbons and Devices----------- --------------------------- 1 (1) The primary purpose of decorations, medals, commendations and citations --------------------- 1 (2) Recommendations----- --- --- ---------------------- ----------- 1 (3) Time Limits ------------ --- ------- - - -------------- - --------- 1 (4) Delegation of Authority ___ _ ----- ---------------------------- 1 (5) Posthumous Awards-------- -------- - ------------- ----------- 1 (6) Presentation of Decorations----------------------------------- 1 (7) Replacement of Medals---------- - - -------- ------- - - - - - ------- 1 2. Precedence of Decorations. Medals, Badges and Ribbons_______ _____ _____ 2 3. Table of Regulations Concerning Decorations and Ribbons- ~----- -------- 3 4. Medal of Honor----- - ----------------- ---5 5. Medal of Honor ( 1917-18)--------- - ---------------------------- 5 6. Medal of Honor Roll__________________ ___ ____ ___ 6 7. Brevet Medal __ _______ ____ 6"
    assert quality.without_contents_list(intro + lst) == intro
    assert quality.contents_list_start(intro + lst) == len(intro) + 1
    a = {"id": "a3", "source": "archive_org", "title": "Decorations, Medals, Ribbons, Badges", "summary": (intro + lst)[:600], "content": intro + lst}
    cleaned = quality.with_text_cleaned(a)
    assert cleaned["content"] == intro and cleaned["summary"] == intro
    # a truck manual's list of models (archive_org, kept): each hyphen is a model number's, not a leader
    models = "The following models of vehicles are covered by this manual: Weapon carrier WC-51 Weapon carrier with winch WC-52 Carryall WC-53 Ambulance WC-54 Command WC-56 Command with winch WC-57 Radio WC-58 Telephone installation WC-59"
    assert quality.contents_list_start(models) == -1
    assert quality.without_contents_list(models) == models


def test_upload_credits_with_an_address_are_cut_from_archive_bodies_and_the_summary_follows():
    # archive_org atoms on the live Commons of 1 January 2027: the credit follows a quoted extract, with the library's
    # address after it and no stop before the address (UPLOAD_CREDIT_RE in text.ts, widened that day)
    extract = '"This manual provides guidance for developing the rifle marksmanship proficiency of the individual soldier and is applicable to both nuclear and nonnuclear warfare."'
    kept = "FM 23-71 Rifle Marksmanship 1964-07-31 " + extract
    for credit in [
        " Digitized by the Combined Arms Research Library Digital Library, US Army Combined Arms Center http://cgsc.cdmhost.com/cdm/",
        " Digitized by the Combined Arms Research Library Digital Library, US Army Combined Arms Center. http://cgsc.cdmhost.com/cdm/",
        " Digitized by AHEC (U.S. Army Heritage Collections) http://www.carlisle.army.mil/ahec/",
        " Digitized by http://www.afhso.af.mil/",
        " Originally digitized by unwcc.org",
        " Digitized by Google Books Cover title",
    ]:
        assert quality.without_upload_credit(kept + credit) == kept, credit
    assert quality.without_upload_credit("Published in Fulton, New York. Digitized from the microfilm by http://www.fultonhistory.com.") == "Published in Fulton, New York."
    # the stored description loses the credit and the summary is the first 600 characters of what is left, trimmed
    long = "In the winter of 1943 the school moved to Bowman Field, where " * 12 + extract
    a = {"id": "a1", "source": "archive_org", "title": "FM 23-71 Rifle Marksmanship", "summary": long[:600], "content": long + " Digitized by AHEC (U.S. Army Heritage Collections) http://www.carlisle.army.mil/ahec/"}
    c = quality.with_text_cleaned(a)
    assert c["content"] == long
    assert c["summary"] == long[:600].strip()
    # a credit mentioned in prose is left alone, and the rule runs on archive_org only
    for prose, source in [
        ("The images have been digitized by the library's Digital Imaging Unit with assistance from outside contractors, according to a press release issued by the library.", "wikinews"),
        ("Both websites run on videos uploaded by their users, and do not condone the uploading of copyrighted material.", "wikinews"),
        ("After the author's death in 1925, the 1913 edition entered the public domain and was digitized by volunteers, becoming freely available online.", "gutenberg"),
    ]:
        assert quality.without_upload_credit(prose) == prose, prose
        o = {"id": "o1", "source": source, "title": "T", "summary": prose, "content": prose}
        assert quality.with_text_cleaned(o) is o
    w = {"id": "w1", "source": "wikinews", "title": "T", "summary": kept, "content": kept + " Digitized by Google Books."}
    assert quality.with_text_cleaned(w) is w
