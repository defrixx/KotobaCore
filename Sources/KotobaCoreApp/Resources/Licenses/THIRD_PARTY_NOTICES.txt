# Third-party notices

The app's project-created icon and synthesized answer feedback tones are
available under the project's MIT License. The icon uses no external images or
fonts, and the tones use no recorded samples.

## OpenJLPT grammar

The grammar resource is adapted from the OpenJLPT contributors' grammar
dataset, commit `0d1d3410bec90bd4098a7c72de820543cb4f707c`:
[OpenJLPT](https://github.com/evanclan/OpenJLPT). OpenJLPT identifies its grammar points,
explanations and example sentences as original contributor content. KotobaCore
selects or replaces examples, revises some English meanings and explanations,
changes the data format and identifiers, and adds Russian translations and
explanations. Fifteen Japanese and English examples
were newly written for KotobaCore. The adapted grammar data is
licensed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/);
the license text is bundled with the application. OpenJLPT does not endorse
this project. Russian text was self-reviewed, without an independent review.
An [upstream notice](Licenses/OpenJLPT-NOTICE.md) for the complete OpenJLPT
dataset is included in the source repository; not every upstream source or
asset mentioned there is included in KotobaCore.

## KANJIDIC2

The kanji resources adapt KANJIDIC2 data from the Electronic Dictionary
Research and Development Group (EDRDG), compiled by James W. Breen and EDRDG,
via OpenJLPT commit `0d1d3410bec90bd4098a7c72de820543cb4f707c`.
OpenJLPT reports KANJIDIC2 database version 2026-272, created 2026-09-29;
this is its declaration, not an independent hash of the original database.
KotobaCore selects and reformats records, adds Russian meanings and separately
written word examples, and assigns new identifiers. The English learner-facing
glosses were edited for clarity and usage; the raw source glosses are retained
separately in the kanji detail resource.

Copyright © James William Breen and the Electronic Dictionary Research and
Development Group. KANJIDIC2 and derived data are available under the
[Creative Commons Attribution-ShareAlike 4.0 International license](https://creativecommons.org/licenses/by-sa/4.0/).
See the [EDRDG General Dictionary Licence Statement](https://www.edrdg.org/edrdg/licence.html)
and the [KANJIDIC project](https://www.edrdg.org/dokuwiki/doku.php?id=wiki_index.php_kanjidic_project).
EDRDG does not endorse this project.

## Vocabulary and JLPT levels

The vocabulary and kanji level assignments are adapted from OpenJLPT at the
commit above, under CC BY-SA 4.0. OpenJLPT attributes these levels and its
vocabulary English glosses to Jonathan Waller's
[JLPT Resources](https://www.tanos.co.uk/jlpt/). The site's
[sharing statement](https://www.tanos.co.uk/jlpt/sharing/) says that material
not being sold is licensed under Creative Commons BY with credit; it does not
identify a license version. OpenJLPT describes the lists as CC BY.
An [archived copy of that statement](https://web.archive.org/web/20251114165345id_/https://www.tanos.co.uk/jlpt/sharing/)
is available if the original page is unavailable.
The levels are unofficial approximations, not an official JLPT syllabus.
OpenJLPT adds 172 supplementary jōyō kanji absent from Waller's lists and
assigns their levels using the easiest OpenJLPT word containing each character,
or N1 if no such word is found. These assignments are OpenJLPT's additions.
OpenJLPT also uses JMdict, from EDRDG and James W. Breen, for vocabulary
identifiers, parts of speech and corrections; see the
[JMdict project documentation](https://www.edrdg.org/dokuwiki/doku.php?id=wiki_index.php_jmdict-edict_dictionary_project) and the EDRDG
licence statement above. OpenJLPT reports a JMdict snapshot created 2026-09-29.
An offline copy of the [JMdict DTD documentation](https://www.edrdg.org/jmdict/jmdict_dtd_h.html)
is bundled; its exact version has not been matched to that reported snapshot.

KotobaCore selects 100 vocabulary entries per level, assigns new IDs and adds
separately written Russian and English meanings and examples. The supplied
vocabulary examples do not use OpenJLPT's Tatoeba example fields. The adapted
data is distributed under CC BY-SA 4.0; the application code is separately
licensed under MIT. The English study text received an editorial pass against the Japanese
entries and examples; no independent human linguistic review is claimed. The bilingual reference also uses a
mechanically selected set of 35 repeated expressions and their romanizations
from the same OpenJLPT vocabulary snapshot, with separately written meanings;
its other explanations and examples were written for KotobaCore.

EDRDG requests a regular update procedure for applications using its data.
The project's proposed maintainer process is documented in
[maintaining third-party data](Docs/update-third-party-data.md); the existence
of the procedure does not establish that future checks have taken place.

## KotobaCore editorial additions

The 25 foundational vocabulary entries, their examples and translations, and the
original 〜てよかった grammar entry and example were written for KotobaCore.
These learning-data additions are released under CC BY-SA 4.0, not attributed
to OpenJLPT or to the user’s private learning materials. Level placement is
editorial and the set is not an official or comprehensive JLPT syllabus.
