# The novel format

What a chapter's text and a `.shadownovel` file may hold. Novel Forge writes it, Shadow Reader reads it, and a catalog source (`Docs/catalog-hosting.md`) uses the same chapter text. One parser reads it everywhere: `MarkdownParser` in `ShadowReading`.

## Chapter text

A chapter is Markdown in UTF-8. Paragraphs are separated by a blank line. Everything below is optional.

| Content | Write |
|---|---|
| Italic, bold, struck out | `*word*`, `**word**`, `~~word~~` |
| Scene break | `***` on a line of its own |
| Heading | `## Title` |
| Quote | `> Text` |
| List | `- Item` or `1. Item`; indent by two spaces for a list inside it |
| Footnote | `word[^1]` in the text and `[^1]: The note.` on its own line |
| Line break inside a paragraph | two spaces, or `\`, at the end of the line |
| Link | `[text](https://…)` or `<https://…>` |
| Image | `![caption](image)` on a line of its own |

### Tables

A header row, a divider row, then the rows. Colons in the divider align a column. Cells take the inline styles; write a `|` inside a cell as `\|`. A header row left blank is not shown.

```
| Attribute | Value | Change |
|:----------|------:|:------:|
| Strength  | 12    | **+1** |
```

### Panels

A fenced block whose first word names the panel; the rest of that line is its title and may be left out.

````
```system Status Window
[You have opened the **Ember Ledger**.]

|          |    |
|----------|---:|
| Strength | 12 |
| Focus    | 31 |

New skill: *Read the Ash*
```
````

| Word | For |
|---|---|
| `system` | A window the story's system shows: status, notices, skills, quests |
| `letter` | A letter, a notice, a page of a diary |
| `chat` | Messages, one `Name: message` on each line |
| `note` | The author speaking to the readers, outside the story |

Inside a panel every line keeps its own line, and tables, lists and the inline styles work. In `chat` only the inline styles do. To put a fence inside a panel, open the outer one with four backticks.

### What degrades, and what never works

- A fence with any other word is shown as plain, unstyled text, its title as the first line, so a panel added later stays readable in an older app.
- Raw HTML is shown as the text it is.
- A web image (`https://…`) is never fetched; its caption is shown.
- A link opens only for `http`, `https` and `mailto`, after the reader confirms. Novel Forge shows links as text.
- There is no ruby markup: write a reading in parentheses after the name.

## Images in a chapter

In a reading copy or a catalog source, the image's address is its `file` in the manifest, such as `![The gale](images/scenes/gale.png)`. A scene no chapter text places is shown at the start of its chapter.

In Novel Forge the address is `image:<key>`, written by "Scene Image…" in the chapter editor. An export turns it into the file's path and drops the line of an image the package cannot hold.

## The `.shadownovel` file

A zip holding `manifest.json`, the chapters and the images. The manifest's `format` is `com.shadow.apps.novelforge.reading` and its `version` 1. A reader ignores members it does not know, so members are only added; `version` rises when one changes meaning or goes.

| Member | Holds |
|---|---|
| `generatedAt` | When the file was written (ISO 8601) |
| `novel` | `id`, `title`, and optionally `description`, `tags`, `author`, `language`, `status`, `plannedChapters`, `revision`, `kind`, `direction` |
| `cover` | The cover's file |
| `chapters` | `number`, `title`, `file`, `wordCount`, and optionally `summary`, `id`, `sha256` |
| `characters` | `name`, `images`, and optionally `appearance`, `firstChapter` |
| `references` | `kind`, `name`, `images`, and optionally `description`, `firstChapter` |
| `scenes` | `chapter` (its number), `file`, and optionally `caption` |

An entry's `images` is a list of `{ "file", "caption"? }`.

`references` are the pictures of everything that is not a character. `kind` is `location`, `item`, `faction`, `creature`, `power` or `concept`; a reader shows any other kind under a heading of its own.

`firstChapter` is the first listed chapter that names the entry. Shadow Reader holds a picture back until the reader has got that far, unless they ask to see it. Novel Forge finds it by the entry's name; an entry no chapter names gets the last chapter.

```json
{
  "references": [
    {
      "kind": "location",
      "name": "The Harbor Tower",
      "description": "Ninety-one steps to the lamp.",
      "firstChapter": 2,
      "images": [{ "file": "images/references/location-harbor-tower-1.png", "caption": "From the quay" }]
    }
  ],
  "scenes": [{ "chapter": 1, "file": "images/scenes/gale.png", "caption": "The gale over the quay" }]
}
```

`Packages/NovelForgeKit/Fixtures/export/rich-novel.shadownovel` is a complete example.

### What Novel Forge leaves out

The author's notes, plans and secrets, and every hidden entry with its pictures. An entry's description is only its Appearance text, never its notes.
