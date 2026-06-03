# Project Rules

- Use lowercase `snake_case` for all file and folder names.
- Separate words with underscores `_`.
- Do not use `CamelCase` or `PascalCase` in filenames.
- This applies to scenes, scripts, data files, and assets unless a third-party tool requires a different name.
- Prefer using many focused autoloads for global managers and services instead of letting one autoload grow too large.
- When something has important styling, layout, or visual tuning, create a proper `.tscn` scene instead of instantiating and styling it in code.
- Do not build styled UI in code unless there is a strong technical reason. Scripts should usually drive behavior, while scenes should define presentation.
- Reserve code-built nodes for highly dynamic/generated content where scene authoring is not a good fit, such as procedural geometry or runtime-only debug primitives.
