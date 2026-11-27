# Maintaining learning data

KotobaCore includes data derived from OpenJLPT, JMdict and KANJIDIC2. The app
works offline; data updates are prepared by maintainers and included in a new
release. See [third-party notices](../THIRD_PARTY_NOTICES.md) for attribution,
licence terms and source versions.

EDRDG requires a regular update procedure. Check upstream data and licence
terms at least monthly and before every release, and record the result and any
follow-up in a public maintenance record. A check is not a substitute for an
update when the data has changed.

1. Compare the bundled data with current [OpenJLPT](https://github.com/evanclan/OpenJLPT),
   [JMdict](https://www.edrdg.org/dokuwiki/doku.php?id=wiki_index.php_jmdict-edict_dictionary_project)
   and [KANJIDIC2](https://www.edrdg.org/dokuwiki/doku.php?id=wiki_index.php_kanjidic_project)
   releases. Record versions, source URLs, hashes, licensing and any changes.
2. Check that each source permits redistribution. JMdict translations other
   than English have separate rights. Tatoeba examples require individual
   attribution and licence checks; do not import them without those checks.
3. Review changes to words, readings, meanings, translations and examples.
   Keep the vocabulary, kanji cards, kanji details and both reference languages
   consistent. Update the bundled notices and documentation for any changes.
4. Preserve stable IDs, SRS progress, answer history, overrides and favourites.
   Resolve ambiguous matches deliberately and use a tested migration and backup
   when identities must change.
5. Run `swift build`, `swift run KotobaCoreCoreTestRunner`, the dictionary
   validator and `swift Scripts/check_learning_data.swift`. Package the app
   and run `swift Scripts/check_packaged_resources.swift`. Review the output and
   document any remaining limitations before release.
