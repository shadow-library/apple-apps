# Files in and out of Shadow Folio

What an import reads, what each export holds, and what is lost on the way. Everything happens on the device: no file is sent anywhere, and no address in a file is
fetched. How to run the app is in [folio-setup.md](folio-setup.md), how it is built in [folio-architecture.md](folio-architecture.md).

## Which file for what

| To | Use |
| -- | --- |
| Keep everything, or move to another device without sync | A backup (`.foliobackup`) |
| Hand some pages to another workspace, lossless | A pages file (`.foliopages`) |
| Go on in another app, or edit in one and come back | Markdown |
| Read in a browser | HTML |
| Calculate with a database | CSV |
| Print or send | PDF |

Only the first two are lossless. A backup holds every record, those a newer version wrote included, and every attachment that is on the device. The app also makes
backups by itself once a day and before a restore or a large import; **those list the attachments and do not contain them**, since the files are in the
workspace as long as it is there. Seven days, four weeks and three of each other kind are kept. They lie beside the workspace on the same device, so they help against
a mistake and not against a lost device.

A pages file holds the pages with what is inside them, the templates of their databases' rows and the tags their views name. Where a page shows a reusable block, the
file has a copy of what it says, as any copy has of a reusable block that was deleted. A two-way relation whose other database stays behind goes along as a relation
of its own, with the links it showed.

## Import

Files or a folder are chosen, dropped on the outlined place of the import sheet (on the Mac on the sidebar too) or opened from another app. They are read first and
shown as a list of pages, counts and warnings; nothing is written until Import is pressed, and Undo Import puts the pages into the trash. The tags it made stay,
since those pages can be taken out again. Before a large import a backup is made.

| From | Comes along | Is lost |
| ---- | ----------- | ------- |
| Notion, HTML export (recommended) | Pages in their order, databases with every row and type, relations, files, callouts, toggles, columns, tables, icons, covers, colors | Views, filters, sorts, grouping, comments, history, permissions; formulas and rollups keep their results; people become text; the group of a status is guessed |
| Notion, Markdown & CSV export | The same without icons, covers and colors; types are told from the values | As above |
| A folder of Markdown (Obsidian and others) | Folders, `[[links]]`, headings in links, pictures, front matter (title, tags, icon, cover, dates; the rest in a small table) | `#tags` stay words, embedded notes become links |
| HTML | Text, lists, tables, pictures, links between the files | Scripts, styles, forms, frames |
| CSV, TSV | A database for each file, with types told from the values | |
| Text, pictures, other files | A page with them | |
| Markdown export of Shadow Folio | Everything, under new ids: types, formulas, relations, views, tags, covers, times. A file that was edited wins over the record beside it | What the text of an edited page cannot say: colors of blocks, synced blocks, the shown view |
| HTML export of Shadow Folio | Pages with tables | Databases, the alignment of pictures |

Limits: 100,000 files and as many pages, 8 GB unpacked, 64 MB for one attachment, 32 MB for one text. An archive over 4 GB, with more than 65,535 files or with file
names in an old encoding has to be unpacked first.

## Export

One page, a page with what is inside it, a database or the workspace. The result is one file where that is enough and a `.zip` otherwise.

| Format | Holds | Leaves out |
| ------ | ----- | ---------- |
| Markdown | A file for each page, folders as in the workspace, a CSV for each database, the attachments, and `folio.json` with what Markdown cannot say, for an import back | Templates, reusable blocks, versions, conflicts |
| HTML | The same pages as a site without scripts, readable offline | The same, and the types of a database |
| CSV | The rows of each database with the values as text | Everything but databases |
| PDF | What the pages say, folded blocks included, with links, page numbers and an outline | Rows of a database after the first 500; tables are read by VoiceOver as paragraphs |

Within a page, Markdown and HTML show the first 500 rows of a database too; its own file has all of them. The export says what it left out. Attachments that are not on the device are downloaded first where the storage has them.

## The Notion tests

The fixtures under `Packages/FolioKit/Fixtures/import` were written by hand after the form of Notion's exports. No export made by Notion itself has been read yet, so
the first real one is a check of its own (6.1 in [hardware-checklist-folio.md](hardware-checklist-folio.md)).
