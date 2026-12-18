"""Run with python3 -m unittest discover -s scripts/i18n."""

import unittest

from build_catalog import swift_placeholder_order, to_format_string


class CatalogFormatTests(unittest.TestCase):
    def test_integer_keeps_its_type_when_location_moves_first(self):
        names = swift_placeholder_order(r"\(days) days at \(place.name)")
        self.assertEqual(
            to_format_string(r"\(place.name) for \(days) days", names, "%lld days at %@"),
            "%2$@ for %1$lld days",
        )

    def test_nested_swift_expressions_preserve_source_order(self):
        name = "format.number(azimuth, fraction: 0)"
        self.assertEqual(
            to_format_string(r"\(label) \(format.number(azimuth, fraction: 0))", [name, "label"], "%@ %@"),
            "%2$@ %1$@",
        )

    def test_invalid_substitution_never_becomes_a_format_string(self):
        for text in [r"\(x)", r"\(x) \(x)", r"\(x) \(z)", r"%1$@ \(y)", r"\(x) \(y) %@"]:
            with self.subTest(text=text), self.assertRaises(ValueError):
                to_format_string(text, ["x", "y"], "%lld %@")

    def test_rejects_unclosed_interpolation_after_valid_arguments(self):
        with self.assertRaises(ValueError):
            to_format_string(r"\(name) \(unfinished", ["name"], "%@")

    def test_rejects_missing_or_unsupported_compiler_formats(self):
        for source in ["no format", "%d", "%1$@", "%@ %@"]:
            with self.subTest(source=source), self.assertRaises(ValueError):
                to_format_string(r"\(number)", ["number"], source)
