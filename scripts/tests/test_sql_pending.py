"""scripts/sql_pending.py: which files it runs, and that it refuses any database that is not on this machine."""
import os
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import sql_pending as sp  # noqa: E402


def test_only_local_databases_are_accepted():
    for ok in ("postgresql://postgres@localhost/x", "postgres://u:p@127.0.0.1:5433/x", "postgresql://postgres@[::1]/x"):
        assert sp.is_local(ok), ok
    for no in ("postgresql://postgres:pw@db.bfldflbkebyapfagsxnr.supabase.co:5432/postgres", "postgresql://localhost@db.example.org/x",
               "postgresql://postgres@localhost/x?host=db.example.org", "postgresql://localhost,db.example.org/x",
               "host=db.example.org dbname=x", "service=live", "x", ""):
        assert not sp.is_local(no), no
    with pytest.raises(SystemExit):
        sp.main(["--dsn", "postgresql://postgres@db.example.org/x"])


def test_the_cleanup_files_are_found_in_order_and_the_rest_named():
    changing, other = sp.cleanup_files(os.path.join(sp.ROOT, "sql"))
    names = [os.path.basename(p)[:3] for p in changing]
    assert names == sorted(names) and names[0] == "010"
    assert {"017", "036", "039", "041", "042"} <= set(names)
    # a source, an answer log, a search function and an export function change no atom
    assert {"011", "022", "029", "040"} <= {os.path.basename(p)[:3] for p in other}


def test_array_literals_survive_quotes_and_commas():
    assert sp.array_literal(None) is None
    assert sp.array_literal([]) == "{}"
    assert sp.array_literal(['Doe, Jane', 'A "B" C\\D']) == '{"Doe, Jane","A \\"B\\" C\\\\D"}'


def test_the_bundle_holds_each_file_unchanged_and_in_order(tmp_path):
    a, b = tmp_path / "010_a.sql", tmp_path / "011_b.sql"
    a.write_text("select 1;\n")
    b.write_text("select 2;\n")
    text = sp.bundle([str(a), str(b)])
    assert text.index("010_a.sql") < text.index("select 1;") < text.index("011_b.sql") < text.index("select 2;")
