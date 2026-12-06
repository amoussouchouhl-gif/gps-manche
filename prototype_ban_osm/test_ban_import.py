import unittest
from ban_import import read_ban_csv


class BanImportTests(unittest.TestCase):
    def test_filters_manche_and_missing_voie(self):
        content = (
            "id,id_fantoir,code_insee,lon,lat\n"
            "a,500010001,50001,-1.5,49.2\n"
            "b,500010002,50001,-1.4,49.1\n"
            "c,140010001,14001,-0.3,49.1\n"
            "d,,50001,-1.5,49.2\n"
        )
        result = read_ban_csv(content)
        self.assertEqual([a.address_id for a in result], ["a", "b"])

    def test_rejects_invalid_coordinates(self):
        content = "id,id_fantoir,code_insee,lon,lat\na,v,50001,999,49\nb,v,50001,foo,49\n"
        self.assertEqual(read_ban_csv(content), [])

    def test_official_semicolon_delimiter_and_bom(self):
        content = (
            "\\ufeffid;id_fantoir;code_insee;lon;lat\\n"
            "a;500010001;50001;-1.5;49.2\\n"
            "b;;50001;-1.4;49.1\\n"
        )
        # Explicit BOM character in a BAN-style semicolon export.
        content = content.replace("\\\\ufeff", chr(0xfeff)).replace("\\\\n", "\\n")
        self.assertEqual([a.address_id for a in read_ban_csv(content)], ["a"])

    def test_missing_columns(self):
        with self.assertRaises(ValueError):
            read_ban_csv("id,lat\na,49\n")


if __name__ == "__main__":
    unittest.main()
