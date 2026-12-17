# Built-in vocabulary

The bundled starter vocabulary contains 125 N5 entries and 100 each for N4–N1, and is
installed alongside the kanji-card resource. The resource manifest records its
hash, byte count and level counts. Parts of speech use a conservative mapping;
mixed or context-dependent cases remain `other`. Definitions repeat short
glosses.

See [third-party notices](../../../../THIRD_PARTY_NOTICES.md) for sources,
licences and attribution. Validate changes with:

```sh
swift run KotobaCoreDictionaryTool validate Sources/KotobaCoreApp/Resources/BuiltinDictionaries/builtin_dictionary.json
swift Scripts/check_learning_data.swift
```
